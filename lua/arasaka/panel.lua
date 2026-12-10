-- Bottom panel: one window below the editor with tabs (PROBLEMS, BUILD, ...). Opened with :Panel,
-- configurable in :Settings (PANEL) and switched off completely with `panel = false` or :Panel off.
-- Tabs are registered with M.register(); a tab either renders its own lines (PROBLEMS) or shows an
-- existing buffer (BUILD shows the build log).
local U = require("arasaka.util")
local P = require("arasaka.colors")
local M = {}

M.tabs = {} -- name -> definition
M.order = {} -- names in display order
M.current = nil -- name of the shown tab
M.win = nil
M.own = nil -- buffer for tabs that render themselves

local ns = vim.api.nvim_create_namespace("arasaka_panel")
local lines_map = {} -- line number in the own buffer -> item (for <CR>)

local function S() return require("arasaka.settings") end

-- ---------------------------------------------------------------- registry

-- def: label, badge() -> text|nil, render(ctx) -> { lines, hls, map }  OR  buffer() -> buf,
--      keys(buf) maps tab specific keys, on_show(buf)
function M.register(name, def)
  if not M.tabs[name] then M.order[#M.order + 1] = name end
  M.tabs[name] = def
end

local function setup_highlights()
  local function hl(n, s) vim.api.nvim_set_hl(0, n, s) end
  hl("ArasakaPanelTab", { fg = P.ink, bg = P.red, bold = true })
  hl("ArasakaPanelTabOff", { fg = P.grey, bg = P.band })
  hl("ArasakaPanelBar", { fg = P.white, bg = P.band })
  hl("ArasakaPanelBadge", { fg = P.orange, bg = P.band, bold = true })
  hl("ArasakaPanelBadgeOn", { fg = P.ink, bg = P.red, bold = true })
  hl("ArasakaPanelFile", { fg = P.cyan, bold = true })
  hl("ArasakaPanelPos", { fg = P.grey })
  hl("ArasakaPanelSrc", { fg = P.grey_teal })
  hl("ArasakaPanelErr", { fg = P.red_bright })
  hl("ArasakaPanelWarn", { fg = P.orange })
  hl("ArasakaPanelInfo", { fg = P.cyan })
  hl("ArasakaPanelHint", { fg = P.green })
  hl("ArasakaPanelDim", { fg = P.grey })
end

-- ---------------------------------------------------------------- state helpers

function M.enabled()
  return require("arasaka.config").enabled("panel") and S().get("panel") ~= false
end

function M.is_open() return M.win ~= nil and vim.api.nvim_win_is_valid(M.win) end

local function target_height()
  local pct = S().get("panel_height") or 30
  return math.max(5, math.floor(vim.o.lines * pct / 100))
end

-- the window that code jumps should land in
local function code_win()
  if U.is_normal_win(U.last_win) then return U.last_win end
  for _, w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    if U.is_normal_win(w) then return w end
  end
end

M.code_win = code_win

function M.item_at_cursor() return lines_map[vim.api.nvim_win_get_cursor(0)[1]] end

function M.jump(file, lnum, col)
  local w = code_win()
  if w then vim.api.nvim_set_current_win(w) end
  if file and file ~= "" then vim.cmd("edit " .. vim.fn.fnameescape(file)) end
  pcall(vim.api.nvim_win_set_cursor, 0, { math.max(1, lnum or 1), math.max(0, (col or 1) - 1) })
  vim.cmd("normal! zz")
end

-- ---------------------------------------------------------------- winbar (tab header)

function _G.arasaka_panel_click(idx)
  local name = M.order[idx]
  if name then M.open(name) end
end

local function winbar()
  local s = {}
  for i, name in ipairs(M.order) do
    local t = M.tabs[name]
    local on = name == M.current
    local badge = t.badge and t.badge() or nil
    s[#s + 1] = ("%%%d@v:lua.arasaka_panel_click@%s %s %s%%X"):format(
      i,
      on and "%#ArasakaPanelTab#" or "%#ArasakaPanelTabOff#",
      t.label,
      badge and ((on and "%#ArasakaPanelBadgeOn#" or "%#ArasakaPanelBadge#") .. (" " .. badge .. " "):gsub("%%", "%%%%")) or ""
    )
  end
  return table.concat(s, "%#ArasakaPanelBar# ") .. "%#ArasakaPanelBar#%=%#ArasakaPanelDim# Tab next · q close "
end

function M.refresh_bar()
  if M.is_open() then vim.wo[M.win].winbar = winbar() end
end

-- ---------------------------------------------------------------- rendering

local function own_buf()
  if not (M.own and vim.api.nvim_buf_is_valid(M.own)) then
    M.own = U.scratch("arasaka-panel", "hide")
    vim.bo[M.own].modifiable = false
  end
  return M.own
end

local function map_common(buf)
  local o = { buffer = buf, silent = true, nowait = true }
  vim.keymap.set("n", "q", function() M.close() end, vim.tbl_extend("force", o, { desc = "Close the panel" }))
  vim.keymap.set("n", "<Tab>", function() M.cycle(1) end, vim.tbl_extend("force", o, { desc = "Next panel tab" }))
  vim.keymap.set("n", "<S-Tab>", function() M.cycle(-1) end, vim.tbl_extend("force", o, { desc = "Previous panel tab" }))
  vim.keymap.set("n", "<Esc>", function()
    local w = code_win()
    if w then vim.api.nvim_set_current_win(w) end
  end, vim.tbl_extend("force", o, { desc = "Back to the editor" }))
end

local function render_own(t)
  local buf = own_buf()
  local r = t.render()
  vim.bo[buf].modifiable = true
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, r.lines)
  vim.bo[buf].modifiable = false
  vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
  for _, h in ipairs(r.hls or {}) do
    pcall(vim.api.nvim_buf_set_extmark, buf, ns, h[1], h[2], { end_col = h[3], hl_group = h[4] })
  end
  lines_map = r.map or {}
  return buf
