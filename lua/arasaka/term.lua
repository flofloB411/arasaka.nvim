-- Floating terminal with a red border: fzf finder, lazygit, run, shell, sudo.
local U = require("arasaka.util")
local M = {}

local function geometry(o)
  local cols, lines = vim.o.columns, vim.o.lines
  local w = math.floor(cols * (o.width or 0.85))
  local h = math.floor((lines - 2) * (o.height or 0.8))
  return {
    relative = "editor",
    width = math.max(20, w),
    height = math.max(5, h),
    row = math.floor((lines - h) / 2) - 1,
    col = math.floor((cols - w) / 2),
  }
end

-- cmd: list or string; o: title, width, height (fractions), cwd, env, keep, on_exit(code)
function M.open(cmd, o)
  o = o or {}
  local buf = vim.api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = "wipe"
  local g = geometry(o)
  g.style, g.border, g.zindex = "minimal", "single", 60
  g.title = { { " 荒坂 ", "ArasakaMenuSeal" }, { " " .. (o.title or "TERMINAL") .. " ", "FloatTitle" } }
  g.title_pos = "left"
  vim.b[buf].arasaka_title = o.title or "TERMINAL"
  local win = vim.api.nvim_open_win(buf, true, g)
  vim.wo[win].winhighlight = "NormalFloat:Normal,FloatBorder:FloatBorder"
  local t = { buf = buf, win = win }

  local function close()
    U.close_win(win)
    if vim.api.nvim_buf_is_valid(buf) then pcall(vim.api.nvim_buf_delete, buf, { force = true }) end
  end
  t.close = close

  local ok, job = pcall(vim.fn.jobstart, cmd, {
    term = true,
    cwd = o.cwd,
    env = o.env,
    on_exit = function(_, code)
      vim.schedule(function()
        if o.keep and vim.api.nvim_buf_is_valid(buf) then
          vim.cmd.stopinsert()
          vim.api.nvim_win_set_config(win, {
            footer = {
              {
                code == 0 and " DONE // 0 " or (" FAILED // exit " .. code .. " "),
                code == 0 and "ArasakaToastInfo" or "ArasakaToastError",
              },
              { " q or Enter closes ", "ArasakaMenuDesc" },
            },
            footer_pos = "left",
          })
          for _, k in ipairs({ "q", "<CR>", "<Esc>" }) do
            vim.keymap.set("n", k, close, { buffer = buf, nowait = true })
          end
        else
          close()
        end
        if o.on_exit then U.try("Terminal", o.on_exit, code, buf) end
      end)
    end,
  })
  if not ok or job <= 0 then
    close()
    U.err("Terminal: could not start (" .. tostring(type(cmd) == "table" and cmd[1] or cmd) .. ")")
    return nil
  end
  t.job = job
  vim.api.nvim_create_autocmd("VimResized", {
    buffer = buf,
    callback = function()
      if vim.api.nvim_win_is_valid(win) then vim.api.nvim_win_set_config(win, geometry(o)) end
    end,
  })
  vim.cmd.startinsert()
  return t
end

-- show/hide the shell (the buffer is kept)
local shell = {}
function M.toggle_shell(cwd)
  if shell.win and vim.api.nvim_win_is_valid(shell.win) then
    vim.api.nvim_win_hide(shell.win)
    shell.win = nil
    return
  end
  if shell.buf and vim.api.nvim_buf_is_valid(shell.buf) and not cwd then
    local g = geometry({})
    g.style, g.border, g.zindex = "minimal", "single", 60
    g.title = { { " 荒坂 ", "ArasakaMenuSeal" }, { " SHELL ", "FloatTitle" } }
    shell.win = vim.api.nvim_open_win(shell.buf, true, g)
    vim.wo[shell.win].winhighlight = "NormalFloat:Normal,FloatBorder:FloatBorder"
    vim.cmd.startinsert()
    return
  end
  local t = M.open({ vim.o.shell }, { title = "SHELL // " .. U.short(cwd or vim.fn.getcwd(), 40), cwd = cwd })
  if not t then return end
  vim.bo[t.buf].bufhidden = "hide"
  shell.buf, shell.win = t.buf, t.win
end

function M.lazygit()
  if vim.fn.executable("lazygit") == 0 then return U.err("lazygit is missing (package: lazygit)") end
  local dir = vim.fn.expand("%:p:h")
  if vim.bo.buftype ~= "" or dir == "" or not U.is_dir(dir) then dir = vim.fn.getcwd() end
  M.open({ "lazygit" }, {
    title = "LAZYGIT",
    width = 0.94,
    height = 0.92,
    cwd = U.git_root(dir) or dir,
    on_exit = function()
      vim.cmd("silent! checktime")
      if package.loaded["arasaka.gitsigns"] then require("arasaka.gitsigns").refresh_all() end
      if package.loaded["arasaka.explorer"] then require("arasaka.explorer").refresh() end
    end,
  })
end

return M
