-- Finder without plugins: fd/rg/fzf in the floating terminal, preview with bat, Arasaka colours.
local U = require("arasaka.util")
local M = {}

local COLORS = table.concat({
  "fg:#dedee5",
  "bg:-1",
  "hl:#ff4a4a",
  "fg+:#ffffff",
  "bg+:#4a1419",
  "hl+:#ff4a4a",
  "gutter:-1",
  "info:#54e0cb",
  "prompt:#d61f26",
  "pointer:#ff4a4a",
  "marker:#ff7a18",
  "spinner:#54e0cb",
  "header:#80808b",
  "border:#4a4a54",
  "separator:#2e2e36",
  "scrollbar:#d61f26",
  "query:#dedee5",
}, ",")

local function have(bin) return vim.fn.executable(bin) == 1 end
local q = vim.fn.shellescape

local function preview_file()
  if have("bat") then return "bat --color=always --style=numbers,changes --line-range=:300 {}" end
  return "head -300 {}"
end

-- core: source (shell command) or input (list of lines) -> fzf -> on_select(lines)
function M.fzf(o)
  if not have("fzf") then return U.err("fzf is missing (package: fzf)") end
  local out = vim.fn.tempname()
  local args = {
    "fzf",
    "--ansi",
    "--layout=reverse",
    "--info=inline-right",
    "--border=none",
    "--prompt=" .. (o.prompt or "荒坂") .. " // ",
    "--pointer=▶",
    "--marker=●",
    "--color=" .. COLORS,
    "--preview-window=right,55%,border-left",
  }
  vim.list_extend(args, o.args or {})
  local cmd = table.concat(vim.tbl_map(q, args), " ")
  local infile
  if o.input then
    infile = vim.fn.tempname()
    vim.fn.writefile(o.input, infile)
    cmd = cmd .. " < " .. q(infile)
  elseif o.source then
    cmd = o.source .. " | " .. cmd
  end
  cmd = cmd .. " > " .. q(out)
  require("arasaka.term").open({ "sh", "-c", cmd }, {
    title = o.title or "SEARCH",
    width = 0.9,
    height = 0.85,
    cwd = o.cwd,
    env = { BAT_THEME = "ansi", FZF_DEFAULT_OPTS = "" },
    on_exit = function(code)
      local lines = vim.fn.filereadable(out) == 1 and vim.fn.readfile(out) or {}
      os.remove(out)
      if infile then os.remove(infile) end
      if code == 0 and #lines > 0 then o.on_select(lines) end
    end,
  })
end

local function edit(path, line, col)
  local ok, err = pcall(vim.cmd, "edit " .. vim.fn.fnameescape(path))
  if not ok then return U.fail("Open", err) end
  if line then pcall(vim.api.nvim_win_set_cursor, 0, { line, math.max(0, (col or 1) - 1) }) end
end

-- open finder results in a normal window (not in the explorer or a float)
local function to_normal_win()
  local cur = vim.api.nvim_get_current_win()
  if U.is_normal_win(cur) then return end
  if U.last_win and U.is_normal_win(U.last_win) then return vim.api.nvim_set_current_win(U.last_win) end
  for _, w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    if U.is_normal_win(w) then return vim.api.nvim_set_current_win(w) end
  end
end

function M.files()
  local src
  if have("fd") then
    src = "fd --type f --hidden --follow --exclude .git --strip-cwd-prefix --color=never"
  elseif have("rg") then
    src = "rg --files --hidden -g '!.git'"
  else
    src = "find . -type f -not -path '*/.git/*'"
  end
  M.fzf({
    title = "FIND FILE // " .. U.short(vim.fn.getcwd(), 50),
    prompt = "file",
    source = src,
    args = { "--multi", "--preview=" .. preview_file() },
    on_select = function(lines)
      to_normal_win()
      for _, l in ipairs(lines) do
        edit(l)
      end
    end,
  })
end

function M.grep(query)
  if not have("rg") then return U.err("ripgrep is missing (package: ripgrep)") end
  local rg = "rg --column --line-number --no-heading --color=always --smart-case --hidden -g '!.git' -- {q} || true"
  local prev = have("bat") and "bat --color=always --style=numbers --highlight-line {2} {1}" or "sed -n '1,200p' {1}"
  M.fzf({
    title = "SEARCH TEXT // " .. U.short(vim.fn.getcwd(), 50),
    prompt = "text",
    args = {
      "--disabled",
      "--delimiter=:",
      "--bind=start:reload:" .. rg,
      "--bind=change:reload:sleep 0.08; " .. rg,
      "--preview=" .. prev,
      "--preview-window=right,55%,border-left,+{2}-/2",
      query and query ~= "" and ("--query=" .. query) or nil,
    },
    input = {},
    on_select = function(lines)
      local f, l, c = lines[1]:match("^(.-):(%d+):(%d+):")
      if f then
        to_normal_win()
        edit(f, tonumber(l), tonumber(c))
      end
    end,
  })
