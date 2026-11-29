-- Arasaka: near-black canvas, signal red, cyan as counterpart (see lua/arasaka/colors.lua)
vim.cmd("highlight clear")
if vim.fn.exists("syntax_on") == 1 then vim.cmd("syntax reset") end
vim.g.colors_name = "arasaka"
vim.o.termguicolors = true
vim.o.background = "dark"

local P = require("arasaka.colors")
local function hl(name, spec) vim.api.nvim_set_hl(0, name, spec) end

-- terminal colours for :terminal
local term = {
  "#000000",
  "#d61f26",
  "#70be95",
  "#ff7a18",
  "#54e0cb",
  "#ff3b4e",
  "#6fc4bc",
  "#d8d8de",
  "#2e2e36",
  "#ff4a4a",
  "#94e0b4",
  "#ffa04a",
  "#8ffdec",
  "#ff7a8a",
  "#97ece4",
  "#ffffff",
}
for i, c in ipairs(term) do
  vim.g["terminal_color_" .. (i - 1)] = c
end

-- interface (Normal stays transparent: the background comes from the terminal)
hl("Normal", { fg = P.white })
hl("NormalNC", { fg = P.white })
hl("NormalFloat", { fg = P.white, bg = P.surface })
hl("FloatBorder", { fg = P.red, bg = P.surface })
hl("FloatTitle", { fg = P.ink, bg = P.red, bold = true })
hl("Cursor", { fg = P.ink, bg = P.red_bright })
hl("CursorLine", { bg = P.surface })
hl("CursorColumn", { bg = P.surface })
hl("ColorColumn", { bg = P.surface })
hl("CursorLineNr", { fg = P.red_bright, bold = true })
hl("LineNr", { fg = P.separator })
hl("LineNrAbove", { fg = P.separator })
hl("LineNrBelow", { fg = P.separator })
hl("SignColumn", {})
hl("FoldColumn", { fg = P.separator })
hl("Folded", { fg = P.grey_teal, bg = P.surface })
hl("EndOfBuffer", { fg = P.line })
hl("NonText", { fg = P.line })
hl("Whitespace", { fg = P.line })
hl("SpecialKey", { fg = P.line })
hl("WinSeparator", { fg = P.line })
hl("VertSplit", { fg = P.line })
hl("Visual", { bg = P.red_surface })
hl("VisualNOS", { bg = P.red_surface })
hl("Search", { fg = P.orange_bright, bg = "#4a3512" })
hl("CurSearch", { fg = P.ink, bg = P.orange, bold = true })
hl("IncSearch", { fg = P.ink, bg = P.orange, bold = true })
hl("Substitute", { fg = P.ink, bg = P.red_bright })
hl("MatchParen", { fg = P.cyan_bright, bg = "#123a35", bold = true })
hl("Directory", { fg = P.cyan })
hl("Title", { fg = P.red_bright, bold = true })
hl("Question", { fg = P.cyan })
hl("MoreMsg", { fg = P.green })
hl("ModeMsg", { fg = P.red_bright, bold = true })
hl("ErrorMsg", { fg = P.red_bright, bold = true })
hl("WarningMsg", { fg = P.orange })
hl("Conceal", { fg = P.grey })
hl("QuickFixLine", { bg = P.red_surface })
hl("WildMenu", { fg = P.white, bg = P.red_surface })
hl("Pmenu", { fg = P.white, bg = P.surface })
hl("PmenuSel", { fg = P.white, bg = P.red_surface, bold = true })
hl("PmenuKind", { fg = P.cyan, bg = P.surface })
hl("PmenuKindSel", { fg = P.cyan_bright, bg = P.red_surface })
hl("PmenuExtra", { fg = P.grey, bg = P.surface })
hl("PmenuSbar", { bg = P.surface })
hl("PmenuThumb", { bg = P.red })
hl("StatusLine", {})
hl("StatusLineNC", {})
hl("TabLine", { fg = P.grey, bg = P.band })
hl("TabLineSel", { fg = P.ink, bg = P.red, bold = true })
hl("TabLineFill", {})
hl("WinBar", { fg = P.cyan })
hl("WinBarNC", { fg = P.grey })
hl("MsgArea", { fg = P.white })

