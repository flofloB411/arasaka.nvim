-- Main menu: the 荒坂 seal, five entries, up to three recent projects and one hint line.
-- Throw-away buffer (bufhidden=wipe, unlisted). Everything else lives in commands.
local U = require("arasaka.util")
local I = require("arasaka.icons")
local api, uv = vim.api, vim.uv
local M = {}

local ns = api.nvim_create_namespace("arasaka_dash")
local ns_sel = api.nvim_create_namespace("arasaka_dash_sel")
local st = { buf = nil, win = nil, entries = {}, sel = nil, info = {} }
M._st = st

-- Seal: 荒 and 坂 as 20x20 pixel grids (rasterized from Noto Sans CJK Medium, cleaned by hand).
-- Two pixel rows make one text row (half blocks); the strokes are cut out of the red field.
local KANJI = {
  {
    ".....##......##.....",
    ".##################.",
    "####################",
    ".....##......##.....",
    ".....##..##..##.....",
    ".........##.........",
    ".##################.",
    ".##################.",
    "...##...............",
    "...##...............",
    "...###############..",
    ".....#############..",
    "....................",
    "....##...##...##....",
    "....##...##...##....",
    "....##...##...##....",
    "...##....##...##..##",
    "..###....##...##..##",
    "####.....##...######",
    ".##......#.....####.",
  },
  {
    "...##...............",
    "...##...############",
    "...##...###########.",
    "...##...##..........",
    "...##...##..........",
    "#######.##..........",
    "...##...###########.",
    "...##...###########.",
    "...##...####.....##.",
    "...##...####....##..",
    "...##...##.##...##..",
    "...####.##.##..##...",
    "...#######..#####...",
    "######.##...####....",
    "###....##....###....",
    "......###...#####...",
    "......##..####.###..",
    ".....##..###....####",
    "......#..##......##.",
    "....................",
  },
}
local SEAL_MARGIN, SEAL_GAP = 1, 2
M.SEAL_WIDTH = 10 + 1 + (2 * SEAL_MARGIN + 40 + SEAL_GAP) + 10 + 1

-- Parallelogram like the seal block of the status line: slanted edges (U+E0BA/U+E0BC),
-- the characters stay upright; the red field grows on the left and shrinks on the right.
local function seal_rows()
  local blank = string.rep(".", 20)
  local px = {} -- 22 pixel rows: one empty row above and below as margin
  for r = 0, 21 do
    local a = KANJI[1][r] or blank
    local b = KANJI[2][r] or blank
    if r == 0 or r == 21 then
      a, b = blank, blank
    end
    local m = string.rep(".", SEAL_MARGIN)
    px[r] = m .. a .. string.rep(".", SEAL_GAP) .. b .. m
  end
  local rows, n = {}, 11
  for r = 0, n - 1 do
    local top, bot = px[2 * r], px[2 * r + 1]
    local cells = {}
    for c = 1, #top do
      local t, b = top:sub(c, c) == "#", bot:sub(c, c) == "#"
      cells[c] = (t and b) and "█" or t and "▀" or b and "▄" or " "
    end
    rows[#rows + 1] = {
      segs = {
        { string.rep(" ", n - 1 - r) },
        { U.icon(0xe0ba), "ArasakaDashSealEdge" },
        { string.rep(" ", r) .. table.concat(cells) .. string.rep(" ", n - 1 - r), "ArasakaDashSeal" },
        { U.icon(0xe0bc), "ArasakaDashSealEdge" },
      },
    }
  end
  return rows
end