end

-- search the word under the cursor / the selection in the project
function M.grep_word()
  local w = vim.fn.expand("<cword>")
  M.grep(w ~= "" and w or nil)
end

function M.grep_selection()
  local ok, reg = pcall(vim.fn.getregion, vim.fn.getpos("v"), vim.fn.getpos("."), { type = vim.fn.mode() })
  if vim.fn.mode():match("[vV\22]") then vim.api.nvim_feedkeys(vim.keycode("<Esc>"), "nx", false) end
  local text = ok and reg[1] or ""
  M.grep(vim.trim(text))
end

-- search help topics (all :help tags including arasaka)
function M.help()
  local tags, seen = {}, {}
  for _, f in ipairs(vim.api.nvim_get_runtime_file("doc/tags", true)) do
    for _, l in ipairs(vim.fn.readfile(f)) do
      local t = l:match("^([^\t]+)\t")
      if t and not seen[t] then
        seen[t] = true
        tags[#tags + 1] = t
      end
    end
  end
  if #tags == 0 then return U.warn("No help topics found") end
  M.fzf({
    title = "HELP",
    prompt = "help",
    input = tags,
    args = { "--tiebreak=length,index" },
    on_select = function(lines) pcall(vim.cmd.help, lines[1]) end,
  })
end

function M.buffers()
  local list = {}
  for _, b in ipairs(vim.api.nvim_list_bufs()) do
    if vim.bo[b].buflisted and vim.api.nvim_buf_get_name(b) ~= "" then
      list[#list + 1] = vim.fn.fnamemodify(vim.api.nvim_buf_get_name(b), ":~:.")
    end
  end
  if #list == 0 then return U.warn("No open files") end
  M.fzf({
    title = "BUFFERS",
    prompt = "buffers",
    input = list,
    args = { "--preview=" .. preview_file() },
    on_select = function(lines)
      to_normal_win()
      vim.cmd("buffer " .. vim.fn.fnameescape(vim.fn.expand(lines[1])))
    end,
  })
end

function M.mru()
  local list = vim.tbl_map(
    function(p) return p .. "\t" .. vim.fn.fnamemodify(p, ":~") end,
    require("arasaka.mru").list()
  )
  if #list == 0 then return U.warn("No recently opened files yet") end
  M.fzf({
    title = "RECENT FILES",
    prompt = "recent",
    input = list,
    args = { "--tiebreak=index", "--delimiter=\t", "--with-nth=2", "--preview=" .. preview_file():gsub("{}", "{1}") },
    on_select = function(lines)
      to_normal_win()
      edit(lines[1]:match("^([^\t]+)"))
    end,
  })
end

local function dir_preview()
  if have("eza") then return "eza -1 --icons=always --color=always --group-directories-first {}" end
  return "ls -1 --color=always {}"
end

-- folders: zoxide list first, then git repos, then the whole index
local function dir_list(with_index)
  local P = require("arasaka.projects")
  local seen, out = {}, {}
  local function add(p)
    if p and not seen[p] then
      seen[p] = true
      out[#out + 1] = p
    end
  end
  for _, r in ipairs(P.recent()) do
    add(r.path)
  end
  if have("zoxide") and require("arasaka.config").options.integrations.zoxide ~= false then
    local r = vim.system({ "zoxide", "query", "-l" }, { text = true }):wait(2000)
    for l in (r.stdout or ""):gmatch("[^\n]+") do
      add(l)
    end
  end
  for _, p in ipairs(P.cached_repos()) do
    add(p)
  end
  if with_index then
    local data = U.read_file(P.index)
    for l in (data or ""):gmatch("[^\n]+") do
      add(l)
    end
  end
  -- field 1 absolute (preview/choice), field 2 short with ~ (display)
  return vim.tbl_map(function(p) return p .. "\t" .. vim.fn.fnamemodify(p, ":~") end, out)
end

local function pick_dir(title, with_index)
  local list = dir_list(with_index)
  if #list == 0 then return U.warn("No folders found – start nvim in a project folder to remember it") end
  M.fzf({
    title = title,
    prompt = "folder",
    input = list,
    args = {
      "--tiebreak=index",
      "--scheme=path",
      "--delimiter=\t",
      "--with-nth=2",
      "--preview=" .. dir_preview():gsub("{}", "{1}"),
    },
    on_select = function(lines)
      local dir = lines[1]:match("^([^\t]+)")
      if not (dir and U.is_dir(dir)) then return U.err("Folder is missing: " .. lines[1]) end
      require("arasaka.projects").open(dir)
    end,
  })
end

function M.dirs() pick_dir("FOLDERS", true) end
function M.projects() pick_dir("PROJECTS", false) end

return M
