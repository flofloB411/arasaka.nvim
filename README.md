# 荒坂 arasaka.nvim

**A complete editor and lightweight IDE for Neovim 0.12 – one `setup()`, no third-party plugins, nothing downloaded at runtime.**
Near-black canvas, signal red, cyan.

## Why

Most Neovim setups start as an empty editor plus forty plugins. arasaka.nvim is the opposite: a single plugin
built only on what Neovim 0.12 already ships (LSP client, completion, tree-sitter, `vim.pack`, Termdebug,
undotree, difftool). Everything is wired up and tested.

It stays out of your way: **every feature is a plain Ex command** (`:Files`, `:Grep`, `:Run`, …) that you
learn once. Nothing pops up on its own, the screen shows one status line and your text.

## Features

| Area | What you get |
|---|---|
| Commands | 63 commands with English names and Tab completion; `:Commands` lists them all |
| SPC prompt | `Space` opens a prompt like `:` that also takes lower case, unique prefixes, aliases and the LazyVim words: `SPC f`, `SPC expl`, `SPC ff`, `SPC sg` |
| Keyboard | QWERTY and QWERTZ (detected from the system): on QWERTZ `ö ä` work like `[ ]`; quick toggles on `ü` / `\` (`üw` wrap, `ül` numbers, `ü?` all); `:Keyboard` draws your keyboard (100/75/65/60 %) with a key tester |
| Friction guard | `:W` `:Q` `:Wq` fixed, "did you mean :Grep?", `:!cmd` as a toast, no "Press ENTER", no W12 or swap questions, crash changes restored, clear hints instead of raw E-errors – checked by a 50-case terminal test |
| Start | A small main menu: new file, find file, recent files, projects, quit, your last three projects |
| Navigation | Side/full explorer (git colours, preview, trash, filter), fuzzy file/text/buffer/project/help search (fzf), tab bar from two files on |
| Projects | Starting nvim in a project folder (git, CMake, Cargo, pyproject, …) is remembered; the project comes first in the menu and in `:Projects` |
| Code | Language servers (clangd, pyright + ruff, lua-ls, bashls, rust-analyzer, taplo, marksman, yamlls), completion, signature help, symbols, formatting (only with a project config) |
| Build & debug | `:Run` / `:Build` / `:Test` / `:Check` for CMake (Ninja), Cargo, Make, Python (.venv), single C/C++ files, shell, Lua, JS; errors to quickfix; gdb and pdb with F5/F9/F10/F11; `:Repl` |
| Git | Signs, `:Hunk preview/stage/reset`, `:Diff`, `:Log`, `:Blame`, `:Lazygit` |
| Panel | `:Panel` bottom panel: **PROBLEMS** (language server, clang-tidy while you type, build), **BUILD** output (opens with every build), **INFO** (type, value and origin of the name under the cursor); resizable, configurable, switch off with `:Panel off` |
| Writing | `:View` Markdown reader (headings, check boxes you can tick with Enter, links incl. `file.md#heading`, table of contents `gO`, code blocks with syntax; status line shows **VIEW**), `:Zen`, `:TableFormat`, spell checking |
| Editing | Auto pairs, comment toggle, move lines, `:Replace` across the project, `:Todos`, `:Undotree`, trailing whitespace trim, auto save (optional), `:SudoWrite`, indentation detection + guides |
| Comfort | `:Settings` (Space toggles, Enter edits, every change is saved), tool check with install command (pacman/apt/dnf/brew), `:checkhealth arasaka`, first-start tour, toasts, right-click menu |

## Install

Requirements: **Neovim ≥ 0.12**, a true-colour terminal and a [Nerd Font](https://www.nerdfonts.com/).
Recommended: `fd`, `ripgrep`, `fzf`, `git`, `bat`, plus language servers for your languages –
`:checkhealth arasaka` tells you what is missing.

```lua
-- init.lua (Neovim 0.12 built-in package manager)
vim.pack.add({ "https://github.com/flofloB411/arasaka.nvim" })
require("arasaka").setup()
```

<details><summary>lazy.nvim / manual</summary>

```lua
{ "flofloB411/arasaka.nvim", lazy = false, priority = 1000, opts = {} }
```

```sh
git clone https://github.com/flofloB411/arasaka.nvim ~/.local/share/nvim/site/pack/arasaka/start/arasaka.nvim
```
</details>

## First steps

| Command | Prompt | Action |
|---|---|---|
| `:Files` | `SPC f` | find a file (also `Ctrl-p`) |
| `:Grep [text]` | `SPC g` | search text in the project |
| `:Explorer` | `SPC expl` | file tree at the side |
| `:Projects` | `SPC p` | switch project |
| `:Run` | `SPC r` | run the file or project (builds first) |
| `:Terminal` | `SPC t` | floating terminal |
| `:Settings` | `SPC set…` | every setting |
| `:Commands` | `SPC ?` | all commands |
| `:help arasaka` | `SPC h` | the manual |
| `:Keyboard` | `SPC keyb` | your keyboard, layout and the key tester |

Anything the prompt does not know goes to Vim unchanged, so `SPC w` saves and `SPC e file` edits.

## Configuration

All options are optional; see `:help arasaka-config`.

```lua
require("arasaka").setup({
  prompt_key = "<Space>",                        -- false = no prompt key
  tabline = false,                               -- turn single parts off
  keymaps = { disable = { "<C-s>" } },
  settings = { wrap = true, autosave = true },   -- start values of the settings menu
  lsp_servers = { gopls = { cmd = { "gopls" }, filetypes = { "go" }, root_markers = { "go.mod" } }, ruff = false },
})
```

## Development

```sh
make test     # headless + terminal (pty) tests, isolated data dirs under /tmp
make lint     # lua-language-server --check
make format   # stylua
make doc      # regenerate doc/arasaka.txt from the command, key and setting tables
```

## License

MIT, see [LICENSE](LICENSE).
