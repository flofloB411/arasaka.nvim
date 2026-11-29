-- Introduction in five short pages. Shown once at the first start (can be switched off),
-- later with :Tour. After that the reference is :help arasaka.
local U = require("arasaka.util")
local M = {}
local ns = vim.api.nvim_create_namespace("arasaka_tour")

M.flag = U.data .. "/tour_done"

-- { title, { {key or command, explanation}, ... } }
M.PAGES = {
  {
    "Welcome",
    {
      { "", "arasaka.nvim turns Neovim into a complete editor: explorer, search," },
      { "", "language servers, build/run/debug and git are ready to use." },
      { "", "Everything is a command, typed like any Vim command:" },
      { ":Files", "find a file" },
      { ":Grep", "search text in the project" },
      { ":Run", "run the program" },
      { "SPC", "the same, shorter: SPC f, SPC g, SPC r (Tab completes)" },
    },
  },
  {
    "Files",
    {
      { ":Files", "find a file in the project (Ctrl-p does the same)" },
      { ":Recent", "recently opened files" },
      { ":Explorer", "file tree at the side (a new, r rename, d trash, ? keys)" },
      { ":Projects", "switch project; projects you start nvim in are remembered" },
      { ":Grep text", "search text in the whole project" },
    },
  },
  {
    "Editing",
    {
      { "Ctrl-s", "save" },
      { "Ctrl-/", "comment line or selection" },
      { "Alt-j Alt-k", "move line or selection" },
      { ":Replace", "search and replace in the project" },
      { ":View", "reading view for Markdown (status line shows VIEW)" },
    },
  },
  {
    "Code",
    {
      { "gd  K", "go to definition / docs under the cursor" },
      { ":Run :Build", "run or build (C, C++, Python, shell, Lua, ...)" },
      { "F9  F5", "breakpoint / start debugger (F10 over, F11 into)" },
      { ":Diagnostics", "errors and warnings of the file" },
      { ":Terminal", "floating terminal" },
    },
  },
  {
    "From here on",
    {
      { ":help arasaka", "the manual: every command, key and option" },
      { ":Commands", "list of all commands (also SPC ?)" },
      { ":Settings", "change anything with Enter, saved automatically" },
      { ":checkhealth arasaka", "shows missing tools with the install command" },
      { ":Tour", "this introduction again" },
    },
  },
}

local state = { win = nil, page = 1 }

local function render(buf)
  local page = M.PAGES[state.page]
  local rows = {
    {},
    { { "  " .. vim.fn.toupper(page[1]), "ArasakaMenuCat" } },
    { { "  " .. string.rep("─", 64), "ArasakaMenuRule" } },
  }
  for _, it in ipairs(page[2]) do
    if it[1] == "" then
      rows[#rows + 1] = { { "  " .. it[2], "ArasakaMenuLabel" } }
    else
      rows[#rows + 1] =
        { { "  " }, { U.pad(" " .. it[1] .. " ", 22), "ArasakaMenuKey" }, { "  " .. it[2], "ArasakaMenuLabel" } }
    end
  end
  rows[#rows + 1] = {}
  local dots = {}
  for i = 1, #M.PAGES do
    dots[#dots + 1] = i == state.page and "●" or "○"
  end
  rows[#rows + 1] = {
    { "  " .. table.concat(dots, " "), "ArasakaMenuPointer" },
    { ("   %d/%d"):format(state.page, #M.PAGES), "ArasakaMenuDesc" },
  }
  U.render_rows(buf, ns, rows)
end

local function go(buf, d)
  state.page = math.max(1, math.min(#M.PAGES, state.page + d))
  render(buf)
end

function M.close()
  U.close_win(state.win)
  state.win = nil
  pcall(U.write_file, M.flag, os.date("%Y-%m-%d") .. "\n")
end

function M.open(page)
  if state.win and vim.api.nvim_win_is_valid(state.win) then return vim.api.nvim_set_current_win(state.win) end
  state.page = page or 1
  local buf = U.scratch("arasaka-tour")
  state.win = U.float(buf, {
    title = "INTRODUCTION",
    width = 92,
    height = 12,
    footer = { { " " .. "l / Enter next  //  h back  //  q close" .. " ", "ArasakaMenuDesc" } },
    winhl = "NormalFloat:ArasakaMenuNormal,FloatBorder:FloatBorder",
  })
  vim.wo[state.win].cursorline = false
  render(buf)
  local function map(k, fn) vim.keymap.set("n", k, fn, { buffer = buf, nowait = true, silent = true }) end
  for _, k in ipairs({ "l", "<CR>", "<Right>", "n", "<Space>", "j" }) do
    map(k, function()
      if state.page == #M.PAGES and (k == "<CR>" or k == "l" or k == "<Space>") then return M.close() end
      go(buf, 1)
    end)
  end
  for _, k in ipairs({ "h", "<Left>", "p", "<BS>", "k" }) do
    map(k, function() go(buf, -1) end)
  end
  for _, k in ipairs({ "q", "<Esc>" }) do
    map(k, M.close)
  end
  vim.api.nvim_create_autocmd(
    "BufLeave",
    { buffer = buf, once = true, callback = function() vim.schedule(M.close) end }
  )
end

-- show once at the first start (not in tests or without a UI)
function M.maybe_first_run()
  if vim.g.arasaka_tour == false or U.exists(M.flag) or #vim.api.nvim_list_uis() == 0 then return end
  vim.defer_fn(function()
    if vim.fn.mode() == "n" then M.open() end
  end, 120)
end

return M
