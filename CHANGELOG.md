# Changelog

Format: [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), versions follow [SemVer](https://semver.org/).

## [2.2.0] – 2026-11-29

A bottom panel and a real Markdown reader.

### Added
- `:Panel`: bottom panel with tabs PROBLEMS, BUILD and INFO (tab/shift-tab, mouse on the header).
  PROBLEMS lists the diagnostics of all open files (language server, clang-tidy via clangd while you
  type, build errors), grouped by file, de-duplicated against the build, filter by level / file.
  BUILD shows the live build output and jumps to `file:line:col:`. INFO shows type/value and the
  definition of the name under the cursor. `:Panel on|off|close|toggle`, setup option `panel = false`
- PANEL settings: on/off, height in percent (also by dragging), automatic opening (every build /
  only on problems / never)
- Reader (`:View`) for Markdown: drawn headings, bullets, check boxes, quotes, rules and code blocks;
  `Enter` ticks check boxes (saves) and follows links (web, `file.md#heading`, `#heading`), `gO`
  contents, `]]` `[[` headings, `q` back; the view ends when the buffer is left

### Changed
- Builds report into the panel instead of the quickfix window (quickfix stays as the fallback with
  the panel off); `:BuildLog` opens the BUILD tab

## [2.1.0] – 2026-11-29

Shortcuts that fit your keyboard, and no more friction in everyday slips.

### Added
- Keyboard layouts: QWERTY and QWERTZ, detected from the system (XKB_DEFAULT_LAYOUT, KDE,
  localectl, macOS) or chosen in the settings
- QWERTZ: `ö ä` work like `[ ]` (`äd`/`öd` problems, `äh` git changes, `äq` quickfix), `Ö Ä` like `{ }`
- Quick toggles behind one key – `ü` on QWERTZ, `\` on QWERTY, or `,`: `üw` wrap, `ül` numbers,
  `üs` spell, `üd` diagnostics, `üh` inlay hints … `ü?` lists them
- KEYBOARD page in `:Settings` and `:Keyboard`: the drawn keyboard in your layout as 100, 75, 65 or
  60 %, keys coloured by meaning; key tester (keycaps go down, modifiers light up, meaning + tips)
- "Show pressed keys" (`ük`): what you type and what it does, bottom right (learning aid, off)
- LazyVim words in the SPC prompt: `ff fr fb fn fe sg sw ss sk sh sd sr st bb bd bo ca cr cf gg gb
  gd gl ghs qq qs` … and `u` + toggle letter (`SPC uw`)
- `:Rename`, `:CodeAction`, `:Keyboard`
- Friction guard (`smooth = true`): `:W :Q :Wq :Qa :X` fixed; unknown commands answer "did you
  mean …?"; `q:` quits; `:!cmd` output as a toast; no E486 for searches and `:s` without a match;
  hints for `gf`/`Ctrl-]` misses, `:close` on the last window, `:w` without a name (asks), without
  permission (`:SudoWrite`) or in the main menu; no W12 question when a file changes outside; crash
  swap files recovered without questions (`u` goes back to the disk version); no W10 on root files
- `tests/pty/frictiontest.py`: 50 everyday flows in a real terminal, part of `make test`

### Changed
- `Ctrl-s` reports why it cannot save instead of failing silently
- `:Keys` shows the layout keys, the toggles and the prompt words in their own sections

### Fixed
- Settings: every editing key gives a hint instead of `E21` (2.0.0 had it only for some windows)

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
