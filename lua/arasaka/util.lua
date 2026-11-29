-- Shared helpers: paths, files/JSON, errors as toasts instead of stack traces, floats.
-- Deliberately without heavy dependencies, because the module loads at startup.
local M = {}
local uv = vim.uv

M.home = uv.os_homedir()
M.data = vim.fn.stdpath("data") .. "/arasaka"
M.last_win = nil -- last active normal window (for explorer/finder)

-- Nerd Font glyphs only via code points, so the source stays plain text.
local icon_cache = {}
function M.icon(cp)
  local s = icon_cache[cp]
  if not s then
    s = vim.fn.nr2char(cp)
    icon_cache[cp] = s
  end
  return s
end

function M.in_home(path) return path == M.home or vim.startswith(path, M.home .. "/") end

-- ~ instead of /home/<user>, optionally shortened in the middle to max display width
function M.short(path, max)
  local p = path
  if M.in_home(p) then p = "~" .. p:sub(#M.home + 1) end
  if not max or vim.fn.strdisplaywidth(p) <= max then return p end
  -- first replace leading folders after the start (~ or /) with …, then cut if needed
  local parts = vim.split(p, "/", { plain = true })
  local head, tail = parts[1], vim.list_slice(parts, 2)
  local cut = false
  while #tail > 1 and vim.fn.strdisplaywidth(head .. "/…/" .. table.concat(tail, "/")) > max do
    table.remove(tail, 1)
    cut = true
  end
  if cut or vim.fn.strdisplaywidth(p) > max then p = head .. "/…/" .. table.concat(tail, "/") end
  if vim.fn.strdisplaywidth(p) > max then p = "…" .. vim.fn.strcharpart(p, vim.fn.strchars(p) - max + 1) end
  return p
end

function M.dw(s) return vim.fn.strdisplaywidth(s) end

function M.pad(s, w)
  local d = w - M.dw(s)
  return d > 0 and (s .. string.rep(" ", d)) or s
end

function M.exists(path) return uv.fs_stat(path) ~= nil end
function M.is_dir(path)
  local st = uv.fs_stat(path)
  return st ~= nil and st.type == "directory"
end

function M.read_file(path)
  local f, err = io.open(path, "rb")
  if not f then return nil, err end
  local data = f:read("*a")
  f:close()
  return data
end

-- write atomically: temp file first, then rename, so there is never a half-written file.
function M.write_file(path, data)
  vim.fn.mkdir(vim.fs.dirname(path), "p")
  local tmp = ("%s.tmp%d"):format(path, uv.os_getpid())
  local f, err = io.open(tmp, "wb")
  if not f then return false, err end
  local ok, werr = f:write(data)
  f:close()
  if not ok then
    os.remove(tmp)
    return false, werr
  end
  local rok, rerr = uv.fs_rename(tmp, path)
  if not rok then
    os.remove(tmp)
    return false, rerr
  end
  return true
end

-- nil, "missing" | nil, "broken: ..." | table
function M.json_read(path)
  local data = M.read_file(path)
  if not data then return nil, "missing" end
  local ok, res = pcall(vim.json.decode, data, { luanil = { object = true, array = true } })
  if not ok or type(res) ~= "table" then return nil, "broken: " .. tostring(res) end
  return res
end

function M.json_write(path, tbl)
  local ok, data = pcall(vim.json.encode, tbl)
  if not ok then return false, data end
  return M.write_file(path, data .. "\n")
end

-- Errors: a short message for the user, the stack trace only goes to the log file.
M.logfile = vim.fn.stdpath("log") .. "/arasaka.log"

local function clean(err)
  local s = tostring(err):gsub("^[^\n]-%.lua:%d+: ", "")
  -- errors from vim.cmd: keep only the Vim message ("E492: Not an editor command: xyz")
  s = s:gsub("^[^\n]-nvim_exec2%(%), line %d+: ", ""):gsub("^Vim:", ""):gsub("^Vim%(%a+%):", "")
  return vim.split(s, "\n", { plain = true })[1]
end
M._clean = clean

function M.log(msg)
  local f = io.open(M.logfile, "a")
  if f then
    f:write(os.date("%Y-%m-%d %H:%M:%S "), msg, "\n")
    f:close()
  end
end

function M.fail(ctx, err)
  M.log(("%s: %s"):format(ctx, tostring(err)))
  vim.notify(("%s: %s"):format(ctx, clean(err)), vim.log.levels.ERROR, { title = ctx })
end

function M.try(ctx, fn, ...)
  local res = { xpcall(fn, debug.traceback, ...) }
  if not res[1] then
    M.fail(ctx, res[2])
    return nil
  end
  return unpack(res, 2)
end

function M.wrap(ctx, fn)
  return function(...) return M.try(ctx, fn, ...) end
end

function M.info(msg) vim.notify(msg, vim.log.levels.INFO) end
function M.warn(msg) vim.notify(msg, vim.log.levels.WARN) end
function M.err(msg) vim.notify(msg, vim.log.levels.ERROR) end

-- keep questions replaceable (tests replace these functions).
function M.confirm(msg, yes_label)
  local choice = vim.fn.confirm(msg, "&" .. (yes_label or "Yes") .. "\n&Cancel", 2, "Question")
  return choice == 1
end

function M.input(opts, cb) vim.ui.input(opts, cb) end
function M.select(items, opts, cb) vim.ui.select(items, opts, cb) end

-- Editing keys in a read-only buffer would end in a raw "E21: 'modifiable' is off".
-- read_only() maps every such key that the buffer does not map itself to a short hint
-- (at most one toast per 1.5 s). Returns the keys it mapped, for unguard().
M.EDIT_KEYS = vim.split("i a I A o O s S c C x X d D p P r R J ~ <Del> <Insert>", " ")
local last_hint = 0
function M.read_only(buf, hint)
  local own = {}
  for _, m in ipairs(vim.api.nvim_buf_get_keymap(buf, "n")) do
    own[m.lhsraw or m.lhs] = true
  end
  local show = function()
    local now = vim.uv.now()
    if now - last_hint < 1500 then return end
    last_hint = now
    M.info(hint)
  end
  local mapped = {}
  for _, k in ipairs(M.EDIT_KEYS) do
    if not own[vim.keycode(k)] then
      vim.keymap.set("n", k, show, { buffer = buf, nowait = true, silent = true, desc = "arasaka: read-only hint" })
      mapped[#mapped + 1] = k
    end
  end
  return mapped
end

function M.unguard(buf, keys)
  for _, k in ipairs(keys or {}) do
    pcall(vim.keymap.del, "n", k, { buffer = buf })
  end
end

-- normal window = no float, no explorer/terminal/quickfix.
function M.is_normal_win(win)
  if not (win and vim.api.nvim_win_is_valid(win)) then return false end
  if vim.api.nvim_win_get_config(win).relative ~= "" then return false end
  local buf = vim.api.nvim_win_get_buf(win)
  local bt, ft = vim.bo[buf].buftype, vim.bo[buf].filetype
  if ft == "arasaka-dash" then return true end
  return bt == "" and ft ~= "arasaka-tree"
end

-- throw-away buffer (unlisted, no swap, gone when hidden)
function M.scratch(ft, hidden)
  local buf = vim.api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = hidden or "wipe"
  vim.bo[buf].swapfile = false
  if ft then vim.bo[buf].filetype = ft end
  return buf
end

-- floating window with red border and title in Arasaka style
function M.float(buf, o)
  local cols, lines = vim.o.columns, vim.o.lines
  local w = math.min(o.width or 80, cols - 4)
  local h = math.min(o.height or 20, lines - 4)
  local cfg = {
    relative = "editor",
    width = w,
    height = h,
    row = o.row or math.floor((lines - h) / 2) - 1,
    col = o.col or math.floor((cols - w) / 2),
    style = "minimal",
    border = o.border or "single",
    zindex = o.zindex or 50,
    focusable = o.focusable ~= false,
  }
  if o.title then
    cfg.title = { { " 荒坂 ", "ArasakaMenuSeal" }, { " " .. o.title .. " ", "FloatTitle" } }
    cfg.title_pos = "left"
  end
  if o.footer then
    cfg.footer = o.footer
    cfg.footer_pos = "left"
  end
  -- the status line shows the float title instead of "[No name] read-only"
  if o.title and not vim.b[buf].arasaka_title then vim.b[buf].arasaka_title = o.title end
  local win = vim.api.nvim_open_win(buf, o.enter ~= false, cfg)
  vim.wo[win].winhighlight = o.winhl or "NormalFloat:NormalFloat,FloatBorder:FloatBorder"
  vim.wo[win].wrap = false
  return win
end

function M.close_win(win)
  if win and vim.api.nvim_win_is_valid(win) then pcall(vim.api.nvim_win_close, win, true) end
end

-- write lines with highlights: rows = { { {text, hl}, {text, hl} }, ... }
function M.render_rows(buf, ns, rows)
  local lines, marks = {}, {}
  for i, row in ipairs(rows) do
    local parts, col = {}, 0
    for _, seg in ipairs(row) do
      local t = seg[1]
      parts[#parts + 1] = t
      if seg[2] and #t > 0 then marks[#marks + 1] = { i - 1, col, col + #t, seg[2] } end
      col = col + #t
    end
    lines[i] = table.concat(parts)
  end
  vim.bo[buf].modifiable = true
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].modifiable = false
  vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
  for _, m in ipairs(marks) do
    vim.api.nvim_buf_set_extmark(buf, ns, m[1], m[2], { end_col = m[3], hl_group = m[4] })
  end
  return lines
end

-- small debounce (e.g. file system events)
function M.debounce(ms, fn)
  local timer = uv.new_timer()
  return function(...)
    local args = { ... }
    timer:stop()
    timer:start(ms, 0, vim.schedule_wrap(function() fn(unpack(args)) end))
  end
end

function M.git_root(dir)
  local found = vim.fs.find(".git", { path = dir, upward = true, limit = 1 })[1]
  return found and vim.fs.dirname(found) or nil
end

return M
