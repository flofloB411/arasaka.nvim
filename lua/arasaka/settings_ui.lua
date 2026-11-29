-- Settings menu: floating window with three pages: SETTINGS (by category), KEYBOARD (layout,
-- drawn keyboard, key tester; keyboard_ui.lua) and TOOL CHECK.
local S = require("arasaka.settings")
local U = require("arasaka.util")
local M = {}
local ns = vim.api.nvim_create_namespace("arasaka_settings")
local ns_sel = vim.api.nvim_create_namespace("arasaka_settings_sel")
local WIDTH = 86
local st = { page = "settings", rows = {}, entries = {}, idx = 1, width = WIDTH }
local PAGES = { "settings", "keyboard", "tools" }
local PAGE_TITLE = { settings = "SETTINGS", keyboard = "KEYBOARD", tools = "TOOL CHECK" }

local function value_chip(d)
  local v = S.get(d.key)
  if d.type == "bool" then
    return v and { " " .. U.pad("ON", 3) .. " ", "ArasakaMenuOn" }
      or { " " .. U.pad("OFF", 3) .. " ", "ArasakaMenuOff" }
  end
  return { "‹ " .. tostring(v) .. " ›", "ArasakaMenuValue" }
end

local function tabs()
  local out = { { "  " } }
  for _, p in ipairs(PAGES) do
    out[#out + 1] = { " " .. PAGE_TITLE[p] .. " ", st.page == p and "ArasakaMenuTab" or "ArasakaMenuTabOff" }
    out[#out + 1] = { "  " }
  end
  out[#out + 1] = { "   Tab: next page", "ArasakaMenuDesc" }
  return out
end

local function rule(title)
  local w = st.width - 4 - U.dw(title) - 1
  return { { "  " }, { title, "ArasakaMenuCat" }, { " " .. string.rep("─", w), "ArasakaMenuRule" } }
end

local function setting_row(d, width)
  local chip = value_chip(d)
  local changed = not S.is_default(d.key)
  local label = U.pad("    " .. d.label, width - 4 - U.dw(chip[1]))
  return {
    { "  " },
    { changed and "●" or " ", "ArasakaMenuChanged" },
    { label:sub(2), "ArasakaMenuLabel" },
    chip,
  }
end

local function build_settings(rows, entries)
  local cat
  for _, d in ipairs(S.DEFS) do
    if S.available(d) and d.cat ~= "KEYBOARD" then
      if d.cat ~= cat then
        cat = d.cat
        if #rows > 2 then rows[#rows + 1] = {} end
        rows[#rows + 1] = rule(cat)
      end
      rows[#rows + 1] = setting_row(d, WIDTH)
      entries[#entries + 1] = { line = #rows, def = d }
    end
  end
  rows[#rows + 1] = {}
  rows[#rows + 1] =
    { { "  " .. "Enter edit // Space toggle // h l step // r default // R all // q close", "ArasakaMenuDesc" } }
  rows[#rows + 1] =
    { { "  " .. "● = changed from default // saved in" .. " " .. U.short(S.path), "ArasakaMenuDesc" } }
end

local function build_tools(rows, entries)
  local list, missing = require("arasaka.tools").check()
  rows[#rows + 1] = rule("EXTERNAL PROGRAMS")
  for _, t in ipairs(list) do
    local ok = t.path ~= nil
    rows[#rows + 1] = {
      { "  " },
      { ok and " ✔ " or " ✘ ", ok and "ArasakaMenuOk" or "ArasakaMenuMissing" },
      { " " .. U.pad(t.bin, 22), ok and "ArasakaMenuLabel" or "ArasakaMenuMissing" },
      {
        U.pad(ok and U.short(t.path, 22) or ("MISSING" .. "  " .. t.pkg), 24),
        ok and "ArasakaMenuDesc" or "ArasakaMenuValue",
      },
      { t.use, "ArasakaMenuDesc" },
    }
    entries[#entries + 1] = { line = #rows, tool = t }
  end
  rows[#rows + 1] = {}
  local cmd = require("arasaka.tools").install_cmd(missing)
  if cmd then
    rows[#rows + 1] =
      { { "  " .. "MISSING" .. " " .. #missing, "ArasakaMenuMissing" }, { "  //  " .. cmd, "ArasakaMenuValue" } }
    rows[#rows + 1] =
      { { "  " .. "y copies the command (run it in a terminal with your password)", "ArasakaMenuDesc" } }
    st.install_cmd = cmd
  else
    rows[#rows + 1] = { { "  " .. "ALL TOOLS READY", "ArasakaMenuOk" } }
    st.install_cmd = nil
  end
end

-- KEYBOARD page: options, drawn keyboard (with the tester's hits), legend, tester entry
local function build_keyboard(rows, entries)
  local KU = require("arasaka.keyboard_ui")
  local K = require("arasaka.keyboard")
  local code, source = require("arasaka.layout").detect()
  rows[#rows + 1] = rule("KEYBOARD")
  for _, d in ipairs(S.DEFS) do
    if d.cat == "KEYBOARD" then
      rows[#rows + 1] = setting_row(d, st.width)
      entries[#entries + 1] = { line = #rows, def = d }
    end
  end
  rows[#rows + 1] = {}
  local fmt = KU.format(st.avail or WIDTH)
  local det = code and ("detected: " .. code .. " via " .. source) or "not detected"
  rows[#rows + 1] = rule(("%s  %s  (%s)"):format(K.layout():upper(), fmt, det))
  rows[#rows + 1] = {}
  for _, r in ipairs(KU.board(fmt, st.kb_hits, st.width)) do
    rows[#rows + 1] = r
  end
  rows[#rows + 1] = KU.legend()
  rows[#rows + 1] = {}
  rows[#rows + 1] = {
    { "    " },
    { st.kb_testing and " TESTING " or " Test keys ", "ArasakaMenuOn" },
    { "  " .. (st.kb_info or "Enter: press keys and see what they do on your keyboard"), "ArasakaMenuValue" },
  }
  entries[#entries + 1] = { line = #rows, action = "test" }
  local p = K.prefix()
  rows[#rows + 1] = {}
  rows[#rows + 1] = {
    {
      ("    %s    %s"):format(
        K.umlauts() and "ö ä = [ ]   Ö Ä = { }" or "[ ] { } as printed",
        p and ("toggles: %sw wrap  %sl numbers  %ss spell  %s? all"):format(p, p, p, p)
          or "toggles: SPC uw, SPC ul, SPC us …"
      ),
      "ArasakaMenuDesc",
    },
  }
end

local function current() return st.entries[st.idx] end

local function update_footer()
  if not (st.win and vim.api.nvim_win_is_valid(st.win)) then return end
  local e = current()
  local text = ""
  if e and e.def then
    text = e.def.desc .. "  [" .. "default" .. ": " .. tostring(e.def.default) .. "]"
  elseif e and e.action == "test" then
    text = "Enter starts the key tester, Esc ends it"
  elseif e and e.tool then
    text = e.tool.path and ("found" .. ": " .. e.tool.path) or ("missing, package" .. ": " .. e.tool.pkg)
  end
  local maxw = vim.api.nvim_win_get_width(st.win) - 4
  if U.dw(text) > maxw then text = vim.fn.strcharpart(text, 0, maxw - 1) .. "…" end
  pcall(
    vim.api.nvim_win_set_config,
    st.win,
    { footer = { { " " .. text .. " ", "ArasakaMenuDesc" } }, footer_pos = "left" }
  )
end

local function select(i)
  if #st.entries == 0 then return end
  st.idx = math.max(1, math.min(#st.entries, i))
  local e = st.entries[st.idx]
  vim.api.nvim_buf_clear_namespace(st.buf, ns_sel, 0, -1)
  vim.api.nvim_buf_set_extmark(st.buf, ns_sel, e.line - 1, 0, { line_hl_group = "ArasakaMenuSel", priority = 50 })
  vim.api.nvim_buf_set_extmark(st.buf, ns_sel, e.line - 1, 0, {
    virt_text = { { "▶", "ArasakaMenuPointer" } },
    virt_text_pos = "overlay",
    priority = 60,
  })
  if vim.api.nvim_get_current_win() == st.win then vim.api.nvim_win_set_cursor(st.win, { e.line, 4 }) end
  update_footer()
end

local function render()
  st.avail = vim.o.columns - 6
  st.width = WIDTH
  if st.page == "keyboard" then
    local KU = require("arasaka.keyboard_ui")
    st.width = math.max(WIDTH, KU.width(KU.format(st.avail)) + 4)
  end
  st.width = math.min(st.width, vim.o.columns - 4)
  local rows, entries = { tabs(), {} }, {}
  if st.page == "settings" then
    build_settings(rows, entries)
  elseif st.page == "keyboard" then
    build_keyboard(rows, entries)
  else
    build_tools(rows, entries)
  end
  st.rows, st.entries = rows, entries
  U.render_rows(st.buf, ns, rows)
  local h = math.min(#rows, vim.o.lines - 6)
  pcall(vim.api.nvim_win_set_config, st.win, {
    relative = "editor",
    height = h,
    width = st.width,
    row = math.floor((vim.o.lines - h) / 2) - 1,
    col = math.floor((vim.o.columns - st.width) / 2),
  })
  select(st.idx)
end

local function run_tester()
  st.kb_testing = true
  require("arasaka.keyboard_ui").test(function(hits, text)
    st.kb_hits, st.kb_info = hits, text
    if not text then st.kb_testing = false end
    if vim.api.nvim_buf_is_valid(st.buf) then render() end
  end)
  st.kb_testing, st.kb_hits, st.kb_info = false, nil, nil
  if vim.api.nvim_buf_is_valid(st.buf) then render() end
end

local function change(dir)
  local e = current()
  if not (e and e.def) then return end
  local d, v = e.def, S.get(e.def.key)
  local new
  if d.type == "bool" then
    new = not v
  elseif d.type == "enum" then
    local ch = S.choices(d)
    local i = 1
    for k, c in ipairs(ch) do
      if c == v then i = k end
    end
    new = ch[(i - 1 + dir) % #ch + 1]
  elseif d.type == "number" then
    new = math.max(d.min, math.min(d.max, v + dir * (d.step or 1)))
  end
  local ok, err = S.set(d.key, new)
  if not ok then U.err("Setting " .. d.label .. ": " .. err) end
  render()
end

local function back()
  if not (st.win and vim.api.nvim_win_is_valid(st.win)) then return end
  vim.api.nvim_set_current_win(st.win)
  render()
end

-- Enter / i / a / c: bool toggles, enum opens a choice list, number asks for a value
-- (empty prompt: typing "10" means 10, not "610" after the old value).
local function edit()
  local e = current()
  if e and e.action == "test" then return run_tester() end
  if not (e and e.def) then return end
  local d = e.def
  if d.type == "bool" then return change(1) end
  local cur = S.get(d.key)
  if d.type == "enum" then
    st.child = true
    return U.select(S.choices(d), {
      prompt = d.label,
      current = vim.fn.index(S.choices(d), cur) + 1,
      format_item = function(c) return c == cur and (c .. "  ●") or c end,
    }, function(c)
      st.child = false
      if c then S.set(d.key, c) end
      back()
    end)
  end
  U.input({ prompt = ("%s %d-%d (now %d): "):format(d.label, d.min, d.max, cur) }, function(s)
    local n = tonumber(vim.trim(s or ""))
    if s and vim.trim(s) ~= "" and not n then U.err(d.label .. ": not a number: " .. s) end
    if n then
      if n < d.min or n > d.max then
        U.err(("%s: %s is outside %d-%d"):format(d.label, s, d.min, d.max))
      else
        S.set(d.key, math.floor(n))
      end
    end
    back()
  end)
end

local function map(lhs, fn) vim.keymap.set("n", lhs, U.wrap("Settings", fn), { buffer = st.buf, nowait = true }) end

function M.close()
  U.close_win(st.win)
  st.win = nil
end

function M.open(page)
  if st.win and vim.api.nvim_win_is_valid(st.win) then
    st.page = page or st.page
    vim.api.nvim_set_current_win(st.win)
    return render()
  end
  st.page, st.idx = page or "settings", 1
  st.buf = U.scratch("arasaka-menu")
  st.win = U.float(st.buf, { title = "SETTINGS", width = WIDTH, height = 10, zindex = 60 })
  vim.wo[st.win].cursorline = false
  vim.wo[st.win].winhighlight = "NormalFloat:ArasakaMenuNormal,FloatBorder:FloatBorder"
  render()

  map("j", function() select(st.idx + 1) end)
  map("k", function() select(st.idx - 1) end)
  map("<Down>", function() select(st.idx + 1) end)
  map("<Up>", function() select(st.idx - 1) end)
  map("gg", function() select(1) end)
  map("G", function() select(#st.entries) end)
  for _, k in ipairs({ "<CR>", "i", "a", "c", "s" }) do
    map(k, edit)
  end
  map("x", function() change(1) end)
  map("<Space>", function() change(1) end)
  map("l", function() change(1) end)
  map("<Right>", function() change(1) end)
  map("+", function() change(1) end)
  map("h", function() change(-1) end)
  map("<Left>", function() change(-1) end)
  map("-", function() change(-1) end)
  map("r", function()
    local e = current()
    if e and e.def then
      S.reset(e.def.key)
      render()
    end
  end)
  map("R", function()
    if U.confirm("Reset all settings to default?", "Reset") then
      S.reset_all()
      U.info("Settings reset")
      render()
    end
  end)
  local function next_page(d)
    local i = vim.fn.index(PAGES, st.page) + 1
    st.page, st.idx = PAGES[(i - 1 + d) % #PAGES + 1], 1
    render()
  end
  map("<Tab>", function() next_page(1) end)
  map("<S-Tab>", function() next_page(-1) end)
  map("y", function()
    if st.install_cmd then
      vim.fn.setreg("+", st.install_cmd)
      vim.fn.setreg('"', st.install_cmd)
      U.info("Copied: " .. st.install_cmd)
    end
  end)
  map("q", M.close)
  map("<Esc>", M.close)
  map("<LeftRelease>", function()
    local line = vim.fn.line(".")
    for i, e in ipairs(st.entries) do
      if e.line == line then
        if i == st.idx and e.def then
          change(1)
        else
          select(i)
        end
        return
      end
    end
    select(st.idx)
  end)
  -- leaving the menu closes it, except for its own choice list (st.child)
  vim.api.nvim_create_autocmd("WinLeave", {
    buffer = st.buf,
    callback = function()
      vim.schedule(function()
        if not st.child then M.close() end
      end)
    end,
  })
  vim.api.nvim_create_autocmd("VimResized", {
    buffer = st.buf,
    callback = function()
      if st.win and vim.api.nvim_win_is_valid(st.win) then render() end
    end,
  })
end

-- for tests: current state without UI details
M._state = st
M._change = change
M._edit = edit
M._select = select
M._render = render

return M
