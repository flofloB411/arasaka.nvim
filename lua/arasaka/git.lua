-- Git in the editor: preview/stage/reset hunks, blame (line + inline), diff against HEAD,
-- file history. Everything through the git program, asynchronous where it would slow you down.
local U = require("arasaka.util")
local G = require("arasaka.gitsigns")
local M = {}
local ns_blame = vim.api.nvim_create_namespace("arasaka_blame")

local function file()
  local p = vim.api.nvim_buf_get_name(0)
  if p == "" or vim.bo.buftype ~= "" then return nil end
  return p
end

local function git(args, opts)
  opts = opts or {}
  return vim
    .system(
      vim.list_extend({ "git", "-C", opts.cwd or vim.fs.dirname(file() or vim.fn.getcwd()) }, args),
      { text = true, stdin = opts.stdin, env = { GIT_OPTIONAL_LOCKS = "0" } }
    )
    :wait(10000)
end

local function current_hunk()
  local p = file()
  if not p then return nil, U.warn("Not a file") end
  if vim.bo.modified then vim.cmd("silent update") end
  local buf = vim.api.nvim_get_current_buf()
  G.refresh_sync(buf)
  local h = G.hunk_at(buf, vim.fn.line("."))
  if not h then return nil, U.info("No change under the cursor (]h jumps to the next one)") end
  return h, buf
end

