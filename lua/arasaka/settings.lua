-- Settings: data driven (table DEFS), effective at once, stored as JSON.
-- A new setting = one entry in DEFS. The menu lives in settings_ui.lua (lazy).
local U = require("arasaka.util")
local M = {}

M.path = U.data .. "/settings.json"
M.store = {} -- only values changed by the user; everything else is default

-- set an option globally and in all normal windows (vim.o alone only hits the current one)
local function winopt(name, value)
  vim.go[name] = value
  for _, w in ipairs(vim.api.nvim_list_wins()) do
    local b = vim.api.nvim_win_get_buf(w)
    if vim.bo[b].buftype == "" and vim.api.nvim_win_get_config(w).relative == "" then vim.wo[w][name] = value end
  end
end

local function loaded(mod) return package.loaded[mod] end

local function spell_langs()
  local out, seen = { "off" }, {}
  for _, f in ipairs(vim.api.nvim_get_runtime_file("spell/*.utf-8.spl", true)) do
    local l = vim.fs.basename(f):match("^(.-)%.utf%-8%.spl$")
    if l and not seen[l] then
      seen[l] = true
      out[#out + 1] = l
    end
  end
  return out
end

local TEXT_FT = { markdown = true, text = true, gitcommit = true, mail = true }

-- fields: key, cat, label, type (bool|enum|number), default, choices, min/max/step,
-- desc, apply(value, initial), when() (only shown/applied when available)
M.DEFS = {
  -- DISPLAY
  {
    key = "numbers",
    cat = "DISPLAY",
    label = "Line numbers",
    type = "enum",
    choices = { "relative", "absolute", "off" },
    default = "relative",
    desc = "relative: distance to the cursor line (handy for 5j), absolute: real line number.",
    apply = function(v)
      winopt("number", v ~= "off")
      winopt("relativenumber", v == "relative")
    end,
  },
  {
    key = "wrap",
    cat = "DISPLAY",
    label = "Line wrap",
    type = "bool",
    default = false,
    desc = "Wrap long lines at the window edge (display only, the file stays the same).",
    apply = function(v)
      winopt("wrap", v)
      winopt("linebreak", v)
    end,
  },
  {
    key = "cursorline",
    cat = "DISPLAY",
    label = "Cursor line",
    type = "bool",
    default = true,
    desc = "Highlights the line under the cursor.",
    apply = function(v) winopt("cursorline", v) end,
  },
  {
    key = "list",
    cat = "DISPLAY",
    label = "Invisible characters",
    type = "bool",
    default = false,
    desc = "Show tabs (│), trailing spaces (·) and non-breaking spaces.",
    apply = function(v) winopt("list", v) end,
  },
  {
    key = "scrolloff",
    cat = "DISPLAY",
    label = "Scroll margin",
    type = "number",
    default = 6,
    min = 0,
    max = 30,
    step = 1,
    desc = "Lines kept visible above/below the cursor (scrolloff).",
    apply = function(v) vim.go.scrolloff = v end,
  },
  {
    key = "background",
    cat = "DISPLAY",
    label = "Background",
    type = "enum",
    choices = { "transparent", "opaque" },
    default = "transparent",
    desc = "transparent: the terminal background shows through. opaque: Neovim paints black itself.",
    apply = function(v, initial)
      vim.g.arasaka_opaque = (v == "opaque")
      if not initial then vim.cmd.colorscheme("arasaka") end
    end,
  },
  {
    key = "title",
    cat = "DISPLAY",
    label = "Window title",
    type = "bool",
    default = true,
    desc = "Sets the terminal title to '荒坂 // file'.",
    apply = function(v)
      vim.go.title = v
      vim.go.titlestring = "荒坂 // %t%( %M%)"
    end,
  },
  {
    key = "toasts",
    cat = "DISPLAY",
    label = "Messages as toasts",
    type = "bool",
    default = true,
    desc = "Messages as tiles at the top right; off: classic message line.",
    apply = function(v) vim.g.arasaka_toasts = v end,
  },

  {
    key = "tabline",
    cat = "DISPLAY",
    label = "Tab bar",
    type = "bool",
    default = true,
    desc = "Open files as tabs (from two files on). Click switches, middle click/✕ closes.",
    apply = function(v, initial)
      vim.g.arasaka_tabline = v
      if not initial and loaded("arasaka.tabline") then require("arasaka.tabline").update() end
    end,
  },
  {
    key = "breadcrumbs",
    cat = "DISPLAY",
    label = "Breadcrumbs",
    type = "bool",
    default = false,
    desc = "Above each file: path › file › class › function (with a language server).",
    apply = function(v, initial)
      vim.g.arasaka_breadcrumbs = v
      if not initial and loaded("arasaka.symbols") then require("arasaka.symbols").refresh_all() end
    end,
  },
  {
    key = "ui2",
    cat = "DISPLAY",
    label = "New message UI (ui2)",
    type = "bool",
    default = false,
    when = function() return pcall(require, "vim._core.ui2") end,
    desc = "Experimental (Neovim 0.12): no 'press Enter' prompts, highlighted command line.",
    apply = function(v, initial)
      vim.g.arasaka_ui2 = v
      if not initial or v then
        if #vim.api.nvim_list_uis() > 0 then
          require("arasaka.qol").ui2(v)
        else
          vim.api.nvim_create_autocmd(
            "UIEnter",
            { once = true, callback = function() require("arasaka.qol").ui2(v) end }
          )
        end
      end
    end,
  },

  -- EDITING
  {
    key = "autopairs",
    cat = "EDITING",
    label = "Auto pairs",
    type = "bool",
    default = true,
    desc = "( [ { \" ' close themselves; Backspace deletes the empty pair.",
    apply = function(v) vim.g.arasaka_autopairs = v end,
  },
  {
    key = "autosave",
    cat = "EDITING",
    label = "Auto save",
    type = "bool",
    default = false,
    desc = "Saves one second after the last change (outside insert mode).",
    apply = function(v) vim.g.arasaka_autosave = v end,
  },
  {
    key = "trim_whitespace",
    cat = "EDITING",
    label = "Trim trailing whitespace",
    type = "bool",
    default = true,
    desc = "Remove trailing whitespace on save (not in Markdown).",
    apply = function(v) vim.g.arasaka_trim_whitespace = v end,
  },
  {
    key = "clipboard",
    cat = "EDITING",
    label = "System clipboard",
    type = "bool",
    default = true,
    when = function()
      for _, b in ipairs({ "wl-copy", "xclip", "xsel", "pbcopy", "win32yank.exe" }) do
        if vim.fn.executable(b) == 1 then return true end
      end
      return vim.env.TMUX ~= nil or vim.env.SSH_TTY ~= nil -- tmux or OSC 52 over SSH
    end,
    desc = "y/p use the system clipboard (wl-copy, xclip, pbcopy or OSC 52).",
    apply = function(v) vim.go.clipboard = v and "unnamedplus" or "" end,
  },
  {
    key = "mouse",
    cat = "EDITING",
    label = "Mouse",
    type = "bool",
    default = true,
    desc = "Click, scroll, drag window borders. Off: the terminal selects text as usual.",
    apply = function(v) vim.go.mouse = v and "a" or "" end,
  },
  {
    key = "spell",
    cat = "EDITING",
    label = "Spell checking",
    type = "enum",
    choices = spell_langs,
    default = "off",
    desc = "Checks Markdown/text/commits. Only installed dictionaries, nothing is downloaded.",
    apply = function(v)
      local on = v ~= "off" and vim.tbl_contains(spell_langs(), v)
      if on then vim.go.spelllang = v end
      vim.g.arasaka_spell = on
      for _, w in ipairs(vim.api.nvim_list_wins()) do
        if TEXT_FT[vim.bo[vim.api.nvim_win_get_buf(w)].filetype] then vim.wo[w].spell = on end
      end
    end,
  },
  {
    key = "session",
    cat = "EDITING",
    label = "Save session per folder",
    type = "bool",
    default = true,
    desc = "On exit, save open files/windows for this folder (main menu: w).",
    apply = function(v) vim.g.arasaka_session = v end,
  },
  {
    key = "session_autoload",
    cat = "EDITING",
    label = "Restore session on start",
    type = "bool",
    default = false,
    desc = "nvim without a file restores the folder's session instead of the main menu.",
    apply = function(v) vim.g.arasaka_session_autoload = v end,
  },

  -- CODE
  {
    key = "lsp",
    cat = "CODE",
    label = "Language servers",
    type = "bool",
    default = true,
    desc = "clangd, pyright, ruff, lua-ls, bashls ... (applies to newly opened files).",
    apply = function(v, initial)
      vim.g.arasaka_lsp = v
      if not initial and not v and loaded("arasaka.lsp") then require("arasaka.lsp").stop_all() end
      if not initial and v then require("arasaka.lsp").setup(true) end
    end,
  },
  {
    key = "diag_text",
    cat = "CODE",
    label = "Inline diagnostic text",
    type = "bool",
    default = true,
    desc = "Error text to the right of the cursor line (other lines: only the sign). Off: signs only.",
    apply = function(v)
      vim.diagnostic.config({ virtual_text = v and { prefix = "●", spacing = 2, current_line = true } or false })
    end,
  },
  {
    key = "format_on_save",
    cat = "CODE",
    label = "Format on save",
    type = "bool",
    default = true,
    desc = "stylua/shfmt/ruff/clang-format/taplo - only with a project config (e.g. stylua.toml).",
    apply = function(v) vim.g.arasaka_format_on_save = v end,
  },
  {
    key = "gitsigns",
    cat = "CODE",
    label = "Git signs in gutter",
    type = "bool",
    default = true,
    desc = "Shows changed/added/deleted lines (git diff) in the sign column.",
    apply = function(v, initial)
      vim.g.arasaka_gitsigns = v
      if not initial and loaded("arasaka.gitsigns") then require("arasaka.gitsigns").refresh_all() end
    end,
  },

  {
    key = "doc_highlight",
    cat = "CODE",
    label = "Highlight references",
    type = "bool",
    default = true,
    desc = "Shortly after the cursor stops: highlight all uses of the same name.",
    apply = function(v) vim.g.arasaka_doc_highlight = v end,
  },
  {
    key = "signature",
    cat = "CODE",
    label = "Signature help while typing",
    type = "bool",
    default = true,
    desc = "Show function parameters after '(' and ',' (Ctrl-k any time).",
    apply = function(v) vim.g.arasaka_signature = v end,
  },
  {
    key = "git_blame",
    cat = "CODE",
    label = "Inline git blame",
    type = "bool",
    default = false,
    desc = "At the end of the cursor line: who, when, commit message (:Toggle git_blame).",
    apply = function(v)
      vim.g.arasaka_git_blame = v
      if not v then
        pcall(vim.api.nvim_buf_clear_namespace, 0, vim.api.nvim_create_namespace("arasaka_blame"), 0, -1)
      end
    end,
  },

  -- BUILD (C/C++, Python)
  {
    key = "build_type",
    cat = "BUILD",
    label = "Build type",
    type = "enum",
    choices = { "Debug", "Release" },
    default = "Debug",
    desc = "Debug: -g -O0 (for gdb). Release: -O2 -DNDEBUG. Applies to CMake and single files.",
    apply = function() end,
  },
  {
    key = "cpp_std",
    cat = "BUILD",
    label = "C++ standard",
    type = "enum",
    choices = { "c++17", "c++20", "c++23" },
    default = "c++20",
    desc = "For single files (g++) and clang-tidy without compile_commands.json.",
    apply = function() end,
  },
  {
    key = "c_std",
    cat = "BUILD",
    label = "C standard",
    type = "enum",
    choices = { "c11", "c17", "c23" },
    default = "c17",
    desc = "For single C files (gcc).",
    apply = function() end,
  },
  {
    key = "sanitizers",
    cat = "BUILD",
    label = "Sanitizers (ASan/UBSan)",
    type = "bool",
    default = false,
    desc = "Build single files with -fsanitize=address,undefined: finds memory errors right away (not with valgrind).",
    apply = function() end,
  },
  {
    key = "repl_python",
    cat = "BUILD",
    label = "Python REPL",
    type = "enum",
    choices = { "ipython", "python" },
    default = "ipython",
    desc = "REPL for :Repl (ipython: colors, completion; python: plain).",
    apply = function() end,
  },

  -- INDENTATION
  {
    key = "indent_detect",
    cat = "INDENTATION",
    label = "Detect style per file",
    type = "bool",
    default = true,
    desc = "Read tabs/spaces and width from the file (.editorconfig wins).",
    apply = function() end,
  },
  {
    key = "indent_width",
    cat = "INDENTATION",
    label = "Default width",
    type = "number",
    default = 4,
    min = 2,
    max = 8,
    step = 2,
    desc = "For unknown file types without a detectable style (Python/C++ 4, Lua/shell 2 are built in).",
    apply = function() end,
  },
  {
    key = "indent_guides",
    cat = "INDENTATION",
    label = "Indent guides",
    type = "bool",
    default = true,
    desc = "Vertical lines per level; the block under the cursor is red.",
    apply = function(v)
      vim.g.arasaka_indent_guides = v
      pcall(vim.cmd.redraw, { bang = true })
    end,
  },

  -- MAIN MENU
  {
    key = "dashboard",
    cat = "MAIN MENU",
    label = "Show on start",
    type = "bool",
    default = true,
    desc = "nvim without a file argument shows the main menu (otherwise an empty buffer).",
    apply = function(v) vim.g.arasaka_dashboard = v end,
  },
  {
    key = "project_explorer",
    cat = "MAIN MENU",
    label = "Explorer in projects",
    type = "bool",
    default = false,
    desc = "nvim in a project folder (Git, CMake, pyproject …) opens the explorer at the side.",
    apply = function() end,
  },
  {
    key = "tour",
    cat = "MAIN MENU",
    label = "Tour on first start",
    type = "bool",
    default = true,
    desc = "Shows the short tour once (any time: :Tour).",
    apply = function(v) vim.g.arasaka_tour = v end,
  },

  -- KEYBOARD (own page in the settings menu)
  {
    key = "kb_layout",
    cat = "KEYBOARD",
    label = "Layout",
    type = "enum",
    choices = { "auto", "qwertz", "qwerty" },
    default = "auto",
    desc = "auto: read from the system (localectl, KDE, XKB_DEFAULT_LAYOUT, macOS). Decides the keys below.",
    apply = function(_, initial)
      if not initial and loaded("arasaka.keyboard") then require("arasaka.keyboard").apply() end
    end,
  },
  {
    key = "kb_format",
    cat = "KEYBOARD",
    label = "Keyboard drawing",
    type = "enum",
    choices = { "auto", "100%", "75%", "65%", "60%" },
    default = "auto",
    desc = "Form factor of the drawn keyboard; auto: the largest that fits the window.",
    apply = function() end,
  },
  {
    key = "kb_umlauts",
    cat = "KEYBOARD",
    label = "ö ä as [ ]  (QWERTZ)",
    type = "bool",
    default = true,
    desc = "QWERTZ only: ö ä work like [ ] (öd/äd diagnostics, äg next git change …), Ö Ä like { }.",
    apply = function(_, initial)
      if not initial and loaded("arasaka.keyboard") then require("arasaka.keyboard").apply() end
    end,
  },
  {
    key = "toggle_prefix",
    cat = "KEYBOARD",
    label = "Toggle key",
    type = "enum",
    choices = { "auto", "ü", "\\", ",", "off" },
    default = "auto",
    desc = "Prefix for quick toggles (+w wrap, +l numbers, +s spell …). auto: ü on QWERTZ, \\ on QWERTY.",
    apply = function(_, initial)
      if not initial and loaded("arasaka.keyboard") then require("arasaka.keyboard").apply() end
    end,
  },
  {
    key = "key_display",
    cat = "KEYBOARD",
    label = "Show pressed keys",
    type = "bool",
    default = false,
    desc = "Shows the keys you press and what they do at the bottom right (for learning).",
    apply = function(v, initial)
      if (v or not initial) and (v or loaded("arasaka.keyboard")) then require("arasaka.keyboard").key_display(v) end
    end,
  },

  -- EXPLORER
  {
    key = "explorer_width",
    cat = "EXPLORER",
    label = "Width",
    type = "number",
    default = 34,
    min = 20,
    max = 80,
    step = 2,
    desc = "Sidebar width in columns.",
    apply = function(_, initial)
      if not initial and loaded("arasaka.explorer") then require("arasaka.explorer").apply_settings() end
    end,
  },
  {
    key = "explorer_side",
    cat = "EXPLORER",
    label = "Side",
    type = "enum",
    choices = { "left", "right" },
    default = "left",
    desc = "Sidebar on the left or right.",
    apply = function(_, initial)
      if not initial and loaded("arasaka.explorer") then require("arasaka.explorer").apply_settings(true) end
    end,
  },
  {
    key = "explorer_hidden",
    cat = "EXPLORER",
    label = "Hidden files",
    type = "bool",
    default = false,
    desc = "Show dot files/folders (key . in the explorer).",
    apply = function(_, initial)
      if not initial and loaded("arasaka.explorer") then require("arasaka.explorer").apply_settings() end
    end,
  },
  {
    key = "explorer_gitignore",
    cat = "EXPLORER",
    label = "Respect .gitignore",
    type = "bool",
    default = true,
    desc = "Hide git-ignored files (key I in the explorer).",
    apply = function(_, initial)
      if not initial and loaded("arasaka.explorer") then require("arasaka.explorer").apply_settings() end
    end,
  },
  {
    key = "explorer_indent",
    cat = "EXPLORER",
    label = "Tree indentation",
    type = "number",
    default = 2,
    min = 2,
    max = 4,
    step = 1,
    desc = "Columns per level in the tree (with tree lines ├ └ │).",
    apply = function(_, initial)
      if not initial and loaded("arasaka.explorer") then require("arasaka.explorer").apply_settings() end
    end,
  },
  {
    key = "explorer_trash",
    cat = "EXPLORER",
    label = "Delete = trash",
    type = "bool",
    default = true,
    desc = "d moves to the trash via 'gio trash'. Off: delete permanently (with warning).",
    apply = function() end,
  },

  -- PANEL
  {
    key = "panel",
    cat = "PANEL",
    label = "Bottom panel",
    type = "bool",
    default = true,
    desc = "Panel below the editor with PROBLEMS and BUILD (:Panel). Off: no panel, builds use the quickfix list.",
    apply = function(v, initial)
      if not initial and not v and loaded("arasaka.panel") then require("arasaka.panel").close() end
    end,
  },
  {
    key = "panel_height",
    cat = "PANEL",
    label = "Height",
    type = "number",
    default = 30,
    min = 10,
    max = 80,
    step = 5,
    desc = "Panel height in percent of the screen. Dragging the border changes it too.",
    apply = function(_, initial)
      if not initial and loaded("arasaka.panel") then require("arasaka.panel").apply_settings() end
    end,
  },
  {
    key = "panel_auto",
    cat = "PANEL",
    label = "Open by itself",
    type = "enum",
    choices = { "build", "errors", "never" },
    default = "build",
    desc = "build: the panel shows the output of every build, errors switch it to PROBLEMS. errors: only when a build has problems. never: only with :Panel.",
    apply = function() end,
  },
}

local by_key = {}
for _, d in ipairs(M.DEFS) do
  by_key[d.key] = d
end
M.by_key = by_key

function M.choices(d) return type(d.choices) == "function" and d.choices() or d.choices end

function M.available(d) return not d.when or d.when() end

local function valid(d, v)
  if d.type == "bool" then return type(v) == "boolean" end
  if d.type == "number" then return type(v) == "number" and v >= d.min and v <= d.max end
  if d.type == "enum" then return vim.tbl_contains(M.choices(d), v) end
  return false
end

function M.get(key)
  local d = by_key[key]
  if not d then return nil end
  local v = M.store[key]
  if v ~= nil and valid(d, v) then return v end
  return d.default
end

function M.is_default(key) return M.store[key] == nil end

local function apply(d, initial)
  if not M.available(d) then return end
  local ok, err = pcall(d.apply, M.get(d.key), initial)
  if not ok then U.fail("Setting " .. d.label, err) end
end

function M.save()
  local ok, err = U.json_write(M.path, { version = 1, values = M.store })
  if not ok then U.err("Settings not saved: " .. tostring(err)) end
  return ok
end

function M.set(key, value)
  local d = by_key[key]
  if not d then return false, "unknown" end
  if not valid(d, value) then return false, "invalid" end
  if value == d.default then
    M.store[key] = nil
  else
    M.store[key] = value
  end
  apply(d, false)
  M.save()
  return true
end

function M.reset(key)
  M.store[key] = nil
  apply(by_key[key], false)
  M.save()
end

function M.reset_all()
  M.store = {}
  for _, d in ipairs(M.DEFS) do
    apply(d, false)
  end
  M.save()
end

-- load safely: a broken file is moved aside and the defaults apply.
function M.load()
  M.store = {}
  local data, err = U.json_read(M.path)
  if not data then
    if err ~= "missing" then
      local bak = M.path .. ".broken"
      vim.uv.fs_rename(M.path, bak)
      vim.schedule(function() U.warn("Settings file damaged, defaults are active.\nBackup: " .. U.short(bak)) end)
    end
    return false
  end
  local values = type(data.values) == "table" and data.values or {}
  for k, v in pairs(values) do
    local d = by_key[k]
    if d and valid(d, v) then M.store[k] = v end
  end
  return true
end

-- overrides: defaults from setup({ settings = { wrap = true, ... } }); changes made in the menu win
function M.setup(overrides)
  for k, v in pairs(overrides or {}) do
    local d = by_key[k]
    if d and valid(d, v) then
      d.default = v
    elseif not d then
      vim.schedule(function() U.warn("arasaka: unknown setting " .. tostring(k)) end)
    end
  end
  M.load()
  for _, d in ipairs(M.DEFS) do
    apply(d, true)
  end
  -- spell checking only for text files
  vim.api.nvim_create_autocmd("FileType", {
    pattern = vim.tbl_keys(TEXT_FT),
    callback = function()
      if vim.g.arasaka_spell then vim.wo.spell = true end
    end,
  })
end

function M.open(page) require("arasaka.settings_ui").open(page) end

return M
