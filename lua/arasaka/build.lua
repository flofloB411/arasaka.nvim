-- Build, run, test, check, debug: detect the project (CMake/Make/Cargo/Python/
-- single file), build asynchronously, compiler errors to quickfix + diagnostics, progress in the status line.
local U = require("arasaka.util")
local S = require("arasaka.settings")
local uv = vim.uv
local M = { running = nil, last = nil, bps = {} }

local ns_diag = vim.api.nvim_create_namespace("arasaka_build")
local ns_bp = vim.api.nvim_create_namespace("arasaka_breakpoints")
M.cfg_path = U.data .. "/projects.json"

local function exe(b) return vim.fn.executable(b) == 1 end

-- ---------------------------------------------------------------- project data (arguments, target)

local function cfg_all() return U.json_read(M.cfg_path) or {} end
function M.cfg(root) return cfg_all()[root] or {} end
function M.cfg_set(root, key, value)
  local all = cfg_all()
  all[root] = all[root] or {}
  all[root][key] = value
  local ok, err = U.json_write(M.cfg_path, all)
  if not ok then U.err("Project data not saved: " .. tostring(err)) end
end

-- ---------------------------------------------------------------- detection

local function up_all(dir, name, stop)
  local out, d = {}, dir
  while d do
    if uv.fs_stat(d .. "/" .. name) then out[#out + 1] = d end
    if d == stop or d == "/" then break end
    local p = vim.fs.dirname(d)
    if p == d then break end
    d = p
  end
  return out
end

local function venv_python(root)
  for _, d in ipairs({ root, vim.env.VIRTUAL_ENV and vim.fs.dirname(vim.env.VIRTUAL_ENV .. "/x") or nil }) do
    if d and uv.fs_stat(d .. "/.venv/bin/python") then return d .. "/.venv/bin/python" end
  end
  if vim.env.VIRTUAL_ENV and uv.fs_stat(vim.env.VIRTUAL_ENV .. "/bin/python") then
    return vim.env.VIRTUAL_ENV .. "/bin/python"
  end
  return "python3"
end
M.venv_python = venv_python

-- { kind, root, file, ft, name }
function M.detect(path)
  local buf = vim.api.nvim_get_current_buf()
  local ft = vim.bo[buf].filetype
  if not path then
    path = vim.api.nvim_buf_get_name(buf)
    if path == "" or vim.bo[buf].buftype ~= "" then
      path, ft = vim.fn.getcwd(), ""
    end
  else
    ft = vim.filetype.match({ filename = path }) or ""
  end
  local dir = U.is_dir(path) and path or vim.fs.dirname(path)
  local git = U.git_root(dir)
  local p = { file = (not U.is_dir(path)) and path or nil, ft = ft, dir = dir }
  local cargo = up_all(dir, "Cargo.toml", git)
  if #cargo > 0 then
    p.kind, p.root = "cargo", cargo[1]
    return p
  end
  local cm = up_all(dir, "CMakeLists.txt", git or dir)
  if #cm > 0 then
    p.kind, p.root = "cmake", cm[#cm]
    return p
  end -- topmost CMakeLists = project root
  local mk = up_all(dir, "Makefile", git or dir)
  if #mk == 0 then mk = up_all(dir, "makefile", git or dir) end
  if #mk > 0 and (ft == "c" or ft == "cpp" or ft == "" or ft == "make") then
    p.kind, p.root = "make", mk[1]
    return p
  end
  if ft == "python" then
    local py = vim.fs.find({ "pyproject.toml", "setup.py", "setup.cfg" }, { path = dir, upward = true, limit = 1 })[1]
    p.kind, p.root = "python", py and vim.fs.dirname(py) or (git or dir)
    return p
  end
  local single =
    { c = true, cpp = true, sh = true, bash = true, zsh = true, lua = true, javascript = true, rust = true }
  if p.file and single[ft] then
    p.kind, p.root = "file", dir
    return p
  end
  p.kind, p.root = nil, git or dir
  return p
end

-- ---------------------------------------------------------------- commands

local function bin_dir()
  local d = vim.fn.stdpath("cache") .. "/arasaka/bin"
  vim.fn.mkdir(d, "p")
  return d
end

-- single-file binary: name + short hash of the path (two main.cpp do not clash)
function M.single_bin(file)
  local h = vim.fn.sha256(file):sub(1, 8)
  return bin_dir() .. "/" .. vim.fn.fnamemodify(file, ":t:r") .. "-" .. h
end

local function compile_cmd(p)
  local cpp = p.ft == "cpp"
  local cc = cpp and (exe("g++") and "g++" or "clang++") or (exe("gcc") and "gcc" or "clang")
  local args = {
    cc,
    "-std=" .. (cpp and S.get("cpp_std") or S.get("c_std")),
    "-Wall",
    "-Wextra",
    "-Wpedantic",
    "-fdiagnostics-color=never",
  }
  if S.get("build_type") == "Release" then
    vim.list_extend(args, { "-O2", "-DNDEBUG" })
  else
    vim.list_extend(args, { "-g", "-O0" })
  end
  if S.get("sanitizers") then args[#args + 1] = "-fsanitize=address,undefined" end
  vim.list_extend(args, { p.file, "-o", M.single_bin(p.file) })
  if not cpp then args[#args + 1] = "-lm" end
  return args
end

function M.build_dir(root) return root .. "/build" end

-- build: list of steps { {cmd, title}, ... } (CMake: configure first when needed)
function M.build_steps(p)
  if p.kind == "cmake" then
    local bdir = M.build_dir(p.root)
    local steps = {}
    local cache = U.read_file(bdir .. "/CMakeCache.txt") or ""
    local bt = S.get("build_type")
    if cache == "" or not cache:find("CMAKE_BUILD_TYPE:STRING=" .. bt, 1, true) then
      local conf =
        { "cmake", "-S", p.root, "-B", bdir, "-DCMAKE_BUILD_TYPE=" .. bt, "-DCMAKE_EXPORT_COMPILE_COMMANDS=ON" }
      if cache == "" and exe("ninja") then vim.list_extend(conf, { "-G", "Ninja" }) end
      steps[#steps + 1] = { conf, "CMAKE CONFIGURE" }
    end
    steps[#steps + 1] = { { "cmake", "--build", bdir, "--parallel" }, "BUILD" }
    return steps
  elseif p.kind == "make" then
    return {
      { { "make", "-C", p.root, "-j" .. (uv.available_parallelism and uv.available_parallelism() or 4) }, "MAKE" },
    }
  elseif p.kind == "cargo" then
    return { { { "cargo", "build", "--message-format=short" }, "CARGO BUILD" } }
  elseif p.kind == "file" and (p.ft == "c" or p.ft == "cpp") then
    return { { compile_cmd(p), "COMPILE" } }
  end
  return nil
end

-- check (lint) for script languages
function M.check_steps(p)
  if p.ft == "python" and exe("ruff") then
    return { { { "ruff", "check", "--output-format=concise", "--no-fix", p.file or p.root }, "RUFF CHECK" } }
  elseif (p.ft == "sh" or p.ft == "bash") and exe("shellcheck") then
    return { { { "shellcheck", "-f", "gcc", p.file }, "SHELLCHECK" } }
  elseif p.ft == "c" or p.ft == "cpp" then
    if p.file and exe("clang-tidy") then
      local args = { "clang-tidy", "--quiet", p.file }
      if not (p.kind == "cmake" and uv.fs_stat(M.build_dir(p.root) .. "/compile_commands.json")) then
        vim.list_extend(args, { "--", "-std=" .. (p.ft == "cpp" and S.get("cpp_std") or S.get("c_std")) })
      else
        table.insert(args, 2, "-p=" .. M.build_dir(p.root))
      end
      return { { args, "CLANG-TIDY" } }
    end
  end
  return nil
end

-- ELF programs in the build folder (CMake/Make): candidates for :Run
function M.executables(dir, depth)
  local out = {}
  local function walk(d, lvl)
    local fd = uv.fs_scandir(d)
    if not fd then return end
    while true do
      local name, t = uv.fs_scandir_next(fd)
      if not name then break end
      local p = d .. "/" .. name
      if
        t == "directory"
        and lvl < (depth or 3)
        and name ~= "CMakeFiles"
        and name:sub(1, 1) ~= "."
        and name ~= "_deps"
      then
        walk(p, lvl + 1)
      elseif t == "file" then
        local st = uv.fs_stat(p)
        if st and bit.band(st.mode, 73) ~= 0 and not name:match("%.so[%.%d]*$") then
          local f = io.open(p, "rb")
          local magic = f and f:read(4)
          if f then f:close() end
          if magic == "\127ELF" then out[#out + 1] = p end
        end
      end
    end
  end
  walk(dir, 1)
  table.sort(out)
  return out
end

-- guess the main program: same name as the project folder, otherwise the only non-test program
function M.main_program(list, root)
  local name = vim.fs.basename(root)
  local non_test = {}
  for _, x in ipairs(list) do
    local b = vim.fs.basename(x)
    if b == name then return x end
    if not b:lower():find("test") then non_test[#non_test + 1] = x end
  end
  return #non_test == 1 and non_test[1] or nil
end

-- program to run (list without arguments) or nil + reason
function M.program(p, cb)
  if p.kind == "file" then
    if p.ft == "c" or p.ft == "cpp" then return cb({ M.single_bin(p.file) }, vim.fs.dirname(p.file)) end
    if p.ft == "sh" or p.ft == "bash" then return cb({ "bash", p.file }, p.dir) end
    if p.ft == "zsh" then return cb({ "zsh", p.file }, p.dir) end
    if p.ft == "lua" then return cb({ "nvim", "-l", p.file }, p.dir) end
    if p.ft == "javascript" then return cb({ "node", p.file }, p.dir) end
    if p.ft == "rust" and exe("rustc") then
      local out = M.single_bin(p.file)
      return cb({ "sh", "-c", 'rustc -g -o "$1" "$2" && exec "$1" "${@:3}"', "sh", out, p.file }, p.dir)
    end
  elseif p.kind == "python" then
    local target = p.file or M.cfg(p.root).target
    if not target then return U.warn("Run: no Python file open") end
    return cb({ venv_python(p.root), target }, p.root)
  elseif p.kind == "cargo" then
    return cb({ "cargo", "run", "--" }, p.root)
  elseif p.kind == "cmake" or p.kind == "make" then
    local dir = p.kind == "cmake" and M.build_dir(p.root) or p.root
    local saved = M.cfg(p.root).target
    if saved and uv.fs_stat(saved) then return cb({ saved }, p.root) end
    local list = M.executables(dir)
    if #list == 0 then return U.err("Run: no program found in " .. U.short(dir) .. "") end
    if #list == 1 then return cb({ list[1] }, p.root) end
    local main = M.main_program(list, p.root)
    if main then return cb({ main }, p.root) end
    U.select(list, { prompt = "Which program?", format_item = function(x) return x:sub(#dir + 2) end }, function(c)
      if c then
        M.cfg_set(p.root, "target", c)
        cb({ c }, p.root)
      end
    end)
    return
  end
  U.warn("Run: nothing set up for '" .. (p.ft ~= "" and p.ft or "?") .. "'")
end

local function args_of(p)
  local key = p.file or p.root
  local a = M.cfg(p.root).args
  if type(a) == "table" then return a[key] or a["*"] or "" end
  return ""
end

-- split an argument string like the shell (single/double quotes)
function M.split_args(s)
  local out, cur, q, i, any = {}, {}, nil, 1, false
  while i <= #s do
    local c = s:sub(i, i)
    if q then
      if c == q then
        q = nil
      elseif c == "\\" and q == '"' and i < #s then
        i = i + 1
        cur[#cur + 1] = s:sub(i, i)
      else
        cur[#cur + 1] = c
      end
    elseif c == "'" or c == '"' then
      q, any = c, true
    elseif c:match("%s") then
      if #cur > 0 or any then
        out[#out + 1] = table.concat(cur)
        cur, any = {}, false
      end
    elseif c == "\\" and i < #s then
      i = i + 1
      cur[#cur + 1] = s:sub(i, i)
    else
      cur[#cur + 1] = c
    end
    i = i + 1
  end
  if #cur > 0 or any then out[#out + 1] = table.concat(cur) end
  return out
end

-- ---------------------------------------------------------------- execution (async) + quickfix

local EFM_PY = [[%A  File "%f"\, line %l%.%#,%Z%[%^ ]%\@=%m,%C%.%#]]
local log = { buf = nil }

local function log_buf()
  if not (log.buf and vim.api.nvim_buf_is_valid(log.buf)) then
    log.buf = U.scratch("arasaka-buildlog", "hide")
    vim.b[log.buf].arasaka_title = "BUILD-LOG"
  end
  return log.buf
end

M.log_buf = log_buf

local function log_append(lines)
  local b = log_buf()
  vim.bo[b].modifiable = true
  vim.api.nvim_buf_set_lines(b, -1, -1, false, lines)
  vim.bo[b].modifiable = false
  local pn = package.loaded["arasaka.panel"]
  if pn then pn.on_log() end
end

-- progress from ninja "[12/40]" or make/cmake "[ 40%]"
function M.parse_progress(line)
  local a, b = line:match("^%[(%d+)/(%d+)%]")
  if a then return tonumber(a) / math.max(1, tonumber(b)) end
  local pct = line:match("^%[%s*(%d+)%%%]")
  if pct then return tonumber(pct) / 100 end
  return nil
end

-- output -> quickfix + diagnostics; returns errors, warnings
function M.publish(lines, title, cwd)
  vim.diagnostic.reset(ns_diag)
  local efm = vim.go.errorformat .. "," .. EFM_PY
  local old = vim.fn.getcwd()
  -- relative paths in compiler output refer to the build's working folder
  if cwd and cwd ~= old then pcall(vim.cmd.lcd, vim.fn.fnameescape(cwd)) end
  vim.fn.setqflist({}, " ", { title = "荒坂 // " .. title, lines = lines, efm = efm })
  if cwd and cwd ~= old then pcall(vim.cmd.lcd, vim.fn.fnameescape(old)) end
  local items = vim.tbl_filter(function(i) return i.valid == 1 end, vim.fn.getqflist())
  vim.fn.setqflist({}, "r", { items = items, title = "荒坂 // " .. title })
  local errors, warns, by_buf = 0, 0, {}
  for _, it in ipairs(items) do
    local t = (it.type or ""):upper()
    local text = it.text or ""
    local sev
    if t == "E" or text:match("^%s*error") or text:match("^%s*fatal") then
      errors, sev = errors + 1, vim.diagnostic.severity.ERROR
    elseif t == "W" or text:match("^%s*warning") then
      warns, sev = warns + 1, vim.diagnostic.severity.WARN
    else
      sev = (t == "N" or text:match("^%s*note")) and vim.diagnostic.severity.HINT or vim.diagnostic.severity.INFO
    end
    if it.bufnr > 0 and it.lnum > 0 then
      by_buf[it.bufnr] = by_buf[it.bufnr] or {}
      table.insert(by_buf[it.bufnr], {
        lnum = it.lnum - 1,
        col = math.max(0, (it.col or 1) - 1),
        severity = sev,
        message = (text:gsub("^%s*%a+:%s*", "")),
        source = "build",
      })
    end
  end
  for b, d in pairs(by_buf) do
    if vim.api.nvim_buf_is_valid(b) then vim.diagnostic.set(ns_diag, b, d) end
  end
  return errors, warns, #items
end

local function finish_toast(ok, title, errors, warns, ms)
  local t = ("%.1f s"):format(ms / 1000):gsub("%.", ",")
  if ok and errors == 0 then
    U.info(("%s // OK in %s%s"):format(title, t, warns > 0 and (" – " .. warns .. " warning(s)") or ""))
  else
    U.err(
      ("%s // %d error(s), %d warning(s) – %s\n]q/[q jump, :copen list, :BuildLog log"):format(
        title,
        errors,
        warns,
        t
      )
    )
  end
end

-- steps one after another; on_done(ok) at the end
function M.exec(steps, opts)
  opts = opts or {}
  if M.running then return U.warn("Already running: " .. M.running.title) end
  local b = log_buf()
  vim.bo[b].modifiable = true
  vim.api.nvim_buf_set_lines(b, 0, -1, false, {})
  vim.bo[b].modifiable = false
  local all, t0, i = {}, uv.hrtime(), 0
  M.last_cwd = opts.cwd
  if require("arasaka.settings").get("panel") and require("arasaka.config").enabled("panel") then
    require("arasaka.panel").on_build_start()
  end
  local function step_done(ok)
    local ms = (uv.hrtime() - t0) / 1e6
    local title = opts.title or steps[#steps][2]
    local errors, warns = M.publish(all, title, opts.cwd)
    M.running = nil
    M.last = { ok = ok and errors == 0, errors = errors, warns = warns, ms = ms, title = title, at = uv.now() }
    vim.defer_fn(function() vim.cmd.redrawstatus() end, 6000)
    vim.cmd.redrawstatus()
    if not opts.quiet then finish_toast(ok, title, errors, warns, ms) end
    local in_panel = false
    if require("arasaka.settings").get("panel") and require("arasaka.config").enabled("panel") then
      in_panel = require("arasaka.panel").on_build_done(errors, warns)
    end
    if not in_panel and (errors > 0 or warns > 0) and opts.open_qf ~= false then
      vim.cmd("botright copen 8")
      vim.cmd("wincmd p")
    end
    if opts.on_done then U.try("Build", opts.on_done, ok and errors == 0) end
  end
  local function run_next()
    i = i + 1
    local st = steps[i]
    if not st then return step_done(true) end
    M.running = { title = st[2], pct = nil, step = i, steps = #steps }
    log_append({ "$ " .. table.concat(st[1], " ") })
    vim.cmd.redrawstatus()
    local carry = { out = "", err = "" }
    local function on_data(kind)
      return function(_, data)
        if not data then return end
        -- strip colour codes: some tools colour even into a pipe
        local text = carry[kind] .. data:gsub("\27%[[%d;]*[mK]", "")
        local lines = vim.split(text, "\n", { plain = true })
        carry[kind] = table.remove(lines)
        if #lines == 0 then return end
        vim.schedule(function()
          vim.list_extend(all, lines)
          log_append(lines)
          for _, l in ipairs(lines) do
            local p = M.parse_progress(l)
            if p and M.running then M.running.pct = p end
          end
          vim.cmd.redrawstatus()
        end)
      end
    end
    local ok, err = pcall(vim.system, st[1], {
      cwd = opts.cwd,
      text = true,
      stdout = on_data("out"),
      stderr = on_data("err"),
      env = { NO_COLOR = "1", NINJA_STATUS = "[%f/%t] " },
    }, function(r)
      vim.schedule(function()
        for _, k in ipairs({ "out", "err" }) do
          if carry[k] ~= "" then
            all[#all + 1] = carry[k]
            log_append({ carry[k] })
          end
        end
        log_append({ ("[Exit %d]"):format(r.code), "" })
        if r.code ~= 0 then return step_done(false) end
        run_next()
      end)
    end)
    if not ok then
      log_append({ "could not start: " .. tostring(err) })
      all[#all + 1] = tostring(err)
      step_done(false)
    end
  end
  run_next()
end

-- status line: "⚙ BUILD ▰▰▱▱▱ 40%" or briefly afterwards "✔ BUILD 1.2 s" / "✘ 3 ERRORS"
function M.status_segment()
  local r = M.running
  if r then
    local s = "%#ArasakaSep#//%#ArasakaBuild# " .. U.icon(0xf013) .. " " .. r.title:gsub("%%", "%%%%")
    if r.pct then
      local n = math.floor(r.pct * 8 + 0.5)
      s = s
        .. " %#ArasakaLspBar#"
        .. string.rep("▰", n)
        .. "%#ArasakaLspDim#"
        .. string.rep("▱", 8 - n)
        .. "%#ArasakaLspTxt# "
        .. math.floor(r.pct * 100)
        .. "%%"
    else
      s = s .. "%#ArasakaLspTxt# …"
    end
    return s .. " "
  end
  local l = M.last
  if l and uv.now() - l.at < 6000 then
    if l.ok then
      return ("%%#ArasakaSep#//%%#ArasakaHint# ✔ %s %s "):format(
        l.title:gsub("%%", "%%%%"),
        (("%.1f s"):format(l.ms / 1000):gsub("%.", ","))
      )
    end
    return ("%%#ArasakaSep#//%%#ArasakaRoot# ✘ %d ERRORS "):format(l.errors)
  end
  return ""
end

-- ---------------------------------------------------------------- commands

local function save_all() pcall(vim.cmd, "silent! wall") end

function M.build(on_done)
  save_all()
  local p = M.detect()
  local steps = M.build_steps(p)
  if not steps then
    steps = M.check_steps(p)
    if not steps then
      if on_done then return on_done(true) end
      return U.info("Build: not needed for this file type")
    end
  end
  M.exec(steps, {
    cwd = p.root,
    on_done = function(ok)
      if p.kind == "cmake" then M.link_compile_commands(p.root) end
      if on_done then on_done(ok) end
    end,
  })
end

-- clangd looks for compile_commands.json in the project root
function M.link_compile_commands(root)
  local cc, link = M.build_dir(root) .. "/compile_commands.json", root .. "/compile_commands.json"
  if uv.fs_stat(cc) and not uv.fs_lstat(link) then uv.fs_symlink(cc, link) end
end

function M.check()
  save_all()
  local p = M.detect()
  local steps = M.check_steps(p)
  if not steps then return U.warn("Check: no lint tool for '" .. p.ft .. "'") end
  M.exec(steps, { cwd = p.root })
end

local function needs_build(p)
  return p.kind == "cmake" or p.kind == "make" or (p.kind == "file" and (p.ft == "c" or p.ft == "cpp"))
end

-- run: compiled languages are built first, then started in the floating terminal
function M.run(extra)
  save_all()
  local p = M.detect()
  local function go()
    M.program(p, function(cmd, cwd)
      local name = vim.fs.basename(p.file or cmd[#cmd])
      vim.list_extend(cmd, M.split_args(args_of(p)))
      if extra then vim.list_extend(cmd, extra) end
      require("arasaka.term").open(cmd, {
        title = "RUN // " .. name,
        cwd = cwd,
        keep = true,
        width = 0.85,
        height = 0.75,
        on_exit = function(code, tbuf)
          if code ~= 0 and p.kind == "python" and tbuf and vim.api.nvim_buf_is_valid(tbuf) then
            -- Python traceback into quickfix (the terminal content is already visible)
            local lines = vim.api.nvim_buf_get_lines(tbuf, 0, -1, false)
            local e = M.publish(lines, "PYTHON", cwd)
            if e > 0 then U.warn("Traceback in the quickfix list (:copen)") end
          end
        end,
      })
    end)
  end
  if needs_build(p) then
    M.build(function(ok)
      if ok then go() end
    end)
  else
    go()
  end
end

function M.test()
  save_all()
  local p = M.detect()
  local steps
  if p.kind == "cmake" then
    local function run_tests()
      require("arasaka.term").open(
        { "ctest", "--test-dir", M.build_dir(p.root), "--output-on-failure" },
        { title = "TESTS // ctest", cwd = p.root, keep = true }
      )
    end
    return M.build(function(ok)
      if ok then run_tests() end
    end)
  elseif p.kind == "cargo" then
    steps = { { { "cargo", "test" }, "CARGO TEST" } }
  elseif p.kind == "python" or p.ft == "python" then
    steps = { { { venv_python(p.root), "-m", "pytest", "-q", "--tb=short", "-p", "no:cacheprovider" }, "PYTEST" } }
  elseif p.kind == "make" then
    steps = { { { "make", "-C", p.root, "test" }, "MAKE TEST" } }
  end
  if not steps then return U.warn("Tests: nothing found (ctest/pytest/cargo test/make test)") end
  M.exec(steps, { cwd = p.root, open_qf = true })
end

function M.configure()
  local p = M.detect()
  if p.kind ~= "cmake" then return U.warn("Not a CMake project") end
  local bdir = M.build_dir(p.root)
  local conf = {
    "cmake",
    "-S",
    p.root,
    "-B",
    bdir,
    "-DCMAKE_BUILD_TYPE=" .. S.get("build_type"),
    "-DCMAKE_EXPORT_COMPILE_COMMANDS=ON",
  }
  if not uv.fs_stat(bdir .. "/CMakeCache.txt") and exe("ninja") then vim.list_extend(conf, { "-G", "Ninja" }) end
  M.exec({ { conf, "CMAKE CONFIGURE" } }, {
    cwd = p.root,
    on_done = function(ok)
      if ok then M.link_compile_commands(p.root) end
    end,
  })
end

function M.clean()
  local p = M.detect()
  if p.kind == "cmake" then
    return M.exec({ { { "cmake", "--build", M.build_dir(p.root), "--target", "clean" }, "CLEAN" } }, { cwd = p.root })
  end
  if p.kind == "make" then return M.exec({ { { "make", "-C", p.root, "clean" }, "MAKE CLEAN" } }, { cwd = p.root }) end
  if p.kind == "cargo" then return M.exec({ { { "cargo", "clean" }, "CARGO CLEAN" } }, { cwd = p.root }) end
  if p.file then
    os.remove(M.single_bin(p.file))
    return U.info("Binary removed")
  end
end

function M.set_args()
  local p = M.detect()
  local key = p.file or p.root
  U.input({ prompt = "Arguments for " .. vim.fs.basename(key) .. ": ", default = args_of(p) }, function(s)
    if s == nil then return end
    local all = M.cfg(p.root).args
    all = type(all) == "table" and all or {}
    all[key] = s
    M.cfg_set(p.root, "args", all)
    U.info("Arguments: " .. (s == "" and "(none)" or s))
  end)
end

function M.choose_target()
  local p = M.detect()
  if p.kind ~= "cmake" and p.kind ~= "make" then return U.warn("Choose target: only for CMake/Make") end
  local dir = p.kind == "cmake" and M.build_dir(p.root) or p.root
  local list = M.executables(dir)
  if #list == 0 then return U.err("No program built yet (:Build)") end
  U.select(list, { prompt = "Program for :Run / F5", format_item = function(x) return x:sub(#dir + 2) end }, function(c)
    if not c then return end
    M.cfg_set(p.root, "target", c)
    U.info("Target: " .. c:sub(#dir + 2))
  end)
end

function M.valgrind()
  if not exe("valgrind") then return U.err("valgrind is missing (package: valgrind)") end
  if S.get("sanitizers") then
    return U.warn("valgrind and sanitizers exclude each other (:Settings → sanitizers off)")
  end
  local p = M.detect()
  M.build(function(ok)
    if not ok then return end
    M.program(p, function(cmd, cwd)
      local full =
        vim.list_extend({ "valgrind", "--leak-check=full", "--track-origins=yes", "--error-exitcode=1" }, cmd)
      vim.list_extend(full, M.split_args(args_of(p)))
      require("arasaka.term").open(full, { title = "VALGRIND", cwd = cwd, keep = true, width = 0.9, height = 0.8 })
    end)
  end)
end

function M.show_log()
  if require("arasaka.settings").get("panel") and require("arasaka.config").enabled("panel") then
    return require("arasaka.panel").open("build", { focus = true })
  end
  local b = log_buf()
  vim.cmd("botright 14split")
  vim.api.nvim_win_set_buf(0, b)
  vim.wo.number, vim.wo.relativenumber, vim.wo.wrap = false, false, true
  vim.cmd("normal! G")
end

-- ---------------------------------------------------------------- breakpoints + debugger

local function bp_render(buf)
  vim.api.nvim_buf_clear_namespace(buf, ns_bp, 0, -1)
  local f = vim.api.nvim_buf_get_name(buf)
  for l in pairs(M.bps[f] or {}) do
    if l <= vim.api.nvim_buf_line_count(buf) then
      vim.api.nvim_buf_set_extmark(
        buf,
        ns_bp,
        l - 1,
        0,
        { sign_text = "●", sign_hl_group = "ArasakaBreak", priority = 30 }
      )
    end
  end
end

local function termdebug_running() return vim.fn.exists(":Gdb") == 2 end

function M.toggle_breakpoint()
  local buf = vim.api.nvim_get_current_buf()
  local f = vim.api.nvim_buf_get_name(buf)
  if f == "" then return end
  local l = vim.fn.line(".")
  M.bps[f] = M.bps[f] or {}
  local on = not M.bps[f][l]
  M.bps[f][l] = on or nil
  bp_render(buf)
  if termdebug_running() then vim.cmd(on and "Break" or "Clear") end
end

function M.breakpoints()
  local out = {}
  for f, ls in pairs(M.bps) do
    for l in pairs(ls) do
      out[#out + 1] = { f, l }
    end
  end
  table.sort(out, function(a, b) return a[1] == b[1] and a[2] < b[2] or a[1] < b[1] end)
  return out
end

local function setup_termdebug()
  vim.g.termdebug_config = { wide = 1, sign = "▶", winbar = 1, map_K = 0, map_minus = 0, map_plus = 0 }
  pcall(vim.cmd, "packadd termdebug")
end

function M.debug()
  save_all()
  local p = M.detect()
  if p.kind == "python" then
    local cmd = { venv_python(p.root), "-m", "pdb" }
    local bps = M.breakpoints()
    for _, b in ipairs(bps) do
      vim.list_extend(cmd, { "-c", ("break %s:%d"):format(b[1], b[2]) })
    end
    if #bps > 0 then vim.list_extend(cmd, { "-c", "continue" }) end
    cmd[#cmd + 1] = p.file
    vim.list_extend(cmd, M.split_args(args_of(p)))
    return require("arasaka.term").open(
      cmd,
      { title = "DEBUG // pdb (h = help, n/s/c/q)", cwd = p.root, keep = true, width = 0.9, height = 0.8 }
    )
  end
  if not needs_build(p) then return U.warn("Debug: C/C++ (gdb) and Python (pdb)") end
  if not exe("gdb") then return U.err("gdb is missing (package: gdb)") end
  if S.get("build_type") == "Release" then U.warn("Build type Release: no debug info (:Settings → build type)") end
  M.build(function(ok)
    if not ok then return end
    M.program(p, function(cmd)
      setup_termdebug()
      local bps, args = M.breakpoints(), M.split_args(args_of(p))
      vim.api.nvim_create_autocmd("User", {
        pattern = "TermdebugStartPost",
        once = true,
        callback = function()
          vim.schedule(function()
            for _, b in ipairs(bps) do
              pcall(vim.fn.TermDebugSendCommand, ("break %s:%d"):format(b[1], b[2]))
            end
            if #args > 0 then
              pcall(
                vim.fn.TermDebugSendCommand,
                "set args " .. table.concat(vim.tbl_map(vim.fn.shellescape, args), " ")
              )
            end
            pcall(vim.fn.TermDebugSendCommand, "run")
            U.info("DEBUG // F5 continue, F10 over, F11 into, S-F11 out, F9 breakpoint, :Gdb console")
          end)
        end,
      })
      -- Termdebug brings its own :Run; ours comes back when gdb ends
      local CMD = require("arasaka.commands")
      CMD.release({ "Run" })
      vim.api.nvim_create_autocmd("User", {
        pattern = "TermdebugStopPost",
        once = true,
        callback = function()
          vim.schedule(function() CMD.restore({ "Run" }) end)
        end,
      })
      vim.cmd("Termdebug " .. vim.fn.fnameescape(cmd[1]))
    end)
  end)
end

-- F keys: gdb commands while it runs, otherwise start debugging
function M.key(action)
  if not termdebug_running() then
    if action == "continue" then return M.debug() end
    return U.warn("No debugger running (F5 starts one)")
  end
  local map = { continue = "Continue", over = "Over", step = "Step", finish = "Finish", stop = "Stop" }
  vim.cmd(map[action])
end

-- called from keys.lua (only when the module is already loaded)
function M.on_buf_enter(buf)
  if M.bps[vim.api.nvim_buf_get_name(buf)] then bp_render(buf) end
end

M._ns_diag = ns_diag
return M
