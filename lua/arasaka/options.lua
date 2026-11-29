-- Editor defaults (switch off with setup({ editor_defaults = false })).
-- Values managed by the settings menu (line numbers, wrap, ...) are set by settings.lua.
local M = {}

function M.apply()
  local o = vim.o
  o.signcolumn = "yes"
  o.ignorecase = true
  o.smartcase = true
  o.undofile = true
  o.splitright = true
  o.splitbelow = true
  o.updatetime = 250
  o.timeoutlen = 500
  o.pumheight = 12
  o.winborder = "single"
  o.listchars = "tab:│ ,trail:·,nbsp:␣"
  o.fillchars = "eob: ,vert:│,fold: ,foldopen:▾,foldclose:▸,foldsep: "
  o.wildoptions = "pum,fuzzy"
  o.confirm = true -- ask instead of error "E37" when closing unsaved files
  o.virtualedit = "block"
  o.inccommand = "split" -- :s shows the replacements live
  o.smoothscroll = true
  o.foldlevelstart = 99 -- start with folds open
  o.shortmess = o.shortmess .. "IcC"
  o.jumpoptions = "stack,view"
  o.diffopt = "internal,filler,closeoff,linematch:60,algorithm:histogram"

  vim.diagnostic.config({
    severity_sort = true,
    virtual_text = { prefix = "●", spacing = 2 },
    float = { border = "single", source = "if_many" },
    signs = {
      text = {
        [vim.diagnostic.severity.ERROR] = "✘",
        [vim.diagnostic.severity.WARN] = "▲",
        [vim.diagnostic.severity.INFO] = "●",
        [vim.diagnostic.severity.HINT] = "◆",
      },
    },
  })
end

return M
