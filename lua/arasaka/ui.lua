-- vim.ui.select as an Arasaka float: j/k/arrows, digits 1-9, Enter, mouse, q/Esc = cancel.
-- on_choice is called exactly once (also when closed with :q or by leaving the window).
local U = require("arasaka.util")
local M = {}
local ns = vim.api.nvim_create_namespace("arasaka_select")

function M.select(items, opts, on_choice)
  opts = opts or {}
  items = items or {}
  if #items == 0 then return on_choice(nil, nil) end
  local fmt = opts.format_item or tostring
  local lines, width = {}, U.dw(opts.prompt or "") + 8
  for i, it in ipairs(items) do
    local key = i <= 9 and tostring(i) or " "
    lines[i] = (" %s  %s"):format(key, fmt(it))
    width = math.max(width, U.dw(lines[i]) + 2)
  end
  local buf = U.scratch("arasaka-select")
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].modifiable = false
  for i = 1, math.min(9, #items) do
    vim.api.nvim_buf_set_extmark(buf, ns, i - 1, 1, { end_col = 2, hl_group = "ArasakaMenuKey" })
  end
  local win = U.float(buf, {
    title = (opts.prompt or "SELECT"):gsub(":%s*$", ""),
    width = math.min(width, vim.o.columns - 6),
    height = math.min(#items, vim.o.lines - 8),
    zindex = 70,
    footer = { { " Enter choose // 1-9 direct // q cancel ", "ArasakaMenuDesc" } },
  })
  vim.wo[win].cursorline = true
  if (opts.current or 0) >= 1 and opts.current <= #items then vim.api.nvim_win_set_cursor(win, { opts.current, 0 }) end
  vim.wo[win].winhighlight = "NormalFloat:ArasakaMenuNormal,FloatBorder:FloatBorder,CursorLine:ArasakaMenuSel"
  local done = false
  local function finish(i)
    if done then return end
    done = true
    U.close_win(win)
    vim.schedule(function() on_choice(i and items[i] or nil, i) end)
  end
  local function map(lhs, fn) vim.keymap.set("n", lhs, fn, { buffer = buf, nowait = true, silent = true }) end
  map("<CR>", function() finish(vim.fn.line(".")) end)
  map("<2-LeftMouse>", function() finish(vim.fn.line(".")) end)
  map("q", function() finish(nil) end)
  map("<Esc>", function() finish(nil) end)
  for i = 1, math.min(9, #items) do
    map(tostring(i), function() finish(i) end)
  end
  vim.api.nvim_create_autocmd(
    { "BufLeave", "WinClosed" },
    { buffer = buf, once = true, callback = function() finish(nil) end }
  )
end

return M
