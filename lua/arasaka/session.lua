-- Project sessions: one mksession file per working folder under stdpath("state").
-- Throw-away windows (explorer, main menu, floats) are removed first, so only files are stored.
local U = require("arasaka.util")
local M = {}

M.dir = vim.fn.stdpath("state") .. "/arasaka/sessions"

function M.file(cwd)
  cwd = cwd or vim.fn.getcwd()
  return M.dir .. "/" .. cwd:gsub("%%", "%%%%"):gsub("/", "%%") .. ".vim"
end

function M.exists(cwd) return vim.uv.fs_stat(M.file(cwd)) ~= nil end

function M.age(cwd)
  local s = vim.uv.fs_stat(M.file(cwd))
  if not s then return nil end
  local d = os.time() - s.mtime.sec
  if d < 3600 then return ("%d min ago"):format(math.max(1, math.floor(d / 60))) end
  if d < 86400 then return ("%d h ago"):format(math.floor(d / 3600)) end
  return ("%d days ago"):format(math.floor(d / 86400))
end

local function real_buffers()
  local n = 0
  for _, b in ipairs(vim.api.nvim_list_bufs()) do
    if vim.bo[b].buflisted and vim.bo[b].buftype == "" then
      local name = vim.api.nvim_buf_get_name(b)
      if name ~= "" and vim.uv.fs_stat(name) then n = n + 1 end
    end
  end
  return n
end

local function strip_special_windows()
  for _, w in ipairs(vim.api.nvim_list_wins()) do
    if vim.api.nvim_win_is_valid(w) then
      local cfg = vim.api.nvim_win_get_config(w)
      local ft = vim.bo[vim.api.nvim_win_get_buf(w)].filetype
      if cfg.relative ~= "" then
        pcall(vim.api.nvim_win_close, w, true)
      elseif ft:match("^arasaka%-") then
        if #vim.api.nvim_tabpage_list_wins(vim.api.nvim_win_get_tabpage(w)) > 1 then
          pcall(vim.api.nvim_win_close, w, true)
        else
          pcall(vim.api.nvim_win_call, w, function() vim.cmd("enew") end)
        end
      end
    end
  end
end

-- returns the session path or nil (nothing to save)
function M.save(force)
  if not force and vim.g.arasaka_session == false then return nil end
  if real_buffers() == 0 then return nil end
  strip_special_windows()
  vim.fn.mkdir(M.dir, "p")
  local f = M.file()
  local old = vim.o.sessionoptions
  vim.o.sessionoptions = "buffers,curdir,folds,tabpages,winsize"
  local ok, err = pcall(vim.cmd, "silent mksession! " .. vim.fn.fnameescape(f))
  vim.o.sessionoptions = old
  if not ok then
    U.log("session: " .. tostring(err))
    return nil
  end
  return f
end

function M.load(cwd)
  local f = M.file(cwd)
  if not vim.uv.fs_stat(f) then return U.warn("No session for " .. U.short(cwd or vim.fn.getcwd())) end
  local ok, err = pcall(vim.cmd, "silent source " .. vim.fn.fnameescape(f))
  if not ok then return U.fail("Session", err) end
  U.info("Session restored: " .. U.short(vim.fn.getcwd()))
  return true
end

function M.setup()
  vim.api.nvim_create_autocmd("VimLeavePre", {
    group = vim.api.nvim_create_augroup("ArasakaSession", { clear = true }),
    callback = function() pcall(M.save) end,
  })
end

return M
