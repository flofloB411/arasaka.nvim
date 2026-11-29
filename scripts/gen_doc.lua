-- Builds doc/arasaka.txt from scripts/doc/arasaka.txt and the tables in the code (commands, keys,
-- settings), then runs :helptags. Usage: nvim --headless -u NONE -l scripts/gen_doc.lua (or: make doc)
local root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h")
vim.opt.rtp:prepend(root)
-- isolated data, so stored settings cannot change the documented defaults
local tmp = vim.fn.tempname()
vim.env.XDG_DATA_HOME, vim.env.XDG_STATE_HOME = tmp, tmp
package.loaded["arasaka.util"] = nil

-- argument signatures shown in the help (the commands themselves only know nargs)
local SIG = {
  Explorer = "[!] [dir]",
  Grep = "[text]",
  Replace = "[file]",
  Symbols = "[project]",
  Diagnostics = "[all]",
  DiffWith = "[file]",
  ReplSend = "[file]",
  Hunk = "[preview|stage|reset]",
  Settings = "[tools]",
  Toggle = "{setting}",
  Cd = "{name}",
  Indent = "[2|4|8|tab]",
  Close = "[!]",
}

local function pad(s, w) return s .. string.rep(" ", math.max(1, w - vim.fn.strdisplaywidth(s))) end

-- wrap text after prefix at 78 columns, continuation lines indented by indent
local function wrap(prefix, text, indent)
  local out, line, fresh = {}, prefix, true
  for word in text:gmatch("%S+") do
    if not fresh and vim.fn.strdisplaywidth(line .. " " .. word) > 78 then
      out[#out + 1] = line
      line, fresh = string.rep(" ", indent), true
    end
    line = fresh and (line .. word) or (line .. " " .. word)
    fresh = false
  end
  out[#out + 1] = line
  return out
end

local function keys_block()
  local KH = require("arasaka.keyhelp")
  local out = {}
  for _, sec in ipairs(KH.sections()) do
    out[#out + 1] = ""
    out[#out + 1] = vim.fn.toupper(sec[1]) .. " ~"
    for _, e in ipairs(sec[2]) do
      vim.list_extend(out, wrap("  " .. pad(e[1], 18), e[2], 20))
    end
  end
  return out
end

local function commands_block()
  local C = require("arasaka.commands")
  local out = {}
  for _, g in ipairs(C.GROUP_ORDER) do
    out[#out + 1] = ""
    out[#out + 1] = vim.fn.toupper(g) .. " ~"
    for _, c in ipairs(C.LIST) do
      if c[2] == g then
        local o = c[5] or {}
        local sig = SIG[c[1]] or (o.nargs == 1 and "{arg}" or (o.nargs == "?" or o.nargs == "*") and "[args]" or "")
        if o.range then sig = (sig ~= "" and (sig .. " ") or "") .. "[range]" end
        local head = ":" .. c[1] .. (sig ~= "" and (" " .. sig) or "")
        local tag = "*:" .. c[1] .. "*"
        out[#out + 1] = head .. string.rep(" ", math.max(2, 78 - vim.fn.strdisplaywidth(head) - #tag)) .. tag
        vim.list_extend(out, wrap("    ", c[3] .. ".", 4))
      end
    end
  end
  return out
end

local function settings_block()
  local S = require("arasaka.settings")
  local out, cat = {}, nil
  for _, d in ipairs(S.DEFS) do
    if d.cat ~= cat then
      cat = d.cat
      out[#out + 1] = ""
      out[#out + 1] = cat .. " ~"
    end
    local kind
    if d.type == "bool" then
      kind = "true/false"
    elseif d.type == "number" then
      kind = ("%d–%d"):format(d.min, d.max)
    else
      local ch = type(d.choices) == "table" and d.choices or { "installed dictionaries" }
      kind = table.concat(vim.tbl_map(function(c) return '"' .. c .. '"' end, ch), " | ")
    end
    local def = type(d.default) == "string" and ('"' .. d.default .. '"') or tostring(d.default)
    out[#out + 1] = ("  %s  (%s, default %s)"):format(d.key, kind, def)
    vim.list_extend(out, wrap("      ", d.label .. ": " .. d.desc, 6))
  end
  return out
end

-- the LazyVim words of the SPC prompt (two or more letters, without the u… toggles)
local function words_block()
  local C = require("arasaka.commands")
  local ws = {}
  for k, v in pairs(C.ALIASES) do
    if #k > 1 and not v:find("arasaka.keyboard", 1, true) then ws[#ws + 1] = { k, v } end
  end
  table.sort(
    ws,
    function(a, b) return a[1]:lower() < b[1]:lower() or (a[1]:lower() == b[1]:lower() and a[1] < b[1]) end
  )
  local out, line = {}, "   "
  for _, w in ipairs(ws) do
    local cell = ("%-4s %-17s"):format(w[1], w[2])
    if #line + #cell > 78 then
      out[#out + 1] = line
      line = "   "
    end
    line = line .. " " .. cell
  end
  out[#out + 1] = line
  return out
end

-- the toggle letters (ü… / \… / SPC u…)
local function toggles_block()
  local out, line = {}, "   "
  for _, t in ipairs(require("arasaka.keyboard").TOGGLES) do
    local cell = ("%-2s %-22s"):format(t[1], t[2])
    if #line + #cell > 78 then
      out[#out + 1] = line
      line = "   "
    end
    line = line .. " " .. cell
  end
  out[#out + 1] = line
  return out
end

local function build(template, target)
  local v = vim.version()
  local text = table.concat(vim.fn.readfile(template), "\n")
  local repl = {
    VERSION = require("arasaka").version,
    NVIM = ("%d.%d"):format(0, 12),
    KEYS = table.concat(keys_block(), "\n"),
    SETTINGS = table.concat(settings_block(), "\n"),
    COMMANDS = table.concat(commands_block(), "\n"),
    WORDS = table.concat(words_block(), "\n"),
    TOGGLES = table.concat(toggles_block(), "\n"),
  }
  text = text:gsub("{{(%u+)}}", function(k) return repl[k] or ("{{" .. k .. "}}") end)
  local lines = vim.split(text, "\n", { plain = true })
  for i, l in ipairs(lines) do
    lines[i] = l:gsub("%s+$", "")
  end
  vim.fn.writefile(lines, target)
  local long = 0
  for _, l in ipairs(lines) do
    if vim.fn.strdisplaywidth(l) > 80 then long = long + 1 end
  end
  io.stdout:write(("%s: %d lines, %d longer than 80 (nvim %s)\n"):format(target, #lines, long, tostring(v)))
end

local ok, err = pcall(function()
  -- the modules need no setup(); the tables are static
  build(root .. "/scripts/doc/arasaka.txt", root .. "/doc/arasaka.txt")
  vim.cmd("helptags " .. vim.fn.fnameescape(root .. "/doc"))
  io.stdout:write("helptags: " .. table.concat(vim.fn.readdir(root .. "/doc"), " ") .. "\n")
end)
vim.fn.delete(tmp, "rf")
if not ok then
  io.stderr:write("gen_doc: " .. tostring(err) .. "\n")
  os.exit(1)
end
