-- Minimal configuration for the tests: only this repo, isolated XDG folders (scripts/test.sh).
-- ARASAKA_INTEGRATIONS=1 switches on the optional folder index helpers (when present on this machine).
local root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h")
vim.opt.rtp:prepend(root)
vim.g.arasaka_t0 = vim.uv.hrtime()
local opts = {}
if os.getenv("ARASAKA_INTEGRATIONS") == "1" then
  opts.integrations = {
    dirfind = "~/.local/bin/dirfind",
    dirindex = "~/.cache/dirindex/dirs.txt",
    dirindex_service = "dirindex",
  }
end
-- ARASAKA_TOUR=0: no introduction at the first start (tests that drive the main menu)
-- ARASAKA_PROJECT_EXPLORER=1: open the explorer at startup in project folders (default off)
opts.settings = {}
if os.getenv("ARASAKA_TOUR") == "0" then opts.settings.tour = false end
if os.getenv("ARASAKA_PROJECT_EXPLORER") == "1" then opts.settings.project_explorer = true end
require("arasaka").setup(opts)
