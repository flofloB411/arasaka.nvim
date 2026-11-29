-- Formatting: external tools via stdin, result applied as a diff (cursor and marks stay).
-- On save only with a project config, so foreign code is never reformatted unasked.
local U = require("arasaka.util")
local M = {}

local function find_up(path, names)
  return vim.fs.find(names, { path = vim.fs.dirname(path), upward = true, limit = 1 })[1]
end

local function ruff_config(path)
  local f = find_up(path, { "ruff.toml", ".ruff.toml", "pyproject.toml" })
  if not f then return nil end
  if vim.fs.basename(f) ~= "pyproject.toml" then return f end
  local data = U.read_file(f) or ""
  return data:find("%[tool%.ruff") and f or nil
end

local function clang_config(path) return find_up(path, { ".clang-format", "_clang-format" }) end

-- file type -> { bin, command(path, buf), config lookup(path) }
local FORMATTERS = {
  lua = {
    "stylua",
    function(p) return { "stylua", "--search-parent-directories", "--stdin-filepath", p, "-" } end,
    function(p) return find_up(p, { "stylua.toml", ".stylua.toml" }) end,
  },
  sh = {
    "shfmt",
    function(p, b)
      local args = { "shfmt", "--filename", p }
      if vim.bo[b].expandtab and not find_up(p, { ".editorconfig" }) then
        vim.list_extend(args, { "-i", tostring(vim.bo[b].shiftwidth) })
      end
      return args
    end,
    function(p) return find_up(p, { ".editorconfig" }) end,
  },
  python = { "ruff", function(p) return { "ruff", "format", "--stdin-filename", p, "-" } end, ruff_config },
  c = { "clang-format", function(p) return { "clang-format", "--assume-filename=" .. p } end, clang_config },
  toml = {
    "taplo",
    function() return { "taplo", "fmt", "-" } end,
    function(p) return find_up(p, { ".taplo.toml", "taplo.toml" }) end,
  },
}
FORMATTERS.bash = FORMATTERS.sh
FORMATTERS.cpp = FORMATTERS.c
M.FORMATTERS = FORMATTERS

-- replace only changed ranges (vim.text.diff), otherwise marks and folds jump
function M.apply(buf, new_text)
  local old_lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  local old_text = table.concat(old_lines, "\n") .. "\n"
  if new_text == old_text then return false end
  local new_lines = vim.split(new_text, "\n", { plain = true })
  if new_lines[#new_lines] == "" then table.remove(new_lines) end
  local hunks = vim.text.diff(old_text, new_text, { result_type = "indices", algorithm = "histogram" })
  for i = #hunks, 1, -1 do
    local sa, ca, sb, cb = unpack(hunks[i])
    local repl = vim.list_slice(new_lines, sb, sb + cb - 1)
    if ca == 0 then
      vim.api.nvim_buf_set_lines(buf, sa, sa, false, repl)
    else
      vim.api.nvim_buf_set_lines(buf, sa - 1, sa - 1 + ca, false, repl)
    end
  end
  return true
end

-- returns "ok" | "unchanged" | "no formatter" | error text
function M.format(buf, opts)
  opts = opts or {}
  buf = buf or vim.api.nvim_get_current_buf()
  local ft, path = vim.bo[buf].filetype, vim.api.nvim_buf_get_name(buf)
  local f = FORMATTERS[ft]
  if not f or vim.fn.executable(f[1]) == 0 then
    if opts.lsp_fallback then
      local clients = vim.lsp.get_clients({ bufnr = buf, method = "textDocument/formatting" })
      if #clients > 0 then
        vim.lsp.buf.format({ bufnr = buf, timeout_ms = 2000 })
        return "ok"
      end
    end
    return "no formatter"
  end
  if opts.need_config and not f[3](path) then return "no configuration" end
  local text = table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), "\n") .. "\n"
  local ok, res = pcall(
    function() return vim.system(f[2](path, buf), { stdin = text, text = true, cwd = vim.fs.dirname(path) }):wait(3000) end
  )
  if not ok then return "could not start: " .. tostring(res) end
  if res.code ~= 0 then
    local first = vim.split(vim.trim(res.stderr or ""), "\n")[1] or ""
    return ("%s Exit %s: %s"):format(f[1], tostring(res.code), first)
  end
  return M.apply(buf, res.stdout) and "ok" or "unchanged"
end

function M.setup()
  vim.api.nvim_create_autocmd("BufWritePre", {
    group = vim.api.nvim_create_augroup("ArasakaFormat", { clear = true }),
    callback = function(a)
      if vim.g.arasaka_format_on_save == false or vim.b[a.buf].arasaka_noformat then return end
      if not FORMATTERS[vim.bo[a.buf].filetype] then return end
      local r = M.format(a.buf, { need_config = true })
      if r ~= "ok" and r ~= "unchanged" and r ~= "no formatter" and r ~= "no configuration" then
        U.err("Format on save: " .. r .. "\nThe file was saved unchanged.")
      end
    end,
  })
  vim.api.nvim_create_user_command("Format", function()
    local r = M.format(nil, { lsp_fallback = true })
    if r == "ok" or r == "unchanged" then
      U.info("Format: " .. r)
    else
      U.warn("Format: " .. r)
    end
  end, { desc = "Format the current file" })
end

return M
