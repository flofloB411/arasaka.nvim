-- Projects/folders: started projects, zoxide history and git repos (from the optional
-- folder index or, without one, from common project folders like ~/Projects, ~/src, ~/code).
-- The repo scan runs in small steps in the background and is cached for the next start.
local U = require("arasaka.util")
local uv = vim.uv
local M = {}

-- resolve the index file only when needed (setup() may change it after loading)
setmetatable(M, {
  __index = function(_, k)
    if k == "index" then return require("arasaka.config").path("dirindex") or "" end
  end,
})
M.cache = vim.fn.stdpath("cache") .. "/arasaka/gitrepos.txt"
local MAX_DEPTH = 7

local function has_git(p) return uv.fs_stat(p .. "/.git") ~= nil end

-- zoxide query -ls: "  22.0 /path" -> { {path, score}, ... }
function M.parse_zoxide(out)
  local res = {}
  for line in (out or ""):gmatch("[^\n]+") do
    local score, path = line:match("^%s*([%d%.]+)%s+(/.+)$")
    if path then res[#res + 1] = { path = path, score = tonumber(score) } end
  end
  return res
end

function M.zoxide(cb)
  if require("arasaka.config").options.integrations.zoxide == false or vim.fn.executable("zoxide") == 0 then
    return cb({})
  end
  local ok = pcall(vim.system, { "zoxide", "query", "-ls" }, { text = true, timeout = 2000 }, function(r)
    local list = r.code == 0 and M.parse_zoxide(r.stdout) or {}
    vim.schedule(function() cb(list) end)
  end)
  if not ok then cb({}) end
end

function M.cached_repos()
  local data = U.read_file(M.cache)
  if not data then return {} end
  return vim.split(data, "\n", { trimempty = true })
end

-- without an index: common project roots up to depth 3 (hidden and build folders skipped)
M.ROOTS = { "Projects", "projects", "src", "code", "Code", "dev", "git", "repos", "workspace", "work", "Documents" }
local SKIP = { node_modules = true, build = true, target = true, dist = true, __pycache__ = true, venv = true }

local function fallback_candidates()
  local out = {}
  for _, r in ipairs(M.ROOTS) do
    local root = U.home .. "/" .. r
    if U.is_dir(root) then
      out[#out + 1] = root
      local ok, iter = pcall(vim.fs.dir, root, {
        depth = 3,
        skip = function(name) return name:sub(1, 1) ~= "." and not SKIP[name] end,
      })
      if ok then
        for name, t in iter do
          if t == "directory" and not name:find("/%.") and not name:match("^%.") then
            out[#out + 1] = root .. "/" .. name
          end
          if #out > 20000 then break end
        end
      end
    end
  end
  return out
end
M._fallback_candidates = fallback_candidates

-- candidates: under ~, no hidden parts, not too deep
local function candidates()
  local data = M.index ~= "" and U.read_file(M.index) or nil
  if not data then return fallback_candidates() end
  local out, home = {}, U.home .. "/"
  for line in data:gmatch("[^\n]+") do
    if vim.startswith(line, home) then
      local rel = line:sub(#home + 1)
      if not rel:find("/%.") and rel:sub(1, 1) ~= "." then
        local _, depth = rel:gsub("/", "")
        if depth < MAX_DEPTH then out[#out + 1] = line end
      end
    end
  end
  return out
end

local scanning = false
function M.scan_repos(cb)
  if scanning then return end
  scanning = true
  local list, repos, i = candidates(), {}, 1
  local function step()
    local stop = math.min(i + 800, #list)
    for k = i, stop do
      if has_git(list[k]) then repos[#repos + 1] = list[k] end
    end
    i = stop + 1
    if i <= #list then return vim.defer_fn(step, 1) end
    scanning = false
    U.write_file(M.cache, table.concat(repos, "\n") .. "\n")
    if cb then cb(repos) end
  end
  vim.schedule(step)
end

-- ---------------------------------------------------------------- remember projects

M.history_file = U.data .. "/projects_history.json"
local MARKERS = {
  ".git",
  "CMakeLists.txt",
  "Makefile",
  "pyproject.toml",
  "setup.py",
  "Cargo.toml",
  "package.json",
  "go.mod",
  "meson.build",
  "compile_commands.json",
  ".arasaka.json",
}

-- project root of a folder (nearest folder with a marker) or nil
function M.root_of(dir)
  local f = vim.fs.find(MARKERS, { path = dir, upward = true, limit = 1, stop = U.home })[1]
  local root = f and vim.fs.dirname(f) or nil
  if root == U.home or root == "/" then return nil end
  return root
end

function M.is_project(dir) return M.root_of(dir) ~= nil end

-- the folder itself is a project root (marker directly inside, no upward search)
function M.is_root(dir)
  if dir == U.home or dir == "/" then return false end
  for _, m in ipairs(MARKERS) do
    if uv.fs_stat(dir .. "/" .. m) then return true end
  end
  return false
end

function M.kind(root)
  local function has(n) return vim.uv.fs_stat(root .. "/" .. n) ~= nil end
  if has("CMakeLists.txt") then return "CMake" end
  if has("Cargo.toml") then return "Rust" end
  if has("pyproject.toml") or has("setup.py") then return "Python" end
  if has("Makefile") then return "Make" end
  if has("package.json") then return "Node" end
  if has("go.mod") then return "Go" end
  return "Git"
end

function M.history()
  local h = U.json_read(M.history_file)
  return type(h) == "table" and h or {}
end

-- called at startup (VimEnter) and on :cd into a project folder
function M.remember(dir)
  local root = M.root_of(dir or vim.fn.getcwd())
  if not root then return nil end
  local h = M.history()
  local e = h[root] or { count = 0 }
  e.count, e.last = (e.count or 0) + 1, os.time()
  h[root] = e
  -- limit to 200 entries (oldest out)
  local keys = vim.tbl_keys(h)
  if #keys > 200 then
    table.sort(keys, function(a, b) return (h[a].last or 0) > (h[b].last or 0) end)
    for i = 201, #keys do
      h[keys[i]] = nil
    end
  end
  U.json_write(M.history_file, h)
  return root
end

function M.remember_start()
  if vim.fn.argc() > 0 then
    local a = vim.fn.fnamemodify(vim.fn.argv(0), ":p")
    return M.remember(U.is_dir(a) and a or vim.fs.dirname(a))
  end
  return M.remember(vim.fn.getcwd())
end

-- recently started projects, newest first
function M.recent(limit)
  local h, out = M.history(), {}
  for root, e in pairs(h) do
    if U.is_dir(root) then out[#out + 1] = { path = root, last = e.last or 0, count = e.count or 0 } end
  end
  table.sort(out, function(a, b) return a.last > b.last end)
  if limit then out = vim.list_slice(out, 1, limit) end
  return out
end

-- started projects first, then zoxide (by score), then git repos from the cache; skip HOME and /
function M.list(zox, limit)
  local out, seen = {}, { [U.home] = true, ["/"] = true }
  for _, r in ipairs(M.recent(12)) do
    if not seen[r.path] then
      seen[r.path] = true
      out[#out + 1] = { path = r.path, git = has_git(r.path), started = true }
    end
  end
  -- from zoxide only real project roots (Downloads, Documents etc. stay out)
  for _, z in ipairs(zox or {}) do
    if not seen[z.path] and M.is_root(z.path) then
      seen[z.path] = true
      out[#out + 1] = { path = z.path, score = z.score, git = has_git(z.path) }
    end
  end
  for _, p in ipairs(M.cached_repos()) do
    if not seen[p] and U.is_dir(p) then
      seen[p] = true
      out[#out + 1] = { path = p, git = true }
    end
  end
  if limit then out = vim.list_slice(out, 1, limit) end
  return out
end

-- number of folders in the index (health check)
function M.index_count()
  if M.index == "" then return nil end
  local data = U.read_file(M.index)
  if not data then return nil end
  local _, n = data:gsub("\n", "")
  return n
end

function M.open(path)
  require("arasaka.cd").go(path)
  M.remember(path)
  require("arasaka.explorer").open({ path = path, mode = "side" })
  local sess = require("arasaka.session")
  if sess.exists(path) then
    vim.notify(
      ("Session for %s found (%s) – :SessionLoad restores it"):format(vim.fs.basename(path), sess.age(path) or "")
    )
  end
end

return M