-- syntax (Vim standard groups; tree-sitter captures link to them)
hl("Comment", { fg = P.grey_teal, italic = true })
hl("Constant", { fg = P.orange })
hl("String", { fg = P.green })
hl("Character", { fg = P.green_bright })
hl("Number", { fg = P.orange })
hl("Boolean", { fg = P.orange, bold = true })
hl("Float", { fg = P.orange })
hl("Identifier", { fg = P.white })
hl("Function", { fg = P.cyan })
hl("Statement", { fg = P.red_bright })
hl("Conditional", { fg = P.red_bright })
hl("Repeat", { fg = P.red_bright })
hl("Label", { fg = P.red_bright })
hl("Operator", { fg = P.light_grey })
hl("Keyword", { fg = P.red_bright })
hl("Exception", { fg = P.crimson, bold = true })
hl("PreProc", { fg = P.pink })
hl("Include", { fg = P.pink })
hl("Define", { fg = P.pink })
hl("Macro", { fg = P.pink })
hl("Type", { fg = P.orange_bright })
hl("StorageClass", { fg = P.orange_bright })
hl("Structure", { fg = P.orange_bright })
hl("Typedef", { fg = P.orange_bright })
hl("Special", { fg = P.cyan_bright })
hl("SpecialChar", { fg = P.cyan_bright })
hl("Tag", { fg = P.red_bright })
hl("Delimiter", { fg = P.grey })
hl("SpecialComment", { fg = P.grey, italic = true })
hl("Debug", { fg = P.crimson })
hl("Underlined", { fg = P.cyan, underline = true })
hl("Ignore", { fg = P.line })
hl("Error", { fg = P.red_bright, bold = true })
hl("Todo", { fg = P.ink, bg = P.orange, bold = true })

-- tree-sitter details (everything else follows the standard groups)
hl("@variable", { fg = P.white })
hl("@variable.builtin", { fg = P.pink })
hl("@variable.parameter", { fg = P.light_grey, italic = true })
hl("@property", { fg = P.light_grey })
hl("@constant.builtin", { fg = P.orange, bold = true })
hl("@module", { fg = P.cyan_bright })
hl("@function.builtin", { fg = P.cyan_bright })
hl("@function.call", { fg = P.cyan })
hl("@keyword.return", { fg = P.crimson, bold = true })
hl("@punctuation.bracket", { fg = P.grey })
hl("@punctuation.delimiter", { fg = P.grey })
hl("@markup.heading", { fg = P.red_bright, bold = true })
hl("@markup.strong", { bold = true })
hl("@markup.italic", { italic = true })
hl("@markup.link.url", { fg = P.cyan, underline = true })
hl("@markup.raw", { fg = P.green })

-- diagnostics and LSP
local diag = { Error = P.red_bright, Warn = P.orange, Info = P.cyan, Hint = P.green, Ok = P.green }
for kind, color in pairs(diag) do
  hl("Diagnostic" .. kind, { fg = color })
  hl("DiagnosticVirtualText" .. kind, { fg = color })
  hl("DiagnosticFloating" .. kind, { fg = color })
  hl("DiagnosticSign" .. kind, { fg = color })
  hl("DiagnosticUnderline" .. kind, { undercurl = true, sp = color })
end
hl("DiagnosticUnnecessary", { fg = P.grey })
hl("LspReferenceText", { bg = P.band })
hl("LspReferenceRead", { bg = P.band })
hl("LspReferenceWrite", { bg = P.band, underline = true })
hl("LspInlayHint", { fg = P.separator, italic = true })

-- diff and git
hl("DiffAdd", { bg = "#0f2a20" })
hl("DiffChange", { bg = "#2b2010" })
hl("DiffDelete", { fg = P.red, bg = "#3a1015" })
hl("DiffText", { bg = "#4a3512", bold = true })
hl("Added", { fg = P.green })
hl("Changed", { fg = P.orange })
hl("Removed", { fg = P.red_bright })

-- spelling
hl("SpellBad", { undercurl = true, sp = P.red_bright })
hl("SpellCap", { undercurl = true, sp = P.orange })
hl("SpellRare", { undercurl = true, sp = P.cyan })
hl("SpellLocal", { undercurl = true, sp = P.green })

-- opaque background (setting "background"); the default stays transparent.
if vim.g.arasaka_opaque then
  for _, g in ipairs({ "Normal", "NormalNC", "SignColumn", "EndOfBuffer", "FoldColumn" }) do
    local cur = vim.api.nvim_get_hl(0, { name = g })
    cur.bg = P.ink
    hl(g, cur)
  end
