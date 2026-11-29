-- Align Markdown tables (:TableFormat).
-- width via strdisplaywidth: umlauts, 荒坂 and symbols count correctly.
local M = {}

local function is_row(l) return l:match("^%s*|") ~= nil end

-- cells split at "|", not inside `code` and not at "\|"
function M.split(line)
  local s = line:gsub("^%s*", ""):gsub("%s*$", "")
  if s:sub(1, 1) == "|" then s = s:sub(2) end
  if s:sub(-1) == "|" and s:sub(-2, -2) ~= "\\" then s = s:sub(1, -2) end
  local cells, cur, in_code, i = {}, {}, false, 1
  while i <= #s do
    local c = s:sub(i, i)
    if c == "\\" and i < #s then
      cur[#cur + 1] = s:sub(i, i + 1)
      i = i + 2
    else
      if c == "`" then in_code = not in_code end
      if c == "|" and not in_code then
        cells[#cells + 1] = vim.trim(table.concat(cur))
        cur = {}
      else
        cur[#cur + 1] = c
      end
      i = i + 1
    end
  end
  cells[#cells + 1] = vim.trim(table.concat(cur))
  return cells
end

local function is_sep(cells)
  for _, c in ipairs(cells) do
    if not c:match("^:?%-+:?$") then return false end
  end
  return #cells > 0
end

function M.format_lines(lines)
  local indent = lines[1]:match("^(%s*)")
  local rows, ncol, sep_idx = {}, 0, nil
  for i, l in ipairs(lines) do
    local cells = M.split(l)
    rows[i] = cells
    ncol = math.max(ncol, #cells)
    if not sep_idx and is_sep(cells) then sep_idx = i end
  end
  local align, width = {}, {}
  for c = 1, ncol do
    width[c] = 3
    align[c] = "l"
    if sep_idx then
      local s = rows[sep_idx][c] or "---"
      local left, right = s:sub(1, 1) == ":", s:sub(-1) == ":"
      align[c] = (left and right) and "c" or right and "r" or (left and "L" or "l")
    end
  end
  for i, cells in ipairs(rows) do
    if i ~= sep_idx then
      for c = 1, ncol do
        width[c] = math.max(width[c], vim.fn.strdisplaywidth(cells[c] or ""))
      end
    end
  end
  local out = {}
  for i, cells in ipairs(rows) do
    local parts = {}
    for c = 1, ncol do
      local w, a = width[c], align[c]
      if i == sep_idx then
        local l = (a == "L" or a == "c") and ":" or "-"
        local r = (a == "r" or a == "c") and ":" or "-"
        parts[c] = l .. string.rep("-", w - 2) .. r
      else
        local t = cells[c] or ""
        local pad = w - vim.fn.strdisplaywidth(t)
        if a == "r" then
          parts[c] = string.rep(" ", pad) .. t
        elseif a == "c" then
          local lp = math.floor(pad / 2)
          parts[c] = string.rep(" ", lp) .. t .. string.rep(" ", pad - lp)
        else
          parts[c] = t .. string.rep(" ", pad)
        end
      end
    end
    out[i] = indent .. "| " .. table.concat(parts, " | ") .. " |"
  end
  return out
end

-- find and replace the table around the cursor line (or range)
function M.format(buf, l1, l2)
  buf = buf or 0
  if not l1 then
    local cur = vim.fn.line(".")
    local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    if not is_row(lines[cur] or "") then return false, "The cursor is not in a table" end
    l1, l2 = cur, cur
    while l1 > 1 and is_row(lines[l1 - 1]) do
      l1 = l1 - 1
    end
    while l2 < #lines and is_row(lines[l2 + 1]) do
      l2 = l2 + 1
    end
  end
  local lines = vim.api.nvim_buf_get_lines(buf, l1 - 1, l2, false)
  local rows = vim.tbl_filter(is_row, lines)
  if #rows ~= #lines then return false, "The range has lines without |" end
  local new = M.format_lines(lines)
  if not vim.deep_equal(new, lines) then vim.api.nvim_buf_set_lines(buf, l1 - 1, l2, false, new) end
  return true, ("%d lines aligned"):format(#new)
end

function M.setup()
  vim.api.nvim_create_user_command("TableFormat", function(o)
    local ok, msg = M.format(0, o.range > 0 and o.line1 or nil, o.range > 0 and o.line2 or nil)
    vim.notify("Table: " .. msg, ok and vim.log.levels.INFO or vim.log.levels.WARN)
  end, { range = true, desc = "Align the Markdown table under the cursor" })
end

return M
