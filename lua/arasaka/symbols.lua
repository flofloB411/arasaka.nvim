-- Symbols via the language server: file outline, project search, breadcrumbs in the winbar.
local U = require("arasaka.util")
local M = {}

local KIND_ICON = {
  [2] = 0xf1b2,
  [5] = 0xf0e8,
  [6] = 0xf1b2,
  [7] = 0xf02b,
  [8] = 0xf02b,
  [9] = 0xf013,
  [10] = 0xf0cb,
  [11] = 0xf0e8,
  [12] = 0xf0e7,
  [13] = 0xf0f6,
  [14] = 0xf02a,
  [22] = 0xf0cb,
  [23] = 0xf0e8,
  [26] = 0xf0e7,
}
local KIND_NAME = {
  [2] = "Module",
  [5] = "Class",
  [6] = "Method",
  [7] = "Property",
  [8] = "Field",
  [9] = "Constructor",
  [10] = "Enum",
  [11] = "Interface",
  [12] = "Function",
  [13] = "Variable",
  [14] = "Constant",
  [22] = "Enum member",
  [23] = "Struct",
}

local function icon(kind) return KIND_ICON[kind] and U.icon(KIND_ICON[kind]) or "·" end

-- flatten nested DocumentSymbols (keep the depth)
function M.flatten(syms, depth, out)
  out = out or {}
  for _, s in ipairs(syms or {}) do
    local range = s.selectionRange or s.range or (s.location and s.location.range)
    out[#out + 1] = { name = s.name, kind = s.kind, depth = depth or 0, range = range, full = s.range or range }
    if s.children then M.flatten(s.children, (depth or 0) + 1, out) end
  end
  return out
end

local function request(buf, method, params, cb)
  local clients = vim.lsp.get_clients({ bufnr = buf, method = method })
  if #clients == 0 then return cb(nil, "no language server with " .. method) end
  clients[1]:request(method, params, function(err, res)
    vim.schedule(function() cb(res, err and err.message) end)
  end, buf)
end

function M.document()
  local buf = vim.api.nvim_get_current_buf()
  local win = vim.api.nvim_get_current_win()
  request(
    buf,
    "textDocument/documentSymbol",
    { textDocument = vim.lsp.util.make_text_document_params(buf) },
    function(res, err)
      if not res then return U.warn("Symbols: " .. (err or "none")) end
      local items = {}
      for _, s in ipairs(M.flatten(res)) do
        if s.range then
          items[#items + 1] = {
            text = string.rep("  ", s.depth) .. s.name,
            icon = icon(s.kind),
            hl = "ArasakaDashIcon",
            key = (KIND_NAME[s.kind] or "") .. " " .. (s.range.start.line + 1),
            data = s,
          }
        end
      end
      require("arasaka.picker").open({
        title = "SYMBOLS // " .. vim.fn.expand("%:t"),
        items = items,
        placeholder = "Search symbol",
        on_choice = function(it)
          if vim.api.nvim_win_is_valid(win) then vim.api.nvim_set_current_win(win) end
          vim.cmd("normal! m'")
          vim.api.nvim_win_set_cursor(0, { it.data.range.start.line + 1, it.data.range.start.character })
          vim.cmd("normal! zz")
        end,
      })
    end
  )
end

function M.workspace()
  local buf = vim.api.nvim_get_current_buf()
  U.input({ prompt = "Symbol in the project: ", default = vim.fn.expand("<cword>") }, function(q)
    if not q then return end
    request(buf, "workspace/symbol", { query = q }, function(res, err)
      if not res or #res == 0 then return U.warn("Symbols: " .. (err or "no matches")) end
      local items = {}
      for _, s in ipairs(res) do
        local uri = s.location and s.location.uri
        if uri then
          local path = vim.uri_to_fname(uri)
          items[#items + 1] = {
            text = s.name,
            icon = icon(s.kind),
            hl = "ArasakaDashIcon",
            key = vim.fn.fnamemodify(path, ":~:.") .. ":" .. (s.location.range.start.line + 1),
            data = { path = path, range = s.location.range },
          }
        end
      end
      require("arasaka.picker").open({
        title = "SYMBOLS // PROJECT",
        items = items,
        on_choice = function(it)
          vim.cmd("edit " .. vim.fn.fnameescape(it.data.path))
          vim.api.nvim_win_set_cursor(0, { it.data.range.start.line + 1, it.data.range.start.character })
        end,
      })
    end)
  end)
end

-- ---------------------------------------------------------------- breadcrumbs (winbar)

local cache = {} -- buf -> { tick, syms }

local function update(buf)
  if vim.g.arasaka_breadcrumbs == false then return end
  local c = cache[buf]
  local tick = vim.api.nvim_buf_get_changedtick(buf)
  if c and c.tick == tick then return end
  cache[buf] = { tick = tick, syms = c and c.syms or {} }
  request(
    buf,
    "textDocument/documentSymbol",
    { textDocument = vim.lsp.util.make_text_document_params(buf) },
    function(res)
      if res and vim.api.nvim_buf_is_valid(buf) then
        cache[buf].syms = M.flatten(res)
        vim.cmd("redrawstatus!")
      end
    end
  )
end

local function contains(r, line, col)
  if not r then return false end
  local s, e = r.start, r["end"]
  if line < s.line or line > e.line then return false end
  if line == s.line and col < s.character then return false end
  if line == e.line and col > e.character then return false end
  return true
end

function M.winbar()
  local win = vim.g.statusline_winid or vim.api.nvim_get_current_win()
  local buf = vim.api.nvim_win_get_buf(win)
  local name = vim.api.nvim_buf_get_name(buf)
  if name == "" then return "" end
  local path = vim.fn.fnamemodify(name, ":~:.")
  local parts = vim.split(path, "/", { plain = true })
  local ic, ichl = require("arasaka.icons").file(parts[#parts])
  local s = { "%#ArasakaCrumbDim# " }
  for i = 1, #parts - 1 do
    s[#s + 1] = parts[i]:gsub("%%", "%%%%") .. " › "
  end
  s[#s + 1] = "%#" .. ichl .. "#" .. ic .. " %#ArasakaCrumbFile#" .. parts[#parts]:gsub("%%", "%%%%")
  local c = cache[buf]
  if c and c.syms then
    local cur = vim.api.nvim_win_get_cursor(win)
    local line, col = cur[1] - 1, cur[2]
    for _, sym in ipairs(c.syms) do
      if
        contains(sym.full, line, col)
        and (
          sym.kind == 5
          or sym.kind == 6
          or sym.kind == 12
          or sym.kind == 9
          or sym.kind == 2
          or sym.kind == 23
          or sym.kind == 10
          or sym.kind == 11
        )
      then
        s[#s + 1] = "%#ArasakaCrumbDim# › %#ArasakaDashIcon#"
          .. icon(sym.kind)
          .. " %#ArasakaCrumbSym#"
          .. sym.name:gsub("%%", "%%%%")
      end
    end
  end
  return table.concat(s)
end

-- only normal file windows get the bar (not floats, explorer, terminal)
local function set_winbar(win)
  if not vim.api.nvim_win_is_valid(win) then return end
  local buf = vim.api.nvim_win_get_buf(win)
  local want = vim.g.arasaka_breadcrumbs ~= false
    and vim.api.nvim_win_get_config(win).relative == ""
    and vim.bo[buf].buftype == ""
    and vim.api.nvim_buf_get_name(buf) ~= ""
  vim.wo[win][0].winbar = want and "%{%v:lua.require'arasaka.symbols'.winbar()%}" or ""
end
M.set_winbar = set_winbar

function M.refresh_all()
  for _, w in ipairs(vim.api.nvim_list_wins()) do
    set_winbar(w)
  end
end

function M.setup()
  local grp = vim.api.nvim_create_augroup("ArasakaCrumbs", { clear = true })
  vim.api.nvim_create_autocmd({ "BufWinEnter", "WinEnter" }, {
    group = grp,
    callback = function() set_winbar(vim.api.nvim_get_current_win()) end,
  })
  vim.api.nvim_create_autocmd({ "LspAttach", "CursorHold", "BufWritePost", "InsertLeave" }, {
    group = grp,
    callback = function(a)
      if #vim.lsp.get_clients({ bufnr = a.buf, method = "textDocument/documentSymbol" }) > 0 then update(a.buf) end
    end,
  })
  vim.api.nvim_create_autocmd("BufWipeout", { group = grp, callback = function(a) cache[a.buf] = nil end })
end

return M
