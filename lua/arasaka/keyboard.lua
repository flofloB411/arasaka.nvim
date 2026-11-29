-- Layout-aware keys: on QWERTZ ö ä act as [ ] (Ö Ä as { }), quick toggles behind one prefix key
-- (ü on QWERTZ, \ on QWERTY), the meaning of every normal-mode key, and the optional key display.
-- The same toggle letters work as SPC words: üw = \w = SPC uw (wrap).
local U = require("arasaka.util")
local M = {}

local function S() return require("arasaka.settings") end

local function flip(key)
  local s = S()
  s.set(key, not s.get(key))
  U.info(s.by_key[key].label .. ": " .. (s.get(key) and "on" or "off"))
end

local last_numbers = "relative"

-- { letter, what it toggles, function }
M.TOGGLES = {
  { "w", "line wrap", function() flip("wrap") end },
  {
    "l",
    "line numbers",
    function()
      local s = S()
      if s.get("numbers") == "off" then
        s.set("numbers", last_numbers)
      else
        last_numbers = tostring(s.get("numbers"))
        s.set("numbers", "off")
      end
      U.info("Line numbers: " .. s.get("numbers"))
    end,
  },
  {
    "L",
    "relative numbers",
    function()
      local s = S()
      s.set("numbers", s.get("numbers") == "relative" and "absolute" or "relative")
      U.info("Line numbers: " .. s.get("numbers"))
    end,
  },
  {
    "s",
    "spell checking",
    function()
      local s = S()
      local ch = s.choices(s.by_key.spell)
      if #ch < 2 then return U.warn("Spell checking: no dictionary installed") end
      s.set("spell", s.get("spell") == "off" and ch[2] or "off")
      U.info("Spell checking: " .. s.get("spell"))
    end,
  },
  {
    "d",
    "diagnostics",
    function()
      local on = not vim.diagnostic.is_enabled()
      vim.diagnostic.enable(on)
      U.info("Diagnostics: " .. (on and "on" or "off"))
    end,
  },
  { "D", "inline diagnostic text", function() flip("diag_text") end },
  { "h", "inlay hints", function() require("arasaka.commands").toggle("inlay") end },
  { "f", "format on save", function() flip("format_on_save") end },
  { "a", "auto save", function() flip("autosave") end },
  { "p", "auto pairs", function() flip("autopairs") end },
  { "g", "indent guides", function() flip("indent_guides") end },
  { "G", "git signs", function() flip("gitsigns") end },
  { "B", "inline git blame", function() flip("git_blame") end },
  { "c", "cursor line", function() flip("cursorline") end },
  { "i", "invisible characters", function() flip("list") end },
  { "t", "tab bar", function() flip("tabline") end },
  { "m", "mouse", function() flip("mouse") end },
  {
    "b",
    "background",
    function()
      local s = S()
      s.set("background", s.get("background") == "opaque" and "transparent" or "opaque")
      U.info("Background: " .. s.get("background"))
    end,
  },
  { "z", "zen mode", function() require("arasaka.qol").zen() end },
  { "v", "reading view (:View)", function() require("arasaka.qol").view() end },
  { "k", "show pressed keys", function() flip("key_display") end },
}

M.by_letter = {}
for _, t in ipairs(M.TOGGLES) do
  M.by_letter[t[1]] = t
end

function M.toggle(letter)
  local t = M.by_letter[letter]
  if not t then
    return U.warn("No toggle on '" .. tostring(letter) .. "' – " .. M.prefix_label() .. "? lists them")
  end
  U.try("Toggle", t[3])
end

-- ---------------------------------------------------------------- layout-dependent keys

function M.layout() return require("arasaka.layout").current() end

function M.umlauts() return M.layout() == "qwertz" and S().get("kb_umlauts") ~= false end

-- the toggle prefix in use, or nil when off
function M.prefix()
  local v = S().get("toggle_prefix") or "auto"
  if v == "off" then return nil end
  if v == "auto" then return M.layout() == "qwertz" and "ü" or "\\" end
  return v
end

function M.prefix_label() return M.prefix() or "SPC u" end

-- what to type for "[" / "]" on this keyboard
function M.prev_key() return M.umlauts() and "ö" or "[" end
function M.next_key() return M.umlauts() and "ä" or "]" end

local mapped = {} -- { mode, lhs } set by apply()

