-- Markdown reader (:View): the file is shown as a document, not as source.
-- Headings, bullets, check boxes, quotes, rules and code blocks are drawn with extmarks (the text
-- itself is never touched); links and emphasis are hidden by tree-sitter concealing, code blocks get
-- their language's syntax colours when a parser exists.
-- Keys in the view: Enter = tick a check box / follow the link under the cursor, ]] [[ = next /
-- previous heading, gO = table of contents, / = search, q = back to editing.
local U = require("arasaka.util")
local P = require("arasaka.colors")
local M = {}

local ns = vim.api.nvim_create_namespace("arasaka_reader")

local VIEW_WO = {
  "conceallevel",
  "concealcursor",
  "wrap",
  "linebreak",
  "number",
  "relativenumber",
  "signcolumn",
  "list",
  "cursorline",
  "colorcolumn",
  "foldcolumn",
}

local KEYS = { "<CR>", "]]", "[[", "gO", "q", "<2-LeftMouse>" }

local function setup_highlights()
  local function hl(n, s) vim.api.nvim_set_hl(0, n, s) end
  hl("ArasakaReaderH1", { fg = P.red_bright, bold = true })
  hl("ArasakaReaderH2", { fg = P.cyan, bold = true })
  hl("ArasakaReaderH3", { fg = P.orange, bold = true })
  hl("ArasakaReaderH4", { fg = P.green, bold = true })
  hl("ArasakaReaderBullet", { fg = P.red })
  hl("ArasakaReaderTodo", { fg = P.cyan, bold = true })
  hl("ArasakaReaderDone", { fg = P.green })
  hl("ArasakaReaderDoneText", { fg = P.grey })
  hl("ArasakaReaderQuote", { fg = P.grey_teal, italic = true })
  hl("ArasakaReaderRule", { fg = P.separator })
  hl("ArasakaReaderCode", { bg = P.surface })
  hl("ArasakaReaderLang", { fg = P.grey, bg = P.surface, italic = true })
end

-- ---------------------------------------------------------------- parsing + drawing

local HEAD_ICON = { "◢ ", "▍ ", "▎ ", "▏ ", "· ", "· " }

-- structure of the buffer: headings (for gO, ]] [[), check boxes and code blocks (not drawn as markup)
function M.scan(lines)
  local out = { headings = {}, code = {} }
  local fence
  for i, line in ipairs(lines) do
    local f = line:match("^%s*(```+)") or line:match("^%s*(~~~+)")
    if fence then
      out.code[i] = true
      if f and f:sub(1, 1) == fence.ch and #f >= fence.n and line:match("^%s*[`~]+%s*$") then fence = nil end
    elseif f then
      fence = { ch = f:sub(1, 1), n = #f }
      out.code[i] = true
    else
      local h, text = line:match("^(#+)%s+(.-)%s*#*%s*$")
      if h and #h <= 6 then out.headings[#out.headings + 1] = { lnum = i, level = #h, text = text } end
    end
  end
  return out
end

local function slug(text)
  local s = text:lower():gsub("[^%w%s%-_\128-\255]", ""):gsub("%s", "-")
  return (s)
end

local function draw(buf, win)
  vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
  local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  local width = win and vim.api.nvim_win_is_valid(win) and vim.api.nvim_win_get_width(win) or 80
  local function mark(row, col, o) pcall(vim.api.nvim_buf_set_extmark, buf, ns, row, col, o) end
  local fence
  for i, line in ipairs(lines) do
    local row = i - 1
    local f = line:match("^%s*(```+)") or line:match("^%s*(~~~+)")
    if fence then
      if f and f:sub(1, 1) == fence.ch and #f >= fence.n and line:match("^%s*[`~]+%s*$") then
        fence = nil
        mark(row, 0, { end_col = #line, conceal = "", line_hl_group = "ArasakaReaderCode" })
      else
        mark(row, 0, { line_hl_group = "ArasakaReaderCode" })
      end
    elseif f then
      fence = { ch = f:sub(1, 1), n = #f }
      local lang = line:match("^%s*[`~]+%s*([%w_%-%+#%.]+)") or ""
      mark(row, 0, {
        end_col = #line,
        conceal = "",
        line_hl_group = "ArasakaReaderCode",
        virt_text = lang ~= "" and { { lang, "ArasakaReaderLang" } } or nil,
        virt_text_pos = "right_align",
      })
    else
      local h, rest = line:match("^(#+)%s+(.*)$")
      if h and #h <= 6 then
        local grp = "ArasakaReaderH" .. math.min(#h, 4)
        mark(row, 0, { end_col = #h + 1, conceal = "" })
        mark(row, 0, {
          virt_text = { { HEAD_ICON[#h], grp } },
          virt_text_pos = "inline",
        })
        mark(row, #h + 1, { end_col = #line, hl_group = grp })
        if #h == 1 then mark(row, 0, { virt_lines = { { { string.rep("─", width - 2), "ArasakaReaderRule" } } } }) end
      elseif line:match("^%s*%-%-%-+%s*$") or line:match("^%s*%*%*%*+%s*$") or line:match("^%s*___+%s*$") then
        mark(row, 0, {
          end_col = #line,
          conceal = "",
          virt_text = { { string.rep("─", width - 2), "ArasakaReaderRule" } },
          virt_text_pos = "overlay",
        })
      else
        local indent, marker, box, tail = line:match("^(%s*)([%-%*%+])%s+(%[[ xX]%])%s?(.*)$")
        if marker then
          local s = #indent
          local done = box:lower() == "[x]"
          mark(row, s, { end_col = s + 1, conceal = "•", hl_group = "ArasakaReaderBullet" })
          local c0 = line:find("[", s + 1, true) - 1
          mark(row, c0, {
            end_col = c0 + 3,
            conceal = done and "☑" or "☐",
            hl_group = done and "ArasakaReaderDone" or "ArasakaReaderTodo",
          })
          if done then mark(row, c0 + 3, { end_col = #line, hl_group = "ArasakaReaderDoneText" }) end
        else
          local ind, mk = line:match("^(%s*)([%-%*%+])%s+%S")
          if mk then
            mark(row, #ind, { end_col = #ind + 1, conceal = "•", hl_group = "ArasakaReaderBullet" })
          elseif line:match("^%s*>") then
            local s = line:find(">", 1, true) - 1
            mark(row, s, { end_col = s + 1, conceal = "▎", hl_group = "ArasakaReaderQuote" })
            mark(row, s + 1, { end_col = #line, hl_group = "ArasakaReaderQuote" })
          end
        end
      end
    end
  end
end

-- ---------------------------------------------------------------- actions

local function lines_of(buf) return vim.api.nvim_buf_get_lines(buf, 0, -1, false) end

local function headings(buf) return M.scan(lines_of(buf)).headings end

function M.goto_heading(dir)
  local cur = vim.api.nvim_win_get_cursor(0)[1]
  local hs = headings(0)
  local target
  if dir > 0 then
    for _, h in ipairs(hs) do
      if h.lnum > cur then target = h break end
    end
  else
    for i = #hs, 1, -1 do
      if hs[i].lnum < cur then target = hs[i] break end
    end
  end
  if not target then return U.info(dir > 0 and "No further heading" or "No earlier heading") end
  vim.api.nvim_win_set_cursor(0, { target.lnum, 0 })
  vim.cmd("normal! zt")
end

function M.toc()
  local hs = headings(0)
  if #hs == 0 then return U.info("No headings in this file") end
  local win = vim.api.nvim_get_current_win()
  vim.ui.select(hs, {
    prompt = "CONTENTS",
    format_item = function(h) return string.rep("  ", h.level - 1) .. h.text end,
  }, function(h)
    if not h then return end
    if vim.api.nvim_win_is_valid(win) then vim.api.nvim_set_current_win(win) end
    vim.api.nvim_win_set_cursor(0, { h.lnum, 0 })
    vim.cmd("normal! zt")
  end)
end

-- tick or untick the check box on this line; saves the file unless it had other unsaved changes
function M.toggle_box(buf, lnum)
  local line = vim.api.nvim_buf_get_lines(buf, lnum - 1, lnum, false)[1] or ""
  local pre, box = line:match("^(%s*[%-%*%+]%s+)(%[[ xX]%])")
  if not box then return false end
  local was_modified = vim.bo[buf].modified
  local new = box == "[ ]" and "[x]" or "[ ]"
  local was = vim.bo[buf].modifiable
  vim.bo[buf].modifiable = true
  vim.api.nvim_buf_set_text(buf, lnum - 1, #pre, lnum - 1, #pre + 3, { new })
  vim.bo[buf].modifiable = was
  if not was_modified and vim.api.nvim_buf_get_name(buf) ~= "" and vim.bo[buf].buftype == "" then
    vim.api.nvim_buf_call(buf, function() pcall(vim.cmd, "silent noautocmd write") end)
  end
  return true
end

-- the link at the cursor: returns the target text or nil
local function link_at(line, col)
  local init = 1
  while true do
    local s, e, target = line:find("%b[]%((.-)%)", init)
    if not s then break end
    if col >= s and col <= e then return (target:gsub("%s+\"[^\"]*\"$", "")) end
    init = e + 1
  end
  init = 1
  while true do
    local s, e, target = line:find("<(%a[%w+.-]*:[^>]+)>", init)
    if not s then break end
    if col >= s and col <= e then return target end
    init = e + 1
  end
  init = 1
  while true do
    local s, e = line:find("https?://[^%s%)>%]]+", init)
    if not s then break end
    if col >= s and col <= e then return line:sub(s, e) end
    init = e + 1
  end
end

local function find_anchor(buf, anchor)
  for _, h in ipairs(headings(buf)) do
    if slug(h.text) == anchor:lower() then return h.lnum end
  end
end

function M.follow(target)
  if target:match("^%a[%w+.-]*://") or target:match("^mailto:") then
    local _, err = vim.ui.open(target)
    if err then U.warn("Cannot open: " .. tostring(err)) end
    return
  end
  local path, anchor = target:match("^([^#]*)#?(.*)$")
  local buf = vim.api.nvim_get_current_buf()
  if path ~= "" then
    local base = vim.fs.dirname(vim.api.nvim_buf_get_name(buf))
    local full = vim.fs.normalize(path:sub(1, 1) == "/" and path or (base .. "/" .. path))
    if vim.fn.filereadable(full) ~= 1 then return U.warn("Link target not found: " .. path) end
    vim.cmd("edit " .. vim.fn.fnameescape(full))
    buf = vim.api.nvim_get_current_buf()
    if vim.bo[buf].filetype == "markdown" and not vim.w.arasaka_view then M.toggle() end
  end
  if anchor ~= "" then
    local l = find_anchor(buf, anchor)
    if l then
      vim.cmd("normal! m'")
      vim.api.nvim_win_set_cursor(0, { l, 0 })
      vim.cmd("normal! zt")
    else
      U.warn("No heading '#" .. anchor .. "' in this file")
    end
  end
end

function M.enter()
  local buf = vim.api.nvim_get_current_buf()
  local pos = vim.api.nvim_win_get_cursor(0)
  local line = vim.api.nvim_get_current_line()
  local target = link_at(line, pos[2] + 1)
  if target then return M.follow(target) end
  if M.toggle_box(buf, pos[1]) then
    draw(buf, vim.api.nvim_get_current_win())
    return
  end
  U.info("Enter: tick a check box or follow a link; gO contents, ]] [[ headings, q back to editing")
end

-- ---------------------------------------------------------------- toggle

local viewing = {} -- buf -> number of windows in view mode

local function map_keys(buf)
  local function m(lhs, fn, desc) vim.keymap.set("n", lhs, fn, { buffer = buf, silent = true, nowait = true, desc = desc }) end
  m("<CR>", M.enter, "Reader: tick box / follow link")
  m("<2-LeftMouse>", M.enter, "Reader: tick box / follow link")
  m("]]", function() M.goto_heading(1) end, "Reader: next heading")
  m("[[", function() M.goto_heading(-1) end, "Reader: previous heading")
  m("gO", M.toc, "Reader: table of contents")
  m("q", function() M.toggle() end, "Reader: back to editing")
end

-- leave the view of window `win` showing `buf` (restores options, keys and drawing)
local function leave(win, buf)
  local saved = vim.w[win].arasaka_view
  if not saved then return end
  if vim.api.nvim_win_is_valid(win) then
    for k, v in pairs(saved.wo) do
      vim.wo[win][k] = v
    end
    vim.w[win].arasaka_view = nil
  end
  pcall(vim.api.nvim_del_augroup_by_id, saved.group)
  if not vim.api.nvim_buf_is_valid(buf) then return end
  vim.bo[buf].modifiable = saved.modifiable
  U.unguard(buf, saved.guard)
  viewing[buf] = math.max(0, (viewing[buf] or 1) - 1)
  if viewing[buf] == 0 then
    vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
    for _, k in ipairs(KEYS) do
      pcall(vim.keymap.del, "n", k, { buffer = buf })
    end
  end
  vim.cmd.redrawstatus()
end

function M.toggle()
  local win, buf = vim.api.nvim_get_current_win(), vim.api.nvim_get_current_buf()
  if vim.w[win].arasaka_view then return leave(win, buf) end
  if vim.bo[buf].buftype ~= "" then return U.warn("View: only for files") end
  setup_highlights()
  local wo = {}
  for _, k in ipairs(VIEW_WO) do
    wo[k] = vim.wo[win][k]
  end
  local was_mod = vim.bo[buf].modifiable
  local is_md = vim.bo[buf].filetype == "markdown"
  local guard = was_mod and U.read_only(buf, "VIEW is read-only, q or :View switches back to editing") or {}
  local group = vim.api.nvim_create_augroup("arasaka_reader_" .. win, { clear = true })
  vim.w[win].arasaka_view = { wo = wo, modifiable = was_mod, guard = guard, group = group }
  vim.api.nvim_create_autocmd("BufWinLeave", {
    group = group,
    buffer = buf,
    callback = function()
      if vim.api.nvim_get_current_win() == win then leave(win, buf) end
    end,
  })
  viewing[buf] = (viewing[buf] or 0) + 1
  local o = vim.wo[win]
  o.conceallevel, o.concealcursor, o.wrap, o.linebreak = 2, "nc", true, true
  o.number, o.relativenumber, o.signcolumn, o.list, o.cursorline, o.colorcolumn = false, false, "no", false, false, ""
  o.foldcolumn = "0"
  vim.bo[buf].modifiable = false
  pcall(vim.treesitter.start, buf)
  if is_md then
    map_keys(buf)
    draw(buf, win)
    vim.api.nvim_create_autocmd({ "WinResized", "VimResized" }, {
      group = group,
      callback = function()
        if vim.api.nvim_win_is_valid(win) and vim.api.nvim_win_get_buf(win) == buf then draw(buf, win) end
      end,
    })
    vim.api.nvim_create_autocmd("ColorScheme", { group = group, callback = setup_highlights })
    -- file changed on disk / reloaded: draw again
    vim.api.nvim_create_autocmd({ "BufReadPost", "FileChangedShellPost" }, {
      group = group,
      buffer = buf,
      callback = function() draw(buf, win) end,
    })
  end
  vim.cmd.redrawstatus()
end

return M
