-- Language servers via vim.lsp.config/enable (0.11+), built-in completion,
-- progress as a bar in the status line. Set up when the first file is opened.
local M = { progress = {} }
local done_setup = false

local function exe(bin) return vim.fn.executable(bin) == 1 end

local SERVERS = {
  clangd = {
    cmd = { "clangd", "--background-index", "--clang-tidy", "--header-insertion=never" },
    filetypes = { "c", "cpp", "objc", "objcpp", "cuda" },
    root_markers = { "compile_commands.json", "compile_flags.txt", ".clangd", "CMakeLists.txt", "Makefile", ".git" },
  },
  pyright = {
    cmd = { "pyright-langserver", "--stdio" },
    filetypes = { "python" },
    root_markers = {
      "pyproject.toml",
      "setup.py",
      "setup.cfg",
      "requirements.txt",
      "Pipfile",
      "pyrightconfig.json",
      ".git",
    },
    settings = {
      python = {
        analysis = { autoSearchPaths = true, useLibraryCodeForTypes = true, diagnosticMode = "openFilesOnly" },
      },
    },
    -- .venv in the project: otherwise pyright cannot find the packages
    before_init = function(_, config)
      local root = config.root_dir
      if root and vim.uv.fs_stat(root .. "/.venv/bin/python") then
        config.settings.python.pythonPath = root .. "/.venv/bin/python"
      end
    end,
  },
  ruff = {
    cmd = { "ruff", "server" },
    filetypes = { "python" },
    root_markers = { "pyproject.toml", "ruff.toml", ".ruff.toml", ".git" },
  },
  lua_ls = {
    cmd = { "lua-language-server" },
    filetypes = { "lua" },
    root_markers = { ".luarc.json", ".luarc.jsonc", "stylua.toml", ".stylua.toml", ".git" },
    settings = { Lua = { telemetry = { enable = false }, hint = { enable = true } } },
    -- in the Neovim configuration: know LuaJIT and the Neovim runtime
    on_init = function(client)
      local f = client.workspace_folders and client.workspace_folders[1]
      if f and vim.startswith(f.name, vim.fn.stdpath("config")) then
        client.config.settings.Lua = vim.tbl_deep_extend("force", client.config.settings.Lua or {}, {
          runtime = { version = "LuaJIT", path = { "lua/?.lua", "lua/?/init.lua" } },
          workspace = { checkThirdParty = false, library = { vim.env.VIMRUNTIME } },
          diagnostics = { globals = { "vim" } },
        })
      end
    end,
  },
  bashls = { cmd = { "bash-language-server", "start" }, filetypes = { "sh", "bash" }, root_markers = { ".git" } },
  rust_analyzer = {
    cmd = { "rust-analyzer" },
    filetypes = { "rust" },
    root_markers = { "Cargo.toml", "rust-project.json", ".git" },
  },
  taplo = {
    cmd = { "taplo", "lsp", "stdio" },
    filetypes = { "toml" },
    root_markers = { ".taplo.toml", "taplo.toml", ".git" },
  },
  marksman = { cmd = { "marksman", "server" }, filetypes = { "markdown" }, root_markers = { ".marksman.toml", ".git" } },
  yamlls = { cmd = { "yaml-language-server", "--stdio" }, filetypes = { "yaml" }, root_markers = { ".git" } },
}
M.SERVERS = SERVERS

local function on_attach(ev)
  local client = vim.lsp.get_client_by_id(ev.data.client_id)
  if not client then return end
  local buf = ev.buf
  -- ruff next to pyright: hover comes from pyright
  if client.name == "ruff" then client.server_capabilities.hoverProvider = false end
  if client:supports_method("textDocument/completion") then
    vim.lsp.completion.enable(true, client.id, buf, { autotrigger = true })
  end
  local function map(lhs, fn, desc) vim.keymap.set("n", lhs, fn, { buffer = buf, desc = desc }) end
  map("gd", vim.lsp.buf.definition, "Definition")
  map("gD", vim.lsp.buf.declaration, "Declaration")
  -- code actions, rename etc. use Neovim's defaults (gra, grn, ...)
