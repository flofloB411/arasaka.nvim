-- REPL in a bottom panel: ipython/python, bash, node, luajit. Send line, selection or file.
-- Multi-line text is sent as "bracketed paste", so Python indentation survives.
local U = require("arasaka.util")
local M = { sessions = {} } -- ft -> { buf, job }

local function exe(b) return vim.fn.executable(b) == 1 end

function M.command(ft, root)
  if ft == "python" then
    local py = require("arasaka.build").venv_python(root or vim.fn.getcwd())
    local want = require("arasaka.settings").get("repl_python")
    if want == "ipython" and exe("ipython") then
      -- ipython from the venv if there is one, otherwise system-wide
      local ip = py ~= "python3" and (vim.fs.dirname(py) .. "/ipython") or "ipython"
      if not exe(ip) then ip = "ipython" end
      return { ip, "--no-autoindent", "--no-confirm-exit" }, "IPYTHON"
    end
    return { py, "-q" }, "PYTHON"
  elseif ft == "sh" or ft == "bash" then
    return { "bash", "--norc" }, "BASH"
  elseif ft == "zsh" then
    return { "zsh" }, "ZSH"
  elseif ft == "javascript" or ft == "typescript" then
    return { "node" }, "NODE"
  elseif ft == "lua" then
    if exe("luajit") then return { "luajit" }, "LUAJIT" end
    if exe("lua") then return { "lua" }, "LUA" end
  end
  return nil
end

local function find_win(buf)
  for _, w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    if vim.api.nvim_win_get_buf(w) == buf then return w end
  end
end

local function show(sess)
  local w = find_win(sess.buf)
  if w then return w end
  local cur = vim.api.nvim_get_current_win()
  vim.cmd("botright 12split")
  w = vim.api.nvim_get_current_win()
  vim.api.nvim_win_set_buf(w, sess.buf)
  vim.wo[w].number, vim.wo[w].relativenumber, vim.wo[w].winfixheight = false, false, true
  vim.api.nvim_set_current_win(cur)
  return w
end

local function ensure(ft)
  local sess = M.sessions[ft]
  if sess and vim.api.nvim_buf_is_valid(sess.buf) and vim.fn.jobwait({ sess.job }, 0)[1] == -1 then return sess end
  local cmd, name = M.command(ft)
  if not cmd then return nil, "no REPL for '" .. ft .. "'" end
  local cur = vim.api.nvim_get_current_win()
  local buf = vim.api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = "hide"
  vim.b[buf].arasaka_title = "REPL // " .. name
  vim.cmd("botright 12split")
  local w = vim.api.nvim_get_current_win()
  vim.api.nvim_win_set_buf(w, buf)
  vim.wo[w].number, vim.wo[w].relativenumber, vim.wo[w].winfixheight = false, false, true
  local ok, job = pcall(vim.fn.jobstart, cmd, { term = true })
  vim.api.nvim_set_current_win(cur)
  if not ok or job <= 0 then
    pcall(vim.api.nvim_buf_delete, buf, { force = true })
    return nil, "could not start: " .. cmd[1]
  end
  sess = { buf = buf, job = job, name = name }
  M.sessions[ft] = sess
  return sess
end

-- panel on/off; the first time starts the REPL
function M.toggle()
  local ft = vim.bo.filetype
  local sess = M.sessions[ft]
  if sess and vim.api.nvim_buf_is_valid(sess.buf) then
    local w = find_win(sess.buf)
    if w then
      if #vim.api.nvim_tabpage_list_wins(0) > 1 then vim.api.nvim_win_hide(w) end
      return
    end
    return show(sess)
  end
  local s, err = ensure(ft)
  if not s then return U.warn("REPL: " .. err) end
end

function M.send(text, ft)
  ft = ft or vim.bo.filetype
  local sess, err = ensure(ft)
  if not sess then return U.warn("REPL: " .. err) end
  show(sess)
  local lines = vim.split(text, "\n", { plain = true })
  while #lines > 0 and vim.trim(lines[#lines]) == "" do
    table.remove(lines)
  end
  if #lines == 0 then return end
  local payload
  if #lines == 1 then
    payload = lines[1] .. "\r"
  else
    -- remove the block indentation, then send as a paste
    local min
    for _, l in ipairs(lines) do
      if l:match("%S") then
        local n = #l:match("^%s*")
        min = min and math.min(min, n) or n
      end
    end
    for i, l in ipairs(lines) do
      lines[i] = l:sub((min or 0) + 1)
    end
    payload = "\27[200~" .. table.concat(lines, "\n") .. "\27[201~\r"
    if ft == "python" then payload = payload .. "\r" end
  end
  vim.fn.chansend(sess.job, payload)
  local w = find_win(sess.buf)
  if w then vim.api.nvim_win_call(w, function() vim.cmd("normal! G") end) end
end

function M.send_line() M.send(vim.api.nvim_get_current_line()) end

function M.send_selection()
  local a, b = vim.fn.getpos("v"), vim.fn.getpos(".")
  local mode = vim.fn.mode()
  local lines = vim.fn.getregion(a, b, { type = mode })
  vim.cmd("normal! \27")
  M.send(table.concat(lines, "\n"))
end

function M.send_file() M.send(table.concat(vim.api.nvim_buf_get_lines(0, 0, -1, false), "\n")) end

return M
