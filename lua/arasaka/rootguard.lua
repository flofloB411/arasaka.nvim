-- Root guard: warns about files owned by root/others and saves them with sudo on request.
-- How: content into a private temp file ($XDG_RUNTIME_DIR, 0700), then in the terminal
-- "sudo tee -- <path>" - the path is passed as an argument, never inside shell text.
local U = require("arasaka.util")
local uv = vim.uv
local M = {}
M._sudo = "sudo" -- tests replace this with a harmless command

function M.check(buf)
  local path = vim.api.nvim_buf_get_name(buf)
  if path == "" or vim.bo[buf].buftype ~= "" then return end
  local s = uv.fs_stat(path)
  if not s then return end
  local mine = s.uid == uv.getuid()
  local writable = uv.fs_access(path, "W")
  if mine and writable then
    vim.b[buf].arasaka_root = nil
    return
  end
  local label = s.uid == 0 and "ROOT" or "OTHER"
  vim.b[buf].arasaka_root = label
  if not vim.b[buf].arasaka_root_warned then
    vim.b[buf].arasaka_root_warned = true
    U.warn(
      ("%s // %s belongs to %s%s\nSave only with :SudoWrite (password in the terminal)"):format(
        label,
        U.short(path),
        s.uid == 0 and "root" or ("UID " .. s.uid),
        writable and "" or ", read-only"
      )
    )
  end
end

local function tmpdir()
  local rt = vim.env.XDG_RUNTIME_DIR
  if rt and U.is_dir(rt) then return rt end
  return vim.fn.stdpath("run")
end

function M.sudo_write(buf)
  buf = buf or vim.api.nvim_get_current_buf()
  local path = vim.api.nvim_buf_get_name(buf)
  if path == "" then return U.err("SudoWrite: the buffer has no file name") end
  if vim.bo[buf].buftype ~= "" then return U.err("SudoWrite: not a file") end
  local tmp = ("%s/arasaka-sudo-%d-%d"):format(tmpdir(), uv.os_getpid(), uv.hrtime() % 1e9)
  local fd = uv.fs_open(tmp, "wx", 384) -- 0600, create only
  if not fd then return U.err("SudoWrite: cannot create a temp file") end
  uv.fs_close(fd)
  local ok, err = pcall(
    vim.api.nvim_buf_call,
    buf,
    function() vim.cmd("silent keepalt noautocmd write! " .. vim.fn.fnameescape(tmp)) end
  )
  if not ok then
    os.remove(tmp)
    return U.fail("SudoWrite", err)
  end
  local script = M._sudo .. ' tee -- "$1" < "$2" > /dev/null'
  require("arasaka.term").open({ "sh", "-c", script, "sh", path, tmp }, {
    title = "SUDO // " .. U.short(path, 50),
    width = 0.6,
    height = 0.3,
    on_exit = function(code)
      os.remove(tmp)
      if code == 0 and vim.api.nvim_buf_is_valid(buf) then
        vim.bo[buf].modified = false
        pcall(vim.api.nvim_buf_call, buf, function() vim.cmd("silent edit!") end)
        U.info("Saved (sudo): " .. U.short(path))
      else
        U.err("SudoWrite: FAILED (exit " .. tostring(code) .. ") – file unchanged")
      end
    end,
  })
end

function M.setup()
  vim.api.nvim_create_autocmd("BufReadPost", {
    group = vim.api.nvim_create_augroup("ArasakaRoot", { clear = true }),
    callback = function(a) M.check(a.buf) end,
  })
end

return M
