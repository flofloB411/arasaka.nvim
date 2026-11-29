-- :Commands (SPC ?): every arasaka command with its description, fuzzy searchable.
-- Enter runs it; commands that need an argument are put on the command line instead.
local M = {}

-- readable key names for :Keys ("<C-s>" -> "Ctrl-s")
function M.key_label(lhs)
  local s = lhs:gsub("<leader>", "SPC "):gsub("<Space>", "SPC ")
  s = s:gsub("<C%-([%w_/]+)>", "Ctrl-%1"):gsub("<A%-([%w_/]+)>", "Alt-%1"):gsub("<S%-([%w_/]+)>", "Shift-%1")
  s = s:gsub("<(F%d+)>", "%1"):gsub("<Esc>", "Esc"):gsub("<CR>", "Enter"):gsub("<Tab>", "Tab")
  return vim.trim(s)
end

function M.items()
  local C = require("arasaka.commands")
  local items = {}
  for _, g in ipairs(C.GROUP_ORDER) do
    for _, c in ipairs(C.LIST) do
      if c[2] == g then
        items[#items + 1] = {
          text = c[1] .. "  " .. c[3],
          key = g,
          hl = "ArasakaDashIcon",
          data = { name = c[1], needs_arg = c[5] and c[5].nargs == 1 },
        }
      end
    end
  end
  return items
end

local function run(item)
  local d = item.data
  if d.needs_arg then return vim.api.nvim_feedkeys(":" .. d.name .. " ", "n", false) end
  vim.cmd(d.name)
end

function M.open(query)
  require("arasaka.picker").open({
    title = "Commands",
    items = M.items(),
    on_choice = run,
    query = query,
  })
end

return M