function M.preview_hunk()
  local h = current_hunk()
  if not h then return end
  local lines = vim.list_extend({ h.head }, h.lines)
  local b = U.scratch("diff")
  vim.api.nvim_buf_set_lines(b, 0, -1, false, lines)
  vim.bo[b].modifiable = false
  local w = 0
  for _, l in ipairs(lines) do
    w = math.max(w, vim.fn.strdisplaywidth(l))
  end
  local win = vim.api.nvim_open_win(b, false, {
    relative = "cursor",
    row = 1,
    col = 0,
    width = math.min(w + 2, vim.o.columns - 4),
    height = math.min(#lines, 20),
    style = "minimal",
    border = "single",
    title = { { " CHANGE ", "FloatTitle" } },
    focusable = false,
    zindex = 60,
  })
  vim.api.nvim_create_autocmd(
    { "CursorMoved", "InsertEnter", "BufLeave" },
    { once = true, callback = function() U.close_win(win) end }
  )
end

function M.patch_for(h, header)
  local out = vim.deepcopy(header)
  out[#out + 1] = h.head
  vim.list_extend(out, h.lines)
  return table.concat(out, "\n") .. "\n"
end

function M.stage_hunk()
  local h, buf = current_hunk()
  if not h then return end
  local hunks = G.hunks[buf]
  local r = git({ "apply", "--cached", "--unidiff-zero", "-" }, { stdin = M.patch_for(h, hunks.header) })
  if r.code ~= 0 then return U.err("Stage: " .. vim.trim(r.stderr)) end
  G.refresh(buf)
  U.info(("Staged: lines %d–%d"):format(h[2], h[3]))
end

-- reset the hunk in the buffer to the index (undo with u)
function M.reset_hunk()
  local h, buf = current_hunk()
  if not h then return end
  local old = {}
  for _, l in ipairs(h.lines) do
    if l:sub(1, 1) == "-" then old[#old + 1] = l:sub(2) end
  end
  if h.new_count == 0 then
    vim.api.nvim_buf_set_lines(buf, h.new_start, h.new_start, false, old)
  else
    vim.api.nvim_buf_set_lines(buf, h.new_start - 1, h.new_start - 1 + h.new_count, false, old)
  end
  U.info("Change reset (in the buffer; u undoes it; remember to save)")
end

local function ago(t)
  local d = os.time() - t
  if d < 3600 then return ("vor %d min"):format(math.max(1, math.floor(d / 60))) end
  if d < 86400 then return ("vor %d h"):format(math.floor(d / 3600)) end
  if d < 86400 * 60 then return ("%d days ago"):format(math.floor(d / 86400)) end
  return os.date("%Y-%m-%d", t)
end

-- git blame --porcelain for one line -> { author, time, summary, hash } or nil
function M.blame(path, line, contents, cb)
  local args = { "git", "-C", vim.fs.dirname(path), "blame", "--porcelain", "-L", line .. "," .. line }
  if contents then vim.list_extend(args, { "--contents", "-" }) end
  vim.list_extend(args, { "--", path })
  vim.system(args, { text = true, stdin = contents, env = { GIT_OPTIONAL_LOCKS = "0" } }, function(r)
    if r.code ~= 0 then
      return vim.schedule(function() cb(nil) end)
    end
    local info = { hash = (r.stdout:match("^(%x+)") or ""):sub(1, 8) }
    info.author = r.stdout:match("\nauthor ([^\n]*)")
    info.time = tonumber(r.stdout:match("\nauthor%-time (%d+)"))
    info.summary = r.stdout:match("\nsummary ([^\n]*)")
    vim.schedule(function() cb(info) end)
  end)
end

local function buf_text()
  if not vim.bo.modified then return nil end
  return table.concat(vim.api.nvim_buf_get_lines(0, 0, -1, false), "\n") .. "\n"
end

function M.blame_line()
  local p = file()
  if not p then return end
  M.blame(p, vim.fn.line("."), buf_text(), function(i)
    if not i then return U.warn("Blame: file is not in git") end
    if i.hash:match("^0+$") then return U.info("Blame: not committed yet") end
    U.info(("%s  %s  %s\n%s"):format(i.hash, i.author or "?", i.time and ago(i.time) or "", i.summary or ""))
  end)
end

-- inline: author/time/message at the end of the cursor line (setting git_blame)
local blame_timer
local function inline_update()
  local buf = vim.api.nvim_get_current_buf()
  vim.api.nvim_buf_clear_namespace(buf, ns_blame, 0, -1)
  if not vim.g.arasaka_git_blame then return end
  local p = file()
  if not p or vim.fn.mode() ~= "n" then return end
  local line = vim.fn.line(".")
  M.blame(p, line, buf_text(), function(i)
    if not (i and vim.api.nvim_buf_is_valid(buf)) or vim.fn.line(".") ~= line then return end
    vim.api.nvim_buf_clear_namespace(buf, ns_blame, 0, -1)
    local text = i.hash:match("^0+$") and "  ◆ not committed yet"
      or ("  ◆ %s, %s · %s"):format(i.author or "?", i.time and ago(i.time) or "", i.summary or "")
    pcall(
      vim.api.nvim_buf_set_extmark,
      buf,
      ns_blame,
      line - 1,
      0,
      { virt_text = { { text, "ArasakaBlame" } }, virt_text_pos = "eol", hl_mode = "combine" }
    )
  end)
end

function M.setup_inline()
  vim.api.nvim_create_autocmd({ "CursorHold", "BufEnter" }, {
    group = vim.api.nvim_create_augroup("ArasakaBlame", { clear = true }),
    callback = function()
      if not vim.g.arasaka_git_blame then return end
      blame_timer = blame_timer or vim.uv.new_timer()
      blame_timer:stop()
      blame_timer:start(150, 0, vim.schedule_wrap(inline_update))
    end,
  })
  vim.api.nvim_create_autocmd({ "CursorMoved", "InsertEnter" }, {
    group = "ArasakaBlame",
    callback = function() pcall(vim.api.nvim_buf_clear_namespace, 0, ns_blame, 0, -1) end,
  })
end

-- diff against HEAD in a vertical split (q closes)
function M.diff_file()
  local p = file()
  if not p then return end
  local top = U.git_root(vim.fs.dirname(p))
  if not top then return U.warn("Not in a git repository") end
  local rel = p:sub(#top + 2)
  local r = git({ "show", "HEAD:" .. rel }, { cwd = top })
  if r.code ~= 0 then return U.warn("Diff: file is not in HEAD (new?)") end
  local ft = vim.bo.filetype
  local cur = vim.api.nvim_get_current_win()
  vim.cmd("diffthis")
  vim.cmd("leftabove vnew")
  local b = vim.api.nvim_get_current_buf()
  vim.bo[b].buftype, vim.bo[b].bufhidden, vim.bo[b].swapfile = "nofile", "wipe", false
  vim.api.nvim_buf_set_lines(b, 0, -1, false, vim.split(r.stdout:gsub("\n$", ""), "\n", { plain = true }))
  vim.bo[b].modifiable, vim.bo[b].filetype = false, ft
  vim.b[b].arasaka_title = "HEAD:" .. rel
  vim.cmd("diffthis")
  vim.keymap.set("n", "q", function()
    vim.cmd("diffoff!")
    vim.api.nvim_win_close(0, true)
    if vim.api.nvim_win_is_valid(cur) then vim.api.nvim_set_current_win(cur) end
  end, { buffer = b, nowait = true })
  vim.api.nvim_set_current_win(cur)
  U.info("Diff against HEAD – ]c/[c jump, do/dp take over, q in the left window closes")
end

function M.log_file()
  local p = file()
  if not p then return end
  local r =
    git({ "log", "--follow", "--date=short", "--pretty=format:%h  %ad  %<(14,trunc)%an  %s", "-n", "200", "--", p })
  if r.code ~= 0 or r.stdout == "" then return U.warn("History: no entries (not in git?)") end
  local items = {}
  for l in r.stdout:gmatch("[^\n]+") do
    items[#items + 1] = { text = l, data = l:match("^(%x+)") }
  end
  require("arasaka.picker").open({
    title = "HISTORY // " .. vim.fs.basename(p),
    items = items,
    placeholder = "Search commit",
    on_choice = function(it)
      local s = git({ "show", "--stat", "--patch", it.data, "--", p })
      local b = U.scratch("git")
      vim.api.nvim_buf_set_lines(b, 0, -1, false, vim.split(s.stdout, "\n", { plain = true }))
      vim.bo[b].modifiable = false
      vim.bo[b].filetype = "git"
      U.float(b, { title = "COMMIT " .. it.data, width = 120, height = 40 })
      vim.keymap.set("n", "q", "<Cmd>close<CR>", { buffer = b, nowait = true })
    end,
  })
end

return M