end

-- (re)draw the current tab in the open panel
function M.render()
  if not M.is_open() then return end
  local t = M.tabs[M.current]
  if not t then return end
  local buf
  if t.buffer then
    buf = t.buffer()
  else
    local view = vim.api.nvim_win_get_cursor(M.win)
    buf = render_own(t)
    if vim.api.nvim_win_get_buf(M.win) == buf then
      pcall(vim.api.nvim_win_set_cursor, M.win, { math.min(view[1], vim.api.nvim_buf_line_count(buf)), 0 })
    end
  end
  if vim.api.nvim_win_get_buf(M.win) ~= buf then vim.api.nvim_win_set_buf(M.win, buf) end
  map_common(buf)
  if t.keys and not vim.b[buf].arasaka_panel_keys then
    vim.b[buf].arasaka_panel_keys = true
    t.keys(buf)
  end
  local w = vim.wo[M.win]
  w.number, w.relativenumber, w.signcolumn, w.list, w.cursorline = false, false, "no", false, true
  w.wrap, w.winfixheight, w.foldcolumn, w.statuscolumn = t.wrap == true, true, "0", ""
  w.winhighlight = "Normal:Normal,WinBar:ArasakaPanelBar,WinBarNC:ArasakaPanelBar"
  M.refresh_bar()
  if t.on_show then t.on_show(buf, M.win) end
end

-- ---------------------------------------------------------------- open / close

-- M.open(name, opts): opts.focus = true moves the cursor into the panel (default for :Panel);
-- automatic opening (build) keeps the cursor where it is.
function M.open(name, opts)
  opts = opts or {}
  if not M.enabled() then return U.info("Panel is off – :Panel on switches it on") end
  name = name or M.current or M.order[1]
  if not M.tabs[name] then return U.warn("Panel: unknown tab '" .. tostring(name) .. "' (" .. table.concat(M.order, ", ") .. ")") end
  M.setup()
  setup_highlights()
  local prev = vim.api.nvim_get_current_win()
  if not M.is_open() then
    if U.is_normal_win(prev) then U.last_win = prev end
    vim.cmd("noautocmd botright " .. target_height() .. "split")
    M.win = vim.api.nvim_get_current_win()
    vim.api.nvim_create_autocmd("WinClosed", {
      pattern = tostring(M.win),
      once = true,
      callback = function() M.win = nil end,
    })
  end
  M.current = name
  if vim.api.nvim_get_current_win() ~= M.win then
    -- render inside the panel window, then come back
    vim.api.nvim_set_current_win(M.win)
    M.render()
    if not opts.focus and vim.api.nvim_win_is_valid(prev) then vim.api.nvim_set_current_win(prev) end
  else
    M.render()
    if not opts.focus and vim.api.nvim_win_is_valid(prev) then vim.api.nvim_set_current_win(prev) end
  end
  if opts.focus and M.is_open() then vim.api.nvim_set_current_win(M.win) end
