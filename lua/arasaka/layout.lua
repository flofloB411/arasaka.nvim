-- Keyboard layouts (QWERTY = US ANSI, QWERTZ = German ISO) and form factors (100 / 75 / 65 / 60 %).
-- Neovim only sees characters, so this table maps every character back to the physical key and
-- the modifier needed for it ("[" on QWERTZ = AltGr+8). Used by the KEYBOARD page and keyboard.lua.
local M = {}

-- key = { label, width in units, normal char, shift char, altgr char }
local function k(label, w, n, s, a) return { label = label, w = w or 1, n = n, s = s, a = a } end
local function mod(label, w, id) return { label = label, w = w, mod = id } end
local function gap(w) return { gap = true, w = w } end

local function letters(str, shift_upper)
  local out = {}
  for ch in str:gmatch(".") do
    out[#out + 1] = k(ch, 1, ch, shift_upper and ch:upper() or nil)
  end
  return out
end

local function cat(...)
  local out = {}
  for _, t in ipairs({ ... }) do
    for _, x in ipairs(t) do
      out[#out + 1] = x
    end
  end
  return out
end

local MAIN = {
  qwerty = {
    {
      k("`", 1, "`", "~"),
      k("1", 1, "1", "!"),
      k("2", 1, "2", "@"),
      k("3", 1, "3", "#"),
      k("4", 1, "4", "$"),
      k("5", 1, "5", "%"),
      k("6", 1, "6", "^"),
      k("7", 1, "7", "&"),
      k("8", 1, "8", "*"),
      k("9", 1, "9", "("),
      k("0", 1, "0", ")"),
      k("-", 1, "-", "_"),
      k("=", 1, "=", "+"),
      mod("Bksp", 2, "bs"),
    },
    cat(
      { mod("Tab", 1.5, "tab") },
      letters("qwertyuiop", true),
      { k("[", 1, "[", "{"), k("]", 1, "]", "}"), k("\\", 1.5, "\\", "|") }
    ),
    cat(
      { mod("Caps", 1.75, "caps") },
      letters("asdfghjkl", true),
      { k(";", 1, ";", ":"), k("'", 1, "'", '"'), mod("Enter", 2.25, "cr") }
    ),
    cat(
      { mod("Shift", 2.25, "shift") },
      letters("zxcvbnm", true),
      { k(",", 1, ",", "<"), k(".", 1, ".", ">"), k("/", 1, "/", "?"), mod("Shift", 2.75, "shift") }
    ),
    {
      mod("Ctrl", 1.25, "ctrl"),
      mod("Super", 1.25, "super"),
      mod("Alt", 1.25, "alt"),
      mod("Space", 6.25, "space"),
      mod("Alt", 1.25, "alt"),
      mod("Fn", 1.25, "fn"),
      mod("Menu", 1.25, "menu"),
      mod("Ctrl", 1.25, "ctrl"),
    },
  },
  qwertz = {
    {
      k("^", 1, "^", "°"),
      k("1", 1, "1", "!"),
      k("2", 1, "2", '"', "²"),
      k("3", 1, "3", "§", "³"),
      k("4", 1, "4", "$"),
      k("5", 1, "5", "%"),
      k("6", 1, "6", "&"),
      k("7", 1, "7", "/", "{"),
      k("8", 1, "8", "(", "["),
      k("9", 1, "9", ")", "]"),
      k("0", 1, "0", "=", "}"),
      k("ß", 1, "ß", "?", "\\"),
      k("´", 1, "´", "`"),
      mod("Bksp", 2, "bs"),
    },
    cat({ mod("Tab", 1.5, "tab") }, {
      k("q", 1, "q", "Q", "@"),
      k("w", 1, "w", "W"),
      k("e", 1, "e", "E", "€"),
    }, letters("rtzuiop", true), { k("ü", 1, "ü", "Ü"), k("+", 1, "+", "*", "~"), mod("Enter", 1.5, "cr") }),
    cat(
      { mod("Caps", 1.75, "caps") },
      letters("asdfghjkl", true),
      { k("ö", 1, "ö", "Ö"), k("ä", 1, "ä", "Ä"), k("#", 1, "#", "'"), mod("", 1.25, "cr") }
    ),
    cat({ mod("Shift", 1.25, "shift"), k("<", 1, "<", ">", "|") }, letters("yxcvbn", true), {
      k("m", 1, "m", "M", "µ"),
      k(",", 1, ",", ";"),
      k(".", 1, ".", ":"),
      k("-", 1, "-", "_"),
      mod("Shift", 2.75, "shift"),
    }),
    {
      mod("Strg", 1.25, "ctrl"),
      mod("Super", 1.25, "super"),
      mod("Alt", 1.25, "alt"),
      mod("Space", 6.25, "space"),
      mod("AltGr", 1.25, "altgr"),
      mod("Fn", 1.25, "fn"),
      mod("Menu", 1.25, "menu"),
      mod("Strg", 1.25, "ctrl"),
    },
  },
}

local function frow()
  local f = {}
  for i = 1, 12 do
    f[#f + 1] = mod("F" .. i, 1, "f" .. i)
    if i == 4 or i == 8 then f[#f + 1] = gap(0.5) end
  end
  return cat({ mod("Esc", 1, "esc"), gap(1) }, f)
end

M.FORMATS = { "100%", "75%", "65%", "60%" }

-- rows of a form factor: list of rows, each a list of keys/gaps
function M.rows(layout, format)
  local main = MAIN[layout] or MAIN.qwerty
  local rows = {}
  local function add(row, extra) rows[#rows + 1] = cat(row, extra or {}) end
  if format == "100%" then
    add(cat(frow(), { gap(0.5), mod("Prt", 1, "prt"), mod("Scr", 1, "scr"), mod("Pau", 1, "pau") }))
    rows[#rows + 1] = { gap(1), spacer = true }
    local nav = {
      { gap(0.5), mod("Ins", 1, "ins"), mod("Home", 1, "home"), mod("PgUp", 1, "pgup") },
      { gap(0.5), mod("Del", 1, "del"), mod("End", 1, "end"), mod("PgDn", 1, "pgdn") },
      { gap(3.5) },
      { gap(1.5), mod("↑", 1, "up"), gap(1) },
      { gap(0.5), mod("←", 1, "left"), mod("↓", 1, "down"), mod("→", 1, "right") },
    }
    local pad = {
      { gap(0.5), mod("Num", 1, "num"), k("/", 1), k("*", 1), k("-", 1) },
      { gap(0.5), k("7", 1), k("8", 1), k("9", 1), k("+", 1) },
      { gap(0.5), k("4", 1), k("5", 1), k("6", 1), gap(1) },
      { gap(0.5), k("1", 1), k("2", 1), k("3", 1), mod("Ent", 1, "cr") },
      { gap(0.5), k("0", 2), k(",", 1), gap(1) },
    }
    for i, r in ipairs(main) do
      add(r, cat(nav[i], pad[i]))
    end
  elseif format == "75%" then
    add(cat(frow(), { mod("Del", 1, "del") }))
    local right = {
      { mod("Home", 1, "home") },
      { mod("PgUp", 1, "pgup") },
      { mod("PgDn", 1, "pgdn") },
      { mod("↑", 1, "up"), mod("End", 1, "end") },
      { mod("←", 1, "left"), mod("↓", 1, "down"), mod("→", 1, "right") },
    }
    for i, r in ipairs(main) do
      local row = vim.deepcopy(r)
      if i == 4 then row[#row].w = row[#row].w - 1 end
      if i == 5 then
        row = { row[1], row[2], row[3], row[4], row[5], row[6], row[8] }
        row[4].w = 16 - 3 - (M.units(row) - row[4].w) -- the space bar makes room for the arrows
      end
      add(row, right[i])
    end
  elseif format == "65%" then
    local right = {
      { mod("`~", 1, "grave") },
      { mod("Del", 1, "del") },
      { mod("PgUp", 1, "pgup") },
      { mod("↑", 1, "up"), mod("PgDn", 1, "pgdn") },
      { mod("←", 1, "left"), mod("↓", 1, "down"), mod("→", 1, "right") },
    }
    for i, r in ipairs(main) do
      local row = vim.deepcopy(r)
      if i == 4 then row[#row].w = row[#row].w - 1 end
      if i == 5 then
        row = { row[1], row[2], row[3], row[4], row[5], row[6], row[8] }
        row[4].w = 16 - 3 - (M.units(row) - row[4].w) -- the space bar makes room for the arrows
      end
      add(row, right[i])
    end
  else -- 60%
    for _, r in ipairs(main) do
      add(vim.deepcopy(r))
    end
  end
  return rows
end

-- width of a row in units
function M.units(row)
  local u = 0
  for _, x in ipairs(row) do
    u = u + x.w
  end
  return u
end

-- physical key + modifier for a character in a layout: { key = keydef, via = nil|"shift"|"altgr" }
function M.locate(layout, ch)
  for _, row in ipairs(MAIN[layout] or MAIN.qwerty) do
    for _, x in ipairs(row) do
      if x.n == ch then return { key = x } end
      if x.s == ch then return { key = x, via = "shift" } end
      if x.a == ch then return { key = x, via = "altgr" } end
    end
  end
  if ch == " " then return { key = { label = "Space", mod = "space" } } end
  return nil
end

-- ---------------------------------------------------------------- detection

local QWERTZ = { de = true, at = true, ch = true, cz = true, sk = true, hu = true, si = true, hr = true }
local detected

local function first_layout(s)
  s = s and vim.trim(s) or ""
  if s == "" then return nil end
  return (s:match("^([%a]+)") or ""):lower()
end

-- the system keyboard layout code (de, us, …) and where it came from; nil when unknown
function M.detect()
  if detected ~= nil then return detected.code, detected.source end
  local code, source
  code = first_layout(vim.env.XKB_DEFAULT_LAYOUT)
  if code then source = "XKB_DEFAULT_LAYOUT" end
  if not code then
    local f = io.open((vim.env.XDG_CONFIG_HOME or (vim.env.HOME .. "/.config")) .. "/kxkbrc")
    if f then
      local txt = f:read("*a")
      f:close()
      code = first_layout(txt:match("\nLayoutList=([^\n]*)"))
      if code then source = "KDE" end
    end
  end
  if not code and vim.fn.executable("localectl") == 1 then
    local ok, r = pcall(function() return vim.system({ "localectl", "status" }, { text = true }):wait(1500) end)
    if ok and r and r.stdout then
      code = first_layout(r.stdout:match("X11 Layout:%s*([^\n]*)"))
        or first_layout(r.stdout:match("VC Keymap:%s*([^\n]*)"))
      if code then source = "localectl" end
    end
  end
  if not code and vim.fn.has("mac") == 1 then
    local ok, r = pcall(
      function()
        return vim
          .system({ "defaults", "read", "com.apple.HIToolbox", "AppleSelectedInputSources" }, { text = true })
          :wait(1500)
      end
    )
    if ok and r and r.stdout then
      local name = r.stdout:match('"KeyboardLayout Name"%s*=%s*"?([^";\n]+)')
      if name then
        code = (name:match("German") or name:match("Austrian") or name:match("Swiss")) and "de" or "us"
        source = "macOS"
      end
    end
  end
  detected = { code = code, source = source }
  return code, source
end

-- "qwerty" or "qwertz" from a layout code
function M.family(code) return (code and QWERTZ[code]) and "qwertz" or "qwerty" end

-- the layout in use: setting kb_layout (auto = detected)
function M.current()
  local S = require("arasaka.settings")
  local v = S.get("kb_layout") or "auto"
  if v ~= "auto" then return v end
  return M.family((M.detect()))
end

function M._reset_detection() detected = nil end

return M