end

local function on_progress(ev)
  local v = ev.data and ev.data.params and ev.data.params.value
  if type(v) ~= "table" then return end
  local id = ev.data.client_id
  local client = vim.lsp.get_client_by_id(id)
  local p = M.progress[id] or { name = client and client.name or "lsp" }
  if v.kind == "end" then
    p.pct, p.done = 100, vim.uv.now()
    vim.defer_fn(function()
      local cur = M.progress[id]
      if cur and cur.done and vim.uv.now() - cur.done >= 1400 then
        M.progress[id] = nil
        vim.cmd.redrawstatus()
      end
    end, 1500)
  else
    p.done = nil
    p.title = v.title or p.title
    if v.percentage then p.pct = v.percentage end
  end
  M.progress[id] = p
  vim.cmd.redrawstatus()
end

-- status line part: "▰▰▰▱▱ pyright 60%" while indexing, briefly "✔ ready" afterwards
function M.status_segment()
  local id, p = next(M.progress)
  if not p then return "" end
  local name = p.name:gsub("%%", "%%%%")
  if p.done then return "%#ArasakaSep#//%#ArasakaHint# ✔ " .. name .. " ready " end
  local pct = p.pct or 0
  local n = math.floor(pct / 20 + 0.5)
  local s = "%#ArasakaSep#//%#ArasakaLspBar# " .. string.rep("▰", n) .. "%#ArasakaLspDim#" .. string.rep("▱", 5 - n)
  s = s .. "%#ArasakaLspTxt# " .. name .. (p.pct and (" " .. pct .. "%%") or " loading") .. " "
  local more = 0
  for k in pairs(M.progress) do
    if k ~= id then more = more + 1 end
  end
  if more > 0 then s = s .. "+" .. more .. " " end
  return s
end

function M.stop_all()
  for _, c in ipairs(vim.lsp.get_clients()) do
    c:stop()
  end
  M.progress = {}
end

-- built-in servers + setup({ lsp_servers = { name = {…} | false } }):
-- a table extends/overrides (like vim.lsp.config), false switches a server off
function M.servers()
  local extra = require("arasaka.config").options.lsp_servers or {}
  local out = {}
  for name, cfg in pairs(SERVERS) do
    out[name] = cfg
  end
  for name, cfg in pairs(extra) do
    if cfg == false then
      out[name] = nil
    elseif type(cfg) == "table" then
      out[name] = out[name] and vim.tbl_deep_extend("force", out[name], cfg) or cfg
    end
  end
  return out
end

function M.enable_all()
  local names = {}
  for name, cfg in pairs(M.servers()) do
    local cmd = type(cfg.cmd) == "table" and cfg.cmd[1] or nil
    -- without cmd (e.g. only settings for a server from lsp/*.lua): Neovim decides itself
    if cmd == nil or type(cfg.cmd) == "function" or exe(cmd) then
      vim.lsp.config(name, cfg)
      names[#names + 1] = name
    end
  end
  table.sort(names)
  vim.lsp.enable(names)
  return names
end

-- now=true: at once (e.g. after switching it on in the menu), otherwise on the first file
function M.setup(now)
  local function go()
    if done_setup or vim.g.arasaka_lsp == false then return end
    done_setup = true
    vim.o.completeopt = "menu,menuone,noinsert,popup,fuzzy"
    local grp = vim.api.nvim_create_augroup("ArasakaLsp", { clear = true })
    vim.api.nvim_create_autocmd("LspAttach", { group = grp, callback = on_attach })
    vim.api.nvim_create_autocmd("LspProgress", { group = grp, callback = on_progress })
    M.enable_all()
  end
  if now then return go() end
  vim.api.nvim_create_autocmd({ "BufReadPre", "BufNewFile" }, { once = true, callback = go })
end

return M
