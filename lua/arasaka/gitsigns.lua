-- Git signs without plugins: git diff -U0 against the index, shown in the sign column.
local U = require("arasaka.util")
local M = {}
local ns = vim.api.nvim_create_namespace("arasaka_gitsigns")
local pending = {}
M.hunks = {} -- buf -> result of parse()

-- "@@ -a,b +c,d @@" -> { {type, from, to, old_start=, old_count=, new_start=, new_count=, lines=}, ... }
-- type add|change|delete; lines = diff lines ("-old", "+new") for preview/stage/reset.
-- Also hunks.header = file header (diff --git/---/+++) for "git apply".
function M.parse(diff)
  local hunks, header, cur = {}, {}, nil
  for line in (diff or ""):gmatch("[^\n]+") do
    local os_, oc, ns_, nc = line:match("^@@ %-(%d+),?(%d*) %+(%d+),?(%d*) @@")
    if os_ then
      oc = oc == "" and 1 or tonumber(oc)
      nc = nc == "" and 1 or tonumber(nc)
      ns_ = tonumber(ns_)
      local h
      if oc == 0 then
        h = { "add", ns_, ns_ + nc - 1 }
      elseif nc == 0 then
        h = { "delete", math.max(1, ns_), math.max(1, ns_) }
      else
        h = { "change", ns_, ns_ + nc - 1 }
      end
      h.old_start, h.old_count, h.new_start, h.new_count = tonumber(os_), oc, ns_, nc
      h.head, h.lines = line, {}
      hunks[#hunks + 1] = h
      cur = h
    elseif cur and (line:sub(1, 1) == "+" or line:sub(1, 1) == "-" or line:sub(1, 1) == "\\") then
      table.insert(cur.lines, line)
    elseif not cur then
      header[#header + 1] = line
    end
  end
  hunks.header = header
  return hunks
end

local SIGN = {
  add = { "▎", "ArasakaGitAdd" },
  change = { "▎", "ArasakaGitChange" },
  delete = { "▁", "ArasakaGitDelete" },
}

local function place(buf, hunks)
  if not vim.api.nvim_buf_is_valid(buf) then return end
  vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
  local n = vim.api.nvim_buf_line_count(buf)
  for _, h in ipairs(hunks) do
    local s = SIGN[h[1]]
    for l = h[2], math.min(h[3], n) do
      vim.api.nvim_buf_set_extmark(buf, ns, l - 1, 0, { sign_text = s[1], sign_hl_group = s[2], priority = 6 })
    end
  end
  M.hunks[buf] = hunks
end

function M.refresh(buf)
  buf = buf or vim.api.nvim_get_current_buf()
  if not vim.api.nvim_buf_is_valid(buf) or vim.bo[buf].buftype ~= "" then return end
  if vim.g.arasaka_gitsigns == false then
    vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
    return
  end
  local path = vim.api.nvim_buf_get_name(buf)
  if path == "" or not vim.uv.fs_stat(path) then return end
  if pending[buf] then return end
  pending[buf] = true
  local ok = pcall(
    vim.system,
    { "git", "-C", vim.fs.dirname(path), "--no-pager", "diff", "--no-color", "--no-ext-diff", "-U0", "--", path },
    { text = true, timeout = 3000, env = { GIT_OPTIONAL_LOCKS = "0" } },
    function(r)
      pending[buf] = nil
      local hunks = r.code == 0 and M.parse(r.stdout) or {}
      vim.schedule(function() place(buf, hunks) end)
    end
  )
  if not ok then pending[buf] = nil end
end

function M.refresh_all()
  for _, b in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_loaded(b) then M.refresh(b) end
  end
end

-- ]h / [h: next/previous hunk
function M.jump(dir)
  local hunks = M.hunks[vim.api.nvim_get_current_buf()] or {}
  local cur = vim.fn.line(".")
  local target
  if dir > 0 then
    for _, h in ipairs(hunks) do
      if h[2] > cur then
        target = h[2]
        break
      end
    end
  else
    for i = #hunks, 1, -1 do
      if hunks[i][3] < cur then
        target = hunks[i][2]
        break
      end
    end
  end
  if target then
    vim.api.nvim_win_set_cursor(0, { target, 0 })
  else
    U.info("No more changes")
  end
end

function M.hunk_at(buf, line)
  for _, h in ipairs(M.hunks[buf] or {}) do
    if line >= h[2] and line <= math.max(h[2], h[3]) then return h end
  end
  return nil
end

-- refresh synchronously (before stage/reset, so the lines are right)
function M.refresh_sync(buf)
  local path = vim.api.nvim_buf_get_name(buf)
  local r = vim
    .system(
      { "git", "-C", vim.fs.dirname(path), "--no-pager", "diff", "--no-color", "--no-ext-diff", "-U0", "--", path },
      { text = true, env = { GIT_OPTIONAL_LOCKS = "0" } }
    )
    :wait(5000)
  local hunks = r.code == 0 and M.parse(r.stdout) or {}
  place(buf, hunks)
  return hunks
end

function M.setup()
  vim.api.nvim_create_autocmd({ "BufReadPost", "BufWritePost", "FocusGained" }, {
    group = vim.api.nvim_create_augroup("ArasakaGitsigns", { clear = true }),
    callback = function(a) M.refresh(a.buf) end,
  })
end

return M
