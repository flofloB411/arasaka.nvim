-- Status line: slanted seal block (荒坂) with the mode, then file, git branch, problems;
-- right side: file type and position. Nothing else, so it stays readable.
local P = require("arasaka.colors")
local M = {}

local SLANT_START = vim.fn.nr2char(0xe0ba) -- ◢
local SLANT_END = vim.fn.nr2char(0xe0bc) -- ◤

-- mode -> { name, color }; the key is the first character of mode()
local MODES = {
  n = { "NORMAL", P.red },
  i = { "INSERT", P.cyan },
  v = { "VISUAL", P.orange },
  V = { "V-LINE", P.orange },
  ["\22"] = { "BLOCK", P.orange },
  s = { "SELECT", P.orange },
  R = { "REPLACE", P.crimson },
  c = { "COMMAND", P.green },
  t = { "TERMINAL", P.green },
  r = { "NORMAL", P.red },
  ["!"] = { "COMMAND", P.green },
  view = { "VIEW", P.yellow }, -- :View reading mode (not a Vim mode)
}

local function mode_key(m) return m == "view" and "MVIEW" or ("M" .. m:byte(1)) end

local function setup_highlights()
  local function hl(n, s) vim.api.nvim_set_hl(0, n, s) end
  for m, info in pairs(MODES) do
    local k, c = mode_key(m), info[2]
    hl("ArasakaMS" .. k, { fg = c }) -- leading slant
    hl("ArasakaMB" .. k, { fg = P.ink, bg = c, bold = true }) -- seal block
    hl("ArasakaME" .. k, { fg = c, bg = P.band }) -- slant towards the band
    hl("ArasakaMT" .. k, { fg = c, bg = P.band, bold = true }) -- mode name
  end
  hl("ArasakaBand", { fg = P.white, bg = P.band })
  hl("ArasakaSep", { fg = P.separator, bg = P.band })
  hl("ArasakaFile", { fg = P.cyan, bg = P.band })
  hl("ArasakaMod", { fg = P.red_bright, bg = P.band, bold = true })
  hl("ArasakaRO", { fg = P.red_bright, bg = P.band })
  hl("ArasakaBranch", { fg = P.orange, bg = P.band })
  hl("ArasakaDim", { fg = P.grey, bg = P.band })
  hl("ArasakaErr", { fg = P.red_bright, bg = P.band })
  hl("ArasakaWarn", { fg = P.orange, bg = P.band })
  hl("ArasakaInfo", { fg = P.cyan, bg = P.band })
  hl("ArasakaHint", { fg = P.green, bg = P.band })
  hl("ArasakaEnd", { fg = P.band })
  hl("ArasakaPosS", { fg = P.red })
  hl("ArasakaPos", { fg = P.ink, bg = P.red, bold = true })
  hl("ArasakaRoot", { fg = P.ink, bg = P.red_bright, bold = true })
  hl("ArasakaLspBar", { fg = P.cyan, bg = P.band })
  hl("ArasakaLspDim", { fg = P.separator, bg = P.band })
  hl("ArasakaLspTxt", { fg = P.grey, bg = P.band })
  hl("ArasakaRec", { fg = P.ink, bg = P.orange, bold = true })
end

local function esc(s) return (s:gsub("%%", "%%%%")) end

local function file_part(buf)
  local title = vim.b[buf].arasaka_title
  if title then return esc(title) end
  local name = vim.api.nvim_buf_get_name(buf)
  if name == "" then return "[No name]" end
  return esc(vim.fn.fnamemodify(name, ":~:."))
end

