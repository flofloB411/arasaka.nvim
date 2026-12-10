---@diagnostic disable: undefined-field, redundant-parameter
-- Headless tests for the bottom panel (PROBLEMS, BUILD). Run like the other suites (scripts/test.sh).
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
local S = require("arasaka.settings")
local PN = require("arasaka.panel")
local B = require("arasaka.build")

local function write(p, s)
  vim.fn.mkdir(vim.fs.dirname(p), "p")
  local f = assert(io.open(p, "w"))
  f:write(s)
  f:close()
end
local function panel_lines() return vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(PN.win), 0, -1, false) end

local pok, perr = pcall(function()
  local file = T .. "/a.lua"
  write(file, "local x = 1\nlocal y = 2\nlocal z = 3\n")
  vim.cmd("edit " .. file)
  local code_win = vim.api.nvim_get_current_win()
  vim.o.lines = 40

  ----------------------------------------------------------------- open / close / settings
  check("panel is on by default", PN.enabled())
  vim.cmd("Panel problems")
  check("panel opens at the bottom", PN.is_open() and vim.api.nvim_win_get_position(PN.win)[1] > 10)
  local h = vim.api.nvim_win_get_height(PN.win)
  check("height follows 30 % setting", h >= 11 and h <= 13, h)
  check("cursor is in the panel after :Panel", vim.api.nvim_get_current_win() == PN.win)
  vim.cmd("Panel problems")
  check(":Panel <same tab> closes it", not PN.is_open())
  vim.cmd("Panel")
  check(":Panel toggles open", PN.is_open())
  PN.close()
  S.set("panel_height", 50)
  vim.cmd("Panel problems")
  check("height setting 50 %", math.abs(vim.api.nvim_win_get_height(PN.win) - 20) <= 1, vim.api.nvim_win_get_height(PN.win))
  S.set("panel_height", 30)
  check("changing the height resizes the open panel", math.abs(vim.api.nvim_win_get_height(PN.win) - 12) <= 1)
  PN.close()

  ----------------------------------------------------------------- problems
  vim.api.nvim_set_current_win(code_win)
  local ns = vim.api.nvim_create_namespace("test_panel")
  vim.diagnostic.set(ns, vim.api.nvim_get_current_buf(), {
    { lnum = 1, col = 4, severity = vim.diagnostic.severity.ERROR, message = "bad thing", source = "clang-tidy", code = "bugprone-x" },
    { lnum = 2, col = 0, severity = vim.diagnostic.severity.WARN, message = "careful" },
  })
  vim.cmd("Panel problems")
  local text = table.concat(panel_lines(), "\n")
  check("problems list shows both messages", text:find("bad thing", 1, true) and text:find("careful", 1, true), text)
  check("source and code are shown", text:find("[clang-tidy/bugprone-x]", 1, true) ~= nil, text)
  check("file header", text:find("a.lua", 1, true) ~= nil)
  local wb = vim.wo[PN.win].winbar
  check("winbar shows counts", wb:find("✘1", 1, true) and wb:find("▲1", 1, true), wb)
  -- jump with <CR> on the first problem
  for i, l in ipairs(panel_lines()) do
    if l:find("bad thing", 1, true) then vim.api.nvim_win_set_cursor(PN.win, { i, 0 }) end
  end
  vim.api.nvim_feedkeys(vim.keycode("<CR>"), "x", false)
  local c = vim.api.nvim_win_get_cursor(0)
  check("<CR> jumps to line 2, column 5", vim.api.nvim_get_current_win() == code_win and c[1] == 2 and c[2] == 4, vim.inspect(c))
  -- level filter: errors only
  vim.api.nvim_set_current_win(PN.win)
  vim.api.nvim_feedkeys("ss", "x", false)
  text = table.concat(panel_lines(), "\n")
  check("level filter hides warnings", text:find("careful", 1, true) == nil and text:find("bad thing", 1, true) ~= nil, text)
  vim.api.nvim_feedkeys("s", "x", false)
  -- diagnostics cleared -> empty message
  vim.diagnostic.reset(ns)
  PN.render()
  check("empty state", table.concat(panel_lines(), "\n"):find("No problems", 1, true) ~= nil)
  -- Tab cycles to BUILD
  vim.api.nvim_feedkeys(vim.keycode("<Tab>"), "x", false)
  check("<Tab> switches tab", PN.current == "build")
  PN.close()

  ----------------------------------------------------------------- build output in the panel
  vim.api.nvim_set_current_win(code_win)
  local done = false
  B.exec({ { { "sh", "-c", "echo line-one; echo " .. file .. ":2:3: error: broken >&2; exit 1" }, "TESTBUILD" } }, {
    title = "TESTBUILD",
    quiet = true,
    on_done = function() done = true end,
  })
  check("build start opens the panel (auto = build)", PN.is_open() and PN.current == "build")
  check("cursor stays in the editor", vim.api.nvim_get_current_win() == code_win)
  vim.wait(10000, function() return B.running == nil and B.last ~= nil end, 50)
  vim.wait(300, function() return false end)
  check("failed build with problems switches to PROBLEMS", PN.is_open() and PN.current == "problems", PN.current)
  PN.open("build")
  local log = table.concat(panel_lines(), "\n")
  check("build output visible", log:find("line-one", 1, true) ~= nil, log)
  check("no quickfix window when the panel handles it", vim.fn.getqflist({ winid = 0 }).winid == 0)
  PN.close()

  S.set("panel_auto", "never")
  B.exec({ { { "true" }, "QUIET" } }, { title = "QUIET", quiet = true })
  vim.wait(5000, function() return B.running == nil end, 50)
  check("panel_auto=never keeps it closed", not PN.is_open())
  S.reset("panel_auto")

  ----------------------------------------------------------------- info tab
  local I = require("arasaka.info")
  local hl = I.hover_lines({ contents = { kind = "markdown", value = "```cpp\nint count\n```\n---\nValue = 5 \\* 2\n\n\nsecond" } })
  check("hover text: fences and rules removed", #hl == 4 and hl[1] == "int count" and hl[2] == "Value = 5 * 2", vim.inspect(hl))
  vim.api.nvim_set_current_win(code_win)
  vim.api.nvim_win_set_cursor(0, { 2, 6 })
  vim.cmd("Panel info")
  local itext = table.concat(panel_lines(), "\n")
  check("info tab names the word under the cursor", itext:find("y", 1, true) ~= nil and PN.current == "info", itext)
  check("info without language server says so", itext:find("No language server", 1, true) ~= nil, itext)
  PN.close()

  ----------------------------------------------------------------- duplicates
  vim.diagnostic.set(ns, vim.api.nvim_get_current_buf(), {
    { lnum = 0, col = 0, severity = vim.diagnostic.severity.ERROR, message = "from server", source = "clangd" },
  })
  local ns2 = vim.api.nvim_create_namespace("test_panel_build")
  vim.diagnostic.set(ns2, vim.api.nvim_get_current_buf(), {
    { lnum = 0, col = 0, severity = vim.diagnostic.severity.ERROR, message = "from compiler", source = "build" },
  })
  vim.cmd("Panel problems")
  local dtext = table.concat(panel_lines(), "\n")
  check("same spot from server and build shows once", dtext:find("from server", 1, true) and not dtext:find("from compiler", 1, true), dtext)
  vim.diagnostic.reset(ns)
  vim.diagnostic.reset(ns2)
  PN.close()

  ----------------------------------------------------------------- off / on
  vim.cmd("Panel off")
  check(":Panel off stores the setting", S.get("panel") == false and not PN.is_open())
  vim.cmd("Panel problems")
  check("no panel while off", not PN.is_open())
  vim.cmd("Panel on")
  check(":Panel on switches it back on and opens", S.get("panel") == true and PN.is_open())
  PN.close()
  check("settings entries", S.by_key.panel and S.by_key.panel_height and S.by_key.panel_auto)
end)
if not pok then
  results[#results + 1] = "FAIL    test run aborted: " .. tostring(perr)
  failed = failed + 1
end
vim.fn.delete(T, "rf")
results[#results + 1] = ("TOTAL %d checks, %d failed"):format(#results, failed)
io.stdout:write(table.concat(results, "\n") .. "\n")
vim.cmd("qa!")
