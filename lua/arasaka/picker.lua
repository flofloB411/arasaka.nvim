-- Picker with fuzzy filter (like the VS Code command palette): input line + list as floats.
-- picker.open({ title, items = { {text, key?, hl?, icon?, data?}, ... }, on_choice = fn(item) })
local U = require("arasaka.util")
local api = vim.api
local M = {}
local ns = api.nvim_create_namespace("arasaka_picker")

function M.open(o)
  local items = o.items or {}
  local cols, lines = vim.o.columns, vim.o.lines
  local width = math.max(40, math.min(o.width or 96, cols - 6))
  local list_h = math.max(3, math.min(o.height or 16, lines - 10))
  local col = math.floor((cols - width) / 2)
  local row = math.max(1, math.floor(lines * 0.12))

  local ibuf = U.scratch("arasaka-picker-input")
  vim.bo[ibuf].modifiable = true
  local lbuf = U.scratch("arasaka-picker")
  vim.b[ibuf].arasaka_title = o.title or "Commands"
  local iwin = api.nvim_open_win(ibuf, true, {
    relative = "editor",
    row = row,
    col = col,
    width = width,
    height = 1,
    style = "minimal",
    border = "single",
    zindex = 80,
    title = { { " 荒坂 ", "ArasakaMenuSeal" }, { " " .. (o.title or "Commands") .. " ", "FloatTitle" } },
    title_pos = "left",
  })
  local lwin = api.nvim_open_win(lbuf, false, {
    relative = "editor",
    row = row + 3,
    col = col,
    width = width,
    height = list_h,
    style = "minimal",
    border = "single",
    zindex = 80,
    focusable = true,
    footer = { { " " .. "Enter run // Esc close" .. " ", "ArasakaMenuDesc" } },
    footer_pos = "right",
  })
  vim.wo[iwin].winhighlight = "NormalFloat:ArasakaMenuNormal,FloatBorder:FloatBorder"
  vim.wo[lwin].winhighlight = "NormalFloat:ArasakaMenuNormal,FloatBorder:ArasakaMenuRule"
  vim.wo[lwin].cursorline = false
  api.nvim_buf_set_extmark(ibuf, ns, 0, 0, {
    virt_text = { { o.placeholder or "Search command", "ArasakaMenuDesc" } },
    virt_text_pos = "overlay",
    id = 1,
  })

  local shown, sel, closed = {}, 1, false
  local texts = vim.tbl_map(function(it) return it.text end, items)

  local function close()
    if closed then return end
    closed = true
    vim.cmd.stopinsert()
    U.close_win(iwin)
    U.close_win(lwin)
  end

  local function draw()
    local out, marks = {}, {}
    for i, it in ipairs(shown) do
      local icon = it.icon and (it.icon .. " ") or ""
      local left = " " .. icon .. it.text
      local key = it.key and (it.key .. " ") or ""
      local pad = width - U.dw(left) - U.dw(key)
      out[i] = left .. string.rep(" ", math.max(1, pad)) .. key
      marks[i] = { #(" " .. icon), it.pos or {}, #out[i] - #key, #key, it.hl }
    end
    if #out == 0 then out = { "  " .. "no matches" } end
    vim.bo[lbuf].modifiable = true
    api.nvim_buf_set_lines(lbuf, 0, -1, false, out)
    vim.bo[lbuf].modifiable = false
    api.nvim_buf_clear_namespace(lbuf, ns, 0, -1)
    for i, m in ipairs(marks) do
      if m[5] then api.nvim_buf_set_extmark(lbuf, ns, i - 1, 1, { end_col = m[1], hl_group = m[5] }) end
      for _, p in ipairs(m[2]) do
        -- matchfuzzypos returns character positions; convert to bytes
        local b = vim.str_byteindex(shown[i].text, "utf-32", p, false)
        local e = vim.str_byteindex(shown[i].text, "utf-32", p + 1, false)
        api.nvim_buf_set_extmark(
          lbuf,
          ns,
          i - 1,
          m[1] + b,
          { end_col = m[1] + e, hl_group = "ArasakaPickerMatch", priority = 120 }
        )
      end
      if m[4] > 0 then
        api.nvim_buf_set_extmark(lbuf, ns, i - 1, m[3], { end_col = m[3] + m[4], hl_group = "ArasakaMenuKey" })
      end
    end
    if #shown > 0 then
      sel = math.max(1, math.min(sel, #shown))
      api.nvim_buf_set_extmark(lbuf, ns, sel - 1, 0, { line_hl_group = "ArasakaMenuSel", priority = 50 })
      api.nvim_buf_set_extmark(
        lbuf,
        ns,
        sel - 1,
        0,
        { virt_text = { { "▶", "ArasakaMenuPointer" } }, virt_text_pos = "overlay", priority = 130 }
      )
      pcall(api.nvim_win_set_cursor, lwin, { sel, 0 })
    end
    pcall(api.nvim_win_set_config, lwin, {
      footer = {
        { (" %d/%d // %s "):format(#shown, #items, "Enter run // Esc close"), "ArasakaMenuDesc" },
      },
      footer_pos = "right",
    })
  end

  local function filter()
    local q = api.nvim_buf_get_lines(ibuf, 0, 1, false)[1] or ""
    if q == "" then
      api.nvim_buf_set_extmark(ibuf, ns, 0, 0, {
        virt_text = { { o.placeholder or "Search command", "ArasakaMenuDesc" } },
        virt_text_pos = "overlay",
        id = 1,
      })
      shown = {}
      for i, it in ipairs(items) do
        shown[i] = vim.tbl_extend("force", it, { pos = nil })
      end
    else
      pcall(api.nvim_buf_del_extmark, ibuf, ns, 1)
      local res = vim.fn.matchfuzzypos(texts, q)
      shown = {}
      local by_text = {}
      for i, it in ipairs(items) do
        by_text[it.text] = by_text[it.text] or {}
        table.insert(by_text[it.text], i)
      end
      local used = {}
      for k, t in ipairs(res[1]) do
        for _, idx in ipairs(by_text[t]) do
          if not used[idx] then
            used[idx] = true
            shown[#shown + 1] = vim.tbl_extend("force", items[idx], { pos = res[2][k] })
            break
          end
        end
      end
    end
    sel = 1
    draw()
  end

  local function choose(i)
    local it = shown[i or sel]
    close()
    if it and o.on_choice then vim.schedule(function() U.try(o.title or "Choice", o.on_choice, it) end) end
  end

  local function move(d)
    if #shown == 0 then return end
    sel = (sel - 1 + d) % #shown + 1
    draw()
  end

  local function imap(lhs, fn) vim.keymap.set({ "i", "n" }, lhs, fn, { buffer = ibuf, nowait = true }) end
  imap("<CR>", function() choose() end)
  imap("<Esc>", close)
  imap("<C-c>", close)
  for _, k in ipairs({ "<Down>", "<C-n>", "<C-j>", "<Tab>" }) do
    imap(k, function() move(1) end)
  end
  for _, k in ipairs({ "<Up>", "<C-p>", "<C-k>", "<S-Tab>" }) do
    imap(k, function() move(-1) end)
  end
  vim.keymap.set("n", "q", close, { buffer = ibuf, nowait = true })
  vim.keymap.set("n", "<LeftRelease>", function() choose(api.nvim_win_get_cursor(lwin)[1]) end, { buffer = lbuf })
  vim.keymap.set("n", "<CR>", function() choose(api.nvim_win_get_cursor(lwin)[1]) end, { buffer = lbuf })
  vim.keymap.set("n", "<Esc>", close, { buffer = lbuf })

  api.nvim_create_autocmd({ "TextChangedI", "TextChanged" }, { buffer = ibuf, callback = filter })
  api.nvim_create_autocmd("WinLeave", {
    buffer = ibuf,
    callback = function()
      vim.schedule(function()
        if closed then return end
        if api.nvim_get_current_win() ~= lwin then close() end
      end)
    end,
  })
  api.nvim_create_autocmd("WinLeave", {
    buffer = lbuf,
    callback = function()
      vim.schedule(function()
        if not closed and api.nvim_get_current_win() ~= iwin then close() end
      end)
    end,
  })
  if o.query and o.query ~= "" then api.nvim_buf_set_lines(ibuf, 0, -1, false, { o.query }) end
  filter()
  vim.cmd.startinsert({ bang = true })
  return {
    close = close,
    filter = filter,
    choose = choose,
    move = move,
    input = ibuf,
    list = lbuf,
    shown = function() return shown end,
  }
end

return M
