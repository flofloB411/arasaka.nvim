-- Close brackets and quotes automatically – conservatively:
-- only before whitespace/end of line/closing bracket, skip instead of doubling,
-- Backspace in an empty pair deletes both, Enter between {} opens a block.
local M = {}
local PAIRS = { ["("] = ")", ["["] = "]", ["{"] = "}", ['"'] = '"', ["'"] = "'", ["`"] = "`" }
local CLOSERS = { [")"] = true, ["]"] = true, ["}"] = true }

local function enabled()
  return vim.g.arasaka_autopairs ~= false and vim.bo.buftype == "" and vim.fn.reg_recording() == ""
end

local function around()
  local col = vim.fn.col(".")
  local line = vim.api.nvim_get_current_line()
  return line:sub(col - 1, col - 1), line:sub(col, col), line, col
end

function M.open(o)
  local c = PAIRS[o]
  if not enabled() then return o end
  local prev, next_ = around()
  local quote = (o == c)
  if quote then
    if next_ == o then return "<Right>" end -- skip the closing quote
    if prev:match("[%w\\]") then return o end -- don't, it's, \"
    if o == "'" and (vim.bo.filetype == "rust" or vim.bo.filetype == "lisp") then return o end
    if
      o == "`"
      and vim.bo.filetype ~= "markdown"
      and vim.bo.filetype ~= "sh"
      and vim.bo.filetype ~= "bash"
      and vim.bo.filetype ~= "javascript"
      and vim.bo.filetype ~= "typescript"
      and vim.bo.filetype ~= "go"
    then
      return o
    end
  end
  if next_ == "" or next_:match("%s") or CLOSERS[next_] or (quote and next_:match("[,;:%)%]}]")) then
    return o .. c .. "<C-g>U<Left>"
  end
  return o
end

function M.close(o)
  if not enabled() then return o end
  local _, next_ = around()
  if next_ == o then return "<C-g>U<Right>" end
  return o
end

function M.bs()
  if not enabled() then return "<BS>" end
  local prev, next_ = around()
  if PAIRS[prev] and PAIRS[prev] == next_ then return "<BS><Del>" end
  return "<BS>"
end

function M.cr()
  if not enabled() then return "<CR>" end
  local prev, next_ = around()
  if (prev == "{" and next_ == "}") or (prev == "[" and next_ == "]") or (prev == "(" and next_ == ")") then
    return "<CR><C-o>O"
  end
  return "<CR>"
end

function M.setup()
  local opts = { expr = true, replace_keycodes = true, desc = "Auto-close brackets" }
  for o in pairs(PAIRS) do
    vim.keymap.set("i", o, function() return M.open(o) end, opts)
  end
  for cl in pairs(CLOSERS) do
    vim.keymap.set("i", cl, function() return M.close(cl) end, opts)
  end
  vim.keymap.set("i", "<BS>", M.bs, opts)
end

return M
