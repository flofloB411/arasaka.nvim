-- Every feature is an Ex command (:Files, :Grep, :Run, ...). This table is the single source
-- for the commands themselves, the SPC prompt, :Commands and the generated help.
-- The SPC prompt works like ":" but knows these names in lower case, short aliases and
-- unique prefixes; anything else is passed on to Vim unchanged.
local U = require("arasaka.util")
local M = {}

local function lazy(mod, fn, ...)
  local args = { ... }
  return function() return require(mod)[fn](unpack(args)) end
end

-- text of the last visual selection (works for :'<,'>Cmd and the SPC prompt)
function M.selection()
  local ok, reg = pcall(vim.fn.getregion, vim.fn.getpos("'<"), vim.fn.getpos("'>"), { type = vim.fn.visualmode() })
  return ok and table.concat(reg, "\n") or ""
end

local function setting_keys()
  local S = require("arasaka.settings")
  local out = { "inlay", "zen" }
  for _, d in ipairs(S.DEFS) do
    if (d.type == "bool" or d.type == "enum") and S.available(d) then out[#out + 1] = d.key end
  end
  table.sort(out)
  return out
end

function M.toggle(key)
  if key == "zen" then return require("arasaka.qol").zen() end
  if key == "inlay" then
    local on = not vim.lsp.inlay_hint.is_enabled({ bufnr = 0 })
    vim.lsp.inlay_hint.enable(on, { bufnr = 0 })
    return U.info("Inlay hints: " .. (on and "on" or "off"))
  end
  local S = require("arasaka.settings")
  local d = S.by_key[key]
  if not d then return U.warn("Toggle: unknown setting '" .. tostring(key) .. "' (Tab lists all)") end
  if d.type == "bool" then
    S.set(key, not S.get(key))
    return U.info(d.label .. ": " .. (S.get(key) and "on" or "off"))
  end
  local ch, i = S.choices(d), 1
  for k, c in ipairs(ch) do
    if c == S.get(key) then i = k end
  end
  S.set(key, ch[i % #ch + 1])
  U.info(d.label .. ": " .. tostring(S.get(key)))
end

-- LSP action with a clear hint instead of "no client" errors
function M.lsp(action)
  if #vim.lsp.get_clients({ bufnr = 0 }) == 0 then
    return U.info(
      "No language server for this file (" .. (vim.bo.filetype ~= "" and vim.bo.filetype or "no type") .. ")"
    )
  end
  vim.lsp.buf[action]()
end

local function close_buffer(force)
  local b = vim.api.nvim_get_current_buf()
  if vim.bo[b].modified and not force then
    local c = vim.fn.confirm("Save changes to " .. vim.fn.expand("%:t") .. "?", "&Save\n&Discard\n&Cancel", 1)
    if c == 1 then
      vim.cmd("write")
    elseif c ~= 2 then
      return
    end
  end
  local listed = vim.tbl_filter(function(x) return vim.bo[x].buflisted and x ~= b end, vim.api.nvim_list_bufs())
  for _, w in ipairs(vim.fn.win_findbuf(b)) do
    vim.api.nvim_win_call(w, function()
      if #listed > 0 then
        local alt = vim.fn.bufnr("#")
        vim.cmd(alt > 0 and alt ~= b and vim.bo[alt].buflisted and "buffer #" or ("buffer " .. listed[1]))
      elseif require("arasaka.config").options.dashboard then
        require("arasaka.dashboard").open()
      else
        vim.cmd("enew")
      end
    end)
  end
  if vim.api.nvim_buf_is_valid(b) then pcall(vim.api.nvim_buf_delete, b, { force = true }) end
end

local function diff_with(other)
  local function go(o)
    if not o or o == "" then return end
    vim.cmd("packadd nvim.difftool")
    local cur = vim.fn.expand("%:p")
    require("difftool").open(cur, vim.fn.fnamemodify(vim.fn.expand(o), ":p"))
  end
  if other and other ~= "" then return go(other) end
  U.input({ prompt = "Compare with (file/folder): ", completion = "file" }, go)
end

local function words(list)
  return function(lead)
    return vim.tbl_filter(function(w) return vim.startswith(w, lead) end, list)
  end
end

-- { name, group, desc, run(a), opts }
-- run gets the table of nvim_create_user_command (a.args, a.bang, a.range, a.line1, a.line2)
M.LIST = {
  -- Files
  { "Files", "Files", "Find a file in the project", lazy("arasaka.finder", "files") },
  { "Recent", "Files", "Recently opened files", lazy("arasaka.finder", "mru") },
  { "Buffers", "Files", "Switch between open files", lazy("arasaka.finder", "buffers") },
  { "Projects", "Files", "Open a project (remembered, zoxide, git)", lazy("arasaka.finder", "projects") },
  { "Dirs", "Files", "Jump to a folder", lazy("arasaka.finder", "dirs") },
  {
    "Explorer",
    "Files",
    "File explorer (side panel; ! = full window)",
    function(a)
      if a.args == "" and not a.bang then return require("arasaka.explorer").toggle() end
      require("arasaka.explorer").open({ path = a.args ~= "" and a.args or nil, mode = a.bang and "full" or "side" })
    end,
    { nargs = "?", bang = true, complete = "dir" },
  },
  { "Reveal", "Files", "Show the current file in the explorer", lazy("arasaka.explorer", "reveal") },
  { "NewFile", "Files", "Create a file (folders are created too)", lazy("arasaka.qol", "new_file") },
  { "RenameFile", "Files", "Rename the current file", lazy("arasaka.qol", "rename_file") },
  { "DeleteFile", "Files", "Move the current file to the trash", lazy("arasaka.qol", "delete_file") },
  { "CopyPath", "Files", "Copy the path of the current file", lazy("arasaka.qol", "copy_path") },
  { "Config", "Files", "Open your Neovim configuration", lazy("arasaka.qol", "open_config") },
  { "Menu", "Files", "Main menu", lazy("arasaka.dashboard", "open") },
  { "Cd", "Files", "Change folder by name (also :cd name)", false },
  -- Search
  {
    "Grep",
    "Search",
    "Search text in the project (with a selection: search it)",
    function(a)
      local F = require("arasaka.finder")
      if a.args ~= "" then return F.grep(a.args) end
      if a.range > 0 then return F.grep(vim.trim(M.selection())) end
      F.grep()
    end,
    { nargs = "*", range = true },
  },
  { "GrepWord", "Search", "Search the word under the cursor", lazy("arasaka.finder", "grep_word") },
  {
    "Replace",
    "Search",
    "Search and replace in the project (file = current file only)",
    function(a)
      local R = require("arasaka.replace")
      if a.args == "file" then return R.buffer() end
      R.project(a.args ~= "" and a.args or nil)
    end,
    { nargs = "?", complete = words({ "file" }) },
  },
  {
    "Symbols",
    "Search",
    "Functions, classes, ... of the file (project = whole project)",
    function(a) require("arasaka.symbols")[a.args == "project" and "workspace" or "document"]() end,
    { nargs = "?", complete = words({ "project" }) },
  },
  { "Todos", "Search", "TODO / FIXME / HACK in the project", lazy("arasaka.replace", "todos") },
  { "HelpFind", "Search", "Search all help topics", lazy("arasaka.finder", "help") },
  -- Code
  { "Run", "Code", "Run the program (builds first)", lazy("arasaka.build", "run") },
  { "Build", "Code", "Build (CMake, make, cargo, single file)", lazy("arasaka.build", "build") },
  { "Check", "Code", "Lint (ruff, shellcheck, clang-tidy)", lazy("arasaka.build", "check") },
  { "Test", "Code", "Run tests (ctest, pytest, cargo)", lazy("arasaka.build", "test") },
  { "Debug", "Code", "Debug (gdb, pdb); F5 F9 F10 F11", lazy("arasaka.build", "debug") },
  { "Args", "Code", "Program arguments for :Run", lazy("arasaka.build", "set_args") },
  { "Target", "Code", "Choose the program to run", lazy("arasaka.build", "choose_target") },
  { "Configure", "Code", "Re-run CMake configure", lazy("arasaka.build", "configure") },
  { "BuildLog", "Code", "Show the last build output", lazy("arasaka.build", "show_log") },
  { "Clean", "Code", "Remove build output", lazy("arasaka.build", "clean") },
  { "Valgrind", "Code", "Run under valgrind", lazy("arasaka.build", "valgrind") },
  { "NewProject", "Code", "New project from a template (C++, C, Python)", lazy("arasaka.templates", "new") },
  {
    "Diagnostics",
    "Code",
    "Problems of the file (all = every file)",
    function(a)
      if a.args == "all" then return vim.diagnostic.setqflist({ title = "Diagnostics" }) end
      vim.diagnostic.setloclist({ title = "Diagnostics" })
    end,
    { nargs = "?", complete = words({ "all" }) },
  },
  {
    "DiffWith",
    "Code",
    "Compare with another file or folder",
    function(a) diff_with(a.args) end,
    { nargs = "?", complete = "file" },
  },
  { "Format", "Code", "Format the file (stylua, ruff, clang-format, shfmt or the language server)", false },
  { "Rename", "Code", "Rename the symbol under the cursor in the project (LSP)", function() M.lsp("rename") end },
  { "CodeAction", "Code", "Fixes and refactorings at the cursor (LSP)", function() M.lsp("code_action") end },
  { "Indent", "Code", "Detect or set the indentation (2, 4, 8, tab)", false },
  { "TableFormat", "Code", "Align the Markdown table under the cursor", false },
  { "Repl", "Code", "Interactive interpreter (Python, Lua, shell)", lazy("arasaka.repl", "toggle") },
  {
    "ReplSend",
    "Code",
    "Send line / selection (file = whole file) to the REPL",
    function(a)
      local R = require("arasaka.repl")
      if a.args == "file" then return R.send_file() end
      if a.range > 0 then
        return R.send(table.concat(vim.api.nvim_buf_get_lines(0, a.line1 - 1, a.line2, false), "\n"))
      end
      R.send_line()
    end,
    { nargs = "?", range = true, complete = words({ "file" }) },
  },
  { "Terminal", "Code", "Floating terminal (toggle)", lazy("arasaka.term", "toggle_shell") },
  -- Git
  { "Lazygit", "Git", "Open lazygit", lazy("arasaka.term", "lazygit") },
  { "Blame", "Git", "Who changed this line and when", lazy("arasaka.git", "blame_line") },
  {
    "Hunk",
    "Git",
    "Change under the cursor: preview, stage or reset",
    function(a)
      local act = ({ preview = "preview_hunk", stage = "stage_hunk", reset = "reset_hunk" })[a.args ~= "" and a.args or "preview"]
      if not act then return U.warn("Hunk: preview, stage or reset") end
      require("arasaka.git")[act]()
    end,
    { nargs = "?", complete = words({ "preview", "stage", "reset" }) },
  },
  { "Diff", "Git", "Diff of the file against HEAD", lazy("arasaka.git", "diff_file") },
  { "Log", "Git", "History of the file", lazy("arasaka.git", "log_file") },
  -- Buffers / session
  {
    "Close",
    "Buffers",
    "Close the file, keep the window (! = discard changes)",
    function(a) close_buffer(a.bang) end,
    { bang = true },
  },
  { "CloseOthers", "Buffers", "Close all other files", lazy("arasaka.qol", "close_other_buffers") },
  {
    "SessionSave",
    "Buffers",
    "Save open files and windows for this folder",
    function()
      local f = require("arasaka.session").save(true)
      if f then return U.info("Session saved: " .. U.short(f)) end
      U.warn("Nothing to save (no files open)")
    end,
  },
  { "SessionLoad", "Buffers", "Restore the session of this folder", lazy("arasaka.session", "load") },
  { "SudoWrite", "Buffers", "Save a root-owned file with sudo", lazy("arasaka.rootguard", "sudo_write") },
  -- Interface
  {
    "Settings",
    "Interface",
    "All settings (tools = tool check)",
    function(a) require("arasaka.settings").open(a.args == "tools" and "tools" or nil) end,
    { nargs = "?", complete = words({ "tools" }) },
  },
  {
    "Toggle",
    "Interface",
    "Switch a setting on/off (wrap, spell, tabline, ...)",
    function(a) M.toggle(a.args) end,
    { nargs = 1, complete = function(lead) return words(setting_keys())(lead) end },
  },
  {
    "Panel",
    "Interface",
    "Bottom panel: problems, build output (on/off/toggle)",
    function(a) require("arasaka.panel").command(a.args) end,
    {
      nargs = "?",
      complete = function(lead) return words(require("arasaka.panel").complete())(lead) end,
    },
  },
  { "View", "Interface", "Reading view for Markdown and text (toggle)", lazy("arasaka.qol", "view") },
  { "Zen", "Interface", "Distraction-free writing (toggle)", lazy("arasaka.qol", "zen") },
  { "Commands", "Interface", "List of all commands", lazy("arasaka.palette", "open") },
  { "Keys", "Interface", "Key reference", lazy("arasaka.keyhelp", "show") },
  {
    "Keyboard",
    "Interface",
    "Keyboard layout, drawn keyboard and key tester",
    function() require("arasaka.settings").open("keyboard") end,
  },
  { "Tour", "Interface", "The introduction from the first start", lazy("arasaka.tour", "open") },
  { "Messages", "Interface", "Recent notifications", lazy("arasaka.toast", "history_view") },
  {
    "Undotree",
    "Interface",
    "Undo history as a tree",
    function()
      vim.cmd("packadd nvim.undotree")
      require("undotree").open()
    end,
  },
}

M.GROUP_ORDER = { "Files", "Search", "Code", "Git", "Buffers", "Interface" }

-- short words for the SPC prompt (SPC f Enter = :Files). Only letters whose Vim meaning is
-- rarely typed by hand; e, s, b, w, q ... keep their Vim meaning.
M.ALIASES = {
  f = "Files",
  g = "Grep",
  r = "Run",
  p = "Projects",
  t = "Terminal",
  c = "Commands",
  m = "Menu",
  h = "help", -- SPC h alone opens :help arasaka
  ["?"] = "Commands",
  -- the LazyVim words (<leader>ff …), so muscle memory from there works: SPC ff Enter
  ff = "Files",
  fr = "Recent",
  fb = "Buffers",
  fn = "NewFile",
  fe = "Explorer",
  fp = "Projects",
  fc = "Config",
  ft = "Terminal",
  [","] = "Buffers",
  ["/"] = "Grep",
  sg = "Grep",
  sw = "GrepWord",
  ss = "Symbols",
  sS = "Symbols project",
  sk = "Keys",
  sh = "HelpFind",
  sd = "Diagnostics",
  sD = "Diagnostics all",
  sr = "Replace",
  st = "Todos",
  sC = "Commands",
  bb = "buffer #",
  bd = "Close",
  bD = "Close!",
  bo = "CloseOthers",
  ca = "CodeAction",
  cr = "Rename",
  cf = "Format",
  gg = "Lazygit",
  gb = "Blame",
  gd = "Diff",
  gl = "Log",
  ghs = "Hunk stage",
  ghr = "Hunk reset",
  ghp = "Hunk preview",
  qq = "confirm qa",
  qs = "SessionLoad",
  qS = "SessionSave",
}
-- u + toggle letter (SPC uw = wrap), the same letters as the toggle key (ü/\); a real Vim
-- command of the same name wins (SPC up stays :update)
for _, t in ipairs(require("arasaka.keyboard").TOGGLES) do
  local w = "u" .. t[1]
  if not pcall(vim.api.nvim_parse_cmd, w, {}) then
    M.ALIASES[w] = ("lua require('arasaka.keyboard').toggle(%q)"):format(t[1])
  end
end

M.by_name = {}
for _, c in ipairs(M.LIST) do
  M.by_name[c[1]] = c
end

-- Resolve the first word of a prompt line. Order: alias, own command (any case), Vim
-- command written out in full (set, help, ...), unique prefix of an own command.
-- Returns the command name, or nil plus the list of own commands the prefix fits.
function M.resolve(word)
  local bang = word:match("!$") and "!" or ""
  local w = word:gsub("!$", "")
  local lw = w:lower()
  if M.ALIASES[w] then return M.ALIASES[w] .. bang, true end
  for name in pairs(M.by_name) do
    if name:lower() == lw then return name .. bang, true end
  end
  if w:match("^%a+$") and vim.fn.exists(":" .. w) == 2 then return w .. bang, false end
  local hits = {}
  for name in pairs(M.by_name) do
    if vim.startswith(name:lower(), lw) then hits[#hits + 1] = name end
  end
  if #hits == 1 and #lw >= 2 then return hits[1] .. bang, true end
  table.sort(hits)
  return nil, hits
end

-- Tab completion inside the prompt: command names first, then the command's own arguments.
-- input() replaces the whole line with the chosen item, so items are complete lines.
function M.complete(_, line)
  local first = line:match("^%s*(%S*)$")
  if first then
    local out = {}
    for _, c in ipairs(M.LIST) do
      local n = c[1]:lower()
      if vim.startswith(n, first:lower()) then out[#out + 1] = n end
    end
    table.sort(out)
    return out
  end
  local word, rest = line:match("^%s*(%S+)%s+(.*)$")
  local name = M.resolve(word or "")
  if not name then return {} end
  local ok, res = pcall(vim.fn.getcompletion, name .. " " .. rest, "cmdline")
  if not ok then return {} end
  local head = line:match("^(.*%s)%S*$") or ""
  return vim.tbl_map(function(x) return head .. x end, res)
end

-- run one prompt line; visual = called from visual mode (own commands get the selection as range)
function M.execute(line, visual)
  line = vim.trim(line or "")
  if line == "" then return end
  local word, rest = line:match("^(%S+)%s*(.*)$")
  local name, own = M.resolve(word)
  if not name and #own > 1 and #word >= 2 then
    return U.warn("'" .. word .. "' could mean: " .. table.concat(own, ", "))
  end
  if not name then
    -- not ours: hand the whole line to Vim (w, q, e file, s/a/b/, 12, ...) through the friction guard
    return require("arasaka.smooth").run(line)
  end
  if name == "help" and rest == "" then rest = "arasaka" end
  local def = own and M.by_name[(name:gsub("!$", ""))]
  local range = visual and def and def[5] and def[5].range and "'<,'>" or ""
  local cmd = range .. name .. (rest ~= "" and (" " .. rest) or "")
  local ok, err = pcall(vim.cmd, cmd)
  if not ok then U.fail(name, err) end
end

-- the SPC prompt itself: Vim's own input line with history and Tab completion
function M.prompt(visual)
  if visual then vim.api.nvim_feedkeys(vim.keycode("<Esc>"), "nx", false) end
  vim.cmd("echohl ArasakaPrompt")
  local ok, line = pcall(vim.fn.input, {
    prompt = "› ",
    completion = "customlist,v:lua.require'arasaka.commands'.complete_list",
    cancelreturn = "",
  })
  vim.cmd("echohl None")
  if ok then M.execute(line, visual) end
end

function M.complete_list(lead, line) return M.complete(lead, line) end

local function define(c)
  local name, desc, run, opts = c[1], c[3], c[4], c[5] or {}
  -- run = false: the command is defined by its own module and only listed here
  if not run then return end
  local o = vim.tbl_extend("force", { desc = desc }, opts)
  vim.api.nvim_create_user_command(name, function(a) U.try(name, run, a) end, o)
end

-- Termdebug defines :Run (and others) without "!" and deletes them when it ends.
-- release() hands our command over while gdb runs, restore() puts it back afterwards.
function M.release(names)
  for _, n in ipairs(names) do
    if M.by_name[n] then pcall(vim.api.nvim_del_user_command, n) end
  end
end

function M.restore(names)
  for _, n in ipairs(names) do
    if M.by_name[n] and vim.fn.exists(":" .. n) ~= 2 then define(M.by_name[n]) end
  end
end

function M.setup()
  for _, c in ipairs(M.LIST) do
    define(c)
  end
end

return M
