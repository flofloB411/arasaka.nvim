-- Right-click menu (PopUp) with the most important actions; entries adapt
-- (language server? file? selection?). Neovim shows it with mousemodel=popup_setpos.
local M = {}

local ITEMS = {
  { "n", "Go to definition", "<Cmd>lua vim.lsp.buf.definition()<CR>", "lsp" },
  { "n", "Show references", "<Cmd>lua vim.lsp.buf.references()<CR>", "lsp" },
  { "n", "Rename symbol", "<Cmd>lua vim.lsp.buf.rename()<CR>", "lsp" },
  { "n", "Code action", "<Cmd>lua vim.lsp.buf.code_action()<CR>", "lsp" },
  { "n", "Documentation (hover)", "<Cmd>lua vim.lsp.buf.hover()<CR>", "lsp" },
  { "n", "-1-", "", nil },
  { "n", "Format", "<Cmd>Format<CR>", "file" },
  { "n", "Toggle comment", "<Cmd>normal gcc<CR>", "file" },
  { "n", "Toggle breakpoint", "<Cmd>lua require('arasaka.build').toggle_breakpoint()<CR>", "file" },
  { "n", "Run", "<Cmd>lua require('arasaka.build').run()<CR>", "file" },
  { "n", "-2-", "", nil },
  { "n", "Reveal file in explorer", "<Cmd>lua require('arasaka.explorer').reveal()<CR>", "file" },
  { "n", "Copy file path", "<Cmd>lua require('arasaka.qol').copy_path()<CR>", "file" },
  { "n", "Git: blame this line", "<Cmd>lua require('arasaka.git').blame_line()<CR>", "file" },
  { "n", "-3-", "", nil },
  { "n", "Commands", "<Cmd>Commands<CR>", nil },
  { "v", "Copy", '"+y', nil },
  { "v", "Cut", '"+d', nil },
  { "v", "Toggle comment", "<Cmd>normal gc<CR>", nil },
  { "v", "Send to REPL", "<Cmd>lua require('arasaka.repl').send_selection()<CR>", nil },
  { "v", "Search selection (project)", "<Cmd>lua require('arasaka.finder').grep_selection()<CR>", nil },
  { "n", "Paste", '"+gP', nil },
  { "n", "Select all", "ggVG", nil },
}

local function menu_name(label) return "PopUp." .. label:gsub("([ .\\])", "\\%1") end

function M.build()
  pcall(vim.cmd, "aunmenu PopUp")
  for _, it in ipairs(ITEMS) do
    if it[2]:match("^%-%d%-$") then
      pcall(vim.cmd, ("anoremenu PopUp.-sep%s- <Nop>"):format(it[2]:match("%d")))
    else
      local cmd = it[1] == "v" and "vnoremenu" or "nnoremenu"
      vim.cmd(("%s %s %s"):format(cmd, menu_name(it[2]), it[3]))
    end
  end
end

-- before opening: grey out entries that need a language server or a file
local function adjust()
  local has_lsp = #vim.lsp.get_clients({ bufnr = 0 }) > 0
  local is_file = vim.bo.buftype == "" and vim.api.nvim_buf_get_name(0) ~= ""
  for _, it in ipairs(ITEMS) do
    if it[4] and it[1] == "n" then
      local on = (it[4] == "lsp" and has_lsp) or (it[4] == "file" and is_file)
      pcall(vim.cmd, ("nmenu %s %s"):format(on and "enable" or "disable", menu_name(it[2])))
    end
  end
end

function M.setup()
  vim.o.mousemodel = "popup_setpos"
  M.build()
  vim.api.nvim_create_autocmd("MenuPopup", {
    group = vim.api.nvim_create_augroup("ArasakaContextMenu", { clear = true }),
    callback = adjust,
  })
end

return M
