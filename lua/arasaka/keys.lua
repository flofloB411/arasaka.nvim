-- Keys, the SPC prompt and autocommands. Heavy modules load on first use.
local U = require("arasaka.util")
local M = {}

local function lazy(mod, fn, ...)
  local args = { ... }
  return function()
    return U.try(mod, function() return require(mod)[fn](unpack(args)) end)
  end
end

-- Keys outside the SPC prompt: { mode, key, action, description }. Everything else is a command
-- (lua/arasaka/commands.lua). Shown by :Keys and in :help arasaka-keys.
M.SPEC = {
  { "n", "<C-p>", lazy("arasaka.finder", "files"), "Find file" },
  { { "n", "i", "x" }, "<C-s>", "<Cmd>lua require('arasaka.smooth').save()<CR><Esc>", "Save" },
  { "n", "<S-h>", "<Cmd>bprevious<CR>", "Previous file" },
  { "n", "<S-l>", "<Cmd>bnext<CR>", "Next file" },
  { "n", "]h", lazy("arasaka.gitsigns", "jump", 1), "Next git change" },
  { "n", "[h", lazy("arasaka.gitsigns", "jump", -1), "Previous git change" },
  { "n", "gl", function() vim.diagnostic.open_float() end, "Show the problem of this line" },
  -- debugging (F keys as in other IDEs)
  { "n", "<F5>", function() require("arasaka.build").key("continue") end, "Debug: start / continue" },
  { "n", "<S-F5>", function() require("arasaka.build").key("stop") end, "Debug: stop" },
  { "n", "<F9>", lazy("arasaka.build", "toggle_breakpoint"), "Toggle breakpoint" },
  { "n", "<F10>", function() require("arasaka.build").key("over") end, "Debug: step over" },
  { "n", "<F11>", function() require("arasaka.build").key("step") end, "Debug: step into" },
  { "n", "<S-F11>", function() require("arasaka.build").key("finish") end, "Debug: step out" },
  -- editing
  { "n", "<A-j>", "<Cmd>execute 'move .+' . v:count1<CR>==", "Move line or selection down" },
  { "n", "<A-k>", "<Cmd>execute 'move .-' . (v:count1 + 1)<CR>==", "Move line or selection up" },
  { "x", "<A-j>", ":<C-u>execute \"'<,'>move '>+\" . v:count1<CR>gv=gv", "Move selection down" },
  { "x", "<A-k>", ":<C-u>execute \"'<,'>move '<-\" . (v:count1 + 1)<CR>gv=gv", "Move selection up" },
  { "x", "<", "<gv", "Indent left, keep selection" },
  { "x", ">", ">gv", "Indent right, keep selection" },
  { { "n", "x" }, "<C-_>", "gcc", "Toggle comment", remap = true, hidden = true }, -- Ctrl-/ in many terminals
  { { "n", "x" }, "<C-/>", "gcc", "Toggle comment", remap = true },
  { "n", "<C-Up>", "<Cmd>resize +2<CR>", "Window taller" },
  { "n", "<C-Down>", "<Cmd>resize -2<CR>", "Window shorter" },
  { "n", "<C-Left>", "<Cmd>vertical resize -2<CR>", "Window narrower" },
  { "n", "<C-Right>", "<Cmd>vertical resize +2<CR>", "Window wider" },
  { "n", "<Esc>", "<Cmd>nohlsearch<CR>", "Clear search highlight" },
  { "t", "<Esc><Esc>", "<C-\\><C-n>", "Leave terminal mode" },
}
for _, k in ipairs({ "h", "j", "k", "l" }) do
  M.SPEC[#M.SPEC + 1] = { "n", "<C-" .. k .. ">", "<C-w>" .. k, "Go to window " .. k }
end

local function disabled_set(o)
  local set = {}
  if type(o.keymaps) == "table" then
    for _, lhs in ipairs(o.keymaps.disable or {}) do
      set[lhs] = true
    end
  end
  return set
end

local function keymaps(o)
  if o.keymaps == false then return end
  local off = disabled_set(o)
  for _, k in ipairs(M.SPEC) do
    if not off[k[2]] then
      -- comment mapping in visual mode: "gc" instead of "gcc"
      local rhs = k[3]
      if rhs == "gcc" and (k[1] == "x" or type(k[1]) == "table") then
        vim.keymap.set("n", k[2], "gcc", { desc = k[4], remap = true, silent = true })
        vim.keymap.set("x", k[2], "gc", { desc = k[4], remap = true, silent = true })
      else
        vim.keymap.set(k[1], k[2], rhs, { desc = k[4], silent = true, remap = k.remap })
      end
    end
  end
  -- the SPC prompt (works like ":", knows the arasaka commands in lower case)
  if o.prompt_key then
    local C = function(visual)
      return function() require("arasaka.commands").prompt(visual) end
    end
    vim.keymap.set("n", o.prompt_key, C(false), { desc = "Command prompt" })
    vim.keymap.set("x", o.prompt_key, C(true), { desc = "Command prompt (with selection)" })
  end
  -- completion menu: Tab/S-Tab move; Enter accepts a selected item, otherwise bracket logic
  vim.keymap.set("i", "<Tab>", function() return vim.fn.pumvisible() == 1 and "<C-n>" or "<Tab>" end, { expr = true })
  vim.keymap.set(
    "i",
    "<S-Tab>",
    function() return vim.fn.pumvisible() == 1 and "<C-p>" or "<S-Tab>" end,
    { expr = true }
  )
  vim.keymap.set("i", "<CR>", function()
    if vim.fn.pumvisible() == 1 and vim.fn.complete_info({ "selected" }).selected ~= -1 then return "<C-y>" end
    local ap = package.loaded["arasaka.autopairs"]
    return ap and ap.cr() or "<CR>"
  end, { expr = true, replace_keycodes = true })
end

local function autocmds(o)
  local grp = vim.api.nvim_create_augroup("ArasakaCore", { clear = true })
  local au = function(ev, opts)
    opts.group = grp
    vim.api.nvim_create_autocmd(ev, opts)
  end

  au("StdinReadPre", { callback = function() vim.g.arasaka_stdin = true end })
  au("VimEnter", {
    once = true,
    callback = function()
      vim.g.arasaka_startup_ms = (vim.uv.hrtime() - vim.g.arasaka_t0) / 1e6
      if #vim.api.nvim_list_uis() > 0 then pcall(function() require("arasaka.projects").remember_start() end) end
      if not o.dashboard then return end
      local dash = require("arasaka.dashboard")
      if not dash.should_show() then return end
      local S = require("arasaka.settings")
      local sess = require("arasaka.session")
      if S.get("session_autoload") and sess.exists() then return sess.load() end
      U.try("Main menu", dash.open)
      require("arasaka.tour").maybe_first_run()
      if S.get("project_explorer") and require("arasaka.projects").is_project(vim.fn.getcwd()) and o.explorer then
        U.try("Explorer", function() require("arasaka.explorer").open({ mode = "side", focus = false }) end)
      end
    end,
  })
  -- remember the last normal window: explorer and finder open files there
  au("WinLeave", {
    callback = function()
      local w = vim.api.nvim_get_current_win()
      if U.is_normal_win(w) then U.last_win = w end
    end,
  })
  if o.explorer then
    -- folder as argument (nvim ~/Projects) or :e folder -> own explorer instead of netrw
    au("BufEnter", {
      callback = function(a)
        local name = vim.api.nvim_buf_get_name(a.buf)
        if name == "" or vim.bo[a.buf].buftype ~= "" or vim.fn.isdirectory(name) == 0 then return end
        local dir = vim.fn.fnamemodify(name, ":p")
        vim.schedule(function()
          if vim.v.vim_did_enter == 0 or #vim.fn.argv() > 0 and vim.fn.argv(0) == name then
            require("arasaka.cd").go(dir, true)
          end
          U.try("Explorer", function() require("arasaka.explorer").open({ path = dir, mode = "full" }) end)
          if vim.api.nvim_buf_is_valid(a.buf) and #vim.fn.win_findbuf(a.buf) == 0 then
            pcall(vim.api.nvim_buf_delete, a.buf, { force = true })
          end
        end)
      end,
    })
  end
  -- tree-sitter highlighting where parser and queries exist (C bundled, others from the system)
  local ts_ready = false
  au("FileType", {
    pattern = { "python", "sh", "bash", "c", "lua", "markdown" },
    callback = function(a)
      if not ts_ready then
        ts_ready = true -- load vim.treesitter only here (saves ~2 ms at startup)
        require("arasaka.qol").register_system_parsers()
      end
      pcall(vim.treesitter.start, a.buf)
    end,
  })
  au("BufWinEnter", {
    callback = function(a)
      local b = package.loaded["arasaka.build"]
      if b then b.on_buf_enter(a.buf) end
    end,
  })
  au("TextYankPost", { callback = function() vim.hl.on_yank({ higroup = "ArasakaYank", timeout = 160 }) end })
  au("FocusGained", {
    callback = function()
      if vim.o.buftype == "" then vim.cmd("silent! checktime") end
    end,
  })
  -- restore the last cursor position
  au("BufReadPost", {
    callback = function(a)
      local ft = vim.bo[a.buf].filetype
      if ft == "gitcommit" or ft == "gitrebase" then return end
      local m = vim.api.nvim_buf_get_mark(a.buf, '"')
      if m[1] > 1 and m[1] <= vim.api.nvim_buf_line_count(a.buf) then pcall(vim.api.nvim_win_set_cursor, 0, m) end
    end,
  })
end

function M.setup(o)
  o = o or require("arasaka.config").options
  keymaps(o)
  require("arasaka.commands").setup()
  if o.smooth ~= false then require("arasaka.smooth").setup() end
  require("arasaka.keyboard").setup()
  autocmds(o)
  require("arasaka.mru").setup()
  require("arasaka.qol").setup()
  if o.sessions then require("arasaka.session").setup() end
  if o.format then require("arasaka.format").setup() end
  if o.gitsigns then
    require("arasaka.gitsigns").setup()
    require("arasaka.git").setup_inline()
  end
  if o.rootguard then require("arasaka.rootguard").setup() end
  require("arasaka.mdtable").setup()
  if o.lsp then require("arasaka.lsp").setup() end
  if o.indent then require("arasaka.indent").setup() end
  if o.tabline then require("arasaka.tabline").setup() end
  if o.context_menu then require("arasaka.contextmenu").setup() end
  if o.autopairs then require("arasaka.autopairs").setup() end
  if o.lsp then require("arasaka.symbols").setup() end
end

return M