local function diag_part(buf)
  local c = vim.diagnostic.count(buf)
  local out = {}
  local order = {
    { vim.diagnostic.severity.ERROR, "ArasakaErr", "✘" },
    { vim.diagnostic.severity.WARN, "ArasakaWarn", "▲" },
    { vim.diagnostic.severity.INFO, "ArasakaInfo", "●" },
    { vim.diagnostic.severity.HINT, "ArasakaHint", "◆" },
  }
  for _, o in ipairs(order) do
    local n = c[o[1]]
    if n and n > 0 then out[#out + 1] = ("%%#%s# %s%d"):format(o[2], o[3], n) end
  end
  if #out == 0 then return "" end
  return "%#ArasakaSep# //" .. table.concat(out) .. " "
end

function M.render()
  local win = vim.g.statusline_winid or vim.api.nvim_get_current_win()
  local buf = vim.api.nvim_win_get_buf(win)
  -- the main menu brings its own line
  if vim.bo[buf].filetype == "arasaka-dash" and package.loaded["arasaka.dashboard"] then
    local ok, line = pcall(require("arasaka.dashboard").statusline)
    if ok and line then return line end
  end
  local m = vim.api.nvim_get_mode().mode
  local info = MODES[m:sub(1, 1)] or MODES[m] or { m:upper(), P.red }
  local mname = info[1]
  local k = mode_key(MODES[m:sub(1, 1)] and m:sub(1, 1) or "n")
  -- reading view (:View) looks like a mode of its own, although Vim is in normal mode
  if vim.w[win].arasaka_view and mname == "NORMAL" then
    mname, k = "VIEW", mode_key("view")
  end

  local s = {}
  s[#s + 1] = "%#ArasakaMS" .. k .. "#" .. SLANT_START
  s[#s + 1] = "%#ArasakaMB" .. k .. "# 荒坂 "
  s[#s + 1] = "%#ArasakaME" .. k .. "#" .. SLANT_END
  s[#s + 1] = "%#ArasakaMT" .. k .. "# " .. mname .. " "
  local rec = vim.fn.reg_recording()
  if rec ~= "" then s[#s + 1] = "%#ArasakaRec# ● REC @" .. rec .. " %#ArasakaBand# " end
  s[#s + 1] = "%#ArasakaSep#//"
  s[#s + 1] = "%#ArasakaFile# " .. file_part(buf)
  if vim.bo[buf].modified then s[#s + 1] = "%#ArasakaMod# ●" end
  if (vim.bo[buf].readonly or not vim.bo[buf].modifiable) and vim.bo[buf].buftype == "" and mname ~= "VIEW" then
    s[#s + 1] = "%#ArasakaRO# read-only"
  end
  local root = vim.b[buf].arasaka_root
  if root then s[#s + 1] = "%#ArasakaBand# %#ArasakaRoot# " .. root .. " " end
  s[#s + 1] = "%#ArasakaBand# "
  local branch = vim.b[buf].arasaka_branch
  if branch then
    s[#s + 1] = "%#ArasakaSep#//%#ArasakaBranch# " .. vim.fn.nr2char(0xe0a0) .. " " .. esc(branch) .. " "
  end
  s[#s + 1] = diag_part(buf)
  local lsp = package.loaded["arasaka.lsp"]
  if lsp then s[#s + 1] = lsp.status_segment() end
  local build = package.loaded["arasaka.build"]
  if build then s[#s + 1] = build.status_segment() end
  s[#s + 1] = "%#ArasakaEnd#" .. SLANT_END .. "%#Normal#"
  s[#s + 1] = "%="
  local ft = vim.bo[buf].filetype
  if ft ~= "" and vim.bo[buf].buftype == "" then s[#s + 1] = "%#ArasakaDim# " .. esc(ft) .. " " end
  s[#s + 1] = "%#ArasakaPosS#" .. SLANT_START .. "%#ArasakaPos# %l:%c "
  return table.concat(s)
end

local function refresh_branch(buf)
  buf = buf or vim.api.nvim_get_current_buf()
  local name = vim.api.nvim_buf_get_name(buf)
  local dir = name ~= "" and vim.fn.fnamemodify(name, ":p:h") or vim.uv.cwd()
  if vim.fn.isdirectory(dir) == 0 then return end
  local ok = pcall(
    vim.system,
    { "git", "-C", dir, "rev-parse", "--abbrev-ref", "HEAD" },
    { text = true },
    vim.schedule_wrap(function(r)
      if not vim.api.nvim_buf_is_valid(buf) then return end
      vim.b[buf].arasaka_branch = (r.code == 0) and vim.trim(r.stdout) or nil
      vim.cmd.redrawstatus()
    end)
  )
  return ok
end

function M.setup()
  setup_highlights()
  vim.api.nvim_create_autocmd("ColorScheme", { callback = setup_highlights })
  vim.api.nvim_create_autocmd({ "BufEnter", "DirChanged", "FocusGained", "BufWritePost" }, {
    callback = function(a) refresh_branch(a.buf) end,
  })
  vim.o.laststatus = 3
  vim.o.showmode = false
  vim.o.statusline = "%!v:lua.require'arasaka.statusline'.render()"
end

return M
