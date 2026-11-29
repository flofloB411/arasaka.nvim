-- Friction guard: catches the everyday situations in which Vim stops you with a raw error,
-- a "Press ENTER" or a surprise question, and does the meant thing or explains it in one line.
--   :W :Q :Wq …        silently fixed          :Grpe            "did you mean :Grep?"
--   :!cmd              output as a toast       q:               :q
--   /x, n, :s no match "No match" hint         gf, Ctrl-] miss  hint instead of E447/E426
--   :w no name/no perm asks / points to :SudoWrite
--   file changed outside while edited: no W12 question; crash swap: recovered without questions
local U = require("arasaka.util")
local M = {}

-- ---------------------------------------------------------------- helpers

-- Damerau-Levenshtein distance (transpositions count as one: "Grpe" -> "Grep" = 1)
function M.distance(a, b)
  a, b = a:lower(), b:lower()
  local la, lb = #a, #b
  if math.abs(la - lb) > 3 then return 99 end
  local d = {}
  for i = 0, la do
    d[i] = { [0] = i }
  end
  for j = 0, lb do
    d[0][j] = j
  end
  for i = 1, la do
    for j = 1, lb do
      local cost = a:sub(i, i) == b:sub(j, j) and 0 or 1
      d[i][j] = math.min(d[i - 1][j] + 1, d[i][j - 1] + 1, d[i - 1][j - 1] + cost)
      if i > 1 and j > 1 and a:sub(i, i) == b:sub(j - 1, j - 1) and a:sub(i - 1, i - 1) == b:sub(j, j) then
        d[i][j] = math.min(d[i][j], d[i - 2][j - 2] + 1)
      end
    end
  end
  return d[la][lb]
end

-- closest existing command; own (capitalised) commands win ties
function M.suggest(name)
  if not name or name == "" then return nil end
  local best, bd = nil, math.huge
  local limit = #name <= 4 and 1 or 2
  for _, c in ipairs(vim.fn.getcompletion("", "command")) do
    local dist = M.distance(name, c)
    if dist < bd or (dist == bd and c:match("^%u") and not (best or ""):match("^%u")) then
      best, bd = c, dist
    end
  end
  return bd <= limit and best or nil
end

-- typos of the save/quit family (Shift held too long): only when no such user command exists
local FIX = { w = true, q = true, wq = true, qa = true, wa = true, wqa = true, x = true, xa = true, e = true }

local function normal_wins()
  local n = 0
  for _, w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    if vim.api.nvim_win_get_config(w).relative == "" then n = n + 1 end
  end
  return n
end

local function writable(path)
  if vim.fn.filereadable(path) == 1 then return vim.fn.filewritable(path) == 1 end
  local dir = vim.fs.dirname(path)
  while dir and not U.is_dir(dir) do -- missing folders are created on write (qol)
    local up = vim.fs.dirname(dir)
    if up == dir then break end
    dir = up
  end
  return dir ~= nil and vim.fn.filewritable(dir) == 2
end

-- reason a plain :w of the current buffer cannot work, or nil
function M.write_problem(buf)
  buf = buf or vim.api.nvim_get_current_buf()
  local bt = vim.bo[buf].buftype
  if bt ~= "" and bt ~= "acwrite" then
    if vim.bo[buf].filetype == "arasaka-dash" then return "menu" end
    return "special"
  end
  local name = vim.api.nvim_buf_get_name(buf)
  if name == "" then return "noname" end
  if name:match("^%a[%w+.-]*://") then return nil end -- remote/plugin paths handle themselves
  if not writable(name) then return "perm" end
  return nil
end

local function ask_name(cmd)
  U.input({ prompt = "Save as: ", completion = "file" }, function(s)
    if not s or vim.trim(s) == "" then return end
    U.try("Save", vim.cmd, cmd .. " " .. vim.fn.fnameescape(vim.fn.expand(vim.trim(s))))
  end)
end

-- explain a write problem; returns true when it handled the command
local function handle_write(cmd, problem)
  if problem == "menu" then
    U.info("Main menu: nothing to save here – n creates a new file")
  elseif problem == "special" then
    U.info("Nothing to save in this window")
  elseif problem == "noname" then
    ask_name(cmd)
  elseif problem == "perm" then
    U.warn(("No permission to write %s\n:SudoWrite saves it as root"):format(U.short(vim.api.nvim_buf_get_name(0))))
  else
    return false
  end
  return true
