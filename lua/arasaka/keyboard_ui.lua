-- KEYBOARD page of the settings menu: the drawn keyboard (QWERTY/QWERTZ, 100/75/65/60 %) with
-- every key coloured by what it does in normal mode, plus a key tester: press a key and its
-- keycap goes down, the modifiers it needs light up and its meaning is shown below.
local L = require("arasaka.layout")
local K = require("arasaka.keyboard")
local S = require("arasaka.settings")
local U = require("arasaka.util")
local M = {}

local UNIT = 4 -- columns per key unit (3 cap + 1 gap)
local INDENT = 4

local CAP = {
  arasaka = { "ArasakaKeyOwn", "ArasakaKeyOwnShadow" },
  move = { "ArasakaKeyMove", "ArasakaKeyMoveShadow" },
  edit = { "ArasakaKeyEdit", "ArasakaKeyEditShadow" },
  other = { "ArasakaKeyCap", "ArasakaKeyCapShadow" },
  mod = { "ArasakaKeyMod", "ArasakaKeyModShadow" },
}

local function key_id(x)
  if x.mod then return "m:" .. x.mod end
  return x.n and ("c:" .. x.n) or ("l:" .. x.label)
end

local function key_class(x)
  if x.mod then return x.mod == "space" and "arasaka" or "mod" end
  if not x.n then return "mod" end
  if x.n == K.prefix() then return "arasaka" end
  local _, cls = K.describe(x.n)
  return cls or "other"
end

local function cols_of(w) return math.floor(w * UNIT + 0.5) end

-- board width in columns for a format
function M.width(format)
  local u = 0
  for _, r in ipairs(L.rows(K.layout(), format)) do
    u = math.max(u, L.units(r))
  end
  return cols_of(u) + INDENT
end

-- the format in use: setting kb_format, auto = the largest that fits in `avail` columns
function M.format(avail)
  local f = S.get("kb_format") or "auto"
  if f ~= "auto" then return f end
  for _, cand in ipairs(L.FORMATS) do
    if M.width(cand) <= avail then return cand end
  end
  return "60%"
end

-- short forms for caps too narrow for the full name
local SHORT = { Shift = "⇧", AltGr = "AGr", Super = "Win", Menu = "Mnu", Strg = "Strg", Ctrl = "Ctl" }

local function center(label, w)
  if vim.fn.strdisplaywidth(label) > w and SHORT[label] then label = SHORT[label] end
  local dw = vim.fn.strdisplaywidth(label)
  if dw > w then
    label = vim.fn.strcharpart(label, 0, w)
    dw = vim.fn.strdisplaywidth(label)
  end
  local left = math.floor((w - dw) / 2)
  return string.rep(" ", left) .. label .. string.rep(" ", w - dw - left)
end

-- rows for U.render_rows: two lines per keyboard row (caps + shadow)
function M.board(format, hits, width)
  hits = hits or {}
  local out = {}
  -- centred in the window (width), at least INDENT columns from the left
  local pad = math.max(INDENT, math.floor(((width or 0) - (M.width(format) - INDENT)) / 2))
  for _, row in ipairs(L.rows(K.layout(), format)) do
    local top, bottom = { { string.rep(" ", pad) } }, { { string.rep(" ", pad) } }
    if not row.spacer then
      for _, x in ipairs(row) do
        local c = cols_of(x.w)
        if x.gap then
          top[#top + 1] = { string.rep(" ", c) }
          bottom[#bottom + 1] = { string.rep(" ", c) }
        else
          local hl = CAP[key_class(x)]
          local hit = hits[key_id(x)]
          top[#top + 1] = { center(x.label, c - 1), hit and "ArasakaKeyHit" or hl[1] }
          top[#top + 1] = { " " }
          bottom[#bottom + 1] = { hit and string.rep(" ", c - 1) or string.rep("▀", c - 1), hl[2] }
          bottom[#bottom + 1] = { " " }
        end
      end
      out[#out + 1] = top
      out[#out + 1] = bottom
    end
  end
  return out
end

function M.legend()
  return {
    { string.rep(" ", INDENT) },
    { " arasaka ", "ArasakaKeyOwn" },
    { "  " },
    { " move ", "ArasakaKeyMove" },
    { "  " },
    { " edit ", "ArasakaKeyEdit" },
    { "  " },
    { " other ", "ArasakaKeyCap" },
    { "    colours = meaning in normal mode", "ArasakaMenuDesc" },
  }
end

local SPECIAL = {
  ["<CR>"] = "cr",
  ["<Tab>"] = "tab",
  ["<BS>"] = "bs",
  ["<Space>"] = "space",
  ["<Del>"] = "del",
  ["<Up>"] = "up",
  ["<Down>"] = "down",
  ["<Left>"] = "left",
  ["<Right>"] = "right",
  ["<Home>"] = "home",
  ["<End>"] = "end",
  ["<PageUp>"] = "pgup",
  ["<PageDown>"] = "pgdn",
  ["<Insert>"] = "ins",
}

local TIPS = {
  ["["] = "ö",
  ["]"] = "ä",
  ["{"] = "Ö",
  ["}"] = "Ä",
}

-- what a typed key means on this keyboard: hits (key ids to light up) + one line of text
function M.explain(raw)
  local layout = K.layout()
  local kt = vim.fn.keytrans(raw)
  local hits, how = {}, nil
  local ctrl = kt:match("^<C%-(.)>$")
  local fkey = kt:match("^<F(%d+)>$")
  if SPECIAL[kt] then
    hits["m:" .. SPECIAL[kt]] = true
  elseif fkey then
    hits["m:f" .. fkey] = true
  elseif ctrl then
    local loc = L.locate(layout, ctrl:lower())
    hits["m:ctrl"] = true
    if loc then hits[key_id(loc.key)] = true end
    how = "Ctrl + " .. ctrl:lower()
  elseif vim.fn.strchars(raw) == 1 then
    local loc = L.locate(layout, raw)
    if loc then
      hits[key_id(loc.key)] = true
      if loc.via then
        hits["m:" .. loc.via] = true
        how = (loc.via == "shift" and "Shift" or "AltGr") .. " + " .. loc.key.label
      end
    end
  end
  local lhs = (kt == "<Space>") and " " or (vim.fn.strchars(raw) == 1 and raw or kt)
  local desc = K.describe(lhs) or "no meaning in normal mode"
  local text = kt .. (how and ("  (" .. how .. ")") or "") .. "  →  " .. desc
  if layout == "qwertz" and how and how:match("^AltGr") then
    local tip = TIPS[raw]
    if tip and K.umlauts() then
      text = text .. "   tip: " .. tip .. " does this without AltGr"
    elseif raw == "\\" and K.prefix() == "ü" then
      text = text .. "   tip: toggles are on ü"
    end
  end
  return hits, text
end

-- tester loop: returns when Esc is pressed. render(hits, text) redraws the page.
function M.test(render)
  render({}, "Press any key – Esc ends the test")
  while true do
    vim.cmd.redraw()
    local ok, c = pcall(vim.fn.getcharstr)
    if not ok or c == "\27" or c == "" then break end
    local hits, text = M.explain(c)
    render(hits, text)
  end
  render({}, nil)
end

function M._center(l, w) return center(l, w) end

return M
