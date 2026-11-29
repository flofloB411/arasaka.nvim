-- :checkhealth arasaka – version, setup, external programs, language servers, data folder.
local M = {}
-- without these, finder/search/git do not work; everything else is optional per language
local CORE = { fd = true, rg = true, fzf = true, git = true }

function M.check()
  local h = vim.health
  local A = require("arasaka")
  local U = require("arasaka.util")

  h.start("arasaka.nvim " .. A.version)
  if vim.fn.has("nvim-0.12") == 1 then
    h.ok("Neovim " .. tostring(vim.version()))
  else
    h.error("Neovim >= 0.12 needed, found: " .. tostring(vim.version()))
  end
  if A.is_setup() then
    h.ok("setup() was called")
  else
    h.warn("setup() was not called", { 'In init.lua: require("arasaka").setup()' })
  end
  if vim.g.colors_name == "arasaka" then
    h.ok("color scheme arasaka active")
  else
    h.info("color scheme: " .. tostring(vim.g.colors_name))
  end
  if vim.o.termguicolors then
    h.ok("termguicolors on (24-bit colors)")
  else
    h.warn("termguicolors off – colors will be inaccurate")
  end

  -- a Nerd Font cannot be detected; a hint is enough
  h.info("Icons need a Nerd Font in the terminal (e.g. JetBrainsMono Nerd Font)")

  h.start("External programs")
  local rows, missing = require("arasaka.tools").check()
  for _, r in ipairs(rows) do
    if r.path then
      h.ok(("%s – %s"):format(r.bin, r.use))
    elseif CORE[r.bin] then
      h.warn(("%s missing – %s"):format(r.bin, r.use), { "package: " .. r.pkg })
    else
      h.info(("%s missing (optional) – %s"):format(r.bin, r.use))
    end
  end
  local cmd, manual = require("arasaka.tools").install_cmd(missing)
  if cmd then h.info("All missing at once: " .. cmd) end
  if manual and #manual > 0 then
    h.info("Not in the package archive, install yourself (e.g. npm, cargo, releases): " .. table.concat(manual, " "))
  end

  h.start("Language servers")
  local active = vim.lsp.get_clients()
  if #active == 0 then
    h.info("No language server running (starts when a matching file is opened)")
  else
    for _, c in ipairs(active) do
      h.ok(("%s running (id %d, root %s)"):format(c.name, c.id, c.root_dir or "-"))
    end
  end

  h.start("Data")
  local ok = pcall(vim.fn.mkdir, U.data, "p")
  if ok and vim.fn.filewritable(U.data) == 2 then
    h.ok("data folder writable: " .. U.data)
  else
    h.error("data folder not writable: " .. U.data)
  end
  local n = vim.tbl_count(require("arasaka.projects").history())
  h.info(("%d projects remembered, %d recent files"):format(n, #require("arasaka.mru").list()))

  -- optional folder index (integrations); only shown when configured
  local C = require("arasaka.config")
  local idx, svc = C.path("dirindex"), C.options.integrations.dirindex_service
  if idx or svc then
    h.start("Folder index (optional)")
    if idx then
      local count = require("arasaka.projects").index_count()
      if count and count > 0 then
        h.ok(("%s: %d folders"):format(U.short(idx), count))
      else
        h.warn("index file empty or missing: " .. U.short(idx))
      end
    end
    if type(svc) == "string" and svc ~= "" then
      local r = vim.system({ "systemctl", "--user", "is-active", svc }, { text = true }):wait(2000)
      local state = vim.trim(r.stdout or "")
      if state == "active" then
        h.ok("service " .. svc .. " active")
      else
        h.warn(("service %s: %s"):format(svc, state ~= "" and state or "unknown"))
      end
    end
  end
end

return M
