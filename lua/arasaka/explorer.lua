-- File explorer: side bar or full window, git status, file system events,
-- file operations (fsops.lua) with confirmation. One explorer per Neovim (state st).
local U = require("arasaka.util")
local I = require("arasaka.icons")
local S = require("arasaka.settings")
local F = require("arasaka.fsops")
local uv = vim.uv
local api = vim.api
local M = {}

local ns = api.nvim_create_namespace("arasaka_tree")
local LIMIT = 400 -- this many entries per folder, then a "more" line
local MAX_WATCH = 64
local EXPAND_MAX = 3000 -- limit for "expand recursively"

local st = {
  buf = nil,
  win = nil,
  mode = "side",
  root = nil,
  tree = nil,
  open = {},
  show_all = {},
  marked = {},
  clip = nil,
  byp = {},
  hidden = nil,
  gitignore = nil,
  git = { st = {}, dirst = {}, ign = {} },
  filter = nil,
  watchers = {},
  dirty = {},
  lines = {},
  index = {},
  namecol = {},
  preview = false,
  pwin = nil,
  pbuf = nil,
}
M._st = st

local function is_dir(n) return n.kind == "directory" or (n.kind == "link" and n.tkind == "directory") end
local function parent(p) return vim.fs.dirname(p) end

-- ---------------------------------------------------------------- Baum

local function new_node(path, name, kind, par)
  local n = { path = path, name = name, kind = kind, parent = par }
  if kind == "link" then
    n.target = uv.fs_readlink(path)
    local s = uv.fs_stat(path)
    n.tkind = s and s.type or nil -- nil: target missing
  end
  return n
end

local function cmp(a, b)
  local da, db = is_dir(a), is_dir(b)
  if da ~= db then return da end
  local la, lb = a.name:lower(), b.name:lower()
  if la ~= lb then return la < lb end
  return a.name < b.name
end

