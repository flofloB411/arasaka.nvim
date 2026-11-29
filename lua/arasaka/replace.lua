-- Search & replace: in the project (rg -> quickfix -> :cfdo s///, undo per file with u)
-- and in the file (:s with live preview). Literal search, case sensitive.
local U = require("arasaka.util")
local M = {}

local function word()
  local w = vim.fn.expand("<cword>")
  return w ~= "" and w or nil
end

-- rg --vimgrep, literal; returns the match lines
function M.search(pat, cwd)
  if vim.fn.executable("rg") == 0 then return nil, "ripgrep is missing (package: ripgrep)" end
  -- folder as search path (not cwd): rg then returns absolute paths, so quickfix resolves nothing wrongly
  cwd = vim.fn.fnamemodify(cwd or vim.fn.getcwd(), ":p"):gsub("/$", "")
  local r = vim
    .system(
      { "rg", "--vimgrep", "--fixed-strings", "--case-sensitive", "--hidden", "-g", "!.git", "--", pat, cwd },
      { text = true }
    )
    :wait(20000)
  if r.code > 1 then return nil, vim.trim(r.stderr or "rg error") end
  return vim.split(r.stdout or "", "\n", { trimempty = true })
end

-- text for :s in \V mode (only \ and / are special)
local function esc_pat(s) return (s:gsub("\\", "\\\\"):gsub("/", "\\/")) end
local function esc_rep(s) return (s:gsub("\\", "\\\\"):gsub("/", "\\/"):gsub("&", "\\&"):gsub("~", "\\~")) end
M._esc_pat, M._esc_rep = esc_pat, esc_rep

function M.apply(pat, rep, lines)
  -- only absolute, existing files (guards against creating new empty files)
  local safe = vim.tbl_filter(function(l)
    local f = l:match("^(.-):%d+:%d+:")
    return f and f:sub(1, 1) == "/" and vim.uv.fs_stat(f) ~= nil
  end, lines)
  if #safe == 0 then return 0 end
  vim.fn.setqflist({}, " ", { title = "荒坂 // Replace: " .. pat, lines = safe, efm = "%f:%l:%c:%m" })
  local files = {}
  for _, it in ipairs(vim.fn.getqflist()) do
    files[it.bufnr] = true
  end
  local cmd = ("cfdo keeppatterns %%s/\\V\\C%s/%s/ge | update"):format(esc_pat(pat), esc_rep(rep))
  local ok, err = pcall(vim.cmd, cmd)
  if not ok then return nil, err end
  return vim.tbl_count(files)
end

function M.project(pat)
  local cwd = vim.fn.getcwd()
  local function step2(p)
    local lines, err = M.search(p, cwd)
    if not lines then return U.err("Replace: " .. err) end
    if #lines == 0 then return U.warn(('Replace: "%s" not found'):format(p)) end
    local files = {}
    for _, l in ipairs(lines) do
      files[vim.fn.fnamemodify(l:match("^(.-):%d+:"), ":~:.")] = true
    end
    local nfiles = vim.tbl_count(files)
    U.input({ prompt = ("Replace with (%d matches in %d files): "):format(#lines, nfiles) }, function(rep)
      if rep == nil then return end
      local list = {}
      for f in pairs(files) do
        list[#list + 1] = "  " .. f
      end
      table.sort(list)
      if #list > 8 then
        list = vim.list_extend(vim.list_slice(list, 1, 8), { ("  … and %d more"):format(#list - 8) })
      end
      if
        not U.confirm(
          ('Replace "%s" → "%s" in %d files?\n%s\n(undo: open the file, u)'):format(
            p,
            rep,
            nfiles,
            table.concat(list, "\n")
          ),
          "Replace"
        )
      then
        return
      end
      local n, e = M.apply(p, rep, lines)
      if not n then return U.err("Replace: " .. tostring(e)) end
      U.info(("Replaced in %d files – list: :copen"):format(n))
    end)
  end
  if pat then return step2(pat) end
  U.input({ prompt = "Search (literal, project): ", default = word() }, function(p)
    if p and p ~= "" then step2(p) end
  end)
end

-- in the file: :%s pre-filled, replacements are shown live (inccommand=split)
function M.buffer()
  local w = word() or ""
  local keys = (":%%s/\\V\\C%s//gc"):format(esc_pat(w))
  vim.api.nvim_feedkeys(keys .. vim.api.nvim_replace_termcodes("<Left><Left><Left>", true, false, true), "n", false)
end

function M.todos()
  local lines = M.search_regex([[\b(TODO|FIXME|HACK|XXX|BUG)\b]])
  if not lines then return end
  if #lines == 0 then return U.info("No TODO/FIXME in the project") end
  vim.fn.setqflist({}, " ", { title = "荒坂 // TODO/FIXME", lines = lines, efm = "%f:%l:%c:%m" })
  vim.cmd("botright copen 12")
end

function M.search_regex(re)
  if vim.fn.executable("rg") == 0 then return U.err("ripgrep is missing (package: ripgrep)") end
  local r = vim
    .system({ "rg", "--vimgrep", "--hidden", "-g", "!.git", "-e", re, vim.fn.getcwd() }, { text = true })
    :wait(20000)
  return vim.split(r.stdout or "", "\n", { trimempty = true })
end

return M
