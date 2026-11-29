-- Recently opened files: own persistent list (one line per path, newest first).
-- Several Neovim instances: saving merges with the state on disk.
local U = require("arasaka.util")
local uv = vim.uv
local M = {}

M.file = U.data .. "/mru.txt"
M.max = 150
local recent = {} -- seen in this session, newest last

local SKIP_PREFIX = { "/tmp/", "/var/tmp/", "/dev/", "/proc/", "/sys/", "/run/" }
local SKIP_FT = { help = true, gitcommit = true, gitrebase = true, qf = true }

function M.trackable(path, buf)
  if not path or path == "" or path:sub(1, 1) ~= "/" then return false end
  if buf then
    if vim.bo[buf].buftype ~= "" or SKIP_FT[vim.bo[buf].filetype] then return false end
  end
  for _, p in ipairs(SKIP_PREFIX) do
    if vim.startswith(path, p) then return false end
  end
  local rt = vim.env.XDG_RUNTIME_DIR
  if rt and rt ~= "" and vim.startswith(path, rt .. "/") then return false end
  if path:find("/%.git/") then return false end
  if vim.startswith(path, vim.fn.stdpath("state") .. "/") then return false end
  return true
end

local function read_disk()
  local data = U.read_file(M.file)
  if not data then return {} end
  return vim.split(data, "\n", { trimempty = true })
end

-- newest first, no duplicates
local function merged()
  local out, seen = {}, {}
  for i = #recent, 1, -1 do
    local p = recent[i]
    if not seen[p] then
      seen[p] = true
      out[#out + 1] = p
    end
  end
  for _, p in ipairs(read_disk()) do
    if not seen[p] then
      seen[p] = true
      out[#out + 1] = p
    end
  end
  return out
end

function M.save()
  if #recent == 0 then return true end
  local list = merged()
  while #list > M.max do
    table.remove(list)
  end
  local ok, err = U.write_file(M.file, table.concat(list, "\n") .. "\n")
  if ok then recent = {} end
  return ok, err
end

local save_later = U.debounce(1500, function() M.save() end)

function M.add(path)
  path = vim.fs.normalize(path)
  for i = #recent, 1, -1 do
    if recent[i] == path then table.remove(recent, i) end
  end
  recent[#recent + 1] = path
  save_later()
end

-- opts.sort = "time" | "project"; only existing files
function M.list(opts)
  opts = opts or {}
  local out = {}
  for _, p in ipairs(merged()) do
    local s = uv.fs_stat(p)
    if s and s.type == "file" then out[#out + 1] = p end
  end
  if opts.sort == "project" then
    local cwd = vim.fn.getcwd() .. "/"
    local inside, other = {}, {}
    for _, p in ipairs(out) do
      if vim.startswith(p, cwd) then
        inside[#inside + 1] = p
      else
        other[#other + 1] = p
      end
    end
    out = vim.list_extend(inside, other)
  end
  if opts.limit then out = vim.list_slice(out, 1, opts.limit) end
  return out
end

function M.setup()
  local grp = vim.api.nvim_create_augroup("ArasakaMru", { clear = true })
  vim.api.nvim_create_autocmd({ "BufReadPost", "BufWritePost" }, {
    group = grp,
    callback = function(a)
      local name = vim.api.nvim_buf_get_name(a.buf)
      if M.trackable(name, a.buf) then M.add(name) end
    end,
  })
  vim.api.nvim_create_autocmd("VimLeavePre", { group = grp, callback = function() M.save() end })
end

M._recent = function() return recent end
return M
