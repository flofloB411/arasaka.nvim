---@diagnostic disable: undefined-field, redundant-parameter
-- Headless tests for the IDE part: build/error list, templates, tests, indentation, tree-sitter, REPL.
-- Run like test_menu.lua (isolated XDG folders, TESTDIR under /tmp).
local results, failed = {}, 0
local function check(name, cond, info)
  results[#results + 1] = (cond and "OK    " or "FAIL  ")
    .. "  "
    .. name
    .. ((info and not cond) and ("  [" .. tostring(info) .. "]") or "")
  if not cond then failed = failed + 1 end
end
local T = os.getenv("TESTDIR") or ""
if not vim.startswith(T, "/tmp/") or not vim.startswith(vim.fn.stdpath("data"), "/tmp/") then
  io.stdout:write("ABORT: TESTDIR and XDG_DATA_HOME must be under /tmp\n")
  vim.cmd("qa!")
end
local U = require("arasaka.util")
U.confirm = function() return true end
local function write(p, s)
  vim.fn.mkdir(vim.fs.dirname(p), "p")
  local f = assert(io.open(p, "w"))
  f:write(s)
  f:close()
end
local B = require("arasaka.build")
local S = require("arasaka.settings")

-- wait synchronously for an asynchronous build
local function run_build(fn, timeout)
  local done, ok = false, nil
  fn(function(r)
    done, ok = true, r
  end)
  vim.wait(timeout or 60000, function() return done end, 50)
  return done and ok, done
end

local pok, perr = pcall(function()
  ----------------------------------------------------------------- helpers
  local a = B.split_args([[one "two three" 'four five' a\ b ""]])
  check(
    "split arguments",
    #a == 5 and a[2] == "two three" and a[3] == "four five" and a[4] == "a b" and a[5] == "",
    vim.inspect(a)
  )
  check("progress ninja", B.parse_progress("[3/12] Building CXX") == 0.25)
  check("progress make", B.parse_progress("[ 40%] Built target x") == 0.4)

  ----------------------------------------------------------------- single file C++
  local cpp = T .. "/single/main.cpp"
  write(
    cpp,
    '#include <iostream>\nint main(int argc, char**) {\n    std::cout << "Hello " << argc << "\\n";\n    return 0;\n}\n'
  )
  vim.cmd("edit " .. cpp)
  local p = B.detect()
  check("detect single C++ file", p.kind == "file" and p.ft == "cpp", vim.inspect(p))
  local steps = B.build_steps(p)
  check(
    "g++ with -std=c++20 -g",
    steps[1][1][1] == "g++" and vim.tbl_contains(steps[1][1], "-std=c++20") and vim.tbl_contains(steps[1][1], "-g")
  )
  local ok = run_build(function(cb) B.build(cb) end)
  check("single file compiles", ok and U.exists(B.single_bin(cpp)), B.last and B.last.errors)
  local r = vim.system({ B.single_bin(cpp), "x", "y" }, { text = true }):wait()
  check("binary runs", r.stdout == "Hello 3\n", r.stdout)
  -- compiler error -> error list + diagnostic
  vim.api.nvim_buf_set_lines(0, 2, 3, false, { '    std::cout << "Hello " << undefined_var << "\\n";' })
  vim.cmd("silent write")
  ok = run_build(function(cb) B.build(cb) end)
  local qf = vim.fn.getqflist()
  check("error detected", ok == false and B.last.errors >= 1, B.last and B.last.errors)
  check(
    "error list shows line 3",
    #qf >= 1 and qf[1].lnum == 3 and vim.fn.bufname(qf[1].bufnr):find("main.cpp"),
    vim.inspect(qf[1])
  )
  local d = vim.diagnostic.get(0, { namespace = B._ns_diag })
  check(
    "diagnostic in the code (line 3)",
    #d >= 1 and d[1].lnum == 2 and d[1].severity == vim.diagnostic.severity.ERROR,
    #d
  )
  check("status line reports ERRORS", B.status_segment():find("ERRORS", 1, true) ~= nil)
  vim.cmd("cclose")
  -- Sanitizer
  S.set("sanitizers", true)
  check("sanitizer flag", vim.tbl_contains(B.build_steps(B.detect())[1][1], "-fsanitize=address,undefined"))
  S.reset("sanitizers")
  S.set("cpp_std", "c++23")
  check("C++ standard can be changed", vim.tbl_contains(B.build_steps(B.detect())[1][1], "-std=c++23"))
  S.reset("cpp_std")

  ----------------------------------------------------------------- templates + CMake
  local T2 = require("arasaka.templates")
  local main = T2.create("cpp", T .. "/cppproj")
  check(
    "C++ template created",
    main and U.exists(T .. "/cppproj/CMakeLists.txt") and U.exists(T .. "/cppproj/.clang-format")
  )
  local _, err = T2.create("cpp", T .. "/cppproj")
  check("template: non-empty folder refused", err and err:find("not empty"), err)
  vim.cmd("edit " .. main)
  p = B.detect()
  check("detect CMake (root)", p.kind == "cmake" and p.root == T .. "/cppproj", vim.inspect(p))
  steps = B.build_steps(p)
  check(
    "CMake: configure first (Ninja, Debug)",
    #steps == 2 and vim.tbl_contains(steps[1][1], "Ninja") and vim.tbl_contains(steps[1][1], "-DCMAKE_BUILD_TYPE=Debug")
  )
  local t0 = vim.uv.hrtime()
  ok = run_build(function(cb) B.build(cb) end, 120000)
  results[#results + 1] = ("TIME  CMake configure + build (template): %.1f s"):format((vim.uv.hrtime() - t0) / 1e9)
  check("CMake build ok", ok, B.last and B.last.errors)
  check("compile_commands.json linked (clangd)", vim.uv.fs_lstat(T .. "/cppproj/compile_commands.json") ~= nil)
  local exes = B.executables(B.build_dir(p.root))
  check("programs in the build folder", #exes == 2, vim.inspect(exes))
  r = vim.system({ B.build_dir(p.root) .. "/cppproj", "World" }, { text = true }):wait()
  check("CMake program runs with an argument", r.stdout == "Hello, World!\n", r.stdout)
  check("log has progress", B.status_segment():find("BUILD", 1, true) ~= nil or B.last.ok)
  -- second build without configuring
  check("second build: build only", #B.build_steps(p) == 1)
  -- program arguments are stored
  U.input = function(_, cb) cb("Arasaka 2077") end
  B.set_args()
  check("arguments persistent", (U.json_read(B.cfg_path) or {})[p.root].args[main] == "Arasaka 2077")
  -- ctest
  r = vim.system({ "ctest", "--test-dir", B.build_dir(p.root) }, { text = true }):wait()
  check("template ctest passes", r.code == 0, r.stdout)

  ----------------------------------------------------------------- C (Make)
  local cmain = T2.create("c", T .. "/cproj")
  vim.cmd("edit " .. cmain)
  p = B.detect()
  check("detect Make", p.kind == "make" and p.root == T .. "/cproj", vim.inspect(p))
  ok = run_build(function(cb) B.build(cb) end)
  check("make builds", ok and U.exists(T .. "/cproj/cproj"))

  ----------------------------------------------------------------- Python
  local pmain = T2.create("python", T .. "/pyproj")
  check(
    "Python template",
    pmain and pmain:find("src/pyproj/__main__.py", 1, true) and U.exists(T .. "/pyproj/tests/test_greet.py"),
    pmain
  )
  vim.cmd("edit " .. pmain)
  p = B.detect()
  check("detect Python (pyproject)", p.kind == "python" and p.root == T .. "/pyproj", vim.inspect(p))
  local tdone
  B.test()
  vim.wait(60000, function() return B.running == nil and B.last and B.last.title == "PYTEST" end, 50)
  check("pytest passes", B.last and B.last.title == "PYTEST" and B.last.ok, vim.inspect(B.last))
  vim.cmd("cclose")
  -- ruff finds problems
  write(T .. "/pyproj/src/pyproj/bad.py", "import os\n\nx = undefined_name\n")
  vim.cmd("edit " .. T .. "/pyproj/src/pyproj/bad.py")
  B.check()
  vim.wait(30000, function() return B.running == nil and B.last and B.last.title == "RUFF CHECK" end, 50)
  local items = vim.fn.getqflist()
  check("ruff: messages in the error list", #items >= 2, #items)
  vim.cmd("cclose")
  -- traceback format
  local e = B.publish({
    "Traceback (most recent call last):",
    '  File "' .. T .. '/pyproj/src/pyproj/bad.py", line 3, in <module>',
    "    x = undefined_name",
    "NameError: name 'undefined_name' is not defined",
  }, "PY", T)
  local q2 = vim.fn.getqflist()
  check("Python traceback -> error list", #q2 >= 1 and q2[1].lnum == 3, vim.inspect(q2[1]))
  -- venv
  local vdone
  T2.make_venv(T .. "/pyproj", function(okv) vdone = okv end)
  vim.wait(60000, function() return vdone ~= nil end, 50)
  check("venv created (with system packages)", vdone and U.exists(T .. "/pyproj/.venv/bin/python"))
  check("venv is used", B.venv_python(T .. "/pyproj") == T .. "/pyproj/.venv/bin/python")
  local R = require("arasaka.repl")
  local rc = R.command("python", T .. "/pyproj")
  local want_py = vim.fn.executable("ipython") == 1 and "ipython" or "python"
  check("REPL Python = " .. want_py, rc and rc[1]:find(want_py, 1, true), vim.inspect(rc))
  check("REPL Bash", R.command("sh")[1] == "bash")
  if vim.fn.executable("luajit") == 1 then check("REPL Lua = luajit", R.command("lua")[1] == "luajit") end

  ----------------------------------------------------------------- breakpoints
  vim.cmd("edit " .. pmain)
  vim.api.nvim_win_set_cursor(0, { 2, 0 })
  B.toggle_breakpoint()
  local bps = B.breakpoints()
  check("breakpoint set", #bps == 1 and bps[1][2] == 2)
  local marks =
    vim.api.nvim_buf_get_extmarks(0, vim.api.nvim_create_namespace("arasaka_breakpoints"), 0, -1, { details = true })
  check("breakpoint sign ●", #marks == 1 and vim.trim(marks[1][4].sign_text) == "●")
  B.toggle_breakpoint()
  check("breakpoint removed", #B.breakpoints() == 0)

  ----------------------------------------------------------------- indentation
  local I = require("arasaka.indent")
  local w, tabs = I.guess({ "def f():", "    if x:", "        y()", "    return 1" })
  check("detect 4 spaces", w == 4 and tabs == false)
  w, tabs = I.guess({ "local t = {", "  a = 1,", "  b = {", "    c = 2,", "  },", "}" })
  check("detect 2 spaces", w == 2 and tabs == false)
  w, tabs = I.guess({ "int f() {", "\treturn 1;", "\tif (x) {", "\t\ty();", "\t}", "}" })
  check("detect tabs", tabs == true)
  write(T .. "/ind/two.py", "def f():\n  if x:\n    y()\n  return 1\n")
  vim.cmd("edit " .. T .. "/ind/two.py")
  check("Python file with 2 spaces detected", vim.bo.shiftwidth == 2 and vim.bo.expandtab, vim.bo.shiftwidth)
  vim.cmd("enew")
  vim.cmd("setfiletype python")
  check("empty Python file: default 4", vim.bo.shiftwidth == 4 and vim.bo.expandtab)
  check("indent label 4 spaces", vim.b.arasaka_indent == "4 spaces", vim.b.arasaka_indent)
  write(T .. "/ind/.editorconfig", "root = true\n[*]\nindent_style = space\nindent_size = 3\n")
  write(T .. "/ind/three.py", "def f():\n  return 1\n")
  vim.cmd("edit " .. T .. "/ind/three.py")
  check(".editorconfig wins", vim.bo.shiftwidth == 3, vim.bo.shiftwidth)
  write(T .. "/ind2/Makefile", "all:\n\techo hi\n")
  vim.cmd("edit " .. T .. "/ind2/Makefile")
  check("Makefile: Tabs", vim.bo.expandtab == false)

  ----------------------------------------------------------------- Tree-sitter
  -- with a parser (e.g. the tree-sitter-python package): tree-sitter; without: Vim syntax, no error
  local function has_parser(lang)
    local okp, res = pcall(vim.treesitter.language.add, lang)
    return okp and res ~= nil and res ~= false
  end
  local function ts_on() return vim.treesitter.highlighter.active[vim.api.nvim_get_current_buf()] ~= nil end
  vim.cmd("edit " .. pmain)
  if has_parser("python") then
    check("tree-sitter active: Python", ts_on())
    local caps = vim.treesitter.get_captures_at_pos(0, 0, 0)
    local names = vim.tbl_map(function(c) return c.capture end, caps)
    check("Python: def = keyword.function", vim.tbl_contains(names, "keyword.function"), table.concat(names, ","))
  else
    check("Python without parser: Vim syntax", not ts_on() and vim.bo.syntax == "python", vim.bo.syntax)
  end
  write(T .. "/script.sh", '#!/bin/bash\nfor f in *; do echo "$f"; done\n')
  vim.cmd("edit " .. T .. "/script.sh")
  if has_parser("bash") then
    check("tree-sitter active: Bash", ts_on())
  else
    check("Bash without parser: Vim syntax", not ts_on() and vim.bo.syntax == "sh", vim.bo.syntax)
  end
  vim.cmd("edit " .. T .. "/single/main.cpp")
  check("C++: Vim syntax (no parser)", vim.bo.syntax == "cpp" or vim.b.current_syntax == "cpp", vim.bo.syntax)

  ----------------------------------------------------------------- explorer tree lines
  S.set("explorer_indent", 3)
  local X = require("arasaka.explorer")
  vim.cmd("only")
  X.open({ path = T .. "/cppproj", mode = "side" })
  local XS = X._st
  for i, l in ipairs(vim.api.nvim_buf_get_lines(XS.buf, 0, -1, false)) do
    if l:find("src", 1, true) then vim.api.nvim_win_set_cursor(XS.win, { i, 0 }) end
  end
  vim.api.nvim_feedkeys("l", "x", false)
  local tl = table.concat(vim.api.nvim_buf_get_lines(XS.buf, 0, -1, false), "\n")
  check("tree lines └─ at width 3", tl:find("└─ ", 1, true) ~= nil, tl)
  S.reset("explorer_indent")
  X.close()
  check(
    "new settings exist",
    S.by_key.build_type and S.by_key.indent_guides and S.by_key.explorer_indent and #S.DEFS >= 34,
    #S.DEFS
  )
end)
if not pok then
  results[#results + 1] = "FAIL    test run aborted: " .. tostring(perr)
  failed = failed + 1
end
vim.fn.delete(T, "rf")
results[#results + 1] = ("TOTAL %d checks, %d failed"):format(#results, failed)
io.stdout:write(table.concat(results, "\n") .. "\n")
vim.cmd("qa!")
