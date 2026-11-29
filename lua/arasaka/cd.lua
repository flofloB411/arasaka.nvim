-- :Cd <name> - folder by name. If the path exists, like :cd. Otherwise the optional
-- program dirfind (integrations.dirfind) or – without it – remembered projects, zoxide and
-- known git repos are searched. One match -> go, several -> choice list. Tab completes.
-- M.resolve/M.go are also used by the explorer (C) and the main menu (projects).
local M = {}
local function finder() return require("arasaka.config").path("dirfind") or "" end

local function dirfind(args)
  local f = finder()
  if f == "" or vim.fn.executable(f) == 0 then return {} end
  local res = vim.system(vim.list_extend({ f }, args), { text = true }):wait()
  if res.code ~= 0 then return {} end
  return vim.split(vim.trim(res.stdout), "\n", { trimempty = true })
end
M.dirfind = dirfind

-- fallback without dirfind: known folders by name (exact before prefix before substring)
local function known_dirs()
  local P = require("arasaka.projects")
  local out, seen = {}, {}
  local function add(p)
    if p and not seen[p] then
      seen[p] = true
      out[#out + 1] = p
    end
  end
  for _, r in ipairs(P.recent()) do
    add(r.path)
  end
  if vim.fn.executable("zoxide") == 1 and require("arasaka.config").options.integrations.zoxide ~= false then
    local r = vim.system({ "zoxide", "query", "-l" }, { text = true }):wait(2000)
    for l in (r.stdout or ""):gmatch("[^\n]+") do
      add(l)
    end
  end
  for _, p in ipairs(P.cached_repos()) do
    add(p)
  end
  return out
end

function M.fallback_find(arg, mode)
  local a = arg:lower()
  local exact, prefix, part = {}, {}, {}
  for _, p in ipairs(known_dirs()) do
    local b = vim.fs.basename(p):lower()
    if b == a then
      exact[#exact + 1] = p
    elseif vim.startswith(b, a) then
      prefix[#prefix + 1] = p
    elseif b:find(a, 1, true) then
      part[#part + 1] = p
    end
  end
  if mode == "complete" then
    return vim.tbl_map(vim.fs.basename, vim.list_extend(vim.list_extend(exact, prefix), part))
  end
  if #exact > 0 then return exact end
  if #prefix > 0 then return prefix end
  return part
end

local function has_finder()
  local f = finder()
  return f ~= "" and vim.fn.executable(f) == 1
end

function M.go(dir, quiet)
  vim.cmd.cd(vim.fn.fnameescape(dir))
  pcall(function() require("arasaka.projects").remember(dir) end)
  if not quiet then vim.notify("cd " .. vim.fn.fnamemodify(dir, ":~"), vim.log.levels.INFO) end
end

-- name or path -> on_dir(absolute folder); errors/ambiguity as with :Cd
function M.resolve(arg, on_dir)
  local dir = vim.fn.expand(arg)
  if vim.fn.isdirectory(dir) == 1 then
    local abs = vim.fn.fnamemodify(dir, ":p"):gsub("(.)/$", "%1")
    return on_dir(abs)
  end
  local hits = has_finder() and dirfind({ arg, vim.fn.getcwd() }) or M.fallback_find(arg)
  if #hits == 0 then
    local sim = has_finder() and dirfind({ "--suggest", arg, vim.fn.getcwd() }) or {}
    local msg = ('✘ cd: no folder named "%s"'):format(arg)
    if #sim > 0 then
      msg = msg
        .. "\nsimilar:\n  "
        .. table.concat(vim.tbl_map(function(p) return vim.fn.fnamemodify(p, ":~") end, sim), "\n  ")
    end
    return vim.notify(msg, vim.log.levels.ERROR)
  elseif #hits == 1 then
    return on_dir(hits[1])
  end
  vim.ui.select(hits, {
    prompt = "cd " .. arg,
    format_item = function(p) return vim.fn.fnamemodify(p, ":~") end,
  }, function(choice)
    if choice then on_dir(choice) end
  end)
end

function M.complete(arg)
  if arg == "" then return {} end
  if not has_finder() then
    local seen, out = {}, {}
    for _, n in ipairs(M.fallback_find(arg, "complete")) do
      if not seen[n] then
        seen[n] = true
        out[#out + 1] = n
      end
    end
    return out
  end
  return dirfind({ "--complete", arg, vim.fn.getcwd() })
end

-- for vim.ui.input(completion = "customlist,v:lua.ArasakaCdComplete") in the explorer
function _G.ArasakaCdComplete(arg) return M.complete(arg) end

function M.setup()
  vim.api.nvim_create_user_command("Cd", function(o)
    M.resolve(o.args, function(dir) M.go(dir) end)
  end, { nargs = 1, complete = M.complete })
  -- ":cd name" on the command line becomes ":Cd name"
  vim.cmd([[cnoreabbrev <expr> cd getcmdtype() == ':' && getcmdline() == 'cd' ? 'Cd' : 'cd']])
end

return M
