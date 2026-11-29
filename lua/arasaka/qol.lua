-- Everyday comfort: file actions, create folders on save, auto save,
-- trim trailing whitespace, q closes helper windows, reference highlighting,
-- signature help, hint about missing language servers, system tree-sitter parsers, ui2, :View, :Zen.
local U = require("arasaka.util")
local M = {}

-- ---------------------------------------------------------------- file actions

function M.new_file()
  local dir = vim.fn.expand("%:p:h")
  if vim.bo.buftype ~= "" or dir == "" then dir = vim.fn.getcwd() end
  U.input({ prompt = "New file: ", default = U.short(dir) .. "/", completion = "file" }, function(name)
    if not name or name == "" then return end
    local p = vim.fn.fnamemodify(vim.fn.expand(name), ":p")
    if U.exists(p) then return vim.cmd("edit " .. vim.fn.fnameescape(p)) end
    vim.fn.mkdir(vim.fs.dirname(p), "p")
    vim.cmd("edit " .. vim.fn.fnameescape(p))
  end)
end

function M.rename_file()
  local old = vim.api.nvim_buf_get_name(0)
  if old == "" or vim.bo.buftype ~= "" then return U.warn("Not a file") end
  U.input({ prompt = "Rename to: ", default = vim.fs.basename(old) }, function(name)
    if not name or name == "" or name == vim.fs.basename(old) then return end
    if vim.bo.modified then vim.cmd("silent write") end
    local new, err = require("arasaka.fsops").rename(old, name)
    if not new then return U.err("Rename: " .. err) end
    U.info("Renamed: " .. vim.fs.basename(old) .. " → " .. vim.fs.basename(new))
  end)
end

function M.delete_file()
  local p = vim.api.nvim_buf_get_name(0)
  if p == "" or vim.bo.buftype ~= "" then return U.warn("Not a file") end
  local F = require("arasaka.fsops")
  if not F.has_trash() then return U.err("gio is missing – no trash") end
  if not U.confirm("Move to trash: " .. U.short(p) .. "?", "Trash") then return end
  local done, failed = F.trash({ p })
  if done and #done == 1 then
    pcall(vim.cmd, "bdelete!")
    U.info("In the trash: " .. vim.fs.basename(p))
  else
    U.err("Trash: " .. (failed and failed[p] or "error"))
  end
end

function M.copy_path()
  local p = vim.api.nvim_buf_get_name(0)
  if p == "" then return end
  vim.fn.setreg('"', p)
  pcall(vim.fn.setreg, "+", p)
  U.info("Path copied: " .. U.short(p))
end

function M.open_config()
  local cfg = vim.fn.stdpath("config")
  require("arasaka.cd").go(cfg, true)
  vim.cmd("edit " .. vim.fn.fnameescape(cfg .. "/init.lua"))
end

function M.close_other_buffers()
  local cur, n = vim.api.nvim_get_current_buf(), 0
  for _, b in ipairs(vim.api.nvim_list_bufs()) do
    if b ~= cur and vim.bo[b].buflisted and not vim.bo[b].modified then
      if pcall(vim.api.nvim_buf_delete, b, {}) then n = n + 1 end
    end
  end
  U.info(("%d files closed (changed ones stay open)"):format(n))
end

-- ---------------------------------------------------------------- tree-sitter from the system

