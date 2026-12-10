---@diagnostic disable: undefined-field, redundant-parameter
-- Headless tests of the plugin layer: setup/config, commands + SPC prompt, keys, :Commands, picker,
-- tab bar, auto pairs, replace, git hunks, remembered projects, tour, health check, help file.
-- Run via scripts/test.sh (isolated XDG folders, TESTDIR under /tmp).
local results, failed = {}, 0
local function check(name, cond, info)
  results[#results + 1] = (cond and "OK    " or "FAIL  ")
    .. "  "
    .. name
    .. ((not cond and info) and ("  [" .. tostring(info) .. "]") or "")
  if not cond then failed = failed + 1 end
end

local T = os.getenv("TESTDIR") or ""
if not vim.startswith(T, "/tmp/") or not vim.startswith(vim.fn.stdpath("data"), "/tmp/") then
  io.stdout:write("ABORT: TESTDIR and XDG_DATA_HOME must be under /tmp\n")
  vim.cmd("qa!")
end
vim.fn.mkdir(T, "p")

local U = require("arasaka.util")
U.confirm = function() return true end
local next_input
U.input = function(_, cb) cb(next_input) end

local function write(p, s)
  vim.fn.mkdir(vim.fs.dirname(p), "p")
  local f = assert(io.open(p, "w"))
  f:write(s or "")
  f:close()
end
local function feed(keys) vim.api.nvim_feedkeys(vim.keycode(keys), "mx", false) end
local function git(dir, ...)
  return vim
    .system(
      { "git", "-C", dir, "-c", "user.name=Test", "-c", "user.email=t@t", "-c", "commit.gpgsign=false", ... },
      { text = true }
    )
    :wait()
end

local ok, err = pcall(function()
  ------------------------------------------------------------------ setup / config
  local A = require("arasaka")
  local S = require("arasaka.settings")
  check("setup() active", A.is_setup())
  check("version set", A.version:match("^%d+%.%d+%.%d+$"), A.version)
  check("second setup() is harmless", pcall(A.setup, { tabline = false }))
  local C = require("arasaka.config")
  check("config: tabline on by default", C.options.tabline == true)
  if os.getenv("ARASAKA_INTEGRATIONS") == "1" then
    check("config: path with ~ resolved", (C.path("dirindex") or ""):sub(1, 1) == "/", C.path("dirindex"))
  else
    check("config: integrations off by default", C.path("dirindex") == nil and C.path("dirfind") == nil)
  end
  local saved = C.options.integrations.dirfind
  C.options.integrations.dirfind = "~/x"
  check("config: ~ is resolved", C.path("dirfind") == vim.fn.expand("~") .. "/x")
  C.options.integrations.dirfind = saved
  check("netrw disabled", vim.g.loaded_netrwPlugin == 1)
  check("prompt key mapped", vim.fn.maparg(" ", "n") ~= "" and vim.fn.maparg(" ", "x") ~= "")
  check("no leader maps left", vim.fn.maparg("<Space>ff", "n") == "" and vim.fn.maparg("<Space>e", "n") == "")
  local before = S.by_key.wrap.default
  S.setup({ wrap = true })
  check("setup({settings}) changes the default", S.get("wrap") == true and vim.o.wrap)
  S.by_key.wrap.default = before
  S.reset("wrap")

  ------------------------------------------------------------------ commands + SPC prompt
  local CM = require("arasaka.commands")
  local missing = {}
  for _, c in ipairs(CM.LIST) do
    if vim.fn.exists(":" .. c[1]) ~= 2 then missing[#missing + 1] = c[1] end
    if not c[3] or c[3] == "" then missing[#missing + 1] = c[1] .. "(no desc)" end
  end
  check("every listed command exists", #missing == 0, table.concat(missing, ", "))
  check("> 50 commands", #CM.LIST > 50, #CM.LIST)
  local groups = {}
  for _, c in ipairs(CM.LIST) do
    groups[c[2]] = true
  end
  local badg = {}
  for g in pairs(groups) do
    if not vim.tbl_contains(CM.GROUP_ORDER, g) then badg[#badg + 1] = g end
  end
  check("every group is in GROUP_ORDER", #badg == 0, table.concat(badg, ","))
  for _, old in ipairs({
    "Arasaka",
    "Hauptmenue",
    "Einstellungen",
    "Ausfuehren",
    "SitzungLaden",
    "Einrueckung",
    "TabelleFormat",
    "SudoSchreiben",
    "Palette",
  }) do
    check("old command gone: " .. old, vim.fn.exists(":" .. old) ~= 2)
  end
  local function res(w) return (CM.resolve(w)) end
  check("prompt: alias f -> Files", res("f") == "Files")
  check("prompt: any case", res("files") == "Files" and res("FILES") == "Files")
  check("prompt: unique prefix", res("expl") == "Explorer" and res("lazy") == "Lazygit")
  check("prompt: bang kept", res("explorer!") == "Explorer!")
  check("prompt: Vim commands win over prefixes", res("set") == "set" and res("help") == "help")
  local n, hits = CM.resolve("re")
  check("prompt: ambiguous prefix -> list", n == nil and #hits > 2, vim.inspect(hits))
  check("prompt: single letter is no prefix", res("x") == nil)
  check("prompt: complete names", vim.tbl_contains(CM.complete("", "fi"), "files"))
  check("prompt: complete arguments as whole line", vim.tbl_contains(CM.complete("", "hunk s"), "hunk stage"))
  check("prompt: complete toggle keys", vim.tbl_contains(CM.complete("", "toggle wr"), "toggle wrap"))
  local was = S.get("wrap")
  CM.execute("toggle wrap")
  check("prompt: execute own command with argument", S.get("wrap") == not was)
  S.reset("wrap")
  CM.execute("setlocal shiftwidth=7")
  check("prompt: unknown words go to Vim", vim.bo.shiftwidth == 7)
  vim.bo.shiftwidth = 4
  local warned
  local real_warn = U.warn
  U.warn = function(m) warned = m end
  CM.execute("doesnotexist")
  check("prompt: unknown command -> friendly warning", warned and warned:find("Unknown command", 1, true), warned)
  CM.execute("re")
  check("prompt: ambiguous -> suggestions", warned and warned:find("could mean", 1, true), warned)
  U.warn = real_warn
  check(
    "error text cleaned",
    U._clean('[string "x"]:1: nvim_exec2(), line 1: Vim:E492: Not an editor command: x')
      == "E492: Not an editor command: x",
    U._clean('[string "x"]:1: nvim_exec2(), line 1: Vim:E492: Not an editor command: x')
  )

  ------------------------------------------------------------------ keys
  local K = require("arasaka.keys")
  local dup, seen = {}, {}
  for _, k in ipairs(K.SPEC) do
    for _, m in ipairs(type(k[1]) == "table" and k[1] or { k[1] }) do
      local id = m .. " " .. k[2]
      if seen[id] then dup[#dup + 1] = id end
      seen[id] = true
    end
  end
  check("SPEC without duplicates", #dup == 0, table.concat(dup, ", "))
  local nodesc, leader = {}, {}
  for _, k in ipairs(K.SPEC) do
    if not k[4] or k[4] == "" then nodesc[#nodesc + 1] = k[2] end
    if k[2]:find("<leader>", 1, true) then leader[#leader + 1] = k[2] end
  end
  check("SPEC: every key has a description", #nodesc == 0, table.concat(nodesc, ", "))
  check("SPEC: no leader keys", #leader == 0, table.concat(leader, ", "))
  local PAL = require("arasaka.palette")
  check("key names", PAL.key_label("<C-s>") == "Ctrl-s" and PAL.key_label("<S-F5>") == "Shift-F5")

  ------------------------------------------------------------------ :Commands + picker
  local items = PAL.items()
  check(":Commands lists every command", #items == #CM.LIST, #items)
  check(":Commands item shows the name first", items[1].text:match("^Files  "), items[1].text)
  local chosen
  local P = require("arasaka.picker")
  local h = P.open({
    title = "TEST",
    items = { { text = "Find file" }, { text = "Search text" }, { text = "Explorer" } },
    on_choice = function(it) chosen = it.text end,
  })
  vim.api.nvim_buf_set_lines(h.input, 0, -1, false, { "srtx" })
  h.filter()
  check("picker: fuzzy filter", #h.shown() == 1 and h.shown()[1].text == "Search text", #h.shown())
  h.choose()
  vim.wait(200, function() return chosen ~= nil end, 10)
  check("picker: choice calls on_choice", chosen == "Search text", chosen)
  vim.cmd.stopinsert()

  ------------------------------------------------------------------ :Keys
  local KH = require("arasaka.keyhelp")
  local secs = KH.sections()
  local titles = {}
  for _, sec in ipairs(secs) do
    titles[#titles + 1] = sec[1]
  end
  check(
    ":Keys: sections",
    #secs == 8
      and table.concat(titles, "|"):find("Toggles", 1, true)
      and table.concat(titles, "|"):find("Keyboard", 1, true),
    table.concat(titles, "|")
  )
  local win = KH.show()
  check(":Keys: float open", win and vim.api.nvim_win_is_valid(win))
  local txt = table.concat(vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(win), 0, -1, false), "\n")
  check(
    ":Keys: shows SPC f and F5",
    txt:find("SPC f", 1, true) and txt:find("F5", 1, true) and txt:find(":Files", 1, true)
  )
  U.close_win(win)

  ------------------------------------------------------------------ keyboard: layouts, ö ä ü, toggles
  local KB = require("arasaka.keyboard")
  local LA = require("arasaka.layout")
  local KU = require("arasaka.keyboard_ui")
  S.set("kb_layout", "qwertz")
  check("qwertz: ö acts as [", vim.fn.maparg("ö", "n") == "[" and vim.fn.maparg("Ä", "n") == "}")
  check("qwertz: toggles on ü", vim.fn.maparg("üw", "n") ~= "" and KB.prefix() == "ü")
  S.set("kb_umlauts", false)
  check("qwertz without umlaut keys: ö free again", vim.fn.maparg("ö", "n") == "")
  S.reset("kb_umlauts")
  S.set("kb_layout", "qwerty")
  check("qwerty: no ö map, toggles on \\", vim.fn.maparg("ö", "n") == "" and vim.fn.maparg("\\w", "n") ~= "")
  S.set("toggle_prefix", ",")
  check("toggle key can be changed (,w)", vim.fn.maparg(",w", "n") ~= "" and vim.fn.maparg("\\w", "n") == "")
  S.reset("toggle_prefix")
  S.set("kb_layout", "qwertz")
  local w0 = S.get("wrap")
  KB.toggle("w")
  check("toggle w flips wrap", S.get("wrap") == not w0)
  KB.toggle("w")
  check(
    "[ on qwertz = AltGr + 8",
    (LA.locate("qwertz", "[") or {}).via == "altgr" and LA.locate("qwertz", "[").key.n == "8"
  )
  check(
    ": on qwertz = Shift + .",
    (LA.locate("qwertz", ":") or {}).via == "shift" and LA.locate("qwertz", ":").key.n == "."
  )
  check("[ on qwerty needs no modifier", LA.locate("qwerty", "[").via == nil)
  local same = true
  for _, lay in ipairs({ "qwerty", "qwertz" }) do
    for _, f in ipairs(LA.FORMATS) do
      local widths = {}
      for i, r in ipairs(LA.rows(lay, f)) do
        if not r.spacer and not (f == "100%" and i == 1) then widths[LA.units(r)] = true end
      end
      if vim.tbl_count(widths) ~= 1 then same = false end
    end
  end
  check("every keyboard row ends flush (all layouts and formats)", same)
  check(
    "auto format: largest that fits",
    KU.format(200) == "100%" and KU.format(70) == "75%" and KU.format(40) == "60%"
  )
  local hits, info = KU.explain("[")
  check(
    "key tester: [ lights 8 + AltGr and suggests ö",
    hits["c:8"] and hits["m:altgr"] and info:find("AltGr + 8", 1, true) and info:find("tip: ö", 1, true),
    info
  )
  hits, info = KU.explain(vim.keycode("<C-s>"))
  check(
    "key tester: Ctrl-s lights Ctrl + s, says Save",
    hits["m:ctrl"] and hits["c:s"] and info:find("Save", 1, true),
    info
  )
  check(
    "meaning: i = edit, h = move, ö = arasaka",
    select(2, KB.describe("i")) == "edit"
      and select(2, KB.describe("h")) == "move"
      and select(2, KB.describe("ö")) == "arasaka"
  )
  check("meaning: n stays a Vim key (only made friendlier)", select(2, KB.describe("n")) == "move")
  local UI = require("arasaka.settings_ui")
  UI.open("keyboard")
  local kst = UI._state
  local kt = table.concat(vim.api.nvim_buf_get_lines(kst.buf, 0, -1, false), "\n")
  check(
    "KEYBOARD page: layout, board, tester",
    kt:find("QWERTZ", 1, true) and kt:find("Test keys", 1, true) and kt:find("Bksp", 1, true),
    kt:sub(1, 200)
  )
  check("KEYBOARD page: i is edit there too (menu maps ignored)", select(2, KB.describe("i")) == "edit")
  local seen_text = {}
  vim.api.nvim_feedkeys("u" .. vim.keycode("<Esc>"), "t", false)
  KU.test(function(_, t) seen_text[#seen_text + 1] = t end)
  check(
    "key tester loop: u explained, Esc ends",
    vim.tbl_contains(seen_text, "u  →  undo") and vim.fn.getchar(0) == 0,
    vim.inspect(seen_text)
  )
  UI.close()
  vim.cmd("enew")
  KB.key_display(true)
  vim.api.nvim_feedkeys("j", "xt", false)
  vim.wait(200, function() return KB._kd.win ~= nil end, 10)
  check("key display shows pressed keys", KB._kd.win and vim.api.nvim_win_is_valid(KB._kd.win))
  KB.key_display(false)
  check("key display off closes it", KB._kd.win == nil)
  vim.cmd("bwipeout!")
  S.reset("kb_layout")

  ------------------------------------------------------------------ prompt words (LazyVim) and friction guard
  check(
    "SPC ff = :Files, SPC sg = :Grep, SPC gg = :Lazygit",
    res("ff") == "Files" and res("sg") == "Grep" and res("gg") == "Lazygit"
  )
  check("SPC uw = toggle wrap", (res("uw") or ""):find("toggle", 1, true) ~= nil)
  check("SPC up stays Vim's :update (no alias)", CM.ALIASES.up == nil and CM.ALIASES.ul ~= nil)
  local wv = S.get("wrap")
  CM.execute("uw")
  check("SPC uw toggles", S.get("wrap") == not wv)
  CM.execute("uw")
  local SM = require("arasaka.smooth")
  check("typo distance (Grpe -> Grep = 1)", SM.distance("Grpe", "Grep") == 1)
  check("did you mean: Grpe -> Grep", SM.suggest("Grpe") == "Grep", SM.suggest("Grpe"))
  check(
    ":W is fixed to :w",
    (SM.plan("W") or {}).fix == "w" and (SM.plan("Wq") or {}).fix == "wq" and (SM.plan("Qa!") or {}).fix == "qa!"
  )
  check("unknown command -> hint, not run", type((SM.plan("Grpe") or {}).fn) == "function")
  check(":!cmd -> toast runner", type((SM.plan("!echo x") or {}).fn) == "function" and SM.plan("%!sort") == nil)
  check("normal commands run unchanged", SM.plan("echo 1") == nil and SM.plan("set wrap") == nil)
  vim.cmd("enew")
  vim.api.nvim_buf_set_lines(0, 0, -1, false, { "hello" })
  check(
    ":s without a match -> hint, with a match -> runs",
    SM.plan("s/zzzq/y/") ~= nil and SM.plan("s/hello/x/") == nil
  )
  check(":close on the last window -> hint", SM.plan("close") ~= nil)
  check(":w without a name -> asks", SM.write_problem() == "noname")
  vim.cmd("bwipeout!")

  ------------------------------------------------------------------ :View
  vim.cmd("enew")
  vim.bo.filetype = "markdown"
  vim.api.nvim_buf_set_lines(0, 0, -1, false, { "# Title", "", "some **bold** text" })
  vim.bo.modified = false
  local nu = vim.wo.number
  vim.cmd("View")
  local slv = require("arasaka.statusline").render()
  check(":View: status line shows VIEW", slv:find("VIEW", 1, true) ~= nil)
  check(":View: conceal + wrap + read-only", vim.wo.conceallevel == 2 and vim.wo.wrap and not vim.bo.modifiable)
  vim.v.errmsg = ""
  vim.api.nvim_feedkeys("ix", "x", false)
  check(":View: editing keys give a hint, no E21", vim.v.errmsg == "" and vim.fn.mode() == "n", vim.v.errmsg)
  vim.cmd("View")
  check(":View off: hint keys removed", vim.fn.maparg("i", "n") == "")
  check(":View off restores", vim.wo.conceallevel == 0 and vim.bo.modifiable and vim.wo.number == nu)
  check(":View off: NORMAL again", require("arasaka.statusline").render():find("NORMAL", 1, true) ~= nil)
  vim.cmd("bwipeout!")

  ------------------------------------------------------------------ tab bar
  vim.cmd("%bwipeout!")
  write(T .. "/tabs/a/init.lua", "return 1\n")
  write(T .. "/tabs/b/init.lua", "return 2\n")
  vim.cmd("edit " .. T .. "/tabs/a/init.lua")
  vim.cmd("edit " .. T .. "/tabs/b/init.lua")
  local TL = require("arasaka.tabline")
  TL.update()
  check("tab bar visible from 2 files on", vim.o.showtabline == 2)
  local tl = TL.render()
  check("tab bar: equal names told apart", tl:find("a/init.lua", 1, true) and tl:find("b/init.lua", 1, true))
  check("tab bar: click handlers", tl:find("ArasakaTabClick", 1, true) and tl:find("ArasakaTabClose", 1, true))
  S.set("tabline", false)
  check("tab bar can be turned off", vim.o.showtabline == 0)
  S.reset("tabline")
  vim.cmd("%bwipeout!")

  ------------------------------------------------------------------ auto pairs
  vim.cmd("enew")
  vim.bo.filetype = "lua"
  feed("ifoo(x<Esc>")
  check("bracket closes itself", vim.api.nvim_get_current_line() == "foo(x)", vim.api.nvim_get_current_line())
  vim.cmd("%d")
  feed("i()<Esc>")
  check("closing bracket is skipped", vim.api.nvim_get_current_line() == "()", vim.api.nvim_get_current_line())
  vim.cmd("%d")
  feed("i[<BS><Esc>")
  check("Backspace deletes an empty pair", vim.api.nvim_get_current_line() == "", vim.api.nvim_get_current_line())
  vim.cmd("%d")
  feed("idon't<Esc>")
  check(
    "apostrophe inside a word stays single",
    vim.api.nvim_get_current_line() == "don't",
    vim.api.nvim_get_current_line()
  )
  vim.cmd("%d")
  feed('ix = "a<Esc>')
  check("quotes come in pairs", vim.api.nvim_get_current_line() == 'x = "a"', vim.api.nvim_get_current_line())
  vim.cmd("%d")
  feed("ifunction f() {<CR>x<Esc>")
  local L = vim.api.nvim_buf_get_lines(0, 0, -1, false)
  check("Enter between {} opens a block", #L == 3 and vim.trim(L[2]) == "x" and vim.trim(L[3]) == "}", vim.inspect(L))
  vim.cmd("bwipeout!")

  ------------------------------------------------------------------ search & replace
  write(T .. "/rep/a.txt", "alpha one\ntwo alpha\n")
  write(T .. "/rep/sub/b.txt", "alpha/x & y\n")
  write(T .. "/rep/c.txt", "nothing\n")
  local R = require("arasaka.replace")
  local hits = R.search("alpha", T .. "/rep")
  check("replace: search finds 3 hits", hits and #hits == 3, hits and #hits)
  local n = R.apply("alpha", "be/ta&", hits)
  check("replace: 2 files changed", n == 2, n)
  local a = U.read_file(T .. "/rep/a.txt")
  local b = U.read_file(T .. "/rep/sub/b.txt")
  check("replace: special characters / and & literal", a == "be/ta& one\ntwo be/ta&\n" and b == "be/ta&/x & y\n", a)
  check("replace: unrelated file unchanged", U.read_file(T .. "/rep/c.txt") == "nothing\n")
  -- end to end through :Replace (question texts are built with format strings)
  vim.cmd.cd(T .. "/rep")
  local asked, warned_r
  local real_confirm, real_warn2 = U.confirm, U.warn
  U.confirm = function(msg)
    asked = msg
    return true
  end
  U.warn = function(m) warned_r = m end
  next_input = "gamma"
  vim.cmd("Replace one")
  vim.wait(500, function() return asked ~= nil end, 10)
  check(
    ":Replace asks with a readable question",
    asked and asked:find('Replace "one" → "gamma" in 1 files?', 1, true),
    asked
  )
  vim.cmd("silent! wall")
  check(
    ":Replace changed the file",
    (U.read_file(T .. "/rep/a.txt") or ""):find("be/ta& gamma", 1, true),
    U.read_file(T .. "/rep/a.txt")
  )
  vim.cmd("Replace nosuchwordxyz")
  check(
    ":Replace not found -> warning",
    warned_r and warned_r:find('Replace: "nosuchwordxyz" not found', 1, true),
    warned_r
  )
  U.confirm, U.warn = real_confirm, real_warn2
  vim.cmd.cd(T)
  vim.cmd("%bwipeout!")

  ------------------------------------------------------------------ Git: Hunks, Diff
  if vim.fn.executable("git") == 1 then
    local G = T .. "/git"
    write(G .. "/f.txt", "one\ntwo\nthree\nfour\n")
    git(G, "init", "-q")
    git(G, "add", "f.txt")
    git(G, "commit", "-qm", "start")
    vim.cmd("edit " .. G .. "/f.txt")
    vim.api.nvim_buf_set_lines(0, 1, 2, false, { "TWO" })
    vim.cmd("silent write")
    local GS = require("arasaka.gitsigns")
    GS.refresh_sync(0)
    local hk = GS.hunk_at(0, 2)
    check(
      "git: hunk under the cursor detected",
      hk ~= nil and hk.new_start == 2,
      vim.inspect(GS.hunks[vim.api.nvim_get_current_buf()])
    )
    vim.api.nvim_win_set_cursor(0, { 2, 0 })
    require("arasaka.git").stage_hunk()
    local cached = git(G, "diff", "--cached").stdout
    check("git: hunk staged", cached:find("+TWO", 1, true) ~= nil, cached)
    vim.api.nvim_buf_set_lines(0, 3, 4, false, { "FOUR" })
    vim.cmd("silent write")
    vim.api.nvim_win_set_cursor(0, { 4, 0 })
    require("arasaka.git").reset_hunk()
    check(
      "git: hunk reset",
      vim.api.nvim_buf_get_lines(0, 3, 4, false)[1] == "four",
      vim.api.nvim_buf_get_lines(0, 3, 4, false)[1]
    )
    local done
    require("arasaka.git").blame(G .. "/f.txt", 1, nil, function(i) done = i or false end)
    vim.wait(3000, function() return done ~= nil end, 20)
    check("git: blame returns the author", done and done.author == "Test", vim.inspect(done))
    local wins = #vim.api.nvim_list_wins()
    require("arasaka.git").diff_file()
    check("git: diff against HEAD opens a split", #vim.api.nvim_list_wins() == wins + 1 and vim.wo.diff)
    vim.cmd("diffoff!")
    vim.cmd("only")
    vim.cmd("%bwipeout!")
  end

  ------------------------------------------------------------------ remembered projects
  local PR = require("arasaka.projects")
  check("project history isolated", vim.startswith(PR.history_file, "/tmp/"), PR.history_file)
  write(T .. "/proj1/CMakeLists.txt", "project(x)\n")
  write(T .. "/proj1/src/main.cpp", "int main(){}\n")
  vim.fn.mkdir(T .. "/no_project", "p")
  check("project detected (CMake)", PR.is_project(T .. "/proj1/src") and PR.root_of(T .. "/proj1/src") == T .. "/proj1")
  check("project kind CMake", PR.kind(T .. "/proj1") == "CMake")
  check("no project detected", not PR.is_project(T .. "/no_project"), PR.root_of(T .. "/no_project"))
  local root = PR.remember(T .. "/proj1/src")
  PR.remember(T .. "/proj1")
  local hist = PR.history()
  check(
    "project remembered with a counter",
    root == T .. "/proj1" and hist[root] and hist[root].count == 2,
    vim.inspect(hist)
  )
  check("recently started: list", PR.recent(5)[1] and PR.recent(5)[1].path == T .. "/proj1")
  local list = PR.list({}, 6)
  check("main menu projects: started ones first", list[1] and list[1].path == T .. "/proj1" and list[1].started)
  check("a non-project is not remembered", PR.remember(T .. "/no_project") == nil)
  vim.cmd.cd(T .. "/proj1")
  require("arasaka.cd").go(T .. "/proj1", true)
  check(":cd via cd.go remembers the project", PR.history()[T .. "/proj1"].count == 3)
  local CD = require("arasaka.cd")
  local hits = CD.fallback_find("proj1")
  check(":Cd fallback without dirfind finds a remembered project", hits[1] == T .. "/proj1", vim.inspect(hits))
  check(":Cd fallback completes", vim.tbl_contains(CD.fallback_find("pro", "complete"), "proj1"))

  ------------------------------------------------------------------ finder extras (fzf stubbed)
  local F = require("arasaka.finder")
  local got
  local orig = F.fzf
  F.fzf = function(o) got = o end
  vim.cmd("enew")
  vim.api.nvim_buf_set_lines(0, 0, -1, false, { "find_me here" })
  vim.api.nvim_win_set_cursor(0, { 1, 2 })
  F.grep_word()
  local qarg
  for _, x in ipairs(got and got.args or {}) do
    if tostring(x):find("^%-%-query=") then qarg = x end
  end
  check("search word under the cursor: prefilled", qarg == "--query=find_me", qarg)
  got = nil
  F.help()
  check("help search: contains the arasaka help", got and vim.tbl_contains(got.input, "arasaka"), got and #got.input)
  F.fzf = orig
  vim.cmd("bwipeout!")

  ------------------------------------------------------------------ comfort
  write(T .. "/ws/x.py", "")
  vim.cmd("edit " .. T .. "/ws/x.py")
  vim.api.nvim_buf_set_lines(0, 0, -1, false, { "a = 1   ", "b = 2\t" })
  vim.cmd("silent write")
  check("trailing whitespace removed", U.read_file(T .. "/ws/x.py") == "a = 1\nb = 2\n", U.read_file(T .. "/ws/x.py"))
  vim.cmd("silent write " .. T .. "/ws/new/folder/y.py")
  check(":w creates missing folders", U.exists(T .. "/ws/new/folder/y.py"))
  vim.cmd("%bwipeout!")
  feed("qq")
  local sl = require("arasaka.statusline").render()
  feed("q")
  check("status line shows macro recording", sl:find("REC @q", 1, true), sl)

  ------------------------------------------------------------------ big files, zen mode, lsp_servers
  local Q = require("arasaka.qol")
  local big = T .. "/big/minified.js"
  write(big, string.rep("x", 6000) .. "\n")
  write(T .. "/big/small.js", "let a = 1\n")
  check("overlong line = big file", Q.is_big(big) and not Q.is_big(T .. "/big/small.js"))
  vim.cmd("edit " .. big)
  check("big file: simplified display", vim.b.arasaka_bigfile == true and vim.bo.undofile == false)
  vim.wait(100)
  check("big file: no syntax", vim.bo.syntax == "", vim.bo.syntax)
  vim.cmd("bwipeout!")
  vim.cmd("edit " .. T .. "/big/small.js")
  local nwins = #vim.api.nvim_list_wins()
  Q.zen()
  check("zen mode: status line + numbers off", vim.go.laststatus == 0 and not vim.wo.number)
  Q.zen()
  check("zen mode off: restored", vim.go.laststatus ~= 0 and #vim.api.nvim_list_wins() == nwins)
  vim.cmd("bwipeout!")
  local LS = require("arasaka.lsp")
  C.options.lsp_servers =
    { ruff = false, gopls = { cmd = { "gopls" }, filetypes = { "go" } }, clangd = { cmd = { "clangd", "--x" } } }
  local sv = LS.servers()
  check(
    "lsp_servers: off/new/change",
    sv.ruff == nil and sv.gopls and sv.clangd.cmd[2] == "--x" and sv.clangd.filetypes[1] == "c",
    vim.inspect(sv.clangd)
  )
  C.options.lsp_servers = {}

  ------------------------------------------------------------------ commands open their windows
  vim.cmd("Keys")
  check(":Keys opens the key reference", vim.bo.filetype == "arasaka-help")
  vim.cmd("close")
  local subs = vim.fn.getcompletion("Toggle ", "cmdline")
  check(":Toggle completes setting keys", vim.tbl_contains(subs, "wrap") and vim.tbl_contains(subs, "zen"), #subs)

  ------------------------------------------------------------------ tour + health check
  local TO = require("arasaka.tour")
  check("tour: 5 pages", #TO.PAGES == 5)
  TO.open()
  local tb = vim.api.nvim_get_current_buf()
  local t1 = table.concat(vim.api.nvim_buf_get_lines(tb, 0, -1, false), "\n")
  check("tour: first page teaches commands and SPC", t1:find(":Files", 1, true) and t1:find("SPC", 1, true))
  TO.close()
  TO.open(#TO.PAGES)
  local tl5 = table.concat(vim.api.nvim_buf_get_lines(vim.api.nvim_get_current_buf(), 0, -1, false), "\n")
  check("tour: last page points to :help arasaka", tl5:find(":help arasaka", 1, true) ~= nil)
  TO.close()
  TO.open()
  tb = vim.api.nvim_get_current_buf()
  feed("l")
  local t2 = table.concat(vim.api.nvim_buf_get_lines(tb, 0, -1, false), "\n")
  check("tour: page forward", t1 ~= t2 and t2:find("2/5", 1, true), t2)
  feed("q")
  check("tour: closing is remembered", U.exists(TO.flag) and vim.bo.filetype ~= "arasaka-tour")
  vim.cmd("checkhealth arasaka")
  -- since Neovim 0.13 :checkhealth fills the buffer asynchronously
  vim.wait(10000, function()
    return table.concat(vim.api.nvim_buf_get_lines(0, 0, -1, false), "\n"):find("setup() was called", 1, true) ~= nil
  end, 50)
  local hc = table.concat(vim.api.nvim_buf_get_lines(0, 0, -1, false), "\n")
  check(
    "checkhealth arasaka runs",
    hc:find("arasaka.nvim", 1, true) and hc:find("setup() was called", 1, true),
    hc:sub(1, 300)
  )
  check(
    "checkhealth without Lua errors",
    not hc:find("Failed to run healthcheck", 1, true) and not hc:find("stack traceback", 1, true)
  )
  vim.cmd("bwipeout!")

  ------------------------------------------------------------------ help file
  local tags = vim.fn.getcompletion("arasaka", "help")
  check("help :help arasaka exists", #tags > 20 and vim.tbl_contains(tags, "arasaka-keys"), #tags)
  local okh = pcall(vim.cmd.help, "arasaka-config")
  check(
    ":help arasaka-config opens",
    okh and vim.bo.filetype == "help" and vim.fn.expand("%:t"):match("^arasaka%.") ~= nil,
    vim.fn.expand("%:t")
  )
  vim.cmd("helpclose")
end)

if not ok then
  results[#results + 1] = "FAIL    test run aborted: " .. tostring(err)
  failed = failed + 1
end
vim.fn.delete(T, "rf")
results[#results + 1] = ("TOTAL %d checks, %d failed"):format(#results, failed)
io.stdout:write(table.concat(results, "\n") .. "\n")
vim.cmd("qa!")
