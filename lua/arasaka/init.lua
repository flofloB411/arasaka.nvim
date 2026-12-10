-- arasaka.nvim – a complete editor in the Arasaka look (Neovim >= 0.12, no third-party plugins).
--   require("arasaka").setup()            -- everything with defaults
--   require("arasaka").setup({ tabline = false, prompt_key = "<C-Space>" })
-- options: lua/arasaka/config.lua, manual: :help arasaka
local M = {}

M.version = "2.2.0"
local done = false

local function check_version()
  if vim.fn.has("nvim-0.12") == 1 then return true end
  vim.api.nvim_echo(
    { { "arasaka.nvim needs Neovim >= 0.12 (found: " .. tostring(vim.version()) .. ")", "ErrorMsg" } },
    true,
    {}
  )
  return false
end

-- messages as toasts; without a UI (scripts) the built-in vim.notify stays
local function install_notify()
  local builtin = vim.notify
  vim.notify = function(msg, level, opts)
    if vim.g.arasaka_toasts == false then return builtin(msg, level, opts) end
    local ok, toast = pcall(require, "arasaka.toast")
    if not ok then return builtin(msg, level, opts) end
    return toast.notify(msg, level, opts, builtin)
  end
end

-- select lists as floats, once a UI exists
local function install_select()
  vim.api.nvim_create_autocmd("UIEnter", {
    once = true,
    callback = function()
      vim.ui.select = function(items, o, cb) return require("arasaka.ui").select(items, o, cb) end
    end,
  })
end

function M.setup(opts)
  if done then return M end
  done = true
  if not check_version() then return M end
  vim.g.arasaka_t0 = vim.g.arasaka_t0 or vim.uv.hrtime()
  local C = require("arasaka.config")
  local o = C.set(opts)

  if o.leader then
    vim.g.mapleader = o.leader
    if vim.g.maplocalleader == nil then vim.g.maplocalleader = "\\" end
  end
  if o.explorer then
    vim.g.loaded_netrw, vim.g.loaded_netrwPlugin = 1, 1
  end
  if o.editor_defaults then require("arasaka.options").apply() end
  if o.toasts then install_notify() end
  install_select()

  require("arasaka.settings").setup(o.settings or {})
  if o.colorscheme then vim.cmd.colorscheme("arasaka") end
  if o.statusline then require("arasaka.statusline").setup() end
  require("arasaka.cd").setup()
  require("arasaka.keys").setup(o)
  return M
end

-- for :checkhealth and tests
function M.is_setup() return done end

return M