end

-- main menu
hl("ArasakaDashSeal", { fg = P.ink, bg = P.red })
hl("ArasakaDashSealEdge", { fg = P.red })
hl("ArasakaDashTitle", { fg = P.white, bold = true })
hl("ArasakaDashSub", { fg = P.grey })
hl("ArasakaDashSep", { fg = P.separator })
hl("ArasakaDashBar", { fg = P.red })
hl("ArasakaDashBarEmpty", { fg = P.line })
hl("ArasakaDashBarText", { fg = P.cyan })
hl("ArasakaDashKey", { fg = P.red_bright, bg = P.red_surface, bold = true })
hl("ArasakaDashIcon", { fg = P.cyan })
hl("ArasakaDashLabel", { fg = P.white })
hl("ArasakaDashDesc", { fg = P.grey })
hl("ArasakaDashSection", { fg = P.red_bright, bold = true })
hl("ArasakaDashRule", { fg = P.line })
hl("ArasakaDashSel", { bg = P.surface })
hl("ArasakaDashPointer", { fg = P.red_bright, bold = true })
hl("ArasakaDashPath", { fg = P.grey })
hl("ArasakaDashFile", { fg = P.white })
hl("ArasakaDashNum", { fg = P.orange, bold = true })
hl("ArasakaDashGit", { fg = P.orange })
hl("ArasakaDashOk", { fg = P.green })
hl("ArasakaDashBad", { fg = P.red_bright, bold = true })
hl("ArasakaDashHint", { fg = P.separator })

-- Explorer
hl("ArasakaTreeDir", { fg = P.cyan })
hl("ArasakaTreeDirOpen", { fg = P.cyan_bright, bold = true })
hl("ArasakaTreeArrow", { fg = P.red })
hl("ArasakaTreeFile", { fg = P.white })
hl("ArasakaTreeExec", { fg = P.green })
hl("ArasakaTreeHidden", { fg = P.grey })
hl("ArasakaTreeIgnored", { fg = P.separator, italic = true })
hl("ArasakaTreeLink", { fg = P.pink })
hl("ArasakaTreeLinkTarget", { fg = P.grey_teal, italic = true })
hl("ArasakaTreeBroken", { fg = P.red_bright, strikethrough = true })
hl("ArasakaTreeIndent", { fg = P.line })
hl("ArasakaTreeMarked", { fg = P.orange, bold = true })
hl("ArasakaTreeMore", { fg = P.grey, italic = true })
hl("ArasakaTreeCursor", { bg = P.red_surface })
hl("ArasakaTreeGitMod", { fg = P.orange })
hl("ArasakaTreeGitNew", { fg = P.green })
hl("ArasakaTreeGitUntracked", { fg = P.cyan_bright })
hl("ArasakaTreeGitConflict", { fg = P.red_bright, bold = true })
hl("ArasakaTreeRoot", { fg = P.ink, bg = P.red, bold = true })
hl("ArasakaTreeRootEdge", { fg = P.red, bg = P.band })
hl("ArasakaTreeRootPath", { fg = P.cyan, bg = P.band })
hl("ArasakaTreeBarDim", { fg = P.grey, bg = P.band })
hl("ArasakaTreeBarSep", { fg = P.separator, bg = P.band })
hl("ArasakaTreeBarEnd", { fg = P.band })
hl("ArasakaTreeLocked", { fg = P.ink, bg = P.red_bright, bold = true })
hl("ArasakaTreeFilter", { fg = P.ink, bg = P.orange, bold = true })
hl("ArasakaTreeIcFile", { fg = P.light_grey })
hl("ArasakaTreeIcLua", { fg = P.cyan })
hl("ArasakaTreeIcPy", { fg = P.orange_bright })
hl("ArasakaTreeIcC", { fg = P.cyan_bright })
hl("ArasakaTreeIcSh", { fg = P.green })
hl("ArasakaTreeIcDoc", { fg = P.white })
hl("ArasakaTreeIcReadme", { fg = P.red_bright })
hl("ArasakaTreeIcConf", { fg = P.grey_teal })
hl("ArasakaTreeIcRust", { fg = P.orange })
hl("ArasakaTreeIcJs", { fg = P.yellow })
hl("ArasakaTreeIcMedia", { fg = P.pink })
hl("ArasakaTreeIcGit", { fg = P.orange })

