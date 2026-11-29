# Changelog

Format: [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), versions follow [SemVer](https://semver.org/).

## [2.0.0] – 2026-11-29

Commands instead of key menus, English only, a calmer screen.

### Added
- Every feature is an Ex command with an English name (59, Tab completion): `:Files`, `:Grep`, `:Run`,
  `:Explorer`, `:Projects`, `:Settings`, `:Toggle {setting}`, `:Hunk {preview|stage|reset}`, …
- SPC prompt: `Space` opens a prompt like `:` that also knows the commands in lower case, by unique
  prefix and by short alias (`SPC f`, `SPC expl`); anything else is passed to Vim unchanged
- `:View` reading view for Markdown and text; the status line shows VIEW
- `:Commands` lists all commands, `:Keys` the few added keys
- `prompt_key` option

### Changed
- Interface, messages, help, comments and docs are English only
- Main menu reduced to five entries, the last three projects and one hint line; its status line only
  shows the seal
- Defaults for a calm screen: no invisible characters, no breadcrumbs, explorer not opened at startup,
  diagnostic text only on the cursor line; the status line no longer shows the indentation
- Tour has five pages and ends at `:help arasaka`
- Old German commands renamed: `:SessionSave`, `:SessionLoad`, `:SudoWrite`, `:TableFormat`, `:Indent`
- `leader` is no longer set by default

### Removed
- Key hints popup after `Space` and all `SPC x…` key sequences (use the commands or the prompt)
- `:Arasaka {sub}`, `:Palette` and the German command aliases
- `lang` option and the German help file
- Settings `modenames` and `mru_sort`

### Fixed
- `:Replace` questions with quotes are built correctly (found by the new end-to-end test)
- `:Settings`: Enter (also `i`, `a`, `c`) edits the value – a list for choices, an empty prompt for
  numbers (typing `10` no longer turns `6` into `610`); the menu stays open
- Editing keys in read-only windows (settings, main menu, explorer, lists, `:View`) show a short hint
  instead of `E21: Cannot make changes, 'modifiable' is off`
- F5 (gdb) works again: Termdebug's own `:Run` no longer clashes with `:Run`

## [1.0.0] – 2026-11-29

First release as a plugin (German interface, key menus). Never published.

### Added
- `require("arasaka").setup(opts)` with options for every part (`:help arasaka-config`)
- Key hints after Space (named groups, backspace, visual mode)
- Command palette `SPC p` over all keys, settings and commands
- `:Arasaka <subcommand>` with Tab completion
- Remembered projects: start in a project folder, `:cd`, project picker; the explorer opens at the side
- Tab bar, breadcrumbs, macro recording in the status line, right-click menu
- Auto pairs, auto save (optional), trailing whitespace trim
- Git: preview/stage/reset hunk, diff against HEAD, file log, blame (line, inline)
- Project-wide search & replace, TODO list, symbols (file/project), help search
- Signature help while typing, highlight references, hint about missing language servers
- First-start tour (`:Tour`), `:checkhealth arasaka`
- German/English interface, help in both languages (`helplang`)
- Tool check with an install command for pacman, apt, dnf and brew
- `lsp_servers` adds/changes/disables language servers
- Tests: headless (Lua) and in a pseudo terminal (Python), `make test`

### Changed
- Keys grouped: `SPC f…` files, `SPC s…` search, `SPC c…` code, `SPC g…` git, `SPC b…` buffers,
  `SPC u…` toggles; settings now `SPC ,`, text search `SPC /`
- The folder index (`dirfind`, `dirindex`) is optional and off by default; without it `:Cd` and the
  project list use remembered projects, zoxide and git repos under common project folders
- The project list shows only real project roots from zoxide

### Fixed
- Project-wide replace could create empty files in the wrong place with a relative search folder
- Key hints did not recognise Space in `nvim_get_keymap` (a literal space)
- The explorer took focus from the main menu when it opened automatically
- Upper-casing headings with umlauts (`vim.fn.toupper` instead of `string.upper`)
