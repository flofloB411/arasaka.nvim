-- Tab bar: open files as tabs (active one red, slanted edges), click switches,
-- click on ✕ or middle click closes. Visible from two files on. Tab pages on the right.
local U = require("arasaka.util")
local I = require("arasaka.icons")
local M = {}

local function bufs()
  return vim.tbl_filter(
    function(b) return vim.bo[b].buflisted and vim.api.nvim_buf_is_valid(b) and vim.bo[b].buftype == "" end,
    vim.api.nvim_list_bufs()
  )
end

-- tell equal file names in different folders apart
local function names(list)
  local out, count = {}, {}
  for _, b in ipairs(list) do
    local n = vim.fn.fnamemodify(vim.api.nvim_buf_get_name(b), ":t")
    if n == "" then n = "[New]" end
    out[b] = n
    count[n] = (count[n] or 0) + 1
  end
  for _, b in ipairs(list) do
    if count[out[b]] > 1 then out[b] = vim.fn.fnamemodify(vim.api.nvim_buf_get_name(b), ":h:t") .. "/" .. out[b] end
  end
  return out
end

function _G.ArasakaTabClick(id, clicks, button)
  if button == "m" then return M.close(id) end
  if vim.api.nvim_buf_is_valid(id) then
    local w = vim.api.nvim_get_current_win()
    if not U.is_normal_win(w) and U.last_win and vim.api.nvim_win_is_valid(U.last_win) then
      vim.api.nvim_set_current_win(U.last_win)
    end
    vim.api.nvim_set_current_buf(id)
  end
end

function _G.ArasakaTabClose(id) M.close(id) end

function M.close(b)
  if not vim.api.nvim_buf_is_valid(b) then return end
  if vim.bo[b].modified then
    return vim.notify(
      "Unsaved: " .. vim.fn.fnamemodify(vim.api.nvim_buf_get_name(b), ":t") .. " (save first)",
      vim.log.levels.WARN
    )
  end
  local cur = vim.api.nvim_get_current_buf()
  if cur == b then
    vim.api.nvim_buf_call(b, function() vim.cmd("bprevious") end)
    for _, w in ipairs(vim.fn.win_findbuf(b)) do
      vim.api.nvim_win_call(w, function() pcall(vim.cmd, "bprevious") end)
    end
  end
  pcall(vim.api.nvim_buf_delete, b, {})
end

local function esc(s) return (s:gsub("%%", "%%%%")) end

function M.render()
  local list = bufs()
  local cur = vim.api.nvim_get_current_buf()
  local nm = names(list)
  local parts, width = {}, 0
  local maxw = vim.o.columns - 12
  for _, b in ipairs(list) do
    local active = b == cur
    local ic = I.file(nm[b])
    local mod = vim.bo[b].modified and " ●" or ""
    local text = " " .. ic .. " " .. nm[b] .. mod .. " "
    local w = vim.fn.strdisplaywidth(text) + 4
    if width + w > maxw then
      parts[#parts + 1] = "%#ArasakaTabFill# …"
      break
    end
    width = width + w
    local hl = active and "ArasakaTabActive" or "ArasakaTab"
    local edge = active and "ArasakaTabActiveEdge" or "ArasakaTabEdge"
    parts[#parts + 1] = ("%%#%s#%s%%%d@v:lua.ArasakaTabClick@%%#%s#%s%%X%%%d@v:lua.ArasakaTabClose@%%#%s#✕ %%X%%#%s#%s"):format(
      edge,
      U.icon(0xe0ba),
      b,
      hl,
      esc(text),
      b,
      active and "ArasakaTabCloseActive" or "ArasakaTabClose",
      edge,
      U.icon(0xe0bc)
    )
  end
  local s = table.concat(parts) .. "%#ArasakaTabFill#%="
  local tabs = vim.api.nvim_list_tabpages()
  if #tabs > 1 then
    local curt = vim.api.nvim_get_current_tabpage()
    for i, t in ipairs(tabs) do
      s = s .. ("%%%dT%%#%s# %d %%T"):format(i, t == curt and "ArasakaTabActive" or "ArasakaTab", i)
    end
  end
  return s
end

local function update()
  local show = vim.g.arasaka_tabline ~= false and (#bufs() > 1 or #vim.api.nvim_list_tabpages() > 1)
  vim.o.showtabline = show and 2 or 0
end
M.update = update

function M.setup()
  vim.o.tabline = "%!v:lua.require'arasaka.tabline'.render()"
  vim.api.nvim_create_autocmd({ "BufAdd", "BufDelete", "BufWipeout", "TabNew", "TabClosed", "VimEnter", "BufEnter" }, {
    group = vim.api.nvim_create_augroup("ArasakaTabline", { clear = true }),
    callback = function() vim.schedule(update) end,
  })
end

return M