-- use system grammars (/usr/lib/tree_sitter/*.so) when Neovim has none
function M.register_system_parsers()
  pcall(vim.treesitter.language.register, "bash", { "sh", "bash" })
  local dirs = require("arasaka.config").options.treesitter_system_parsers or {}
  for _, lang in ipairs({ "python", "bash" }) do
    if #vim.api.nvim_get_runtime_file("parser/" .. lang .. ".so", false) == 0 then
      for _, d in ipairs(dirs) do
        local p = d .. "/" .. lang .. ".so"
        if vim.uv.fs_stat(p) then
          pcall(vim.treesitter.language.add, lang, { path = p })
          break
        end
      end
    end
  end
end

-- ---------------------------------------------------------------- hints about missing language servers

local HINT = {
  python = { "pyright-langserver", "pyright" },
  c = { "clangd", "clang" },
  cpp = { "clangd", "clang" },
  lua = { "lua-language-server", "lua-language-server" },
  sh = { "bash-language-server", "bash-language-server" },
  rust = { "rust-analyzer", "rust-analyzer" },
  toml = { "taplo", "taplo-cli" },
  markdown = { "marksman", "marksman" },
  yaml = { "yaml-language-server", "yaml-language-server" },
}
local hinted = {}

local function lsp_hint(ft)
  local h = HINT[ft]
  if not h or hinted[ft] or vim.g.arasaka_lsp == false then return end
  if vim.fn.executable(h[1]) == 0 then
    hinted[ft] = true
    U.warn(("No language server for %s (%s is missing)\nInstall: %s"):format(ft, h[1], h[2]))
  end
end

-- ---------------------------------------------------------------- large files

M.BIG_BYTES = 1536 * 1024 -- ab 1,5 MB
M.BIG_LINE = 5000 -- or a line longer than that (minified JS/JSON, logs)

function M.is_big(path)
  local st = path ~= "" and vim.uv.fs_stat(path)
  if not st or st.type ~= "file" then return false end
  if st.size > M.BIG_BYTES then return true end
  if st.size < M.BIG_LINE then return false end
  -- scan the first 64 KB for an overlong line
  local f = io.open(path, "rb")
  if not f then return false end
  local chunk = f:read(65536) or ""
  f:close()
  for line in chunk:gmatch("[^\n]*") do
    if #line > M.BIG_LINE then return true end
  end
  return false
end

-- simplified display: no syntax/tree-sitter, no guides, no language server, no undo file
local function bigfile(buf)
  vim.b[buf].arasaka_bigfile = true
  vim.bo[buf].undofile = false
  vim.bo[buf].swapfile = false
  vim.api.nvim_buf_call(buf, function()
    vim.opt_local.foldmethod = "manual"
    vim.opt_local.spell = false
    vim.opt_local.list = false
  end)
  vim.schedule(function()
    if not vim.api.nvim_buf_is_valid(buf) then return end
    pcall(vim.treesitter.stop, buf)
    vim.bo[buf].syntax = ""
    U.info("Large file: simplified display (no highlighting, no language server)")
  end)
end

-- ---------------------------------------------------------------- reading view

-- :View toggles a reading view for the current window: markup hidden (bold, links, code
-- fences), soft wrap, no line numbers, buffer read-only. The status line shows VIEW.
local VIEW_WO = {
  "conceallevel",
  "concealcursor",
  "wrap",
  "linebreak",
  "number",
  "relativenumber",
  "signcolumn",
  "list",
  "cursorline",
  "colorcolumn",
}
function M.view()
  local win, buf = vim.api.nvim_get_current_win(), vim.api.nvim_get_current_buf()
  local saved = vim.w[win].arasaka_view
  if saved then
    for k, v in pairs(saved.wo) do
      vim.wo[win][k] = v
    end
    vim.bo[buf].modifiable = saved.modifiable
    U.unguard(buf, saved.guard)
    vim.w[win].arasaka_view = nil
    vim.cmd.redrawstatus()
    return
  end
  if vim.bo[buf].buftype ~= "" then return U.warn("View: only for files") end
  local wo = {}
  for _, k in ipairs(VIEW_WO) do
    wo[k] = vim.wo[win][k]
  end
  local guard = vim.bo[buf].modifiable and U.read_only(buf, "VIEW is read-only, :View switches back to editing") or {}
  vim.w[win].arasaka_view = { wo = wo, modifiable = vim.bo[buf].modifiable, guard = guard }
  local o = vim.wo[win]
  o.conceallevel, o.concealcursor, o.wrap, o.linebreak = 2, "nc", true, true
  o.number, o.relativenumber, o.signcolumn, o.list, o.cursorline, o.colorcolumn = false, false, "no", false, false, ""
  vim.bo[buf].modifiable = false
  pcall(vim.treesitter.start, buf)
  vim.cmd.redrawstatus()
end

-- ---------------------------------------------------------------- zen mode

local zen_saved
function M.zen()
  if zen_saved then
    for k, v in pairs(zen_saved.go) do
      vim.go[k] = v
    end
    for k, v in pairs(zen_saved.wo) do
      pcall(function() vim.wo[k] = v end)
    end
    pcall(vim.api.nvim_win_close, zen_saved.pad_l, true)
    pcall(vim.api.nvim_win_close, zen_saved.pad_r, true)
    zen_saved = nil
    if package.loaded["arasaka.tabline"] then require("arasaka.tabline").update() end
    return U.info("Zen mode off")
  end
  local go = { laststatus = vim.go.laststatus, showtabline = vim.go.showtabline, ruler = vim.go.ruler }
  local wo = {
    number = vim.wo.number,
    relativenumber = vim.wo.relativenumber,
    signcolumn = vim.wo.signcolumn,
    cursorline = vim.wo.cursorline,
    winbar = vim.wo.winbar,
    list = vim.wo.list,
    wrap = vim.wo.wrap,
    linebreak = vim.wo.linebreak,
  }
  zen_saved = { go = go, wo = wo }
  vim.cmd("only")
  vim.go.laststatus, vim.go.showtabline, vim.go.ruler = 0, 0, false
  vim.wo.number, vim.wo.relativenumber, vim.wo.signcolumn = false, false, "no"
  vim.wo.cursorline, vim.wo.winbar, vim.wo.list, vim.wo.wrap, vim.wo.linebreak = false, "", false, true, true
  -- centre the text: empty padding windows left and right
  local width = math.min(100, vim.o.columns)
  local side = math.floor((vim.o.columns - width) / 2)
  if side > 4 then
    local main = vim.api.nvim_get_current_win()
    local function pad(dir)
      local b = U.scratch(nil)
      local w = vim.api.nvim_open_win(b, false, { split = dir, win = main, width = side, style = "minimal" })
      vim.wo[w].winhighlight = "Normal:Normal,EndOfBuffer:Normal"
      vim.wo[w].fillchars = "eob: ,vert: "
      vim.api.nvim_create_autocmd(
        "WinEnter",
        { buffer = b, callback = function() pcall(vim.api.nvim_set_current_win, main) end }
      )
      return w
    end
    zen_saved.pad_l, zen_saved.pad_r = pad("left"), pad("right")
  end
  U.info("Zen mode on – :Zen ends it")
end

-- ---------------------------------------------------------------- autocommands

local autosave_timer
local function autosave(buf)
  if vim.g.arasaka_autosave ~= true then return end
  if not vim.api.nvim_buf_is_valid(buf) or vim.bo[buf].buftype ~= "" or not vim.bo[buf].modified then return end
  if vim.bo[buf].readonly or vim.api.nvim_buf_get_name(buf) == "" then return end
  autosave_timer = autosave_timer or vim.uv.new_timer()
  autosave_timer:stop()
  autosave_timer:start(
    1000,
    0,
    vim.schedule_wrap(function()
      if vim.api.nvim_buf_is_valid(buf) and vim.bo[buf].modified and vim.fn.mode() ~= "i" then
        vim.api.nvim_buf_call(buf, function() vim.cmd("silent! lockmarks update") end)
      end
    end)
  )
end

function M.setup()
  local grp = vim.api.nvim_create_augroup("ArasakaQol", { clear = true })
  local au = function(ev, o)
    o.group = grp
    vim.api.nvim_create_autocmd(ev, o)
  end

  -- open large files gently
  au("BufReadPre", {
    callback = function(a)
      if M.is_big(a.match) then bigfile(a.buf) end
    end,
  })
  au("LspAttach", {
    callback = function(ev)
      if vim.b[ev.buf].arasaka_bigfile then
        vim.schedule(function() pcall(vim.lsp.buf_detach_client, ev.buf, ev.data.client_id) end)
      end
    end,
  })
  -- :w new/folder/file creates missing folders
  au("BufWritePre", {
    callback = function(a)
      if a.match:match("^%w%w+:[\\/][\\/]") then return end
      local dir = vim.fs.dirname(vim.uv.fs_realpath(a.match) or a.match)
      if dir and not U.is_dir(dir) then vim.fn.mkdir(dir, "p") end
      -- trailing whitespace (setting; Markdown excluded: two spaces = line break)
      if vim.g.arasaka_trim_whitespace and vim.bo[a.buf].filetype ~= "markdown" and vim.bo[a.buf].binary == false then
        local view = vim.fn.winsaveview()
        vim.cmd([[silent! keeppatterns keepjumps %s/\s\+$//e]])
        vim.fn.winrestview(view)
      end
    end,
  })
  au({ "InsertLeave", "TextChanged", "FocusLost" }, { callback = function(a) autosave(a.buf) end })
  -- q closes help, quickfix, man pages, checkhealth, build log
  au("FileType", {
    pattern = { "help", "qf", "man", "checkhealth", "arasaka-buildlog", "lspinfo", "notify", "gitsigns-blame", "git" },
    callback = function(a)
      vim.bo[a.buf].buflisted = false
      vim.keymap.set(
        "n",
        "q",
        "<Cmd>close<CR>",
        { buffer = a.buf, silent = true, nowait = true, desc = "Close window" }
      )
    end,
  })
  -- read-only plugin windows: editing keys give a hint instead of "E21 'modifiable' is off"
  local HINTS = {
    ["arasaka-menu"] = "Settings: Enter or Space changes the value, h l step, q closes",
    ["arasaka-dash"] = "Main menu: press the key of an entry, SPC for a command",
    ["arasaka-tree"] = "Explorer: ? lists its keys",
  }
  au("FileType", {
    pattern = "arasaka-*",
    callback = function(a)
      if a.match == "arasaka-picker-input" then return end
      U.read_only(a.buf, HINTS[a.match] or "Read-only window, q closes")
    end,
  })
  -- show macro recording in the status line (showmode is off)
  au({ "RecordingEnter", "RecordingLeave" }, {
    callback = function()
      vim.schedule(function() vim.cmd.redrawstatus() end)
    end,
  })
  au("FileType", {
    callback = function(a)
      if vim.bo[a.buf].buftype == "" then vim.schedule(function() lsp_hint(a.match) end) end
    end,
  })

  -- LSP comfort: highlight references, signature help after "(" and ","
  au("LspAttach", {
    callback = function(ev)
      local client = vim.lsp.get_client_by_id(ev.data.client_id)
      if not client then return end
      local buf = ev.buf
      if client:supports_method("textDocument/documentHighlight") then
        local g = vim.api.nvim_create_augroup("ArasakaDocHl" .. buf, { clear = true })
        vim.api.nvim_create_autocmd({ "CursorHold", "CursorHoldI" }, {
          group = g,
          buffer = buf,
          callback = function()
            if vim.g.arasaka_doc_highlight ~= false then pcall(vim.lsp.buf.document_highlight) end
          end,
        })
        vim.api.nvim_create_autocmd({ "CursorMoved", "CursorMovedI", "BufLeave" }, {
          group = g,
          buffer = buf,
          callback = function() pcall(vim.lsp.buf.clear_references) end,
        })
      end
      if client:supports_method("textDocument/signatureHelp") then
        vim.api.nvim_create_autocmd("InsertCharPre", {
          group = vim.api.nvim_create_augroup("ArasakaSig" .. buf, { clear = true }),
          buffer = buf,
          callback = function()
            if vim.g.arasaka_signature == false then return end
            if vim.v.char == "(" or vim.v.char == "," then
              vim.schedule(function()
                if vim.fn.mode() == "i" and vim.fn.pumvisible() == 0 then
                  pcall(
                    vim.lsp.buf.signature_help,
                    { focusable = false, silent = true, close_events = { "InsertLeave", "CursorMoved" } }
                  )
                end
              end)
            end
          end,
        })
      end
      vim.keymap.set(
        "i",
        "<C-k>",
        function() vim.lsp.buf.signature_help() end,
        { buffer = buf, desc = "Signature help" }
      )
    end,
  })
end

-- ui2: the new message/command line of Neovim 0.12 (experimental, no "press Enter" pauses)
function M.ui2(on)
  local ok, ui2 = pcall(require, "vim._core.ui2")
  if not ok then return false end
  if on then
    pcall(ui2.enable, {})
  else
    pcall(ui2.enable, { enable = false })
  end
  return true
end

return M
