-- Toasts instead of the message line: small floats top right with a chip (ERROR/WARNING/INFO).
-- Without a UI (headless, scripts) the built-in vim.notify stays in charge.
local M = { history = {}, active = {} }
local L = vim.log.levels
local MAX_ACTIVE, MAX_HISTORY = 5, 200

local CHIP = {
  [L.ERROR] = { "ERROR", "ArasakaToastError", "ArasakaToastBorderError", 6000 },
  [L.WARN] = { "WARNING", "ArasakaToastWarn", "ArasakaToastBorderWarn", 4500 },
  [L.INFO] = { "INFO", "ArasakaToastInfo", "ArasakaToastBorderInfo", 2800 },
  [L.DEBUG] = { "DIAG", "ArasakaToastDebug", "ArasakaToastBorderInfo", 2000 },
}

local function wrap_text(lines, width)
  local out = {}
  for _, line in ipairs(lines) do
    if vim.fn.strdisplaywidth(line) <= width then
      out[#out + 1] = line
    else
      local cur = ""
      for word in line:gmatch("%S+%s*") do
        if cur ~= "" and vim.fn.strdisplaywidth(cur .. word) > width then
          out[#out + 1] = vim.trim(cur)
          cur = "  " .. word
        else
          cur = cur .. word
        end
      end
      if cur ~= "" then out[#out + 1] = vim.trim(cur) end
    end
  end
  return out
end

-- re-stack: newest on top, older ones below
local function layout()
  local row = 1
  for i = #M.active, 1, -1 do
    local t = M.active[i]
    if vim.api.nvim_win_is_valid(t.win) then
      pcall(vim.api.nvim_win_set_config, t.win, {
        relative = "editor",
        row = row,
        col = vim.o.columns - t.width - 3,
      })
      row = row + t.height + 2
    end
  end
end

local function close(t)
  for i, a in ipairs(M.active) do
    if a == t then
      table.remove(M.active, i)
      break
    end
  end
  if t.timer then
    t.timer:stop()
    if not t.timer:is_closing() then t.timer:close() end
  end
  if vim.api.nvim_win_is_valid(t.win) then pcall(vim.api.nvim_win_close, t.win, true) end
  if vim.api.nvim_buf_is_valid(t.buf) then pcall(vim.api.nvim_buf_delete, t.buf, { force = true }) end
  layout()
end

local function show(msg, level)
  local chip = CHIP[level] or CHIP[L.INFO]
  local label = " " .. chip[1] .. " "
  local indent = string.rep(" ", vim.fn.strdisplaywidth(label) + 1)
  local maxw = math.max(20, math.min(72, vim.o.columns - 8))
  local body = wrap_text(vim.split(msg, "\n", { plain = true }), maxw - #indent)

  -- same message already visible: extend its time instead of stacking
  for _, a in ipairs(M.active) do
    if a.msg == msg and a.level == level then
      a.timer:stop()
      a.timer:start(chip[4], 0, vim.schedule_wrap(function() close(a) end))
      return
    end
  end

  local lines = {}
  for i, l in ipairs(body) do
    lines[i] = (i == 1 and label .. " " or indent) .. l
  end
  local width = 0
  for _, l in ipairs(lines) do
    width = math.max(width, vim.fn.strdisplaywidth(l) + 1)
  end

  local buf = vim.api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = "wipe"
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  local ns = vim.api.nvim_create_namespace("arasaka_toast")
  vim.api.nvim_buf_set_extmark(buf, ns, 0, 0, { end_col = #label, hl_group = chip[2] })
  local win = vim.api.nvim_open_win(buf, false, {
    relative = "editor",
    row = 1,
    col = vim.o.columns - width - 3,
    width = width,
    height = #lines,
    style = "minimal",
    border = "single",
    focusable = false,
    zindex = 250,
    noautocmd = true,
  })
  vim.wo[win].winhighlight = "NormalFloat:ArasakaToastBody,FloatBorder:" .. chip[3]
  vim.wo[win].wrap = false

  local t = { buf = buf, win = win, width = width, height = #lines, msg = msg, level = level }
  t.timer = vim.uv.new_timer()
  t.timer:start(chip[4], 0, vim.schedule_wrap(function() close(t) end))
  M.active[#M.active + 1] = t
  while #M.active > MAX_ACTIVE do
    close(M.active[1])
  end
  layout()
end

function M.notify(msg, level, opts, orig)
  msg = type(msg) == "string" and msg or vim.inspect(msg)
  level = level or L.INFO
  table.insert(M.history, { time = os.time(), level = level, msg = msg })
  if #M.history > MAX_HISTORY then table.remove(M.history, 1) end
  if level < L.INFO and level ~= L.DEBUG then return end
  if #vim.api.nvim_list_uis() == 0 or vim.v.exiting ~= vim.NIL then
    if orig then return orig(msg, level, opts) end
    return vim.api.nvim_echo({ { msg } }, true, {})
  end
  if vim.in_fast_event() then
    return vim.schedule(function() M.notify_ui(msg, level) end)
  end
  M.notify_ui(msg, level)
end

-- If the float fails (e.g. window too small) the message is still shown.
function M.notify_ui(msg, level)
  if not pcall(show, msg, level) then
    vim.api.nvim_echo({ { msg, level >= L.ERROR and "ErrorMsg" or "Normal" } }, true, {})
  end
end

-- :Messages - history in a float
function M.history_view()
  local names = { [L.ERROR] = "ERROR", [L.WARN] = "WARNING", [L.INFO] = "INFO", [L.DEBUG] = "DIAG", [L.TRACE] = "SPUR" }
  local lines = {}
  for i = #M.history, 1, -1 do
    local h = M.history[i]
    local first = true
    for _, l in ipairs(vim.split(h.msg, "\n", { plain = true })) do
      lines[#lines + 1] = first and ("%s  %-8s %s"):format(os.date("%H:%M:%S", h.time), names[h.level] or "?", l)
        or ("%s%s"):format(string.rep(" ", 19), l)
      first = false
    end
  end
  if #lines == 0 then lines = { "No notifications." } end
  local U = require("arasaka.util")
  local buf = U.scratch("arasaka-log")
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].modifiable = false
  local win = U.float(buf, { title = "NOTIFICATIONS", width = 100, height = math.min(#lines, 30) })
  for _, k in ipairs({ "q", "<Esc>" }) do
    vim.keymap.set("n", k, function() U.close_win(win) end, { buffer = buf, nowait = true })
  end
  vim.fn.matchadd("ArasakaToastErrorText", [[\v^\S+\s+\zsABBRUCH]], 10, -1, { window = win })
  vim.fn.matchadd("ArasakaToastWarnText", [[\v^\S+\s+\zsWARNUNG]], 10, -1, { window = win })
end

function M.dismiss_all()
  for i = #M.active, 1, -1 do
    close(M.active[i])
  end
end

return M
