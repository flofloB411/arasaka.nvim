-- Options for require("arasaka").setup(opts). Everything has a default; an empty call gives
-- the complete package. Single parts can be switched off with `false`.
local M = {}

M.defaults = {
  -- key that opens the command prompt (like ":", knows :Files as "files" or "f"); false = none
  prompt_key = "<Space>",
  -- set vim.g.mapleader (nil = leave it alone)
  leader = nil,
  -- sensible editor defaults (line numbers, undofile, smartcase, ...)
  editor_defaults = true,
  -- load the "arasaka" color scheme
  colorscheme = true,
  -- building blocks (true/false)
  statusline = true,
  tabline = true, -- file tabs at the top (only shown with two or more files)
  dashboard = true,
  explorer = true,
  panel = true, -- bottom panel (:Panel) with PROBLEMS and BUILD
  toasts = true,
  context_menu = true, -- right-click menu
  autopairs = true,
  lsp = true,
  format = true,
  gitsigns = true,
  indent = true,
  sessions = true,
  rootguard = true,
  smooth = true, -- friction guard: typo fixes, no "Press ENTER", no raw E-errors for everyday mistakes
  -- keys: true = all, false = none, { disable = { "<C-p>", ... } } = single ones off
  keymaps = true,
  -- start values for the settings menu (the user can change them in the menu)
  settings = {},
  -- additional or changed language servers (like vim.lsp.config)
  lsp_servers = {},
  -- optional helpers (off by default); if missing, the feature is skipped silently
  integrations = {
    dirfind = false, -- program: find folders by name for :Cd, e.g. "~/.local/bin/dirfind"
    dirindex = false, -- text file with one folder per line, e.g. "~/.cache/dirindex/dirs.txt"
    dirindex_service = false, -- systemd --user service that keeps the index fresh (shown by :checkhealth)
    zoxide = true, -- zoxide history for projects and folders (only if installed)
  },
  -- use tree-sitter parsers from the system when Neovim has none of its own
  treesitter_system_parsers = { "/usr/lib/tree_sitter", "/usr/local/lib/tree_sitter" },
}

M.options = vim.deepcopy(M.defaults)

function M.set(opts)
  M.options = vim.tbl_deep_extend("force", vim.deepcopy(M.defaults), opts or {})
  return M.options
end

-- path from integrations with ~ expanded; nil when switched off
function M.path(key)
  local v = M.options.integrations[key]
  if type(v) ~= "string" or v == "" then return nil end
  return vim.fn.expand(v)
end

function M.enabled(key) return M.options[key] ~= false end

return M
