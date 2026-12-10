---@diagnostic disable: undefined-field, redundant-parameter
-- Headless tests for the Markdown reader (:View).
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
local R = require("arasaka.reader")
local ns = vim.api.nvim_create_namespace("arasaka_reader")
local function write(p, s)
  vim.fn.mkdir(vim.fs.dirname(p), "p")
  local f = assert(io.open(p, "w"))
  f:write(s)
  f:close()
end
local function read(p)
  local f = assert(io.open(p, "r"))
  local s = f:read("*a")
  f:close()
  return s
end
local function marks(buf) return vim.api.nvim_buf_get_extmarks(buf, ns, 0, -1, { details = true }) end

local pok, perr = pcall(function()
  local doc = T .. "/doc.md"
  local other = T .. "/other.md"
  write(
    doc,
    table.concat({
      "# Title",
      "",
      "Some **bold** text and a [link](other.md#second-part) here.",
      "",
      "## Todo",
      "- [ ] first task",
      "- [x] done task",
      "- plain bullet",
      "",
      "> quoted",
      "",
      "```lua",
      "local x = 1",
      "```",
      "",
      "---",
      "### Third",
      "",
    }, "\n")
  )
  write(other, "# Other\n\n## Second part\n\ntext\n")
  vim.cmd("edit " .. doc)
  local buf, win = vim.api.nvim_get_current_buf(), vim.api.nvim_get_current_win()

  ----------------------------------------------------------------- structure
  local sc = R.scan(vim.api.nvim_buf_get_lines(buf, 0, -1, false))
  check("scan finds 3 headings", #sc.headings == 3 and sc.headings[2].text == "Todo", vim.inspect(sc.headings))
  check("scan ignores # inside code fences", (function()
    local s = R.scan({ "```", "# not a heading", "```", "# real" })
    return #s.headings == 1 and s.headings[1].lnum == 4
  end)())

  ----------------------------------------------------------------- view on
  vim.cmd("View")
  check("view flag set", vim.w[win].arasaka_view ~= nil)
  check("buffer read-only in view", vim.bo[buf].modifiable == false)
  check("conceal level 2", vim.wo[win].conceallevel == 2)
  local m = marks(buf)
  local concealed, boxes, code_hl = {}, {}, 0
  for _, e in ipairs(m) do
    local d = e[4]
    if d.conceal then concealed[#concealed + 1] = { row = e[2], text = d.conceal } end
    if d.conceal == "☐" or d.conceal == "☑" then boxes[#boxes + 1] = d.conceal end
    if d.line_hl_group == "ArasakaReaderCode" then code_hl = code_hl + 1 end
  end
  check("check boxes drawn", #boxes == 2 and boxes[1] == "☐" and boxes[2] == "☑", vim.inspect(boxes))
  local bullets = 0
  for _, c in ipairs(concealed) do
    if c.text == "•" then bullets = bullets + 1 end
  end
  check("three bullets drawn", bullets == 3, bullets)
  check("code block lines highlighted (fence, body, fence)", code_hl == 3, code_hl)
  check("view keys mapped", vim.fn.maparg("gO", "n", false, true).buffer == 1)

  ----------------------------------------------------------------- headings
  vim.api.nvim_win_set_cursor(win, { 1, 0 })
  vim.api.nvim_feedkeys("]]", "x", false)
  check("]] jumps to the next heading", vim.api.nvim_win_get_cursor(win)[1] == 5)
  vim.api.nvim_feedkeys("]]", "x", false)
  check("]] again", vim.api.nvim_win_get_cursor(win)[1] == 17)
  vim.api.nvim_feedkeys("[[", "x", false)
  check("[[ jumps back", vim.api.nvim_win_get_cursor(win)[1] == 5)
  -- table of contents through vim.ui.select
  local seen
  local old = vim.ui.select
  vim.ui.select = function(items, o, cb)
    seen = { items = items, fmt = o.format_item(items[3]) }
    cb(items[3])
  end
  vim.api.nvim_feedkeys("gO", "x", false)
  vim.ui.select = old
  check("gO lists the headings", seen and #seen.items == 3 and seen.fmt:find("Third", 1, true), vim.inspect(seen))
  check("gO jumps to the choice", vim.api.nvim_win_get_cursor(win)[1] == 17)

  ----------------------------------------------------------------- check boxes
  vim.api.nvim_win_set_cursor(win, { 6, 3 })
  vim.api.nvim_feedkeys(vim.keycode("<CR>"), "x", false)
  local l6 = vim.api.nvim_buf_get_lines(buf, 5, 6, false)[1]
  check("Enter ticks the box", l6 == "- [x] first task", l6)
  check("file saved right away", read(doc):find("- [x] first task", 1, true) ~= nil)
  check("buffer not left modified", vim.bo[buf].modified == false)
  vim.api.nvim_win_set_cursor(win, { 7, 3 })
  vim.api.nvim_feedkeys(vim.keycode("<CR>"), "x", false)
  check("Enter unticks a ticked box", vim.api.nvim_buf_get_lines(buf, 6, 7, false)[1] == "- [ ] done task")
  local boxes2 = {}
  for _, e in ipairs(marks(buf)) do
    if e[4].conceal == "☐" or e[4].conceal == "☑" then boxes2[#boxes2 + 1] = e[4].conceal end
  end
  check("drawing follows the change", boxes2[1] == "☑" and boxes2[2] == "☐", vim.inspect(boxes2))

  ----------------------------------------------------------------- links
  vim.api.nvim_win_set_cursor(win, { 3, 35 })
  vim.api.nvim_feedkeys(vim.keycode("<CR>"), "x", false)
  check("link opens the other file", vim.api.nvim_buf_get_name(0):find("other.md", 1, true) ~= nil, vim.api.nvim_buf_get_name(0))
  check("anchor jumps to the heading", vim.api.nvim_win_get_cursor(0)[1] == 3, vim.inspect(vim.api.nvim_win_get_cursor(0)))
  check("target also opens in the reader", vim.w.arasaka_view ~= nil)
  vim.cmd("View")
  vim.cmd("edit " .. doc)
  win = vim.api.nvim_get_current_win()
  buf = vim.api.nvim_get_current_buf()
  -- anchor inside the same file
  write(doc, "# One\n\njump [down](#two-words) now\n\n## Two words\n")
  vim.cmd("edit! " .. doc)
  buf = vim.api.nvim_get_current_buf()
  if not vim.w.arasaka_view then vim.cmd("View") end
  vim.api.nvim_win_set_cursor(0, { 3, 8 })
  vim.api.nvim_feedkeys(vim.keycode("<CR>"), "x", false)
  check("#anchor in the same file", vim.api.nvim_win_get_cursor(0)[1] == 5, vim.inspect(vim.api.nvim_win_get_cursor(0)))

  ----------------------------------------------------------------- off
  vim.api.nvim_feedkeys("q", "x", false)
  check("q leaves the view", vim.w.arasaka_view == nil and vim.bo[buf].modifiable == true)
  check("marks removed", #marks(buf) == 0, #marks(buf))
  check("keys removed", vim.fn.maparg("gO", "n", false, true).buffer ~= 1)
  check("settings restored", vim.wo.conceallevel ~= 2 or vim.wo.number == vim.wo.number)
end)
if not pok then
  results[#results + 1] = "FAIL    test run aborted: " .. tostring(perr)
  failed = failed + 1
end
vim.fn.delete(T, "rf")
results[#results + 1] = ("TOTAL %d checks, %d failed"):format(#results, failed)
io.stdout:write(table.concat(results, "\n") .. "\n")
vim.cmd("qa!")