-- menus (settings, help)
hl("ArasakaMenuNormal", { fg = P.white, bg = P.surface })
hl("ArasakaMenuSeal", { fg = P.ink, bg = P.red, bold = true })
hl("ArasakaMenuCat", { fg = P.red_bright, bg = P.surface, bold = true })
hl("ArasakaMenuRule", { fg = P.line, bg = P.surface })
hl("ArasakaMenuLabel", { fg = P.white, bg = P.surface })
hl("ArasakaMenuOn", { fg = P.ink, bg = P.cyan, bold = true })
hl("ArasakaMenuOff", { fg = P.grey, bg = P.band })
hl("ArasakaMenuValue", { fg = P.orange, bg = P.surface, bold = true })
hl("ArasakaMenuDesc", { fg = P.grey, bg = P.surface })
hl("ArasakaMenuSel", { bg = P.red_surface })
hl("ArasakaMenuPointer", { fg = P.red_bright, bold = true })
hl("ArasakaMenuTab", { fg = P.ink, bg = P.red, bold = true })
hl("ArasakaMenuTabOff", { fg = P.grey, bg = P.band })
hl("ArasakaMenuOk", { fg = P.green, bg = P.surface, bold = true })
hl("ArasakaMenuMissing", { fg = P.red_bright, bg = P.surface, bold = true })
hl("ArasakaMenuChanged", { fg = P.orange, bg = P.surface })
hl("ArasakaMenuKey", { fg = P.red_bright, bg = P.red_surface, bold = true })

-- Toasts
hl("ArasakaToastBody", { fg = P.white, bg = P.surface })
hl("ArasakaToastError", { fg = P.ink, bg = P.red_bright, bold = true })
hl("ArasakaToastWarn", { fg = P.ink, bg = P.orange, bold = true })
hl("ArasakaToastInfo", { fg = P.ink, bg = P.cyan, bold = true })
hl("ArasakaToastDebug", { fg = P.ink, bg = P.grey, bold = true })
hl("ArasakaToastBorderError", { fg = P.red_bright, bg = P.surface })
hl("ArasakaToastBorderWarn", { fg = P.orange, bg = P.surface })
hl("ArasakaToastBorderInfo", { fg = P.red, bg = P.surface })
hl("ArasakaToastErrorText", { fg = P.red_bright, bold = true })
hl("ArasakaToastWarnText", { fg = P.orange, bold = true })

-- git signs, yank flash
hl("ArasakaGitAdd", { fg = P.green })
hl("ArasakaGitChange", { fg = P.orange })
hl("ArasakaGitDelete", { fg = P.red_bright })
hl("ArasakaYank", { fg = P.ink, bg = P.red })

-- build, debug, indentation
hl("ArasakaBuild", { fg = P.orange, bg = P.band, bold = true })
hl("ArasakaBreak", { fg = P.red_bright, bold = true })
hl("ArasakaIndent", { fg = P.line, nocombine = true })
hl("ArasakaIndentScope", { fg = P.red, nocombine = true })
hl("debugPC", { bg = P.red_surface })
hl("debugBreakpoint", { fg = P.red_bright, bold = true })
hl("ArasakaTreeIcCmake", { fg = P.green })

-- picker, SPC prompt, tab bar, breadcrumbs, blame
hl("ArasakaPickerMatch", { fg = P.red_bright, bold = true })
hl("ArasakaPrompt", { fg = P.red, bold = true })
hl("ArasakaTabFill", { bg = P.ink })
hl("ArasakaTab", { fg = P.grey, bg = P.band })
hl("ArasakaTabEdge", { fg = P.band, bg = P.ink })
hl("ArasakaTabActive", { fg = P.ink, bg = P.red, bold = true })
hl("ArasakaTabActiveEdge", { fg = P.red, bg = P.ink })
hl("ArasakaTabClose", { fg = P.separator, bg = P.band })
hl("ArasakaTabCloseActive", { fg = P.ink, bg = P.red })
hl("ArasakaTabMod", { fg = P.orange, bg = P.band, bold = true })
hl("ArasakaCrumbDim", { fg = P.grey })
hl("ArasakaCrumbFile", { fg = P.white, bold = true })
hl("ArasakaCrumbSym", { fg = P.cyan })
hl("ArasakaBlame", { fg = P.grey_teal, italic = true })
hl("LspSignatureActiveParameter", { fg = P.red_bright, bold = true, underline = true })