local function scan(node)
  local old = {}
  for _, c in ipairs(node.children or {}) do
    old[c.path] = c
  end
  local kids = {}
  local fd, err = uv.fs_scandir(node.path)
  node.err = (not fd) and err or nil
  if fd then
    while true do
      local name, t = uv.fs_scandir_next(fd)
      if not name then break end
      local p = F.join(node.path, name)
      if not t then
        local l = uv.fs_lstat(p)
        t = l and l.type or "file"
      end
      local c = new_node(p, name, t, node)
      local prev = old[p]
      if prev and prev.children and is_dir(c) then
        c.children = prev.children -- keep the subtree, only this folder is read again
        for _, g in ipairs(c.children) do
          g.parent = c
        end
      end
      kids[#kids + 1] = c
      st.byp[p] = c
    end
  end
  table.sort(kids, cmp)
  node.children = kids
end

-- symlink loops: a folder whose real path is already an ancestor is not opened
local function real(n)
  if n.real == nil then n.real = uv.fs_realpath(n.path) or false end
  return n.real
end

local function is_loop(n)
  if n.kind ~= "link" then return false end
  local r = real(n)
  if not r then return false end
  local p = n.parent
  while p do
    if real(p) == r then return true end
    p = p.parent
  end
  local root = real(st.tree)
  return root and (r == root or vim.startswith(root, r .. "/")) or false
end

-- ---------------------------------------------------------------- Git

local PRIO = { ["?"] = 1, ["+"] = 2, ["●"] = 3, ["!"] = 4 }
local CONFLICT = { DD = true, AU = true, UD = true, UA = true, DU = true, AA = true, UU = true }
local GIT_HL = {
  ["●"] = "ArasakaTreeGitMod",
  ["+"] = "ArasakaTreeGitNew",
  ["?"] = "ArasakaTreeGitUntracked",
  ["!"] = "ArasakaTreeGitConflict",
}

-- output of git status --porcelain=v1 -z --ignored -> tables with absolute paths
function M._parse_git(top, out)
  local g = { top = top, st = {}, dirst = {}, ign = {} }
  local items = vim.split(out or "", "\0", { plain = true })
  local i = 1
  while i <= #items do
    local e = items[i]
    if #e > 3 then
      local xy = e:sub(1, 2)
      local abs = top .. "/" .. e:sub(4):gsub("/$", "")
      local x = xy:sub(1, 1)
      if x == "R" or x == "C" then i = i + 1 end -- the old path follows as its own field
      if xy == "!!" then
        g.ign[abs] = true
      else
        local m = (xy == "??" and "?") or (CONFLICT[xy] and "!") or (x == "A" and "+") or "●"
        g.st[abs] = m
        local p = parent(abs)
        while #p >= #top do
          local cur = g.dirst[p]
          if not cur or PRIO[m] > PRIO[cur] then g.dirst[p] = m end
          if p == top then break end
          p = parent(p)
        end
      end
    end
    i = i + 1
  end
  return g
end

local function git_ignored(path)
  local g = st.git
  if not g.top or not next(g.ign) then return false end
  local p = path
  while #p > #g.top do
    if g.ign[p] then return true end
    p = parent(p)
  end
  return false
end

local function git_mark(n)
  local g = st.git
  if not g.top then return nil end
  local m = g.st[n.path] or (is_dir(n) and g.dirst[n.path]) or nil
  if m then return m end
  local p = parent(n.path)
  while #p > #g.top do
    if g.st[p] == "?" then return "?" end
    p = parent(p)
  end
  return nil
end

local git_gen = 0
local function refresh_git()
  if vim.fn.executable("git") == 0 or not st.root then return end
  git_gen = git_gen + 1
  local gen, root = git_gen, st.root
  local env = { GIT_OPTIONAL_LOCKS = "0" } -- status must not touch .git/index (no event loop)
  vim.system(
    { "git", "-C", root, "rev-parse", "--show-toplevel" },
    { text = true, timeout = 3000, env = env },
    function(r)
      if gen ~= git_gen then return end
      if r.code ~= 0 then
        return vim.schedule(function()
          st.git = { st = {}, dirst = {}, ign = {} }
          M.render()
        end)
      end
      local top = vim.trim(r.stdout)
      vim.system(
        { "git", "-C", top, "-c", "core.quotepath=off", "status", "--porcelain=v1", "-z", "--ignored", "-unormal" },
        { text = true, timeout = 10000, env = env },
        function(r2)
          if gen ~= git_gen or r2.code ~= 0 then return end
          local g = M._parse_git(top, r2.stdout)
          vim.schedule(function()
            st.git = g
            M.render()
          end)
        end
      )
    end
  )
end
local refresh_git_later = U.debounce(400, refresh_git)

-- ---------------------------------------------------------------- rendering

local function visible(n)
  if st.filter then return true end
  if not st.hidden and n.name:sub(1, 1) == "." then return false end
  if st.gitignore and git_ignored(n.path) then return false end
  return true
end

local function is_open(n)
  if st.filter and n.virtual then return not st.filter.closed[n.path] end
  return st.open[n.path] == true
end

local function exec_bit(n)
  if n.exec == nil then
    local s = uv.fs_stat(n.path)
    n.exec = s ~= nil and s.type == "file" and bit.band(s.mode, 73) ~= 0 -- 0o111
  end
  return n.exec
end

local function emit(ctx, segs, node, virt)
  local parts, col, li = {}, 0, #ctx.lines
  for _, sg in ipairs(segs) do
    local t = sg[1]
    parts[#parts + 1] = t
    if sg[2] and #t > 0 then ctx.hls[#ctx.hls + 1] = { li, col, col + #t, sg[2] } end
    if sg.name then ctx.namecol[li + 1] = col end
    col = col + #t
  end
  ctx.lines[li + 1] = table.concat(parts)
  ctx.nodes[li + 1] = node
  if virt then ctx.virt[li + 1] = virt end
  if node and node.path and not node.pseudo then ctx.index[node.path] = li + 1 end
end

local function name_segs(n, segs)
  local hl
  if is_dir(n) then
    hl = is_open(n) and "ArasakaTreeDirOpen" or "ArasakaTreeDir"
  elseif n.kind == "link" and not n.tkind then
    hl = "ArasakaTreeBroken"
  elseif n.kind == "link" then
    hl = "ArasakaTreeLink"
  elseif exec_bit(n) then
    hl = "ArasakaTreeExec"
  else
    hl = "ArasakaTreeFile"
  end
  if n.name:sub(1, 1) == "." then hl = "ArasakaTreeHidden" end
  if git_ignored(n.path) then hl = "ArasakaTreeIgnored" end
  if st.marked[n.path] then hl = "ArasakaTreeMarked" end
  local fpat = st.filter and st.filter.pat:lower()
  local s, e = nil, nil
  if fpat and fpat ~= "" then
    s, e = n.name:lower():find(fpat, 1, true)
  end
  if s then
    segs[#segs + 1] = { n.name:sub(1, s - 1), hl }
    segs[#segs + 1] = { n.name:sub(s, e), "ArasakaTreeFilter" }
    segs[#segs + 1] = { n.name:sub(e + 1), hl }
  else
    segs[#segs + 1] = { n.name, hl }
  end
  if n.kind == "link" then
    segs[#segs + 1] = { " → " .. (n.target or "?"), n.tkind and "ArasakaTreeLinkTarget" or "ArasakaTreeBroken" }
  end
end

-- tree lines per setting "Tree indentation" (2-4 columns per level)
local function guides()
  local w = S.get("explorer_indent")
  local bar = string.rep("─", w - 2)
  return {
    mid = "├" .. bar .. " ",
    last = "└" .. bar .. " ",
    cont = "│" .. string.rep(" ", w - 1),
    none = string.rep(" ", w),
  }
end

local function walk(ctx, dir, prefix, depth)
  local G = ctx.g or guides()
  ctx.g = G
  if not dir.children then scan(dir) end
  if dir.err then
    emit(ctx, {
      { " " .. prefix .. "  ", "ArasakaTreeIndent" },
      { "✘ locked: " .. dir.err:gsub(":.*", ""), "ArasakaTreeGitConflict" },
    }, { pseudo = true, kind = "err", parent = dir })
    return
  end
  local kids = {}
  for _, c in ipairs(dir.children) do
    if visible(c) then kids[#kids + 1] = c end
  end
  if #kids == 0 and depth > 0 and not st.filter then
    emit(
      ctx,
      { { " " .. prefix .. "   ", "ArasakaTreeIndent" }, { "(empty)", "ArasakaTreeMore" } },
      { pseudo = true, kind = "empty", parent = dir }
    )
  end
  local limit = st.show_all[dir.path] and #kids or LIMIT
  local shown = math.min(#kids, limit)
  for i = 1, shown do
    local c = kids[i]
    local last = (i == #kids)
    local guide = depth > 0 and (last and G.last or G.mid) or ""
    local segs =
      { { st.marked[c.path] and "▌" or " ", "ArasakaTreeMarked" }, { prefix .. guide, "ArasakaTreeIndent" } }
    local open = is_dir(c) and is_open(c)
    if is_dir(c) then
      segs[#segs + 1] = { open and "▾ " or "▸ ", "ArasakaTreeArrow" }
      segs[#segs + 1] =
        { I.dir(open, c.kind == "link") .. " ", open and "ArasakaTreeDirOpen" or "ArasakaTreeDir", name = true }
    else
      local ic, ichl = I.file(c.name)
      if c.kind == "link" then ic = I.get("file_link") end
      segs[#segs + 1] = { "  " }
      segs[#segs + 1] = { ic .. " ", ichl, name = true }
    end
    name_segs(c, segs)
    local m = git_mark(c)
    local virt = m and { { m .. " ", GIT_HL[m] } } or nil
    if st.clip and st.clip.set[c.path] then
      virt = virt or {}
      table.insert(virt, 1, { st.clip.mode == "cut" and "✂ " or "⧉ ", "ArasakaTreeMarked" })
    end
    emit(ctx, segs, c, virt)
    if open then
      local sub = prefix .. (depth > 0 and (last and G.none or G.cont) or "")
      if is_loop(c) then
        emit(ctx, {
          { " " .. sub .. "   ", "ArasakaTreeIndent" },
          { "↺ loop – not opened", "ArasakaTreeGitConflict" },
        }, { pseudo = true, kind = "loop", parent = c })
      else
        walk(ctx, c, sub, depth + 1)
      end
    end
  end
  if shown < #kids then
    emit(ctx, {
      { " " .. prefix .. "   ", "ArasakaTreeIndent" },
      { ("… %d more – Enter shows all"):format(#kids - shown), "ArasakaTreeMore" },
    }, { pseudo = true, kind = "more", parent = dir })
  end
end

local function cursor_node()
  if not (st.win and api.nvim_win_is_valid(st.win)) then return nil end
  return st.lines[api.nvim_win_get_cursor(st.win)[1]]
end
M.cursor_node = cursor_node

local function set_cursor_path(path)
  if not (st.win and api.nvim_win_is_valid(st.win)) then return false end
  local l = path and st.index[path]
  if not l then return false end
  api.nvim_win_set_cursor(st.win, { l, st.namecol[l] or 0 })
  return true
end

function M.render(focus_path)
  if not (st.buf and api.nvim_buf_is_valid(st.buf) and st.tree) then return end
  local t0 = uv.hrtime()
  local prev = cursor_node()
  local prev_line = st.win and api.nvim_win_is_valid(st.win) and api.nvim_win_get_cursor(st.win)[1] or 1
  local ctx = { lines = {}, hls = {}, nodes = {}, virt = {}, index = {}, namecol = {} }
  walk(ctx, st.filter and st.filter.tree or st.tree, "", 0)
  if #ctx.lines == 0 then
    emit(
      ctx,
      { { "  " }, { st.filter and "no matches" or "(empty)", "ArasakaTreeMore" } },
      { pseudo = true, kind = "empty" }
    )
  end
  vim.bo[st.buf].modifiable = true
  api.nvim_buf_set_lines(st.buf, 0, -1, false, ctx.lines)
  vim.bo[st.buf].modifiable = false
  api.nvim_buf_clear_namespace(st.buf, ns, 0, -1)
  for _, h in ipairs(ctx.hls) do
    api.nvim_buf_set_extmark(st.buf, ns, h[1], h[2], { end_col = h[3], hl_group = h[4] })
  end
  for l, v in pairs(ctx.virt) do
    api.nvim_buf_set_extmark(
      st.buf,
      ns,
      l - 1,
      0,
      { virt_text = v, virt_text_pos = "right_align", hl_mode = "combine" }
    )
  end
  st.lines, st.index, st.namecol = ctx.nodes, ctx.index, ctx.namecol
  local n = 0
  for _ in pairs(st.marked) do
    n = n + 1
  end
  vim.b[st.buf].arasaka_title = n > 0 and ("EXPLORER // %d marked"):format(n) or "EXPLORER"
  -- cursor: same path as before, otherwise same line number
  if st.win and api.nvim_win_is_valid(st.win) then
    if not set_cursor_path(focus_path or (prev and not prev.pseudo and prev.path)) then
      local l = math.min(prev_line, #ctx.lines)
      api.nvim_win_set_cursor(st.win, { l, ctx.namecol[l] or 0 })
    end
  end
  st.render_ms = (uv.hrtime() - t0) / 1e6
end

-- ---------------------------------------------------------------- watching

local function stop_watchers()
  for p, h in pairs(st.watchers) do
    pcall(function()
      h:stop()
      h:close()
    end)
    st.watchers[p] = nil
  end
end

local on_fs = U.debounce(150, function()
  local only_git = true
  for p in pairs(st.dirty) do
    local n = (p == st.root) and st.tree or st.byp[p]
    if n and n.children then scan(n) end
    if not p:find("/%.git$") and not p:find("/%.git/") then only_git = false end
  end
  st.dirty = {}
  M.render()
  if not only_git then refresh_git_later() end
end)

local function sync_watchers()
  if not (st.win and api.nvim_win_is_valid(st.win)) or not st.tree then return stop_watchers() end
  local want, count = { [st.root] = true }, 1
  for p in pairs(st.open) do
    if count >= MAX_WATCH then break end
    if vim.startswith(p, st.root .. "/") and st.byp[p] and st.byp[p].children then
      want[p] = true
      count = count + 1
    end
  end
  for p, h in pairs(st.watchers) do
    if not want[p] then
      pcall(function()
        h:stop()
        h:close()
      end)
      st.watchers[p] = nil
    end
  end
  for p in pairs(want) do
    if not st.watchers[p] then
      local h = uv.new_fs_event()
      if h and h:start(p, {}, function()
        st.dirty[p] = true
        on_fs()
      end) then
        st.watchers[p] = h
      elseif h then
        h:close()
      end
    end
  end
end

-- ---------------------------------------------------------------- Wurzel

local function norm(p)
  p = vim.fn.fnamemodify(vim.fn.expand(p), ":p")
  if #p > 1 then p = p:gsub("/$", "") end
  return p
end

function M.set_root(path)
  path = norm(path)
  if path == st.root and st.tree then return end
  st.root = path
  st.byp = {}
  st.filter = nil
  st.tree = new_node(path, vim.fs.basename(path) ~= "" and vim.fs.basename(path) or "/", "directory", nil)
  scan(st.tree)
  st.git = { st = {}, dirst = {}, ign = {} }
  if st.win and api.nvim_win_is_valid(st.win) then
    M.render()
    sync_watchers()
    refresh_git()
  end
end

-- ---------------------------------------------------------------- windows

local function win_setup(win)
  local wo = vim.wo[win][0]
  wo.number, wo.relativenumber, wo.signcolumn, wo.foldcolumn = false, false, "no", "0"
  wo.wrap, wo.list, wo.spell, wo.cursorline, wo.colorcolumn = false, false, false, true, ""
  wo.statuscolumn, wo.conceallevel, wo.sidescrolloff = "", 0, 0
  wo.winhighlight = "CursorLine:ArasakaTreeCursor"
  wo.winbar = "%!v:lua.require'arasaka.explorer'.winbar()"
  wo.winfixwidth = st.mode == "side"
  wo.winfixbuf = false
end

function M.winbar()
  local w = (st.win and api.nvim_win_is_valid(st.win)) and api.nvim_win_get_width(st.win) or 40
  local parts = { "%#ArasakaTreeRoot# " .. I.get("tree") .. " %#ArasakaTreeRootEdge#" .. U.icon(0xe0bc) }
  local flags = {}
  if st.root and not U.in_home(st.root) then flags[#flags + 1] = "%#ArasakaTreeLocked# locked " end
  if st.filter then flags[#flags + 1] = "%#ArasakaTreeFilter# /" .. st.filter.pat:gsub("%%", "%%%%") .. " " end
  if st.clip then
    flags[#flags + 1] = "%#ArasakaTreeBarDim# " .. (st.clip.mode == "cut" and "✂" or "⧉") .. #st.clip.paths .. " "
  end
  local room = w - 8 - (#flags * 10)
  parts[#parts + 1] = "%#ArasakaTreeRootPath# " .. U.short(st.root or "?", math.max(8, room)):gsub("%%", "%%%%") .. " "
  parts[#parts + 1] = table.concat(flags)
  local tog = (st.hidden and "." or "") .. (st.gitignore and "" or "I")
  if tog ~= "" then parts[#parts + 1] = "%#ArasakaTreeBarSep#//%#ArasakaTreeBarDim#" .. tog .. " " end
  parts[#parts + 1] = "%#ArasakaTreeBarEnd#" .. U.icon(0xe0bc)
  return table.concat(parts)
end

local function close_preview()
  U.close_win(st.pwin)
  st.pwin = nil
end

local function load_toggles()
  if st.hidden == nil then st.hidden = S.get("explorer_hidden") end
  if st.gitignore == nil then st.gitignore = S.get("explorer_gitignore") end
end

local setup_buffer -- bottom

function M.is_open() return st.win ~= nil and api.nvim_win_is_valid(st.win) end

-- o: { path, mode = "side"|"full", focus = true, reveal = pfad }
function M.open(o)
  o = o or {}
  load_toggles()
  local mode = o.mode or "side"
  if o.path then
    M.set_root(o.path)
  elseif not st.tree then
    M.set_root(vim.fn.getcwd())
  end
  setup_buffer()
  if M.is_open() and st.mode ~= mode then M.close() end
  if not M.is_open() then
    st.mode = mode
    if mode == "full" then
      st.win = api.nvim_get_current_win()
      api.nvim_win_set_buf(st.win, st.buf)
    else
      local side = S.get("explorer_side") == "right" and "right" or "left"
      -- focus = false: open the side bar, the cursor stays where it was (e.g. in the main menu)
      st.win = api.nvim_open_win(st.buf, o.focus ~= false, { split = side, win = -1, width = S.get("explorer_width") })
    end
    win_setup(st.win)
  elseif o.focus ~= false then
    api.nvim_set_current_win(st.win)
  end
  M.render(o.reveal)
  sync_watchers()
  refresh_git()
end

function M.close()
  close_preview()
  stop_watchers()
  if not M.is_open() then return end
  local wins = vim.tbl_filter(
    function(w) return api.nvim_win_get_config(w).relative == "" end,
    api.nvim_tabpage_list_wins(0)
  )
  if st.mode == "full" or #wins == 1 then
    -- last window: go to the main menu (or an empty buffer) instead of quitting Neovim
    local alt = vim.fn.bufnr("#")
    if alt > 0 and alt ~= st.buf and vim.bo[alt].buflisted and api.nvim_buf_is_loaded(alt) then
      api.nvim_win_set_buf(st.win, alt)
    elseif vim.g.arasaka_dashboard ~= false then
      api.nvim_set_current_win(st.win)
      require("arasaka.dashboard").open()
    else
      api.nvim_set_current_win(st.win)
      vim.cmd.enew()
    end
  else
    api.nvim_win_close(st.win, true)
  end
  st.win = nil
end

function M.toggle()
  if M.is_open() then return M.close() end
  M.open({ mode = "side" })
end

function M.focus()
  if M.is_open() then
    api.nvim_set_current_win(st.win)
  else
    M.open({ mode = "side" })
  end
end

-- show the current file in the tree
function M.reveal(path)
  if not path then
    local b = api.nvim_get_current_buf()
    if b == st.buf and U.last_win and api.nvim_win_is_valid(U.last_win) then b = api.nvim_win_get_buf(U.last_win) end
    path = api.nvim_buf_get_name(b)
  end
  if path == "" or not uv.fs_lstat(path) then return M.open({ mode = st.mode }) end
  path = norm(path)
  local cwd = norm(vim.fn.getcwd())
  if not (st.root and vim.startswith(path, st.root .. "/")) then
    local root = vim.startswith(path, cwd .. "/") and cwd or (U.git_root(parent(path)) or parent(path))
    M.set_root(root)
  end
  local p = parent(path)
  while #p > #st.root do
    st.open[p] = true
    p = parent(p)
  end
  if vim.fs.basename(path):sub(1, 1) == "." and not st.hidden then st.hidden = true end
  M.open({ mode = M.is_open() and st.mode or "side", reveal = path })
  if not st.index[path] then U.warn("File is hidden (gitignore: key I)") end
end

-- ---------------------------------------------------------------- actions

local function target_window()
  if U.last_win and U.last_win ~= st.win and U.is_normal_win(U.last_win) then return U.last_win end
  for _, w in ipairs(api.nvim_tabpage_list_wins(0)) do
    if w ~= st.win and U.is_normal_win(w) then return w end
  end
  return nil
end

function M.open_file(path, how)
  local f = vim.fn.fnameescape(path)
  if st.mode == "full" and not how then
    api.nvim_set_current_win(st.win)
    close_preview()
    stop_watchers()
    st.win = nil
    vim.cmd("keepalt edit " .. f)
    return
  end
  local w = target_window()
  if not w then
    local side = S.get("explorer_side") == "right" and "topleft" or "botright"
    vim.cmd(side .. " vsplit " .. f)
    if M.is_open() then api.nvim_win_set_width(st.win, S.get("explorer_width")) end
    return
  end
  api.nvim_set_current_win(w)
  local cmd = ({ vsplit = "vsplit ", split = "split ", tab = "tabedit " })[how] or "edit "
  vim.cmd(cmd .. f)
end

local function toggle_dir(n, force)
  if force == nil then force = not st.open[n.path] end
  st.open[n.path] = force or nil
  if force and not n.children then scan(n) end
  M.render()
  sync_watchers()
end

local function activate(how)
  local n = cursor_node()
  if not n then return end
  if n.kind == "more" then
    st.show_all[n.parent.path] = true
    return M.render()
  end
  if n.pseudo then return end
  if is_dir(n) then
    if how then return end
    if st.filter and n.virtual then
      st.filter.closed[n.path] = not st.filter.closed[n.path] or nil
      return M.render()
    end
    return toggle_dir(n)
  end
  if n.kind == "link" and not n.tkind then return U.err("Broken symlink: " .. tostring(n.target)) end
  M.open_file(n.path, how)
end

local function collapse_or_parent()
  local n = cursor_node()
  if not n then return end
  if n.pseudo then n = n.parent end
  if n and is_dir(n) and is_open(n) and not n.pseudo and st.lines[api.nvim_win_get_cursor(st.win)[1]] == n then
    if st.filter and n.virtual then
      st.filter.closed[n.path] = true
    else
      st.open[n.path] = nil
    end
    return M.render(n.path)
  end
  local p = n and n.parent
  if p and p ~= st.tree and p.path ~= st.root then set_cursor_path(p.path) end
end

local function up()
  if st.root == "/" then return end
  local old = st.root
  M.set_root(parent(old))
  st.open[old] = true
  M.render(old)
end

local function marked_or_cursor()
  local list = {}
  for p in pairs(st.marked) do
    list[#list + 1] = p
  end
  table.sort(list)
  if #list > 0 then return list, true end
  local n = cursor_node()
  if n and not n.pseudo then return { n.path }, false end
  return {}, false
end

local function dir_at_cursor()
  local n = cursor_node()
  if not n then return st.root end
  if n.pseudo then n = n.parent or st.tree end
  if is_dir(n) then return n.path end
  return parent(n.path)
end

local function list_short(paths, max)
  local out = {}
  for i, p in ipairs(paths) do
    if i > (max or 6) then
      out[#out + 1] = ("  … and %d more"):format(#paths - i + 1)
      break
    end
    out[#out + 1] = "  " .. U.short(p)
  end
  return table.concat(out, "\n")
end

-- paths outside ~ (e.g. /etc): only after explicit confirmation
local function guard(paths, what)
  local outside = vim.tbl_filter(function(p) return not U.in_home(p) end, paths)
  if #outside == 0 then return true end
  return U.confirm(
    ("LOCKED // outside of ~ (system area?):\n%s\n%s anyway?"):format(list_short(outside), what),
    "Anyway"
  )
end

local function rescan_path(dir)
  local n = (dir == st.root) and st.tree or st.byp[dir]
  if n and n.children then scan(n) end
end

local function after_op(focus, dirs)
  for _, d in ipairs(dirs or {}) do
    rescan_path(d)
  end
  if focus then
    local p = parent(focus)
    while #p > #st.root do
      st.open[p] = true
      p = parent(p)
    end
    -- read new intermediate folders
    local q, chain = parent(focus), {}
    while #q >= #st.root do
      table.insert(chain, 1, q)
      if q == st.root then break end
      q = parent(q)
    end
    for _, d in ipairs(chain) do
      rescan_path(d)
    end
  end
  M.render(focus)
  sync_watchers()
  refresh_git_later()
end

local function summary(verb, done, failed, where)
  local nfail = vim.tbl_count(failed)
  local total = #done + nfail
  if nfail == 0 then
    U.info(("%s %d/%d%s"):format(verb, #done, total, where and (" → " .. U.short(where)) or ""))
  else
    local lines = { ("%s %d/%d – %d failed:"):format(verb, #done, total, nfail) }
    for p, e in pairs(failed) do
      lines[#lines + 1] = "  " .. vim.fs.basename(p) .. ": " .. e
    end
    U.err(table.concat(lines, "\n"))
  end
end

function M.create()
  local dir = dir_at_cursor()
  if not guard({ dir }, "create here") then return end
  U.input({ prompt = "New in " .. U.short(dir, 40) .. "/ (folder: end with /): ", completion = "file" }, function(name)
    if not name or name == "" then return end
    local p, err = F.create(dir, name)
    if not p then return U.err("Create: " .. err) end
    U.info("Created: " .. U.short(p, 60))
    after_op(p, { dir })
    if not U.is_dir(p) then M.open_file(p) end
  end)
end

function M.rename()
  local n = cursor_node()
  if not n or n.pseudo then return end
  if not guard({ n.path }, "rename") then return end
  U.input({ prompt = "Rename: ", default = n.name }, function(name)
    if not name or name == "" or name == n.name then return end
    local p, err = F.rename(n.path, name)
    if not p then return U.err("Rename: " .. err) end
    if st.marked[n.path] then
      st.marked[n.path], st.marked[p] = nil, true
    end
    if st.open[n.path] then
      st.open[n.path], st.open[p] = nil, true
    end
    U.info("Renamed: " .. n.name .. " → " .. name)
    after_op(p, { parent(n.path) })
  end)
end

local function set_clip(mode)
  local paths = marked_or_cursor()
  if #paths == 0 then return end
  local set = {}
  for _, p in ipairs(paths) do
    set[p] = true
  end
  st.clip = { mode = mode, paths = paths, set = set }
  st.marked = {}
  U.info(("%s: %d item(s) – p pastes"):format(mode == "cut" and "Cut" or "Copied", #paths))
  M.render()
end

function M.paste()
  if not st.clip then return U.warn("Clipboard empty (c copies, x cuts)") end
  local dst = dir_at_cursor()
  local paths, cut = st.clip.paths, st.clip.mode == "cut"
  local all = vim.list_extend({ dst }, paths)
  if not guard(all, cut and "move" or "copy") then return end
  local q = ("%s %d item(s) to %s?\n%s"):format(cut and "Move" or "Copy", #paths, U.short(dst), list_short(paths))
  if not U.confirm(q, cut and "Move" or "Copy") then return end
  local done, failed, last = {}, {}, nil
  local dirs = { dst }
  for _, p in ipairs(paths) do
    local r, err = (cut and F.move or F.copy)(p, dst)
    if r then
      done[#done + 1] = r
      last = r
      dirs[#dirs + 1] = parent(p)
    else
      failed[p] = err
    end
  end
  if cut then st.clip = nil end
  summary(cut and "MOVED" or "COPIED", done, failed, dst)
  after_op(last, dirs)
end

function M.delete()
  local paths = marked_or_cursor()
  if #paths == 0 then return end
  if not guard(paths, "delete") then return end
  local trash = S.get("explorer_trash") and F.has_trash()
  local done, failed
  if trash then
    if not U.confirm(("Move %d item(s) to the trash?\n%s"):format(#paths, list_short(paths)), "Trash") then return end
    done, failed = F.trash(paths)
    if not done then return U.err(failed) end
    summary("TRASHED", done, failed)
    -- e.g. /tmp or USB media: gio has no trash there -> ask explicitly
    local rest = vim.tbl_keys(failed)
    table.sort(rest)
    if
      #rest > 0
      and U.confirm(
        ("No trash available for %d item(s).\nDELETE PERMANENTLY – cannot be undone!\n%s"):format(
          #rest,
          list_short(rest)
        ),
        "Delete permanently"
      )
    then
      local d2, f2 = F.delete(rest)
      summary("DELETED", d2, f2)
      vim.list_extend(done, d2)
    end
  else
    local why = F.has_trash() and "" or "\n(gio is missing – no trash possible)"
    if
      not U.confirm(
        ("DELETE PERMANENTLY – cannot be undone!%s\n%s"):format(why, list_short(paths)),
        "Delete permanently"
      )
    then
      return
    end
    done, failed = F.delete(paths)
    summary("DELETED", done, failed)
  end
  local kept = F.wipe_buffers(done)
  if #kept > 0 then U.warn("Changed buffers of deleted files stay open:\n" .. list_short(kept)) end
  for _, p in ipairs(done) do
    st.marked[p] = nil
    st.open[p] = nil
  end
  local dirs = {}
  for _, p in ipairs(done) do
    dirs[#dirs + 1] = parent(p)
  end
  after_op(nil, dirs)
end

local function toggle_mark(n)
  if not n or n.pseudo then return end
  st.marked[n.path] = not st.marked[n.path] or nil
end

function M.mark()
  toggle_mark(cursor_node())
  local l = api.nvim_win_get_cursor(st.win)[1]
  M.render()
  if l < #st.lines then api.nvim_win_set_cursor(st.win, { l + 1, st.namecol[l + 1] or 0 }) end
end

function M.mark_range()
  local a, b = vim.fn.line("v"), vim.fn.line(".")
  if a > b then
    a, b = b, a
  end
  for l = a, b do
    toggle_mark(st.lines[l])
  end
  vim.cmd("normal! \27")
  M.render()
end

function M.filter(pat)
  if pat == nil then
    return U.input({ prompt = "Filter (empty = off): ", default = st.filter and st.filter.pat or "" }, function(s)
      if s ~= nil then M.filter(s) end
    end)
  end
  if pat == "" then
    st.filter = nil
    return M.render()
  end
  local paths = {}
  if vim.fn.executable("fd") == 1 then
    local args = { "fd", "--color=never", "--fixed-strings", "--max-results", "2000", "--exclude", ".git" }
    if st.hidden then args[#args + 1] = "--hidden" end
    if not st.gitignore then args[#args + 1] = "--no-ignore" end
    vim.list_extend(args, { "--", pat, st.root })
    local r = vim.system(args, { text = true }):wait(5000)
    paths = vim.split(r.stdout or "", "\n", { trimempty = true })
  else
    -- without fd: only the tree already loaded
    for p, n in pairs(st.byp) do
      if n.name:lower():find(pat:lower(), 1, true) then paths[#paths + 1] = p end
    end
  end
  local top = { path = st.root, name = vim.fs.basename(st.root), kind = "directory", children = {}, virtual = true }
  local map = { [st.root] = top }
  local function ensure(p)
    if map[p] then return map[p] end
    local par = ensure(parent(p))
    local l = uv.fs_lstat(p)
    local n = new_node(p, vim.fs.basename(p), l and l.type or "file", par)
    n.virtual = true
    if is_dir(n) then n.children = {} end
    par.children[#par.children + 1] = n
    map[p] = n
    return n
  end
  for _, p in ipairs(paths) do
    p = p:gsub("/$", "")
    if vim.startswith(p, st.root .. "/") then ensure(p) end
  end
  local function sort(n)
    if n.children then
      table.sort(n.children, cmp)
      for _, c in ipairs(n.children) do
        sort(c)
      end
    end
  end
  sort(top)
  st.filter = { pat = pat, tree = top, closed = {}, count = #paths }
  M.render()
  U.info(("Filter /%s: %d matches%s"):format(pat, #paths, #paths >= 2000 and " (capped)" or ""))
end

function M.expand_recursive()
  local n = cursor_node()
  if not n or n.pseudo or not is_dir(n) then return end
  local count, stack = 0, { n }
  while #stack > 0 and count < EXPAND_MAX do
    local d = table.remove(stack)
    if not is_loop(d) then
      st.open[d.path] = true
      if not d.children then scan(d) end
      for _, c in ipairs(d.children or {}) do
        count = count + 1
        if is_dir(c) and visible(c) and c.kind ~= "link" then stack[#stack + 1] = c end
      end
    end
  end
  if count >= EXPAND_MAX then U.warn(("Expanding stopped at %d entries"):format(EXPAND_MAX)) end
  M.render()
  sync_watchers()
end

function M.refresh()
  if not st.tree then return end
  scan(st.tree)
  for p in pairs(st.open) do
    local n = st.byp[p]
    if n and n.children then scan(n) end
  end
  if st.filter then return M.filter(st.filter.pat) end
  M.render()
  refresh_git()
end

local function copy_path(kind)
  local n = cursor_node()
  if not n or n.pseudo then return end
  local s = kind == "abs" and n.path or kind == "name" and n.name or vim.fn.fnamemodify(n.path, ":.")
  vim.fn.setreg('"', s)
  if vim.fn.executable("wl-copy") == 1 then pcall(vim.fn.setreg, "+", s) end
  U.info("Path copied: " .. s)
end

-- preview: first 300 lines in a float next to the side bar
local function show_preview()
  if not st.preview or not M.is_open() then return close_preview() end
  local n = cursor_node()
  if not n or n.pseudo or is_dir(n) then return close_preview() end
  local lines
  local st_ = uv.fs_stat(n.path)
  if not st_ then
    lines = { "[not readable]" }
  else
    local f = io.open(n.path, "rb")
    local data = f and f:read(65536) or ""
    if f then f:close() end
    if data:find("%z") then
      lines = { "[binary file – no preview]", ("%d Bytes"):format(st_.size) }
    else
      lines = vim.split(data, "\n", { plain = true })
      if #lines > 300 then lines = vim.list_slice(lines, 1, 300) end
    end
  end
  if not (st.pbuf and api.nvim_buf_is_valid(st.pbuf)) then st.pbuf = U.scratch(nil, "hide") end
  vim.bo[st.pbuf].modifiable = true
  api.nvim_buf_set_lines(st.pbuf, 0, -1, false, lines)
  vim.bo[st.pbuf].modifiable = false
  -- syntax without a FileType event (otherwise language servers attach to the throw-away buffer)
  local ft = vim.filetype.match({ filename = n.path, buf = st.pbuf }) or ""
  local lang = ft ~= "" and vim.treesitter.language.get_lang(ft) or nil
  pcall(vim.treesitter.stop, st.pbuf)
  if not (lang and pcall(vim.treesitter.start, st.pbuf, lang)) then vim.bo[st.pbuf].syntax = ft end
  local ew = api.nvim_win_get_width(st.win)
  local width = math.min(100, vim.o.columns - ew - 6)
  local col = (st.mode == "side" and S.get("explorer_side") ~= "right") and (ew + 1) or (vim.o.columns - width - 3)
  local cfg = {
    relative = "editor",
    row = 1,
    col = col,
    width = math.max(20, width),
    height = math.max(5, vim.o.lines - 6),
    style = "minimal",
    border = "single",
    focusable = false,
    zindex = 45,
    title = { { " PREVIEW ", "FloatTitle" }, { " " .. n.name .. " ", "FloatBorder" } },
    title_pos = "left",
  }
  if st.pwin and api.nvim_win_is_valid(st.pwin) then
    api.nvim_win_set_config(st.pwin, cfg)
  else
    st.pwin = api.nvim_open_win(st.pbuf, false, cfg)
  end
  vim.wo[st.pwin].number = true
  vim.wo[st.pwin].cursorline = false
end
local show_preview_later = U.debounce(60, show_preview)

function M.help()
  local keys = {
    { "Enter / l / double-click", "open / expand" },
    { "h", "collapse / go to parent" },
    { "s  S  t", "open in vsplit / split / tab" },
    { "a", "new (folder: name ending in /)" },
    { "r", "rename" },
    { "c  x  p", "copy / cut / paste" },
    { "d", "delete (trash)" },
    { "m  M", "mark / clear marks (also visual m)" },
    { "/  Esc", "filter (fd) / filter off" },
    { ".  I", "toggle hidden / gitignored" },
    { "-  +  C", "up one level / folder as root / root via :Cd search" },
    { "y  Y  gy", "copy absolute path / relative path / name" },
    { "gx", "open externally (xdg-open)" },
    { "T", "terminal in this folder" },
    { "P", "preview on/off" },
    { "L  W", "expand recursively / collapse all" },
    { "R", "reload" },
    { "f  <  >", "full window / narrower / wider" },
    { "q", "close" },
  }
  local lines = {}
  for _, k in ipairs(keys) do
    lines[#lines + 1] = "  " .. U.pad(k[1], 26) .. k[2]
  end
  local buf = U.scratch("arasaka-help")
  api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].modifiable = false
  local win = U.float(buf, { title = "EXPLORER // KEYS", width = 72, height = #lines })
  for i = 1, #lines do
    vim.hl.range(buf, ns, "ArasakaMenuValue", { i - 1, 0 }, { i - 1, 28 })
  end
  for _, k in ipairs({ "q", "<Esc>", "?" }) do
    vim.keymap.set("n", k, function() U.close_win(win) end, { buffer = buf, nowait = true })
  end
end

local function change_root_prompt()
  local d = dir_at_cursor()
  U.input({
    prompt = "Root (name or path, :Cd search): ",
    default = U.short(d),
    completion = "customlist,v:lua.ArasakaCdComplete",
  }, function(s)
    if not s or s == "" then return end
    require("arasaka.cd").resolve(s, function(dir)
      require("arasaka.cd").go(dir)
      M.set_root(dir)
      M.render()
    end)
  end)
end

function M.apply_settings(reopen)
  st.hidden = S.get("explorer_hidden")
  st.gitignore = S.get("explorer_gitignore")
  if M.is_open() then
    if reopen and st.mode == "side" then
      M.close()
      return M.open({ mode = "side" })
    end
    if st.mode == "side" then api.nvim_win_set_width(st.win, S.get("explorer_width")) end
    M.render()
  end
end

local function map(lhs, fn, mode)
  vim.keymap.set(mode or "n", lhs, U.wrap("Explorer", fn), { buffer = st.buf, nowait = true, silent = true })
end

setup_buffer = function()
  if st.buf and api.nvim_buf_is_valid(st.buf) then return end
  st.buf = api.nvim_create_buf(false, true)
  local bo = vim.bo[st.buf]
  bo.bufhidden, bo.swapfile, bo.modifiable, bo.undolevels = "hide", false, false, -1
  bo.filetype = "arasaka-tree"
  vim.b[st.buf].arasaka_title = "EXPLORER"

  map("<CR>", function() activate() end)
  map("l", function()
    local n = cursor_node()
    if n and is_dir(n) and not n.pseudo then
      if not is_open(n) then return activate() end
      local l = api.nvim_win_get_cursor(st.win)[1]
      if l < #st.lines then api.nvim_win_set_cursor(st.win, { l + 1, st.namecol[l + 1] or 0 }) end
    else
      activate()
    end
  end)
  map("<2-LeftMouse>", function() activate() end)
  map("o", function() activate() end)
  map("h", collapse_or_parent)
  map("<BS>", collapse_or_parent)
  map("s", function() activate("vsplit") end)
  map("S", function() activate("split") end)
  map("t", function() activate("tab") end)
  map("a", M.create)
  map("r", M.rename)
  map("c", function() set_clip("copy") end)
  map("x", function() set_clip("cut") end)
  map("p", M.paste)
  map("d", M.delete)
  map("m", M.mark)
  map("m", M.mark_range, "x")
  map("M", function()
    st.marked = {}
    M.render()
  end)
  map("/", function() M.filter() end)
  map("<Esc>", function()
    if st.filter then
      st.filter = nil
      M.render()
    elseif next(st.marked) or st.clip then
      st.marked, st.clip = {}, nil
      M.render()
    end
  end)
  map(".", function()
    st.hidden = not st.hidden
    S.set("explorer_hidden", st.hidden)
    M.render()
  end)
  map("I", function()
    st.gitignore = not st.gitignore
    S.set("explorer_gitignore", st.gitignore)
    U.info(st.gitignore and "gitignore: ignored files hidden" or "gitignore: everything visible")
    M.render()
  end)
  map("-", up)
  map("+", function()
    local n = cursor_node()
    if n and is_dir(n) and not n.pseudo then
      M.set_root(n.path)
      M.render()
    end
  end)
  map("C", change_root_prompt)
  map("y", function() copy_path("abs") end)
  map("Y", function() copy_path("rel") end)
  map("gy", function() copy_path("name") end)
  map("gx", function()
    local n = cursor_node()
    if not n or n.pseudo then return end
    local _, err = vim.ui.open(n.path)
    if err then U.err("Open externally: " .. err) end
  end)
  map(
    "T",
    function()
      require("arasaka.term").open(
        { vim.o.shell },
        { title = "SHELL // " .. U.short(dir_at_cursor(), 40), cwd = dir_at_cursor() }
      )
    end
  )
  map("P", function()
    st.preview = not st.preview
    show_preview()
  end)
  map("L", M.expand_recursive)
  map("W", function()
    st.open = {}
    M.render()
    sync_watchers()
  end)
  map("R", function()
    M.refresh()
    U.info("Explorer reloaded")
  end)
  map("f", function()
    local mode = st.mode == "side" and "full" or "side"
    M.close()
    M.open({ mode = mode })
  end)
  map("<", function()
    if st.mode == "side" then api.nvim_win_set_width(st.win, math.max(16, api.nvim_win_get_width(st.win) - 4)) end
  end)
  map(">", function()
    if st.mode == "side" then api.nvim_win_set_width(st.win, api.nvim_win_get_width(st.win) + 4) end
  end)
  map("q", M.close)
  map("?", M.help)

  local grp = api.nvim_create_augroup("ArasakaExplorerBuf", { clear = true })
  api.nvim_create_autocmd("CursorMoved", {
    group = grp,
    buffer = st.buf,
    callback = function()
      local c = api.nvim_win_get_cursor(0)
      local nc = st.namecol[c[1]]
      if nc and c[2] ~= nc then pcall(api.nvim_win_set_cursor, 0, { c[1], nc }) end
      if st.preview then show_preview_later() end
    end,
  })
  api.nvim_create_autocmd("BufLeave", { group = grp, buffer = st.buf, callback = close_preview })
  api.nvim_create_autocmd("WinClosed", {
    group = grp,
    callback = function(a)
      if tonumber(a.match) == st.win then
        st.win = nil
        close_preview()
        stop_watchers()
      end
    end,
  })
  api.nvim_create_autocmd("FocusGained", {
    group = grp,
    callback = function()
      if M.is_open() then M.refresh() end
    end,
  })
  api.nvim_create_autocmd("DirChanged", {
    group = grp,
    callback = function()
      if M.is_open() and not st.filter then
        local cwd = norm(vim.fn.getcwd())
        if cwd ~= st.root then M.set_root(cwd) end
      end
    end,
  })
  -- foreign buffer in the explorer window (e.g. :bnext): move it to where files belong
  api.nvim_create_autocmd("BufWinEnter", {
    group = grp,
    callback = function(a)
      local win = api.nvim_get_current_win()
      if win ~= st.win or a.buf == st.buf or st.mode ~= "side" then return end
      if vim.bo[a.buf].buftype ~= "" then return end
      vim.schedule(function()
        if not (api.nvim_win_is_valid(win) and api.nvim_buf_is_valid(a.buf)) then return end
        api.nvim_win_set_buf(win, st.buf)
        win_setup(win)
        M.open_file(api.nvim_buf_get_name(a.buf))
      end)
    end,
  })
  -- second window with the explorer buffer (e.g. :split): close it again
  api.nvim_create_autocmd("WinEnter", {
    group = grp,
    callback = function()
      local win = api.nvim_get_current_win()
      if api.nvim_win_get_buf(win) == st.buf and st.win and win ~= st.win and api.nvim_win_is_valid(st.win) then
        vim.schedule(function()
          if api.nvim_win_is_valid(win) and #api.nvim_list_wins() > 1 then pcall(api.nvim_win_close, win, false) end
          if st.win and api.nvim_win_is_valid(st.win) then api.nvim_set_current_win(st.win) end
        end)
      end
    end,
  })
end

return M
