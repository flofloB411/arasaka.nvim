-- File operations for the explorer: no UI, every function returns (result, error).
-- Questions and toasts are done by explorer.lua; nothing is ever overwritten silently here.
local uv = vim.uv
local M = {}

local function lexists(p) return uv.fs_lstat(p) ~= nil end
local function is_real_dir(p)
  local l = uv.fs_lstat(p)
  return l ~= nil and l.type == "directory"
end
local function join(dir, name) return dir == "/" and ("/" .. name) or (dir .. "/" .. name) end
M.join = join

-- "file.txt" -> "file_copy.txt", "file_copy2.txt", ...
function M.unique(path)
  if not lexists(path) then return path end
  local dir, base = vim.fs.dirname(path), vim.fs.basename(path)
  local stem, ext = base:match("^(.+)(%.[^.]+)$")
  if not stem then
    stem, ext = base, ""
  end
  for i = 1, 999 do
    local cand = join(dir, stem .. "_copy" .. (i > 1 and tostring(i) or "") .. ext)
    if not lexists(cand) then return cand end
  end
  return nil
end

function M.check_name(name)
  if not name or vim.trim(name) == "" then return "Name is empty" end
  if name:find("%z") then return "Null character in the name" end
  if name:sub(1, 1) == "/" or name:sub(1, 1) == "~" then return "only relative names are allowed" end
  for part in name:gmatch("[^/]+") do
    if part == ".." or part == "." then return "'" .. part .. "' is not allowed in a name" end
  end
  return nil
end

local function mkdir_p(dir)
  if is_real_dir(dir) then return true end
  if vim.fn.mkdir(dir, "p") == 0 then return false, "Cannot create folder: " .. dir end
  return true
end

-- name ending in "/" = folder; intermediate folders are created
function M.create(dir, name)
  local bad = M.check_name(name)
  if bad then return nil, bad end
  local want_dir = name:sub(-1) == "/"
  local target = join(dir, (name:gsub("/+$", "")))
  if lexists(target) then return nil, "already exists: " .. vim.fs.basename(target) end
  local ok, err = mkdir_p(vim.fs.dirname(target))
  if not ok then return nil, err end
  if want_dir then
    local r, e = uv.fs_mkdir(target, 493) -- 0755
    if not r then return nil, e end
  else
    local fd, e = uv.fs_open(target, "wx", 420) -- 0644, fails if it exists
    if not fd then return nil, e end
    uv.fs_close(fd)
  end
  return target
end

-- move open buffers along, so they do not point to the old path
function M.update_buffers(src, dst)
  local kept = {}
  for _, b in ipairs(vim.api.nvim_list_bufs()) do
    local n = vim.api.nvim_buf_get_name(b)
    if n == src or vim.startswith(n, src .. "/") then
      local new = dst .. n:sub(#src + 1)
      pcall(vim.api.nvim_buf_set_name, b, new)
      if vim.bo[b].modified then
        kept[#kept + 1] = new
      elseif vim.api.nvim_buf_is_loaded(b) then
        pcall(vim.api.nvim_buf_call, b, function() vim.cmd("silent! edit!") end)
      end
    end
  end
  return kept
end

function M.rename(src, newname)
  local bad = M.check_name(newname)
  if bad then return nil, bad end
  local dst = join(vim.fs.dirname(src), (newname:gsub("/+$", "")))
  if dst == src then return nil, "Name unchanged" end
  if lexists(dst) then return nil, "Target exists: " .. newname end
  local ok, err = mkdir_p(vim.fs.dirname(dst))
  if not ok then return nil, err end
  local r, e = uv.fs_rename(src, dst)
  if not r then return nil, e end
  M.update_buffers(src, dst)
  return dst
end

local function inside(dir, src) return dir == src or vim.startswith(dir, src .. "/") end

function M.copy(src, dstdir)
  if not lexists(src) then return nil, "Source is missing: " .. src end
  if is_real_dir(src) and inside(dstdir, src) then return nil, "A folder cannot be copied into itself" end
  local dst = M.unique(join(dstdir, vim.fs.basename(src)))
  if not dst then return nil, "no free name" end
  local r = vim.system({ "cp", "-a", "--", src, dst }, { text = true }):wait(60000)
  if r.code ~= 0 then
    -- remove a half copy: dst was a fresh name of our own
    if lexists(dst) then vim.fn.delete(dst, "rf") end
    return nil, vim.trim(r.stderr ~= "" and r.stderr or ("cp Exit " .. r.code))
  end
  return dst
end

function M.move(src, dstdir)
  if not lexists(src) then return nil, "Source is missing: " .. src end
  if is_real_dir(src) and inside(dstdir, src) then return nil, "A folder cannot be moved into itself" end
  local dst = join(dstdir, vim.fs.basename(src))
  if dst == src then return nil, "is already there" end
  if lexists(dst) then return nil, "Target exists: " .. vim.fs.basename(dst) end
  local ok, err, code = uv.fs_rename(src, dst)
  if not ok then
    if code ~= "EXDEV" then return nil, err end
    -- other file system: mv copies and deletes itself; -n never overwrites
    local r = vim.system({ "mv", "-n", "--", src, dst }, { text = true }):wait(120000)
    if r.code ~= 0 or lexists(src) or not lexists(dst) then
      return nil, vim.trim(r.stderr ~= "" and r.stderr or "mv incomplete")
    end
  end
  M.update_buffers(src, dst)
  return dst
end

M._gio = "gio" -- tests put a stand-in script here
function M.has_trash() return vim.fn.executable(M._gio) == 1 end

-- trash: one call per path, so errors are attributed exactly
function M.trash(paths)
  if not M.has_trash() then return nil, "gio is missing (package glib2)" end
  local done, failed = {}, {}
  for _, p in ipairs(paths) do
    local r = vim.system({ M._gio, "trash", "--", p }, { text = true }):wait(30000)
    if r.code == 0 and not lexists(p) then
      done[#done + 1] = p
    else
      failed[p] = vim.trim(r.stderr ~= "" and r.stderr or ("gio Exit " .. tostring(r.code)))
    end
  end
  return done, failed
end

-- permanent: symlinks themselves are removed, never their target
function M.delete(paths)
  local done, failed = {}, {}
  for _, p in ipairs(paths) do
    local flags = is_real_dir(p) and "rf" or ""
    if vim.fn.delete(p, flags) == 0 and not lexists(p) then
      done[#done + 1] = p
    else
      failed[p] = "cannot be deleted"
    end
  end
  return done, failed
end

-- close buffers of deleted files; changed ones stay (returned)
function M.wipe_buffers(paths)
  local kept = {}
  for _, b in ipairs(vim.api.nvim_list_bufs()) do
    local n = vim.api.nvim_buf_get_name(b)
    for _, p in ipairs(paths) do
      if n == p or vim.startswith(n, p .. "/") then
        if vim.bo[b].modified then
          kept[#kept + 1] = n
        else
          pcall(vim.api.nvim_buf_delete, b, { force = false })
        end
        break
      end
    end
  end
  return kept
end

return M
