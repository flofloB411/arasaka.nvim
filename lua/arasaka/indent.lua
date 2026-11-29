-- Indentation: (1) detect the style per file (tabs/spaces, width), otherwise a default per language,
-- (2) indent guides "│" for visible lines only, current block red.
-- .editorconfig wins (Neovim applies it itself).
local M = {}
local ns = vim.api.nvim_create_namespace("arasaka_indent")

-- default per file type: { width, tabs? }
M.DEFAULTS = {
  python = { 4, false },
  c = { 4, false },
  cpp = { 4, false },
  rust = { 4, false },
  java = { 4, false },
  lua = { 2, false },
  sh = { 2, false },
  bash = { 2, false },
  zsh = { 2, false },
  vim = { 2, false },
  javascript = { 2, false },
  typescript = { 2, false },
  json = { 2, false },
  yaml = { 2, false },
  toml = { 2, false },
  markdown = { 2, false },
  html = { 2, false },
  css = { 2, false },
  cmake = { 2, false },
  make = { 8, true },
  go = { 8, true },
}

-- evaluate lines -> width, tabs (or nil when nothing is clear)
function M.guess(lines)
  local tabs, spaces, deltas = 0, 0, {}
  local prev = 0
  for i = 1, math.min(#lines, 1000) do
    local l = lines[i]
    -- block comments (C) and docstrings barely skew the statistics; skip empty lines
    if l:match("%S") then
      local ws = l:match("^[ \t]*")
      if ws:find("\t") then
        tabs = tabs + 1
        prev = 0
      elseif #ws > 0 then
        if not l:match("^%s*%*") then -- " * " in C comments
          spaces = spaces + 1
          local d = #ws - prev
          if d > 0 and d <= 8 then deltas[d] = (deltas[d] or 0) + 1 end
        end
        prev = #ws
      else
        prev = 0
      end
    end
  end
  if tabs == 0 and spaces == 0 then return nil end
  if tabs > spaces * 2 then return 8, true end
  if spaces < 3 then return nil end
  local best, bestn = nil, 0
  for d, n in pairs(deltas) do
    -- prefer 2/4/8, 3 only when clearly dominant
    local w = (d == 2 or d == 4 or d == 8) and n * 1.2 or n
    if w > bestn then
      best, bestn = d, w
    end
  end
  return best, false
end

local function apply(buf, width, tabs)
  local bo = vim.bo[buf]
  bo.expandtab = not tabs
  bo.shiftwidth = width
  bo.softtabstop = tabs and 0 or width
  bo.tabstop = tabs and 4 or 8 -- tabs are shown 4 wide
  if tabs then bo.shiftwidth = 0 end -- follows tabstop
end

function M.detect(buf)
  buf = buf or vim.api.nvim_get_current_buf()
  if vim.bo[buf].buftype ~= "" then return end
  local ec = vim.b[buf].editorconfig
  if type(ec) == "table" and (ec.indent_style or ec.indent_size) then return "editorconfig" end
  local ft = vim.bo[buf].filetype
  local def = M.DEFAULTS[ft]
  local S = require("arasaka.settings")
  if S.get("indent_detect") then
    local w, tabs = M.guess(vim.api.nvim_buf_get_lines(buf, 0, 1000, false))
    if w then
      apply(buf, w, tabs)
      vim.b[buf].arasaka_indent = (tabs and "TAB" or (w .. " spaces"))
      return "detected"
    end
  end
  local w = def and def[1] or S.get("indent_width")
  apply(buf, w, def and def[2] or false)
  vim.b[buf].arasaka_indent = (def and def[2]) and "TAB" or (w .. " spaces")
  return "standard"
end

-- ---------------------------------------------------------------- guides

local SKIP_FT = { help = true, markdown = true, text = true, gitcommit = true, [""] = true }
local cache = {} -- win -> { levels = {lnum -> indent in columns}, sw, scope = {col, from, to} }

local function indent_of(line, ts)
  local w = 0
  for i = 1, #line do
    local c = line:byte(i)
    if c == 32 then
      w = w + 1
    elseif c == 9 then
      w = w + ts - (w % ts)
    else
      return w, true
    end
  end
  return w, false -- whitespace only
end

local function compute(win, buf, top, bot)
  local sw = vim.bo[buf].shiftwidth
  if sw == 0 then sw = vim.bo[buf].tabstop end
  local ts = vim.bo[buf].tabstop
  local n = vim.api.nvim_buf_line_count(buf)
  -- some margin, so empty lines at the window edge know their neighbours
  local from, to = math.max(1, top - 30), math.min(n, bot + 30)
  local lines = vim.api.nvim_buf_get_lines(buf, from - 1, to, false)
  local raw, blank = {}, {}
  for i, l in ipairs(lines) do
    local w, has = indent_of(l, ts)
    raw[from + i - 1], blank[from + i - 1] = w, not has
  end
  -- empty lines: min(previous, next non-empty line)
  local levels = {}
  local last = 0
  for l = from, to do
    if blank[l] then
      levels[l] = -1
    else
      levels[l] = raw[l]
      last = raw[l]
    end
  end
  local nxt = 0
  for l = to, from, -1 do
    if levels[l] == -1 then
      local prev = 0
      for k = l - 1, from, -1 do
        if levels[k] and levels[k] >= 0 then
          prev = levels[k]
          break
        end
      end
      levels[l] = math.min(prev, nxt)
    else
      nxt = levels[l]
    end
  end
  -- current block: cursor line; if it opens a block, the next level counts
  local cur = vim.api.nvim_win_get_cursor(win)[1]
  local scope
  if levels[cur] then
    local lvl = levels[cur]
    if cur < to and (levels[cur + 1] or 0) > lvl and not blank[cur] then lvl = levels[cur + 1] end
    if lvl >= sw then
      local col = (math.floor(lvl / sw) - 1) * sw
      local a, b = cur, cur
      while a > from and (levels[a - 1] or 0) > col do
        a = a - 1
      end
      while b < to and (levels[b + 1] or 0) > col do
        b = b + 1
      end
      scope = { col = col, from = a, to = b }
    end
  end
  local ok, leftcol = pcall(vim.api.nvim_win_call, win, function() return vim.fn.winsaveview().leftcol end)
  cache[win] = { levels = levels, sw = sw, scope = scope, leftcol = ok and leftcol or 0 }
end

local function enabled(buf)
  return vim.g.arasaka_indent_guides ~= false
    and vim.bo[buf].buftype == ""
    and not SKIP_FT[vim.bo[buf].filetype]
    and not vim.b[buf].arasaka_bigfile
end

function M.setup_guides()
  vim.api.nvim_set_decoration_provider(ns, {
    on_win = function(_, win, buf, top, bot)
      if not enabled(buf) then return false end
      local ok = pcall(compute, win, buf, top + 1, bot + 1)
      return ok
    end,
    on_line = function(_, win, buf, row)
      local c = cache[win]
      if not c then return end
      local l = row + 1
      local lvl = c.levels[l]
      if not lvl or lvl < c.sw then return end
      local sc = c.scope
      for col = 0, lvl - 1, c.sw do
        local x = col - c.leftcol
        if x >= 0 then
          local hl = (sc and col == sc.col and l >= sc.from and l <= sc.to) and "ArasakaIndentScope" or "ArasakaIndent"
          vim.api.nvim_buf_set_extmark(buf, ns, row, 0, {
            virt_text = { { "│", hl } },
            virt_text_win_col = x,
            ephemeral = true,
            priority = 1,
            hl_mode = "combine",
          })
        end
      end
    end,
  })
end

function M.setup()
  vim.api.nvim_create_autocmd({ "BufReadPost", "BufNewFile", "FileType" }, {
    group = vim.api.nvim_create_augroup("ArasakaIndent", { clear = true }),
    callback = function(a)
      if vim.bo[a.buf].buftype ~= "" or vim.bo[a.buf].filetype == "" then return end
      pcall(M.detect, a.buf)
    end,
  })
  vim.api.nvim_create_user_command(
    "Indent",
    function(o)
      if o.args ~= "" then
        local tabs = o.args == "tab"
        local w = tonumber(o.args) or 4
        apply(0, w, tabs)
        vim.b.arasaka_indent = tabs and "TAB" or (w .. " spaces")
        return
      end
      local r = M.detect(0)
      vim.notify(
        ("Indent %s: %s (shiftwidth=%d, expandtab=%s)"):format(
          r or "?",
          vim.b.arasaka_indent or "?",
          vim.bo.shiftwidth,
          tostring(vim.bo.expandtab)
        )
      )
    end,
    { nargs = "?", complete = function() return { "2", "4", "8", "tab" } end, desc = "Detect or set the indentation" }
  )
  M.setup_guides()
end

return M