end

-- save the current buffer (Ctrl-s): like :update, but never silent about problems
function M.save()
  local problem = M.write_problem()
  if problem then return handle_write("write", problem) end
  if not vim.bo.modified then return end
  U.try("Save", vim.cmd, "silent update")
end

-- :!cmd without range: run it and show the output as a toast instead of "Press ENTER"
function M.bang(cmd)
  local shown = cmd:gsub("%s+", " ")
  vim.system({ vim.o.shell, vim.o.shellcmdflag, cmd }, { text = true, cwd = vim.fn.getcwd() }, function(r)
    vim.schedule(function()
      local out = vim.trim((r.stdout or "") .. ((r.stderr or "") ~= "" and ("\n" .. r.stderr) or ""))
      local lines = vim.split(out, "\n", { plain = true })
      if #lines > 12 then
        out = table.concat(vim.list_slice(lines, 1, 12), "\n")
          .. ("\n… %d more lines (:Terminal for long output)"):format(#lines - 12)
      end
      local head = ("! %s  // exit %d"):format(shown, r.code)
      if out == "" then out = "(no output)" end
      local level = r.code == 0 and vim.log.levels.INFO or vim.log.levels.WARN
      vim.notify(head .. "\n" .. out, level)
      vim.cmd("silent! checktime")
    end)
  end)
end

-- pattern of a / or ? command line without a trailing offset ("/foo/e+1" -> "foo")
local function search_pattern(line, delim)
  local i, n = 1, #line
  while i <= n do
    local ch = line:sub(i, i)
    if ch == "\\" then
      i = i + 2
    elseif ch == delim then
      return line:sub(1, i - 1)
    else
      i = i + 1
    end
  end
  return line
end

function M.has_match(pat, backward)
  if pat == "" then return true end
  local flags = "n" .. (vim.o.wrapscan and "w" or "W") .. (backward and "b" or "")
  local ok, r = pcall(vim.fn.search, pat, flags)
  return not ok or r > 0 -- invalid pattern: let Vim show its own message
end

-- substitute without a match in its range (precheck, so no E486)
local function sub_has_match(p, line)
  local args = p.args and p.args[1] or line:match("s%a*%s*(.*)$") or ""
  local delim = args:sub(1, 1)
  if delim == "" or delim:match('[%w%s\\"|]') then return true end
  local pat = search_pattern(args:sub(2), delim)
  if pat == "" then return true end
  local flags = args:match(vim.pesc(delim) .. "([%a&#]*)%s*$") or ""
  if flags:find("e", 1, true) then return true end
  local l1, l2 = vim.fn.line("."), vim.fn.line(".")
  if p.range and #p.range > 0 then
    l1, l2 = p.range[1], p.range[2] or p.range[1]
  end
  local ok, rx =
    pcall(vim.regex, (vim.o.ignorecase and not (vim.o.smartcase and pat:match("%u")) and "\\c" or "") .. pat)
  if not ok then return true end
  for l = l1, l2 do
    if rx:match_line(0, l - 1) then return true end
  end
  return false
end

-- ---------------------------------------------------------------- the <CR> of the command line

local function abort_with(fn)
  vim.schedule(function() U.try("Command", fn) end)
  return "<C-c>"
end

local function keys_escape(s) return (s:gsub("<", "<lt>")) end

-- what to do with an Ex command line: nil = run it as it is, { fix = line } = run this line
-- instead, { fn = function } = do this instead (the line is not run)
function M.plan(line)
  if line:match("^%s*$") or line:find("silent!", 1, true) then return nil end
  local ok, p = pcall(vim.api.nvim_parse_cmd, line, {})
  if not ok then
    if not tostring(p):find("E492", 1, true) then return nil end
    local head, rest = line:match("^%s*(%a+)(.*)$")
    if head and FIX[head:lower()] and vim.fn.exists(":" .. head) ~= 2 then return { fix = head:lower() .. rest } end
    local name = head or vim.trim(line)
    local hint = M.suggest(name)
    return {
      fn = function()
        if hint then
          U.warn(("Unknown command :%s – did you mean :%s?"):format(name, hint))
        else
          U.warn(("Unknown command :%s – :Commands lists all"):format(name))
        end
      end,
    }
  end
  local cmd, args = p.cmd, p.args or {}
  if cmd == "!" and (not p.range or #p.range == 0) and #args > 0 and not line:match("^%s*!%s*!") then
    local shell = line:match("^%s*!(.*)$")
    return { fn = function() M.bang(shell) end }
  end
  if (cmd == "write" or cmd == "wq" or cmd == "xit" or cmd == "update") and #args == 0 then
    local problem = M.write_problem()
    if problem and not (cmd == "update" and problem ~= "noname" and not vim.bo.modified) then
      return { fn = function() handle_write(cmd, problem) end }
    end
  end
  if cmd == "close" and normal_wins() <= 1 and vim.api.nvim_win_get_config(0).relative == "" then
    return { fn = function() U.info("This is the last window – :q quits Neovim") end }
  end
  if cmd == "substitute" and not sub_has_match(p, line) then
    local a1 = args[1] or "/"
    local pat = search_pattern(a1:sub(2), a1:sub(1, 1))
    return { fn = function() U.info("No match for " .. pat) end }
  end
  return nil
end

-- run a command line through plan() (used by the SPC prompt); errors as clean toasts
function M.run(line)
  local pl = M.plan(line)
  if pl and pl.fn then return pl.fn() end
  local ok, err = pcall(vim.cmd, pl and pl.fix or line)
  if not ok then U.fail(vim.trim(line):match("^%S+") or "Command", err) end
end

-- the <CR> of the command line: an <expr> mapping, so it only decides which keys to feed
function M.cr()
  local t = vim.fn.getcmdtype()
  local line = vim.fn.getcmdline()
  if t == "/" or t == "?" then
    local pat = search_pattern(line, t)
    if not M.has_match(pat, t == "?") then
      vim.fn.histadd(t, line)
      return abort_with(function() U.info("No match for " .. pat) end)
    end
    return "<CR>"
  end
  if t ~= ":" then return "<CR>" end
  local ok, pl = pcall(M.plan, line)
  if not ok or not pl then return "<CR>" end
  if pl.fix then return "<C-u>" .. keys_escape(pl.fix) .. "<CR>" end
  vim.fn.histadd(":", line)
  return abort_with(pl.fn)
end

-- ---------------------------------------------------------------- normal mode

local function search_next(key)
  return function()
    local pat = vim.fn.getreg("/")
    if pat == "" then
      vim.schedule(function() U.info("No search yet – / starts one") end)
      return ""
    end
    if not M.has_match(pat, false) then
      vim.schedule(function() U.info("No match for " .. pat) end)
      return ""
    end
    return key
  end
end

local function goto_file()
  local f = vim.fn.expand("<cfile>")
  if f == "" then return end
  local found = vim.fn.findfile(f) ~= "" or vim.fn.filereadable(vim.fn.expand(f)) == 1 or U.is_dir(vim.fn.expand(f))
  if not found then return U.info(("No file %s – :e %s creates it"):format(f, f)) end
  local ok, err = pcall(vim.cmd, "normal! gf")
  if not ok then U.info(U._clean(err)) end
end

local function goto_tag()
  local word = vim.fn.expand("<cword>")
  local ok = pcall(vim.cmd, "normal! " .. vim.keycode("<C-]>"))
  if not ok then U.info(("No definition found for %s (no language server or tags)"):format(word)) end
end

-- ---------------------------------------------------------------- files changed outside, crash swap files

local function on_file_changed(a)
  local reason, buf = vim.v.fcs_reason, a.buf
  local name = U.short(a.file)
  if reason == "deleted" then
    vim.v.fcs_choice = ""
    U.warn(name .. " was deleted on disk – :w writes it again")
  elseif reason == "conflict" or ((reason == "changed" or reason == "mode") and vim.bo[buf].modified) then
    vim.v.fcs_choice = ""
    U.warn(name .. " changed on disk and here\n:w keeps your version, :e! loads the disk version")
  elseif reason == "changed" or reason == "mode" then
    vim.v.fcs_choice = "reload"
  else
    vim.v.fcs_choice = ""
  end
end

local recovered = {} -- file -> recovered text, filled in SwapExists, applied after reading

local function pid_alive(pid) return pid and pid > 0 and vim.uv.kill(pid, 0) == 0 end

local function on_swap_exists(a)
  local swap = vim.v.swapname
  local ok, info = pcall(vim.fn.swapinfo, swap)
  if not ok or type(info) ~= "table" or info.error then return end -- leave it to Neovim
  if pid_alive(info.pid) and info.host == vim.uv.os_gethostname() then return end -- open elsewhere: Neovim's default
  if (info.dirty or 0) == 0 then
    vim.v.swapchoice = "d" -- stale swap without changes
    return
  end
  -- unsaved changes from a crash: recover in a separate headless Neovim (no messages here)
  local tmp = vim.fn.tempname()
  local r = vim
    .system({
      vim.v.progpath,
      "--headless",
      "-u",
      "NONE",
      "-i",
      "NONE",
      "-n",
      "-r",
      swap,
      "-c",
      "write! " .. vim.fn.fnameescape(tmp),
      "-c",
      "qa!",
    }, { text = true })
    :wait(10000)
  local text = r.code == 0 and U.read_file(tmp) or nil
  os.remove(tmp)
  if not text then
    vim.v.swapchoice = "o" -- could not recover: open read-only, keep the swap file
    vim.schedule(
      function() U.warn("Swap file found and could not be recovered – opened read-only\n" .. U.short(swap)) end
    )
    return
  end
  recovered[vim.fn.fnamemodify(a.file, ":p")] = text
  vim.v.swapchoice = "d"
end

local function apply_recovered(a)
  local key = vim.fn.fnamemodify(a.file, ":p")
  local text = recovered[key]
  if not text then return end
  recovered[key] = nil
  local disk = table.concat(vim.api.nvim_buf_get_lines(a.buf, 0, -1, false), "\n") .. "\n"
  if text == disk then return end
  local lines = vim.split(text, "\n", { plain = true })
  if lines[#lines] == "" then lines[#lines] = nil end
  vim.api.nvim_buf_set_lines(a.buf, 0, -1, false, lines)
  vim.schedule(
    function()
      U.warn(
        ("Restored unsaved changes of %s after a crash\n:w keeps them, u goes back to the disk version"):format(
          U.short(a.file)
        )
      )
    end
  )
end

-- ---------------------------------------------------------------- setup

function M.setup()
  local grp = vim.api.nvim_create_augroup("ArasakaSmooth", { clear = true })
  vim.keymap.set("c", "<CR>", M.cr, { expr = true, desc = "arasaka: run the command (friction guard)" })
  vim.keymap.set("n", "q:", "<Cmd>confirm q<CR>", { desc = "Quit (q: is almost always a typo of :q)" })
  vim.keymap.set("n", "n", search_next("n"), { expr = true, desc = "Next match" })
  vim.keymap.set("n", "N", search_next("N"), { expr = true, desc = "Previous match" })
  vim.keymap.set("n", "gf", goto_file, { desc = "Go to file under the cursor" })
  vim.keymap.set("n", "<C-]>", goto_tag, { desc = "Go to definition (LSP or tags)" })
  vim.api.nvim_create_autocmd("FileChangedShell", { group = grp, callback = on_file_changed })
  vim.api.nvim_create_autocmd("SwapExists", { group = grp, callback = on_swap_exists })
  vim.api.nvim_create_autocmd("BufReadPost", { group = grp, callback = apply_recovered })
  -- first change to a read-only file: no "W10" line; saving is guarded (write_problem -> :SudoWrite)
  vim.api.nvim_create_autocmd("FileChangedRO", {
    group = grp,
    callback = function(a)
      vim.bo[a.buf].readonly = false
      if M.write_problem(a.buf) == "perm" and not vim.b[a.buf].arasaka_ro_hint then
        vim.b[a.buf].arasaka_ro_hint = true
        vim.schedule(function() U.info("Read-only file: changes can be saved with :SudoWrite") end)
      end
    end,
  })
end

return M