end

function M.close()
  if M.is_open() then
    local w = code_win()
    if w and vim.api.nvim_get_current_win() == M.win then vim.api.nvim_set_current_win(w) end
    pcall(vim.api.nvim_win_close, M.win, true)
  end
  M.win = nil
end

function M.toggle(name)
  if M.is_open() and (not name or name == M.current) then return M.close() end
  M.open(name or M.current, { focus = true })
end

function M.cycle(dir)
  if #M.order == 0 then return end
  local idx = 1
  for i, n in ipairs(M.order) do
    if n == M.current then idx = i end
  end
  M.current = M.order[(idx - 1 + dir) % #M.order + 1]
  M.render()
  if M.is_open() then vim.api.nvim_set_current_win(M.win) end
end

-- :Panel [problems|build|toggle|on|off]
function M.command(arg)
  arg = (arg or ""):lower()
  if arg == "off" then
    M.close()
    S().set("panel", false)
    return U.info("Panel: off (:Panel on switches it back on)")
  end
  if arg == "on" then
    S().set("panel", true)
    return M.open(M.current, { focus = true })
  end
  if arg == "" or arg == "toggle" then return M.toggle() end
  if arg == "close" then return M.close() end
  if M.tabs[arg] then
    if M.is_open() and M.current == arg and vim.api.nvim_get_current_win() == M.win then return M.close() end
    return M.open(arg, { focus = true })
  end
  U.warn("Panel: problems, build, toggle, on, off or close")
end

function M.complete()
  local out = vim.list_extend(vim.deepcopy(M.order), { "toggle", "close", "on", "off" })
  return out
end

-- height from the settings (after a change in :Settings)
function M.apply_settings()
  if not M.enabled() then return M.close() end
  if M.is_open() then pcall(vim.api.nvim_win_set_height, M.win, target_height()) end
end

-- ---------------------------------------------------------------- PROBLEMS tab

local SEV = {
  [vim.diagnostic.severity.ERROR] = { "✘", "ArasakaPanelErr" },
  [vim.diagnostic.severity.WARN] = { "▲", "ArasakaPanelWarn" },
  [vim.diagnostic.severity.INFO] = { "●", "ArasakaPanelInfo" },
  [vim.diagnostic.severity.HINT] = { "◆", "ArasakaPanelHint" },
}
local MIN_NAMES = { [1] = "all", [2] = "errors + warnings", [3] = "errors" } -- cycles via "s"

M.pstate = { only_file = false, level = 1 }

local function sev_floor()
  -- level 1: hints and up, 2: warnings and up, 3: errors only
  return ({ vim.diagnostic.severity.HINT, vim.diagnostic.severity.WARN, vim.diagnostic.severity.ERROR })[M.pstate.level]
end

local function collect()
  local cur = M.last_buf
  local items = {}
  for _, d in ipairs(vim.diagnostic.get(nil)) do
    local ok = d.severity <= sev_floor() and vim.api.nvim_buf_is_valid(d.bufnr)
    if ok and M.pstate.only_file and cur and d.bufnr ~= cur then ok = false end
    if ok then items[#items + 1] = d end
  end
  -- the same spot reported by a language server and by the build: show the server's message
  local seen = {}
  for _, d in ipairs(items) do
    if d.source ~= "build" then seen[("%d:%d:%d:%d"):format(d.bufnr, d.lnum, d.col, d.severity)] = true end
  end
  items = vim.tbl_filter(function(d)
    return d.source ~= "build" or not seen[("%d:%d:%d:%d"):format(d.bufnr, d.lnum, d.col, d.severity)]
  end, items)
  table.sort(items, function(a, b)
    local fa, fb = vim.api.nvim_buf_get_name(a.bufnr), vim.api.nvim_buf_get_name(b.bufnr)
    if fa ~= fb then return fa < fb end
    if a.lnum ~= b.lnum then return a.lnum < b.lnum end
    return a.col < b.col
  end)
  return items
end

function M.problem_counts()
  local c = { 0, 0, 0, 0 }
  for _, d in ipairs(vim.diagnostic.get(nil)) do
    c[d.severity] = c[d.severity] + 1
  end
  return c
end

local function render_problems()
  local items = collect()
  local lines, hls, map = {}, {}, {}
  local last
  local root = vim.fn.getcwd()
  for _, d in ipairs(items) do
    local name = vim.api.nvim_buf_get_name(d.bufnr)
    if name ~= last then
      last = name
      local rel = vim.startswith(name, root .. "/") and name:sub(#root + 2) or U.short(name)
      if name == "" then rel = "[No Name]" end
      lines[#lines + 1] = " " .. rel
      hls[#hls + 1] = { #lines - 1, 0, #lines[#lines], "ArasakaPanelFile" }
    end
    local s = SEV[d.severity] or SEV[vim.diagnostic.severity.INFO]
    local pos = ("%d:%d"):format(d.lnum + 1, d.col + 1)
    local msg = (d.message:gsub("\n.*", ""))
    local src = d.source and (" [" .. d.source .. (d.code and ("/" .. tostring(d.code)) or "") .. "]") or ""
    local pre = "   " .. s[1] .. " "
    local line = pre .. U.pad(pos, 8) .. msg .. src
    lines[#lines + 1] = line
    local ln = #lines - 1
    hls[#hls + 1] = { ln, 3, 3 + #s[1], s[2] }
    hls[#hls + 1] = { ln, #pre, #pre + 8, "ArasakaPanelPos" }
    if src ~= "" then hls[#hls + 1] = { ln, #line - #src, #line, "ArasakaPanelSrc" } end
    map[#lines] = { file = name, lnum = d.lnum + 1, col = d.col + 1 }
  end
  if #items == 0 then
    local msg = M.pstate.only_file and "  No problems in this file" or "  No problems"
    lines[1] = msg
    hls[1] = { 0, 0, #msg, "ArasakaPanelHint" }
  end
  lines[#lines + 1] = ""
  local foot = ("  filter: %s%s   s level · f this file/all"):format(
    MIN_NAMES[M.pstate.level],
    M.pstate.only_file and " · this file" or ""
  )
  lines[#lines + 1] = foot
  hls[#hls + 1] = { #lines - 1, 0, #foot, "ArasakaPanelDim" }
  return { lines = lines, hls = hls, map = map }
end

local function enter_problem()
  local it = lines_map[vim.api.nvim_win_get_cursor(0)[1]]
  if it then M.jump(it.file, it.lnum, it.col) end
end

M.register("problems", {
  label = "PROBLEMS",
  badge = function()
    local c = M.problem_counts()
    local parts = {}
    if c[1] > 0 then parts[#parts + 1] = "✘" .. c[1] end
    if c[2] > 0 then parts[#parts + 1] = "▲" .. c[2] end
    return #parts > 0 and table.concat(parts, " ") or nil
  end,
  render = render_problems,
  keys = function(buf)
    local o = { buffer = buf, silent = true, nowait = true }
    vim.keymap.set("n", "<CR>", enter_problem, vim.tbl_extend("force", o, { desc = "Go to the problem" }))
    vim.keymap.set("n", "<2-LeftMouse>", enter_problem, o)
    vim.keymap.set("n", "s", function()
      M.pstate.level = M.pstate.level % 3 + 1
      M.render()
    end, vim.tbl_extend("force", o, { desc = "Problem level" }))
    vim.keymap.set("n", "f", function()
      M.pstate.only_file = not M.pstate.only_file
      M.render()
    end, vim.tbl_extend("force", o, { desc = "This file / all files" }))
  end,
})

-- ---------------------------------------------------------------- BUILD tab (shows the build log)

M.register("build", {
  label = "BUILD",
  wrap = true,
  buffer = function() return require("arasaka.build").log_buf() end,
  badge = function()
    local B = package.loaded["arasaka.build"]
    if not B then return nil end
    if B.running then
      local r = B.running
      return r.pct and (math.floor(r.pct * 100) .. "%") or "…"
    end
    local l = B.last
    if not l then return nil end
    if l.ok then return (("✔ %.1f s"):format(l.ms / 1000):gsub("%.", ",")) end
    return "✘ " .. l.errors
  end,
  keys = function(buf)
    local function go()
      local line = vim.api.nvim_get_current_line()
      local f, l, c = line:match("^(%S[^:]*):(%d+):(%d+):")
      if not f then
        f, l = line:match("^(%S[^:]*):(%d+):")
      end
      if f then
        local B = require("arasaka.build")
        local path = vim.fn.filereadable(f) == 1 and f or ((B.last_cwd or vim.fn.getcwd()) .. "/" .. f)
        if vim.fn.filereadable(path) == 1 then return M.jump(path, tonumber(l), tonumber(c)) end
      end
      U.info("No file position on this line")
    end
    vim.keymap.set("n", "<CR>", go, { buffer = buf, silent = true, nowait = true, desc = "Go to the position" })
  end,
  on_show = function(buf, win)
    local n = vim.api.nvim_buf_line_count(buf)
    pcall(vim.api.nvim_win_set_cursor, win, { n, 0 })
  end,
})

-- called by build.lua: new output arrived / build started / build finished
function M.on_log()
  if M.is_open() and M.current == "build" and vim.api.nvim_win_is_valid(M.win) then
    local buf = vim.api.nvim_win_get_buf(M.win)
    pcall(vim.api.nvim_win_set_cursor, M.win, { vim.api.nvim_buf_line_count(buf), 0 })
  end
  M.refresh_bar()
end

function M.on_build_start()
  if not M.enabled() then return end
  M.setup()
  if S().get("panel_auto") == "build" then M.open("build") end
end

-- returns true when the panel took over the job of the quickfix window
function M.on_build_done(errors, warns)
  M.refresh_bar()
  if not M.enabled() then return false end
  local mode = S().get("panel_auto")
  if mode == "never" then return false end
  if errors + warns > 0 then
    M.open("problems")
    return true
  end
  return M.is_open()
end

-- ---------------------------------------------------------------- automatic updates

local timer
local function schedule_update()
  if timer then timer:stop() end
  timer = timer or vim.uv.new_timer()
  timer:start(
    120,
    0,
    vim.schedule_wrap(function()
      if M.is_open() and M.current == "problems" then M.render() end
      M.refresh_bar()
      if package.loaded["arasaka.statusline"] then vim.cmd.redrawstatus() end
    end)
  )
end

local ready = false
function M.setup()
  if ready then return end
  ready = true
  setup_highlights()
  local g = vim.api.nvim_create_augroup("arasaka_panel", { clear = true })
  vim.api.nvim_create_autocmd("DiagnosticChanged", { group = g, callback = schedule_update })
  vim.api.nvim_create_autocmd("ColorScheme", { group = g, callback = setup_highlights })
  vim.api.nvim_create_autocmd("BufEnter", {
    group = g,
    callback = function(a)
      if vim.bo[a.buf].buftype == "" then
        M.last_buf = a.buf
        if M.is_open() and M.current == "problems" and M.pstate.only_file then schedule_update() end
      end
    end,
  })
  require("arasaka.info").register(M)
  -- remember a size the user dragged to
  vim.api.nvim_create_autocmd("WinResized", {
    group = g,
    callback = function()
      if not M.is_open() then return end
      if vim.tbl_contains(vim.v.event.windows or {}, M.win) then
        local pct = math.floor(vim.api.nvim_win_get_height(M.win) * 100 / vim.o.lines + 0.5)
        pct = math.max(10, math.min(80, pct))
        if pct ~= S().get("panel_height") then S().set("panel_height", pct) end
      end
    end,
  })
  -- the panel never stays alone: when the last editor window closes, Neovim quits
  vim.api.nvim_create_autocmd("WinClosed", {
    group = g,
    callback = function()
      vim.schedule(function()
        if not M.is_open() then return end
        for _, w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
          if w ~= M.win and vim.api.nvim_win_get_config(w).relative == "" then
            local ft = vim.bo[vim.api.nvim_win_get_buf(w)].filetype
            if ft ~= "arasaka-tree" then return end
          end
        end
        pcall(vim.cmd, "quit")
      end)
    end,
  })
end

return M