-- small seal as in the status line, with the name
local function seal_small(with_name)
  local segs = {
    { U.icon(0xe0ba), "ArasakaDashSealEdge" },
    { " 荒坂 ", "ArasakaDashSeal" },
    { U.icon(0xe0bc), "ArasakaDashSealEdge" },
  }
  if with_name then segs[#segs + 1] = { "  ARASAKA", "ArasakaDashTitle" } end
  return { segs = segs }
end

-- ---------------------------------------------------------------- building blocks

local function seg_w(segs)
  local w = 0
  for _, s in ipairs(segs) do
    w = w + U.dw(s[1])
  end
  return w
end

local function block(rows)
  local w = 0
  for _, r in ipairs(rows) do
    w = math.max(w, seg_w(r.segs))
  end
  return { rows = rows, width = w }
end

local function blank() return { segs = {} } end

local function entry_row(e, segs)
  for _, s in ipairs(segs) do
    s.e = e
  end
  return { segs = segs }
end

local function edit(path)
  local ok, err = pcall(vim.cmd, "keepalt keepjumps edit " .. vim.fn.fnameescape(path))
  if not ok then U.fail("Open", err) end
end

local function new_file()
  U.input({ prompt = "New file (empty = unnamed): ", completion = "file" }, function(name)
    if name == nil then return end
    if name == "" then return vim.cmd("enew") end
    edit(name)
  end)
end

local function menu_items()
  local items = {
    { "n", "new", "New file", new_file },
    { "f", "search", "Find file", function() vim.cmd("Files") end },
    { "r", "history", "Recent files", function() vim.cmd("Recent") end },
    { "p", "briefcase", "Projects", function() vim.cmd("Projects") end },
  }
  local sess = require("arasaka.session")
  if sess.exists() then
    items[#items + 1] = { "s", "session", "Restore session (" .. (sess.age() or "") .. ")", function() sess.load() end }
  end
  items[#items + 1] = { "q", "power", "Quit", function() vim.cmd("confirm qa") end }
  return items
end

M.WIDTH = 44

local function menu_block()
  local rows = {}
  for _, it in ipairs(menu_items()) do
    local e = { key = it[1], action = it[4] }
    rows[#rows + 1] = entry_row(e, {
      { "  " .. I.get(it[2]) .. "  ", "ArasakaDashIcon" },
      { U.pad(it[3], M.WIDTH - 10), "ArasakaDashLabel" },
      { " " .. it[1] .. " ", "ArasakaDashKey" },
    })
    st.entries[#st.entries + 1] = e
  end
  return rows
end

local function proj_block(n)
  local P = require("arasaka.projects")
  local list = P.list(st.info.zox, n)
  local rows = {}
  for i, pr in ipairs(list) do
    local key = tostring(i)
    local e = { key = key, action = function() P.open(pr.path) end, path = pr.path }
    local name = vim.fs.basename(pr.path)
    local where = U.short(vim.fs.dirname(pr.path), math.max(8, M.WIDTH - 12 - U.dw(name)))
    rows[#rows + 1] = entry_row(e, {
      {
        "  " .. (pr.git and I.get("git") or I.get("folder")) .. "  ",
        pr.git and "ArasakaDashGit" or "ArasakaDashIcon",
      },
      { name, "ArasakaDashFile" },
      { U.pad("  " .. where, M.WIDTH - 10 - U.dw(name)), "ArasakaDashPath" },
      { " " .. key .. " ", "ArasakaDashKey" },
    })
    st.entries[#st.entries + 1] = e
  end
  return rows
end

local function hint_row()
  return {
    segs = {
      { "SPC", "ArasakaDashKey" },
      { " command   ", "ArasakaDashHint" },
      { ":help arasaka", "ArasakaDashKey" },
      { " manual", "ArasakaDashHint" },
    },
  }
end

-- ---------------------------------------------------------------- layout

-- the smaller the window, the less is shown: seal -> small seal -> no projects
local function layout(W, H)
  local variants = { { seal = true, proj = 3 }, { seal = false, proj = 3 }, { seal = false, proj = 0 } }
  for _, v in ipairs(variants) do
    st.entries = {}
    local head = {}
    if v.seal and W >= M.SEAL_WIDTH + 2 then
      vim.list_extend(head, seal_rows())
    else
      head[#head + 1] = seal_small(true)
    end
    local body = menu_block()
    if v.proj > 0 then
      local pr = proj_block(v.proj)
      if #pr > 0 then
        body[#body + 1] = blank()
        vim.list_extend(body, pr)
      end
    end
    local blocks = { block(head), block({ blank(), blank() }), block(body), block({ blank(), hint_row() }) }
    local height = 0
    for _, b in ipairs(blocks) do
      height = height + #b.rows
    end
    if height <= H or v == variants[#variants] then return blocks, height end
  end
end

local function render()
  if not (st.buf and api.nvim_buf_is_valid(st.buf)) then return end
  -- window closed but the buffer is visible elsewhere: follow it
  if not (st.win and api.nvim_win_is_valid(st.win) and api.nvim_win_get_buf(st.win) == st.buf) then
    st.win = vim.fn.win_findbuf(st.buf)[1]
    if not st.win then return end
  end
  local t0 = uv.hrtime()
  local W, H = api.nvim_win_get_width(st.win), api.nvim_win_get_height(st.win)
  local blocks, height = layout(W, H)
  local total = 0
  for _, b in ipairs(blocks) do
    total = math.max(total, b.width)
  end
  local left = math.max(0, math.floor((W - total) / 2))
  local lines, marks = {}, {}
  for _ = 1, math.max(0, math.floor((H - height) / 2)) do
    lines[#lines + 1] = ""
  end
  for _, b in ipairs(blocks) do
    local pad = string.rep(" ", left + math.floor((total - b.width) / 2))
    for _, r in ipairs(b.rows) do
      local parts, col = { pad }, #pad
      local li = #lines
      for _, s in ipairs(r.segs) do
        local t = s[1]
        if s[2] and #t > 0 then marks[#marks + 1] = { li, col, col + #t, s[2] } end
        if s.e then
          if s.e.line ~= li + 1 then
            s.e.line, s.e.col = li + 1, col
          end
          s.e.end_col = col + #t
        end
        parts[#parts + 1] = t
        col = col + #t
      end
      lines[#lines + 1] = table.concat(parts)
    end
  end
  vim.bo[st.buf].modifiable = true
  api.nvim_buf_set_lines(st.buf, 0, -1, false, lines)
  vim.bo[st.buf].modifiable = false
  api.nvim_buf_clear_namespace(st.buf, ns, 0, -1)
  for _, m in ipairs(marks) do
    api.nvim_buf_set_extmark(st.buf, ns, m[1], m[2], { end_col = m[3], hl_group = m[4] })
  end
  -- keep the selection (by key), otherwise the first entry
  local idx = 1
  for i, e in ipairs(st.entries) do
    if e.key == st.sel then idx = i end
  end
  M.select(idx)
  st.render_ms = (uv.hrtime() - t0) / 1e6
end
M.render = render

function M.select(i)
  local e = st.entries[i]
  if not e or not e.line then return end
  st.sel, st.idx = e.key, i
  api.nvim_buf_clear_namespace(st.buf, ns_sel, 0, -1)
  api.nvim_buf_set_extmark(
    st.buf,
    ns_sel,
    e.line - 1,
    e.col,
    { end_col = e.end_col, hl_group = "ArasakaDashSel", priority = 50, hl_mode = "combine" }
  )
  api.nvim_buf_set_extmark(
    st.buf,
    ns_sel,
    e.line - 1,
    e.col,
    { virt_text = { { "▶", "ArasakaDashPointer" } }, virt_text_pos = "overlay", priority = 60 }
  )
  if api.nvim_get_current_win() == st.win then
    st.moving = true
    pcall(api.nvim_win_set_cursor, st.win, { e.line, e.col + 2 })
    st.moving = false
  end
end

local function run(e)
  if not e then return end
  U.try("Main menu", e.action)
end

-- the cursor only rests on entries: after mouse/gg/G jump to the nearest one
local function snap()
  if st.moving or not st.win or api.nvim_get_current_win() ~= st.win then return end
  local line = api.nvim_win_get_cursor(st.win)[1]
  local best, bd = st.idx or 1, math.huge
  for i, e in ipairs(st.entries) do
    local d = math.abs((e.line or 0) - line)
    if d < bd then
      best, bd = i, d
    end
  end
  M.select(best)
end

local function load_async()
  local P = require("arasaka.projects")
  P.zoxide(function(z)
    st.info.zox = z
    render()
  end)
  -- refresh the cached repo list in the background
  vim.defer_fn(function()
    local before = table.concat(P.cached_repos(), "\n")
    P.scan_repos(function(repos)
      if table.concat(repos, "\n") ~= before then render() end
    end)
  end, 300)
end

-- ---------------------------------------------------------------- status line

function M.statusline()
  local k = "M110" -- colors of normal mode
  return table.concat({
    "%#ArasakaMS" .. k .. "#" .. U.icon(0xe0ba),
    "%#ArasakaMB" .. k .. "# 荒坂 ",
    "%#ArasakaME" .. k .. "#" .. U.icon(0xe0bc),
    "%#ArasakaMT" .. k .. "# ARASAKA ",
    "%#ArasakaEnd#" .. U.icon(0xe0bc) .. "%#Normal#%=",
  })
end

-- ---------------------------------------------------------------- open

function M.should_show()
  if vim.g.arasaka_dashboard == false then return false end
  if #api.nvim_list_uis() == 0 then return false end
  if vim.fn.argc() > 0 or vim.g.arasaka_stdin then return false end
  if vim.v.this_session ~= "" or vim.o.diff then return false end
  local block_args = {
    ["-c"] = 1,
    ["-S"] = 1,
    ["-l"] = 1,
    ["-d"] = 1,
    ["-q"] = 1,
    ["-t"] = 1,
    ["-"] = 1,
    ["--cmd"] = 1,
    ["-e"] = 1,
    ["-E"] = 1,
    ["-es"] = 1,
    ["-Es"] = 1,
    ["-s"] = 1,
  }
  for i, a in ipairs(vim.v.argv) do
    if i > 1 and (block_args[a] or a:sub(1, 1) == "+") then return false end
  end
  local buf = api.nvim_get_current_buf()
  if api.nvim_buf_get_name(buf) ~= "" or vim.bo[buf].modified or api.nvim_buf_line_count(buf) > 1 then return false end
  return (api.nvim_buf_get_lines(buf, 0, 1, false)[1] or "") == ""
end

local function map(lhs, fn)
  vim.keymap.set("n", lhs, U.wrap("Main menu", fn), { buffer = st.buf, nowait = true, silent = true })
end

function M.open()
  local win = api.nvim_get_current_win()
  if api.nvim_win_get_config(win).relative ~= "" then return end
  local cur = api.nvim_get_current_buf()
  if st.buf and api.nvim_buf_is_valid(st.buf) then
    api.nvim_win_set_buf(win, st.buf)
  else
    st.buf = U.scratch("arasaka-dash", "wipe")
    vim.b[st.buf].arasaka_title = "MAIN MENU"
    api.nvim_win_set_buf(win, st.buf)
  end
  st.win = win
  -- the empty start buffer should leave no trace in the buffer list
  if
    cur ~= st.buf
    and api.nvim_buf_get_name(cur) == ""
    and vim.bo[cur].buftype == ""
    and not vim.bo[cur].modified
    and api.nvim_buf_line_count(cur) == 1
    and api.nvim_buf_get_lines(cur, 0, 1, false)[1] == ""
    and #vim.fn.win_findbuf(cur) == 0
  then
    pcall(api.nvim_buf_delete, cur, {})
  end
  local wo = vim.wo[win][0]
  wo.number, wo.relativenumber, wo.cursorline, wo.cursorcolumn = false, false, false, false
  wo.signcolumn, wo.foldcolumn, wo.list, wo.spell, wo.wrap = "no", "0", false, false, false
  wo.colorcolumn, wo.statuscolumn, wo.winbar, wo.sidescrolloff, wo.scrolloff = "", "", "", 0, 0

  local function move(d)
    local n = #st.entries
    if n == 0 then return end
    M.select(((st.idx or 1) - 1 + d) % n + 1)
  end
  map("j", function() move(1) end)
  map("k", function() move(-1) end)
  map("<Down>", function() move(1) end)
  map("<Up>", function() move(-1) end)
  map("<Tab>", function() move(1) end)
  map("<S-Tab>", function() move(-1) end)
  map("<CR>", function() run(st.entries[st.idx or 1]) end)
  -- click: only run when an entry was really hit
  map("<LeftRelease>", function()
    local mp = vim.fn.getmousepos()
    if mp.winid ~= st.win then return end
    for i, e in ipairs(st.entries) do
      if e.line == mp.line then
        local c = vim.fn.virtcol2col(st.win, mp.line, mp.column) - 1
        if c >= e.col and c < e.end_col then
          M.select(i)
          return run(e)
        end
      end
    end
    snap()
  end)
  map("?", function() vim.cmd("Commands") end)
  -- shortcut keys of all entries, mapped once for every possible key
  for _, k in ipairs({ "n", "f", "r", "p", "s", "q", "1", "2", "3" }) do
    map(k, function()
      for _, e in ipairs(st.entries) do
        if e.key == k then return run(e) end
      end
    end)
  end

  local grp = api.nvim_create_augroup("ArasakaDash", { clear = true })
  api.nvim_create_autocmd("CursorMoved", { group = grp, buffer = st.buf, callback = snap })
  api.nvim_create_autocmd({ "VimResized", "WinResized" }, {
    group = grp,
    callback = function()
      if st.buf and api.nvim_buf_is_valid(st.buf) then render() end
    end,
  })
  api.nvim_create_autocmd("BufEnter", {
    group = grp,
    buffer = st.buf,
    callback = function()
      st.win = api.nvim_get_current_win()
      render()
    end,
  })
  api.nvim_create_autocmd("BufWipeout", {
    group = grp,
    buffer = st.buf,
    callback = function()
      st.buf, st.win = nil, nil
      pcall(api.nvim_del_augroup_by_name, "ArasakaDash")
    end,
  })
  render()
  load_async()
end

function M.refresh()
  if st.buf and api.nvim_buf_is_valid(st.buf) then render() end
end

return M
