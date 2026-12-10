-- INFO tab of the bottom panel: what is under the cursor? Type/value (hover) and where it comes from
-- (definition with its source line). Updates by itself while the cursor rests on a symbol.
local U = require("arasaka.util")
local M = {}

local st = { word = nil, hover = nil, defs = nil, id = 0, pos = nil }

local function client_of(buf)
  for _, c in ipairs(vim.lsp.get_clients({ bufnr = buf })) do
    if c:supports_method("textDocument/hover") then return c end
  end
end

-- hover result -> plain text lines (code fences removed, blank runs collapsed)
function M.hover_lines(result)
  if not result or not result.contents then return {} end
  local ok, lines = pcall(vim.lsp.util.convert_input_to_markdown_lines, result.contents)
  if not ok then return {} end
  local out = {}
  for _, l in ipairs(lines) do
    if not l:match("^%s*```") and not l:match("^%s*%-%-%-+%s*$") then
      l = l:gsub("\\([%[%]%(%)%*_`#<>~|])", "%1")
      if l ~= "" or (out[#out] and out[#out] ~= "") then out[#out + 1] = l end
    end
  end
  while out[#out] == "" do
    out[#out] = nil
  end
  return out
end

local function line_of(uri, lnum)
  local path = vim.uri_to_fname(uri)
  local b = vim.fn.bufnr(path)
  if b > 0 and vim.api.nvim_buf_is_loaded(b) then
    return vim.api.nvim_buf_get_lines(b, lnum, lnum + 1, false)[1], path
  end
  local ok, lines = pcall(vim.fn.readfile, path, "", lnum + 1)
  return ok and lines[lnum + 1] or nil, path
end

-- ask the language server (hover + definition), then redraw the tab
function M.update()
  local panel = require("arasaka.panel")
  local win = panel.code_win()
  if not win then return end
  local buf = vim.api.nvim_win_get_buf(win)
  if vim.bo[buf].buftype ~= "" then return end
  local c = client_of(buf)
  local at = vim.api.nvim_win_call(win, function() return { vim.fn.expand("<cword>"), vim.api.nvim_win_get_cursor(0) } end)
  local word, pos = at[1], at[2]
  local key = ("%d:%d:%d"):format(buf, pos[1], pos[2])
  if st.pos == key then return end
  st.pos = key
  st.id = st.id + 1
  local id = st.id
  st.word, st.hover, st.defs, st.nolsp = word, nil, nil, c == nil
  if not c or word == "" then return panel.render() end
  local params = vim.api.nvim_win_call(win, function() return vim.lsp.util.make_position_params(0, c.offset_encoding) end)
  local pending = 2
  local function done()
    pending = pending - 1
    if pending == 0 and id == st.id then vim.schedule(panel.render) end
  end
  c:request("textDocument/hover", params, function(_, res)
    if id == st.id then st.hover = M.hover_lines(res) end
    done()
  end, buf)
  c:request("textDocument/definition", params, function(_, res)
    if id == st.id and res then
      local list = vim.islist(res) and res or { res }
      st.defs = {}
      for _, l in ipairs(list) do
        local uri = l.uri or l.targetUri
        local range = l.range or l.targetSelectionRange or l.targetRange
        if uri and range then
          local text, path = line_of(uri, range.start.line)
          st.defs[#st.defs + 1] = {
            file = path,
            lnum = range.start.line + 1,
            col = range.start.character + 1,
            text = text and vim.trim(text) or "",
          }
        end
      end
    end
    done()
  end, buf)
end

local function render()
  local lines, hls, map = {}, {}, {}
  local function add(text, hl, item)
    lines[#lines + 1] = text
    if hl then hls[#hls + 1] = { #lines - 1, 0, #text, hl } end
    if item then map[#lines] = item end
  end
  if not st.word or st.word == "" then
    add("  Put the cursor on a name – type, value and origin show up here.", "ArasakaPanelDim")
    return { lines = lines, hls = hls, map = map }
  end
  add(" " .. st.word, "ArasakaPanelFile")
  if st.nolsp then
    add("  No language server for this file", "ArasakaPanelDim")
    return { lines = lines, hls = hls, map = map }
  end
  if st.hover == nil then
    add("  …", "ArasakaPanelDim")
  elseif #st.hover == 0 then
    add("  (no type information)", "ArasakaPanelDim")
  else
    for i, l in ipairs(st.hover) do
      if i > 14 then
        add("  …", "ArasakaPanelDim")
        break
      end
      add("  " .. l, i == 1 and "ArasakaPanelInfo" or nil)
    end
  end
  if st.defs and #st.defs > 0 then
    add("")
    add(" DEFINED IN", "ArasakaPanelDim")
    local root = vim.fn.getcwd()
    for _, d in ipairs(st.defs) do
      local rel = vim.startswith(d.file, root .. "/") and d.file:sub(#root + 2) or U.short(d.file)
      local head = ("  %s:%d:%d"):format(rel, d.lnum, d.col)
      add(head, "ArasakaPanelFile", d)
      if d.text ~= "" then add("    " .. d.text, nil, d) end
    end
  end
  return { lines = lines, hls = hls, map = map }
end

local timer
function M.register(panel)
  panel.register("info", {
    label = "INFO",
    wrap = true,
    render = render,
    keys = function(buf)
      vim.keymap.set("n", "<CR>", function()
        local it = panel.item_at_cursor()
        if it then panel.jump(it.file, it.lnum, it.col) end
      end, { buffer = buf, silent = true, nowait = true, desc = "Go to the definition" })
    end,
    on_show = function() M.update() end,
  })
  local g = vim.api.nvim_create_augroup("arasaka_info", { clear = true })
  vim.api.nvim_create_autocmd({ "CursorMoved", "CursorHold" }, {
    group = g,
    callback = function()
      if not (panel.is_open() and panel.current == "info") then return end
      if vim.api.nvim_get_current_win() == panel.win then return end
      timer = timer or vim.uv.new_timer()
      timer:stop()
      timer:start(200, 0, vim.schedule_wrap(function() pcall(M.update) end))
    end,
  })
end

return M
