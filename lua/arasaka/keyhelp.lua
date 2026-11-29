-- :Keys: the few keys arasaka adds plus the most useful built-in ones, grouped, in a float.
-- Everything else is a command (:Commands). Columns adapt to the window width.
local U = require("arasaka.util")
local M = {}
local ns = vim.api.nvim_create_namespace("arasaka_keyhelp")

-- built-in keys that are worth knowing (Neovim defaults and language servers)
M.BUILTIN = {
  { "gd", "Go to definition" },
  { "K", "Docs under the cursor" },
  { "grn", "Rename symbol" },
  { "gra", "Code action" },
  { "grr", "References" },
  { "gO", "Document outline" },
  { "gcc", "Comment line" },
  { "Ctrl-o Ctrl-i", "Jump back / forward" },
}

-- { { title, { {key, desc}, ... } }, ... }
function M.sections()
  local K = require("arasaka.keys")
  local C = require("arasaka.commands")
  local P = require("arasaka.palette")
  local KB = require("arasaka.keyboard")
  local prompt, words = { { "SPC", "Command prompt (like :)" } }, {}
  local aliases = vim.tbl_keys(C.ALIASES)
  table.sort(aliases, function(x, y) return x:lower() < y:lower() end)
  for _, k in ipairs(aliases) do
    local target = C.ALIASES[k] == "help" and "help arasaka" or C.ALIASES[k]
    if #k == 1 then
      prompt[#prompt + 1] = { "SPC " .. k, ":" .. target }
    elseif not target:find("arasaka.keyboard", 1, true) then
      words[#words + 1] = { "SPC " .. k, ":" .. target }
    end
  end
  local p = KB.prefix()
  local toggles = {}
  for _, t in ipairs(KB.TOGGLES) do
    toggles[#toggles + 1] = { (p and (p .. t[1] .. "  ") or "") .. "SPC u" .. t[1], t[2] }
  end
  local prev, nxt = KB.prev_key(), KB.next_key()
  local layout = {
    { prev .. "d " .. nxt .. "d", "Previous / next problem" },
    { prev .. "h " .. nxt .. "h", "Previous / next git change" },
    { prev .. "q " .. nxt .. "q", "Previous / next quickfix entry" },
  }
  if KB.umlauts() then layout[#layout + 1] = { "Ö Ä", "Previous / next paragraph ({ })" } end
  layout[#layout + 1] = { ":Keyboard", "Layout, drawn keyboard, key tester" }
  local general, fkeys, other, seen, normal_keys = {}, {}, {}, {}, {}
  for _, k in ipairs(K.SPEC) do
    if vim.tbl_contains(type(k[1]) == "table" and k[1] or { k[1] }, "n") then normal_keys[k[2]] = true end
  end
  for _, k in ipairs(K.SPEC) do
    local modes = type(k[1]) == "table" and k[1] or { k[1] }
    local lhs, desc = k[2], k[4]
    local id = lhs .. "\0" .. desc
    -- the visual twin of a normal-mode key is described by the normal entry
    local twin = not vim.tbl_contains(modes, "n") and normal_keys[lhs]
    if
      not seen[id]
      and not k.hidden
      and not twin
      and (vim.tbl_contains(modes, "n") or vim.tbl_contains(modes, "x"))
    then
      seen[id] = true
      if not vim.tbl_contains(modes, "n") then desc = desc .. " [visual]" end
      local entry = { P.key_label(lhs), desc }
      if lhs:match("^<S?%-?F%d+>$") then
        fkeys[#fkeys + 1] = entry
      elseif lhs:match("^<C%-[hjkl]>$") then
        -- one line for all four below
      elseif lhs:match("^<C%-[ps]>$") or lhs:match("^<S%-[hl]>$") then
        general[#general + 1] = entry
      else
        other[#other + 1] = entry
      end
    end
  end
  other[#other + 1] = { "Ctrl-h/j/k/l", "Go to window" }
  local b = {}
  for _, x in ipairs(M.BUILTIN) do
    b[#b + 1] = { x[1], x[2] }
  end
  return {
    { "Prompt", prompt },
    { "Prompt words (LazyVim)", words },
    { "General", general },
    { "Debug", fkeys },
    { "Editing & windows", other },
    { "Keyboard (" .. KB.layout() .. ")", layout },
    { "Toggles", toggles },
    { "Code (built-in)", b },
  }
end

-- spread sections over columns: next column when the height would be exceeded
local function columns(secs, ncol, keyw, colw)
  local blocks = {}
  for _, s in ipairs(secs) do
    local rows =
      { { { " " .. vim.fn.toupper(s[1]), "ArasakaMenuCat" }, s[3] and { "  " .. s[3], "ArasakaMenuDesc" } or nil } }
    for _, e in ipairs(s[2]) do
      rows[#rows + 1] = { { " " }, { U.pad(e[1], keyw), "ArasakaMenuValue" }, { " " .. e[2], "ArasakaMenuLabel" } }
    end
    rows[#rows + 1] = {}
    blocks[#blocks + 1] = rows
  end
  local total = 0
  for _, b in ipairs(blocks) do
    total = total + #b
  end
  local target = math.ceil(total / ncol)
  local cols, cur = {}, {}
  for _, b in ipairs(blocks) do
    if #cur > 0 and #cur + #b > target + 3 and #cols < ncol - 1 then
      cols[#cols + 1] = cur
      cur = {}
    end
    vim.list_extend(cur, b)
  end
  cols[#cols + 1] = cur
  local height = 0
  for _, c in ipairs(cols) do
    height = math.max(height, #c)
  end
  -- build rows: pad the segments of each column to colw
  local rows = {}
  for i = 1, height do
    local row = {}
    for ci, c in ipairs(cols) do
      local segs = c[i] or {}
      local w = 0
      for _, sg in ipairs(segs) do
        local text = sg[1]
        if w + U.dw(text) > colw - 1 then text = vim.fn.strcharpart(text, 0, math.max(0, colw - 2 - w)) .. "…" end
        row[#row + 1] = { text, sg[2] }
        w = w + U.dw(text)
      end
      if ci < #cols then row[#row + 1] = { string.rep(" ", math.max(1, colw - w)) } end
    end
    rows[i] = row
  end
  return rows
end

function M.show()
  local keyw, colw = 15, 50
  local avail = vim.o.columns - 6
  local ncol = math.max(1, math.min(3, math.floor(avail / colw)))
  local rows = columns(M.sections(), ncol, keyw, colw)
  local buf = U.scratch("arasaka-help")
  U.render_rows(buf, ns, rows)
  local width = 0
  for _, l in ipairs(vim.api.nvim_buf_get_lines(buf, 0, -1, false)) do
    width = math.max(width, U.dw(l))
  end
  local win = U.float(buf, {
    title = "KEYS",
    width = width + 1,
    height = math.min(#rows, vim.o.lines - 6),
    footer = {
      { " j k scroll  //  q close  //  all commands: :Commands ", "ArasakaMenuDesc" },
    },
    winhl = "NormalFloat:ArasakaMenuNormal,FloatBorder:FloatBorder",
  })
  vim.wo[win].cursorline = false
  for _, k in ipairs({ "q", "<Esc>", "?" }) do
    vim.keymap.set("n", k, function() U.close_win(win) end, { buffer = buf, nowait = true })
  end
  vim.api.nvim_create_autocmd("BufLeave", { buffer = buf, once = true, callback = function() U.close_win(win) end })
  return win
end

return M