local function set(modes, lhs, rhs, desc, remap)
  vim.keymap.set(modes, lhs, rhs, { desc = desc, remap = remap, silent = true })
  for _, m in ipairs(type(modes) == "table" and modes or { modes }) do
    mapped[#mapped + 1] = { m, lhs }
  end
end

-- (re)create the layout-dependent maps; called at startup and when a KEYBOARD setting changes
function M.apply()
  for _, m in ipairs(mapped) do
    pcall(vim.keymap.del, m[1], m[2])
  end
  mapped = {}
  if M.umlauts() then
    set({ "n", "x", "o" }, "ö", "[", "like [ (previous …)", true)
    set({ "n", "x", "o" }, "ä", "]", "like ] (next …)", true)
    set({ "n", "x", "o" }, "Ö", "{", "previous paragraph ({)", false)
    set({ "n", "x", "o" }, "Ä", "}", "next paragraph (})", false)
  end
  local p = M.prefix()
  if p then
    for _, t in ipairs(M.TOGGLES) do
      set("n", p .. t[1], function() M.toggle(t[1]) end, "Toggle " .. t[2], false)
    end
    set("n", p .. "?", M.show_toggles, "List the toggles", false)
  end
end

function M.show_toggles()
  local p = M.prefix_label()
  local lines = {}
  for _, t in ipairs(M.TOGGLES) do
    lines[#lines + 1] = ("%s%s  %s"):format(p, t[1], t[2])
  end
  U.info("Toggles (also SPC u…)\n" .. table.concat(lines, "\n"))
end

-- ---------------------------------------------------------------- meaning of the keys

-- built-in normal-mode meaning of single characters; class: move | edit | other
M.INFO = {
  h = { "move", "left" },
  j = { "move", "down" },
  k = { "move", "up" },
  l = { "move", "right" },
  w = { "move", "next word" },
  b = { "move", "previous word" },
  e = { "move", "end of word" },
  W = { "move", "next WORD (spaces only)" },
  B = { "move", "previous WORD" },
  E = { "move", "end of WORD" },
  ["0"] = { "move", "start of line" },
  ["^"] = { "move", "first character of the line" },
  ["$"] = { "move", "end of line" },
  g = { "move", "g… prefix: gg top, gd definition, gc comment …" },
  G = { "move", "last line (5G: line 5)" },
  f = { "move", "find character to the right (f,)" },
  F = { "move", "find character to the left" },
  t = { "move", "till character to the right" },
  T = { "move", "till character to the left" },
  [";"] = { "move", "repeat f/t" },
  [","] = { "move", "repeat f/t backwards" },
  ["%"] = { "move", "matching bracket" },
  ["{"] = { "move", "previous paragraph" },
  ["}"] = { "move", "next paragraph" },
  ["("] = { "move", "previous sentence" },
  [")"] = { "move", "next sentence" },
  ["["] = { "move", "[… previous: [d diagnostic, [q quickfix, [h git change" },
  ["]"] = { "move", "]… next: ]d diagnostic, ]q quickfix, ]h git change" },
  H = { "move", "top of the window" },
  M = { "move", "middle of the window" },
  L = { "move", "bottom of the window" },
  ["/"] = { "move", "search forward" },
  ["?"] = { "move", "search backward" },
  n = { "move", "next match" },
  N = { "move", "previous match" },
  ["*"] = { "move", "search the word under the cursor" },
  ["#"] = { "move", "search the word under the cursor backwards" },
  ["`"] = { "move", "jump to a mark (exact)" },
  ["'"] = { "move", "jump to a mark (line)" },
  ["|"] = { "move", "to column (5|)" },
  ["-"] = { "move", "previous line, first character" },
  ["+"] = { "move", "next line, first character" },
  z = { "other", "z… view: zz centre, za fold" },
  i = { "edit", "insert before the cursor" },
  a = { "edit", "insert after the cursor" },
  I = { "edit", "insert at the start of the line" },
  A = { "edit", "insert at the end of the line" },
  o = { "edit", "new line below" },
  O = { "edit", "new line above" },
  x = { "edit", "delete character" },
  X = { "edit", "delete character before" },
  d = { "edit", "delete … (dd line, dw word)" },
  D = { "edit", "delete to the end of the line" },
  c = { "edit", "change … (cw word, cc line)" },
  C = { "edit", "change to the end of the line" },
  s = { "edit", "substitute character" },
  S = { "edit", "substitute line" },
  r = { "edit", "replace one character" },
  R = { "edit", "replace mode" },
  y = { "edit", "copy … (yy line, yw word)" },
  Y = { "edit", "copy to the end of the line" },
  p = { "edit", "paste after" },
  P = { "edit", "paste before" },
  u = { "edit", "undo" },
  U = { "edit", "undo line" },
  ["."] = { "edit", "repeat the last change" },
  ["~"] = { "edit", "switch case" },
  J = { "edit", "join lines" },
  [">"] = { "edit", "indent (>>)" },
  ["<"] = { "edit", "unindent (<<)" },
  ["="] = { "edit", "re-indent (==)" },
  v = { "other", "visual mode (select characters)" },
  V = { "other", "visual line mode" },
  q = { "other", "record a macro (qa … q)" },
  ["@"] = { "other", "play a macro (@a)" },
  m = { "other", "set a mark (ma)" },
  ['"'] = { "other", 'choose a register ("ay)' },
  [":"] = { "other", "command line" },
  K = { "other", "documentation under the cursor" },
  Z = { "other", "ZZ save + close, ZQ close without saving" },
  ["&"] = { "edit", "repeat the last :s" },
  Q = { "other", "replay the last macro" },
}

-- meaning of a key (sequence) in normal mode: own/plugin mapping first, then the built-in one.
-- returns description, class (arasaka | move | edit | other) or nil
-- global normal-mode mappings (lhs in keytrans form -> desc), rebuilt at most every 300 ms.
-- Buffer-local maps are ignored on purpose: a key means what it does while editing, not what
-- it does inside a menu window.
local gmaps, gmaps_at = {}, -1
local function global_maps()
  local now = vim.uv.now()
  if now - gmaps_at > 300 then
    gmaps = {}
    for _, m in ipairs(vim.api.nvim_get_keymap("n")) do
      if m.desc and m.desc ~= "" then gmaps[vim.fn.keytrans(m.lhsraw or m.lhs)] = m.desc end
    end
    gmaps_at = now
  end
  return gmaps
end

-- keys arasaka only makes friendlier (smooth.lua): they keep their Vim meaning and colour
M.ENHANCED = { n = true, N = true, gf = true, ["<C-]>"] = true }

function M.describe(lhs)
  local own = global_maps()[vim.fn.keytrans(lhs)]
  if own and not (M.ENHANCED[lhs] and M.INFO[lhs]) then return own, "arasaka" end
  if lhs == " " then return "SPC prompt (like :)", "arasaka" end
  local i = M.INFO[lhs]
  if i then return i[2], i[1] end
  if lhs:match("^%d$") then return "count (3j = 3 lines down)", "move" end
  return nil
end

-- ---------------------------------------------------------------- key display (learning aid)

local ns = vim.api.nvim_create_namespace("arasaka_keydisplay")
local kd = { keys = {}, win = nil, buf = nil, timer = nil }

local function kd_close()
  if kd.win and vim.api.nvim_win_is_valid(kd.win) then pcall(vim.api.nvim_win_close, kd.win, true) end
  kd.win = nil
  kd.keys = {}
end

local function kd_show()
  local seq = table.concat(kd.keys, "")
  if seq == "" then return kd_close() end
  local desc = M.describe(seq) or (#kd.keys == 1 and M.describe(kd.keys[1])) or ""
  local text = " " .. vim.fn.keytrans(seq) .. (desc ~= "" and ("  " .. desc) or "") .. " "
  if not (kd.buf and vim.api.nvim_buf_is_valid(kd.buf)) then kd.buf = U.scratch(nil, "hide") end
  vim.bo[kd.buf].modifiable = true
  vim.api.nvim_buf_set_lines(kd.buf, 0, -1, false, { text })
  vim.bo[kd.buf].modifiable = false
  vim.api.nvim_buf_clear_namespace(kd.buf, ns, 0, -1)
  vim.api.nvim_buf_set_extmark(kd.buf, ns, 0, 0, { end_col = #vim.fn.keytrans(seq) + 1, hl_group = "ArasakaMenuKey" })
  local w = math.min(vim.fn.strdisplaywidth(text), vim.o.columns - 4)
  local cfg = {
    relative = "editor",
    anchor = "SE",
    row = vim.o.lines - vim.o.cmdheight - 1,
    col = vim.o.columns - 1,
    width = w,
    height = 1,
    style = "minimal",
    border = "single",
    focusable = false,
    zindex = 250,
    noautocmd = true,
  }
  if kd.win and vim.api.nvim_win_is_valid(kd.win) then
    vim.api.nvim_win_set_config(kd.win, cfg)
  else
    kd.win = vim.api.nvim_open_win(kd.buf, false, cfg)
    vim.wo[kd.win].winhighlight = "NormalFloat:ArasakaMenuNormal,FloatBorder:FloatBorder"
  end
  if kd.timer then kd.timer:stop() end
  kd.timer = vim.defer_fn(kd_close, 1600)
end

local function on_key(_, typed)
  if not typed or typed == "" then return end
  local mode = vim.api.nvim_get_mode().mode
  -- typing text is not shown, only commands (normal, visual, operator-pending)
  if mode:match("^[iRct]") and typed ~= vim.keycode("<Esc>") then return end
  vim.schedule(function()
    if #kd.keys >= 6 or vim.api.nvim_get_mode().mode == "n" and #kd.keys > 0 and M.describe(table.concat(kd.keys)) then
      kd.keys = {}
    end
    kd.keys[#kd.keys + 1] = typed
    pcall(kd_show)
  end)
end

function M.key_display(on)
  if on then
    vim.on_key(on_key, ns)
  else
    vim.on_key(nil, ns)
    kd_close()
  end
end

function M.setup() M.apply() end

M._kd = kd

return M
