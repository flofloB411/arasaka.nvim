---@diagnostic disable: undefined-field, redundant-parameter
-- Headless tests for the main menu, explorer, settings and extra modules.
-- Run via scripts/test.sh (isolated XDG folders, TESTDIR = an empty folder under /tmp).
-- Test data only under $TESTDIR; everything in it is removed at the end.
local results, failed = {}, 0
local last_err = ""
local function check(name, cond, info)
  if vim.v.errmsg ~= "" and vim.v.errmsg ~= last_err then
    results[#results + 1] = "INFO    errmsg before '" .. name .. "': " .. vim.v.errmsg
    last_err = vim.v.errmsg
  end
  results[#results + 1] = (cond and "OK    " or "FAIL  ")
    .. "  "
    .. name
    .. (info and ("  [" .. tostring(info) .. "]") or "")
  if not cond then failed = failed + 1 end
end

local T = os.getenv("TESTDIR") or ""
if not vim.startswith(T, "/tmp/") or not vim.startswith(vim.fn.stdpath("data"), "/tmp/") then
  io.stdout:write("ABORT: TESTDIR and XDG_DATA_HOME must be under /tmp\n")
  vim.cmd("qa!")
end

local U = require("arasaka.util")
-- answer questions automatically
local answers = {}
U.confirm = function(msg)
  answers[#answers + 1] = msg
  return true
end
local next_input
U.input = function(_, cb) cb(next_input) end

local function write(p, s)
  vim.fn.mkdir(vim.fs.dirname(p), "p")
  local f = assert(io.open(p, "w"))
  f:write(s or "")
  f:close()
end

local ok, err = pcall(function()
  ----------------------------------------------------------------- settings
  local S = require("arasaka.settings")
  check("settings: path isolated", vim.startswith(S.path, "/tmp/"), S.path)
  S.reset_all()
  check("default numbers=relative", S.get("numbers") == "relative" and vim.o.relativenumber)
  S.set("numbers", "absolute")
  check("numbers=absolute applies at once", vim.o.number and not vim.o.relativenumber)
  S.set("scrolloff", 12)
  check("scrolloff=12 applies", vim.o.scrolloff == 12)
  check("invalid value refused", S.set("scrolloff", 999) == false and S.get("scrolloff") == 12)
  S.set("explorer_width", 40)
  local disk = U.json_read(S.path)
  check("JSON written", disk and disk.values and disk.values.numbers == "absolute" and disk.values.scrolloff == 12)
  S.store = {}
  S.load()
  check("JSON read", S.get("numbers") == "absolute" and S.get("explorer_width") == 40)
  write(S.path, "{ broken")
  S.load()
  check("broken file -> defaults", S.get("numbers") == "relative" and S.get("scrolloff") == 6)
  check("broken file backed up", U.exists(S.path .. ".broken"))
  write(S.path, vim.json.encode({ version = 1, values = { numbers = "nonsense", wrap = "yes", scrolloff = 3 } }))
  S.load()
  check(
    "wrong types dropped, valid ones stay",
    S.get("numbers") == "relative" and S.get("wrap") == false and S.get("scrolloff") == 3
  )
  local sl = require("arasaka.statusline").render()
  check("status line: NORMAL + seal", sl:find("NORMAL", 1, true) ~= nil and sl:find("荒坂", 1, true) ~= nil)
  S.set("background", "opaque")
  check("background opaque", vim.api.nvim_get_hl(0, { name = "Normal" }).bg ~= nil)
  S.set("background", "transparent")
  check("background transparent", vim.api.nvim_get_hl(0, { name = "Normal" }).bg == nil)
  local spell = S.choices(S.by_key.spell)
  check(
    "spell checking: only installed languages",
    vim.tbl_contains(spell, "en") and not vim.tbl_contains(spell, "de"),
    table.concat(spell, ",")
  )
  S.reset_all()
  check("reset", next(S.store) == nil and vim.o.relativenumber and vim.o.scrolloff == 6)
  local nd = 0
  for _ in ipairs(S.DEFS) do
    nd = nd + 1
  end
  check("settings defined", nd >= 20, nd)

  -- settings UI: open, change an entry, tool page
  local UI = require("arasaka.settings_ui")
  UI.open()
  local st = UI._state
  check("menu open", st.win and vim.api.nvim_win_is_valid(st.win))
  local lines = vim.api.nvim_buf_get_lines(st.buf, 0, -1, false)
  local txt = table.concat(lines, "\n")
  check("menu shows categories", txt:find("DISPLAY") and txt:find("EXPLORER") and txt:find("MAIN MENU"))
  UI._select(2) -- second entry = line wrap
  UI._change(1)
  check("menu: toggle applies + saves", S.get("wrap") == true and U.json_read(S.path).values.wrap == true)
  UI._change(1)
  -- Enter on a number asks with an empty prompt (typing replaces, does not append)
  local function select_key(key)
    for i, e in ipairs(st.entries) do
      if e.def and e.def.key == key then return UI._select(i) end
    end
  end
  local asked
  local real_input = U.input
  U.input = function(o, cb)
    asked = o
    cb("12")
  end
  select_key("scrolloff")
  UI._edit()
  check(
    "settings: Enter on a number sets the typed value",
    S.get("scrolloff") == 12 and asked and asked.default == nil and asked.prompt:find("now 6"),
    asked and asked.prompt
  )
  U.input = function(_, cb) cb("99") end
  UI._edit()
  check("settings: out of range is refused", S.get("scrolloff") == 12)
  U.input = real_input
  S.reset("scrolloff")
  -- Enter on a choice opens a list, the menu stays open
  local real_select = U.select
  U.select = function(items, o, cb)
    asked = { items = items, current = o.current }
    cb("absolute")
  end
  select_key("numbers")
  UI._edit()
  check(
    "settings: Enter on a choice picks from a list",
    S.get("numbers") == "absolute" and asked.current == 1 and #asked.items == 3 and vim.api.nvim_win_is_valid(st.win),
    vim.inspect(asked)
  )
  U.select = real_select
  S.reset("numbers")
  -- editing keys: own action or a hint, never E21
  vim.v.errmsg = ""
  vim.api.nvim_set_current_win(st.win)
  vim.api.nvim_feedkeys("Odd~", "x", false)
  check("settings: editing keys give no E21", vim.v.errmsg == "", vim.v.errmsg)
  vim.api.nvim_feedkeys(vim.keycode("<S-Tab>"), "x", false)
  txt = table.concat(vim.api.nvim_buf_get_lines(st.buf, 0, -1, false), "\n")
  check(
    "tool check page (Shift-Tab: previous page)",
    txt:find("TOOL CHECK") and txt:find("lazygit") and (txt:find("ALL TOOLS READY") or txt:find("MISSING")),
    st.install_cmd
  )
  UI.close()

  ----------------------------------------------------------------- MRU
  local mru = require("arasaka.mru")
  check("MRU file isolated", vim.startswith(mru.file, "/tmp/"))
  write(T .. "/mru/a.lua", "a")
  write(T .. "/mru/b.py", "b")
  mru.add(T .. "/mru/a.lua")
  mru.add(T .. "/mru/b.py")
  mru.add(T .. "/mru/a.lua")
  mru.add(T .. "/mru/missing.txt")
  local l = mru.list()
  check(
    "MRU: newest first, no duplicates, only existing",
    l[1] == T .. "/mru/a.lua" and l[2] == T .. "/mru/b.py" and #l == 2,
    #l
  )
  mru.save()
  check("MRU persistent", (U.read_file(mru.file) or ""):find("a.lua", 1, true) ~= nil)
  check("MRU: /tmp excluded", not mru.trackable("/tmp/x.txt"))
  check("MRU: .git excluded", not mru.trackable(U.home .. "/p/.git/COMMIT_EDITMSG"))
  check("MRU: normal file allowed", mru.trackable("/home/someone/p/x.lua"))
  vim.cmd.cd(T .. "/mru")
  local lp = mru.list({ sort = "project" })
  check("MRU sorted by project", vim.startswith(lp[1], T .. "/mru/"))

  ----------------------------------------------------------------- explorer tree
  local R = T .. "/tree"
  write(R .. "/b_file.txt", "hello\n")
  write(R .. "/A_file.lua", "print(1)\n")
  write(R .. "/.hidden", "x")
  write(R .. "/folder/inner.py", "print(2)\n")
  write(R .. "/zz/deep/file.c", "int main(){}\n")
  vim.uv.fs_symlink(R .. "/folder", R .. "/link_folder")
  vim.uv.fs_symlink(R .. "/missing", R .. "/link_broken")
  vim.uv.fs_symlink(R, R .. "/folder/loop") -- loop back to the root
  local X = require("arasaka.explorer")
  local XS = X._st
  vim.cmd("enew")
  X.open({ path = R, mode = "side" })
  local function tree_lines() return vim.api.nvim_buf_get_lines(XS.buf, 0, -1, false) end
  -- exact name match: "folder" does not hit "link_folder"
  local function line_of(name)
    for i, s in ipairs(tree_lines()) do
      local a = s:find(name, 1, true)
      if a then
        local before, after = s:sub(a - 1, a - 1), s:sub(a + #name, a + #name)
        if (before == " " or a == 1) and (after == "" or after == " ") then return i end
      end
    end
  end
  local function at(path) return XS.index[path] end
  local function to_editor()
    for _, w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
      if w ~= XS.win and vim.api.nvim_win_get_config(w).relative == "" then return vim.api.nvim_set_current_win(w) end
    end
  end
  local tl = tree_lines()
  check("explorer open", X.is_open() and #tl >= 5, #tl)
  check("folders first", line_of("folder") < line_of("A_file.lua") and line_of("zz") < line_of("b_file.txt"))
  check("sorting ignores case", line_of("A_file.lua") < line_of("b_file.txt"))
  check("hidden files not shown", line_of(".hidden") == nil)
  check(
    "symlink with target",
    vim.iter(tree_lines()):any(function(x) return x:find("link_folder → " .. R .. "/folder", 1, true) ~= nil end)
  )
  check(
    "broken symlink visible",
    vim.iter(tree_lines()):any(function(x) return x:find("link_broken →", 1, true) ~= nil end)
  )
  XS.hidden = true
  X.render()
  check("hidden files can be toggled", line_of(".hidden") ~= nil)
  XS.hidden = false
  -- expand
  vim.api.nvim_win_set_cursor(XS.win, { line_of("folder"), 0 })
  vim.api.nvim_feedkeys("l", "x", false)
  check("folder expanded", line_of("inner.py") ~= nil)
  local ls_ = nil
  for i, x in ipairs(tree_lines()) do
    if x:find("loop →", 1, true) then ls_ = i end
  end
  vim.api.nvim_win_set_cursor(XS.win, { ls_, 0 })
  vim.api.nvim_feedkeys("l", "x", false)
  check(
    "symlink loop detected",
    vim.iter(tree_lines()):any(function(x) return x:find("loop – not opened", 1, true) ~= nil end)
  )
  vim.api.nvim_win_set_cursor(XS.win, { line_of("zz"), 0 })
  X.expand_recursive()
  check("expand recursively", line_of("file.c") ~= nil)
  -- cursor stays on its path after a redraw
  vim.api.nvim_win_set_cursor(XS.win, { line_of("inner.py"), 0 })
  write(R .. "/folder/aaa_new.txt", "")
  X.refresh()
  local cn = X.cursor_node()
  check("cursor keeps its file after a change", cn and cn.name == "inner.py", cn and cn.name)
  check("new file appears after refresh", line_of("aaa_new.txt") ~= nil)

  -- git parser
  local g = X._parse_git("/r", "?? new.txt\0 M a/b.lua\0A  c.lua\0UU k.txt\0R  new_name\0old_name\0!! build/\0")
  check("git: untracked", g.st["/r/new.txt"] == "?")
  check("git: modified + folder marked", g.st["/r/a/b.lua"] == "●" and g.dirst["/r/a"] == "●")
  check("git: added", g.st["/r/c.lua"] == "+")
  check("git: conflict wins at the root folder", g.st["/r/k.txt"] == "!" and g.dirst["/r"] == "!")
  check("git: rename, old path skipped", g.st["/r/new_name"] == "●" and g.st["/r/old_name"] == nil)
  check("git: ignored", g.ign["/r/build"] == true)

  -- real git status in the test folder (async)
  vim.system({ "git", "init", "-q", R }):wait()
  write(R .. "/.gitignore", "*.log\n")
  write(R .. "/x.log", "log")
  X.refresh()
  vim.wait(3000, function() return XS.git.top ~= nil end, 20)
  check("git async: root detected", XS.git.top == R, XS.git.top)
  check("gitignore hides *.log", line_of("x.log") == nil)
  XS.gitignore = false
  X.render()
  check("gitignore can be toggled", line_of("x.log") ~= nil)
  XS.gitignore = true
  X.render()
  local vt =
    vim.api.nvim_buf_get_extmarks(XS.buf, vim.api.nvim_create_namespace("arasaka_tree"), 0, -1, { details = true })
  local has_q = false
  for _, m in ipairs(vt) do
    if m[4].virt_text and m[4].virt_text[1][1]:find("?", 1, true) then has_q = true end
  end
  check("git mark ? visible", has_q)

  -- file system event without refresh
  write(R .. "/event.txt", "")
  vim.wait(2000, function() return line_of("event.txt") ~= nil end, 20)
  check("fs_event updates the tree", line_of("event.txt") ~= nil)

  -- operations
  local F = require("arasaka.fsops")
  vim.api.nvim_win_set_cursor(XS.win, { line_of("folder"), 0 })
  next_input = "new/sub/file.md"
  X.create()
  check("create with intermediate folders", U.exists(R .. "/folder/new/sub/file.md"))
  vim.api.nvim_set_current_win(XS.win)
  next_input = "new_folder/"
  vim.api.nvim_win_set_cursor(XS.win, { line_of("folder"), 0 })
  X.create()
  check("create folder", U.is_dir(R .. "/folder/new_folder"))
  check("create: exists -> error", F.create(R, "b_file.txt") == nil)
  check("create: .. forbidden", F.create(R, "../out.txt") == nil)
  vim.api.nvim_set_current_win(XS.win)
  vim.api.nvim_win_set_cursor(XS.win, { line_of("b_file.txt"), 0 })
  next_input = "renamed.txt"
  X.rename()
  check("rename", U.exists(R .. "/renamed.txt") and not U.exists(R .. "/b_file.txt"))
  check(
    "rename: target exists -> error",
    F.rename(R .. "/renamed.txt", "A_file.lua") == nil and U.exists(R .. "/A_file.lua")
  )
  -- an open buffer follows
  to_editor()
  vim.cmd("edit " .. R .. "/renamed.txt")
  local pb = vim.api.nvim_get_current_buf()
  F.rename(R .. "/renamed.txt", "buffer.txt")
  check("buffer name follows the rename", vim.api.nvim_buf_get_name(pb) == R .. "/buffer.txt")
  X.focus()
  X.refresh()
  -- copy with multi-select
  vim.api.nvim_win_set_cursor(XS.win, { at(R .. "/A_file.lua"), 0 })
  X.mark()
  vim.api.nvim_win_set_cursor(XS.win, { at(R .. "/buffer.txt"), 0 })
  X.mark()
  vim.api.nvim_feedkeys("c", "x", false)
  check("clipboard: 2 copied", XS.clip and #XS.clip.paths == 2)
  vim.api.nvim_win_set_cursor(XS.win, { line_of("zz"), 0 })
  X.paste()
  check(
    "paste (copy)",
    U.exists(R .. "/zz/A_file.lua") and U.exists(R .. "/zz/buffer.txt") and U.exists(R .. "/A_file.lua")
  )
  X.paste()
  check("second paste -> _copy", U.exists(R .. "/zz/A_file_copy.lua"))
  check("folder not into itself", F.copy(R .. "/zz", R .. "/zz/deep") == nil)
  -- cut
  vim.api.nvim_set_current_win(XS.win)
  X.refresh()
  vim.api.nvim_win_set_cursor(XS.win, { line_of("A_file_copy.lua"), 0 })
  vim.api.nvim_feedkeys("x", "x", false)
  vim.api.nvim_win_set_cursor(XS.win, { line_of("folder"), 0 })
  X.paste()
  check("move", U.exists(R .. "/folder/A_file_copy.lua") and not U.exists(R .. "/zz/A_file_copy.lua"))
  check("move: target exists -> error", F.move(R .. "/zz/A_file.lua", R) == nil and U.exists(R .. "/zz/A_file.lua"))
  -- trash
  vim.api.nvim_set_current_win(XS.win)
  X.refresh()
  vim.api.nvim_win_set_cursor(XS.win, { at(R .. "/buffer.txt"), 0 })
  -- gio fails (like /tmp or USB media: "Trashing not supported") -> fallback with a question
  local failgio = T .. "/failgio"
  write(failgio, "#!/bin/sh\necho 'Trashing on system internal mounts is not supported' >&2\nexit 1\n")
  vim.uv.fs_chmod(failgio, 493)
  F._gio = failgio
  local nans = #answers
  U.confirm = function(msg)
    answers[#answers + 1] = msg
    return not msg:find("PERMANENTLY")
  end
  X.delete()
  check(
    "gio error: file stays, asks for permanent delete",
    U.exists(R .. "/buffer.txt") and answers[#answers]:find("No trash available"),
    answers[#answers]
  )
  U.confirm = function(msg)
    answers[#answers + 1] = msg
    return true
  end
  -- fake gio (moves into a test folder), checks the success path
  local fake = T .. "/fakegio"
  write(
    fake,
    '#!/bin/sh\n[ "$1" = trash ] || exit 2\nshift; [ "$1" = -- ] && shift\nmkdir -p "'
      .. T
      .. '/trashdir" && mv -- "$1" "'
      .. T
      .. '/trashdir/"\n'
  )
  vim.uv.fs_chmod(fake, 493)
  F._gio = fake
  X.refresh()
  vim.api.nvim_win_set_cursor(XS.win, { at(R .. "/buffer.txt"), 0 })
  nans = #answers
  X.delete()
  check(
    "trash with a question",
    not U.exists(R .. "/buffer.txt")
      and #answers >= nans + 2
      and answers[nans + 1]:find("LOCKED")
      and answers[nans + 2]:find("trash"),
    ("exists=%s n=%d/%d trashdir=%s"):format(
      tostring(U.exists(R .. "/buffer.txt")),
      #answers,
      nans,
      tostring(U.exists(T .. "/trashdir"))
    )
  )
  check("file is in the trash (fake gio)", U.exists(T .. "/trashdir/buffer.txt"))
  F._gio = "gio"
  -- path outside ~ (TESTDIR is in /tmp) -> extra LOCKED question
  local found_lock = false
  for _, a in ipairs(answers) do
    if a:find("LOCKED") then found_lock = true end
  end
  check("outside ~: LOCKED question", found_lock)
  check("winbar shows locked", X.winbar():find("locked", 1, true) ~= nil)
  -- a declined question changes nothing
  U.confirm = function() return false end
  vim.api.nvim_win_set_cursor(XS.win, { at(R .. "/A_file.lua"), 0 })
  X.delete()
  check("decline = nothing deleted", U.exists(R .. "/A_file.lua"))
  U.confirm = function(msg)
    answers[#answers + 1] = msg
    return true
  end
  -- delete permanently (setting off)
  S.set("explorer_trash", false)
  write(R .. "/gone.txt", "")
  X.refresh()
  vim.api.nvim_win_set_cursor(XS.win, { line_of("gone.txt"), 0 })
  X.delete()
  check("permanent delete with a warning", not U.exists(R .. "/gone.txt") and answers[#answers]:find("PERMANENTLY"))
  S.reset("explorer_trash")
  check("deleting a symlink keeps the target", F.delete({ R .. "/link_folder" }) and U.is_dir(R .. "/folder"))
  -- filter
  X.filter("inner")
  check("filter finds a file in a subfolder", line_of("inner.py") ~= nil and line_of("A_file.lua") == nil)
  X.filter("")
  check("filter off", line_of("A_file.lua") ~= nil)
  -- opening a file goes to the normal window, not the explorer
  vim.api.nvim_win_set_cursor(XS.win, { at(R .. "/A_file.lua"), 0 })
  vim.api.nvim_set_current_win(XS.win)
  vim.api.nvim_feedkeys(vim.keycode("<CR>"), "x", false)
  check(
    "file opens in the editor window",
    vim.api.nvim_buf_get_name(0) == R .. "/A_file.lua" and X.is_open() and vim.api.nvim_get_current_win() ~= XS.win,
    vim.api.nvim_buf_get_name(0) .. " open=" .. tostring(X.is_open())
  )
  -- reveal
  vim.cmd("edit " .. R .. "/zz/deep/file.c")
  X.close()
  X.open({ path = R })
  X.open({ mode = "side", focus = false })
  vim.cmd("wincmd p")
  vim.cmd("edit " .. R .. "/zz/deep/file.c")
  X.reveal()
  local rn = X.cursor_node()
  check("reveal the current file in the tree", rn and rn.path == R .. "/zz/deep/file.c", rn and rn.path)
  -- only one explorer
  X.open({ mode = "side" })
  local n_tree = 0
  for _, w in ipairs(vim.api.nvim_list_wins()) do
    if vim.bo[vim.api.nvim_win_get_buf(w)].filetype == "arasaka-tree" then n_tree = n_tree + 1 end
  end
  check("only one explorer window", n_tree == 1, n_tree)
  -- full window
  X.close()
  vim.cmd("only")
  X.open({ path = R, mode = "full" })
  check("full window", X.is_open() and #vim.api.nvim_list_wins() == 1)
  vim.api.nvim_win_set_cursor(XS.win, { at(R .. "/A_file.lua"), 0 })
  vim.api.nvim_feedkeys(vim.keycode("<CR>"), "x", false)
  check(
    "full window: file replaces the explorer",
    vim.api.nvim_buf_get_name(0) == R .. "/A_file.lua" and not X.is_open(),
    vim.api.nvim_buf_get_name(0) .. " open=" .. tostring(X.is_open())
  )
  check("window options restored (number)", vim.wo.number == true, vim.wo.number)

  -- big folder: 6000 entries
  local big = T .. "/big"
  vim.fn.mkdir(big, "p")
  for i = 1, 6000 do
    local f = io.open(("%s/file_%05d.txt"):format(big, i), "w")
    f:close()
  end
  X.close()
  local t0 = vim.uv.hrtime()
  X.open({ path = big, mode = "side" })
  local ms = (vim.uv.hrtime() - t0) / 1e6
  check("6000 entries: lazy (400 + more)", #tree_lines() == 401 and tree_lines()[401]:find("5600 more"), #tree_lines())
  check("open 6000 entries < 150 ms", ms < 150, ("%.1f ms"):format(ms))
  results[#results + 1] = ("TIME  explorer open 6000 entries: %.1f ms (draw %.1f ms)"):format(ms, XS.render_ms)
  vim.api.nvim_win_set_cursor(XS.win, { 401, 0 })
  t0 = vim.uv.hrtime()
  vim.api.nvim_feedkeys(vim.keycode("<CR>"), "x", false)
  ms = (vim.uv.hrtime() - t0) / 1e6
  check("show all", #tree_lines() == 6000, #tree_lines())
  results[#results + 1] = ("TIME  show all 6000: %.1f ms"):format(ms)
  X.close()

  ----------------------------------------------------------------- main menu
  vim.cmd("only")
  vim.cmd("enew")
  local D = require("arasaka.dashboard")
  check("no menu when headless (should_show)", D.should_show() == false)
  vim.o.columns, vim.o.lines = 160, 50
  vim.cmd.cd(T)
  t0 = vim.uv.hrtime()
  D.open()
  ms = (vim.uv.hrtime() - t0) / 1e6
  local ds = D._st
  local dl = vim.api.nvim_buf_get_lines(ds.buf, 0, -1, false)
  local dt = table.concat(dl, "\n")
  results[#results + 1] = ("TIME  main menu open: %.1f ms (build %.1f ms), window %dx%d"):format(
    ms,
    ds.render_ms or -1,
    vim.api.nvim_win_get_width(0),
    vim.api.nvim_win_get_height(0)
  )
  check(
    "menu: entries",
    dt:find("New file") and dt:find("Find file") and dt:find("Recent files") and dt:find("Projects") and dt:find("Quit")
  )
  check("menu: seal from half blocks", dt:find("▀") ~= nil and dt:find("▄") ~= nil)
  check("menu: hint line", dt:find("SPC", 1, true) and dt:find(":help arasaka", 1, true))
  check("menu: no clutter (no bar, no file list)", not dt:find("━") and not dt:find("RECENT FILES", 1, true))
  local nent = 0
  for _, e in ipairs(ds.entries) do
    if not e.key:match("^%d$") then nent = nent + 1 end
  end
  check("menu: at most 6 entries + 3 projects", nent <= 6 and #ds.entries <= 9, #ds.entries)
  check("menu: buffer unlisted", not vim.bo[ds.buf].buflisted and vim.bo[ds.buf].bufhidden == "wipe")
  check("menu: no line numbers", vim.wo.number == false and vim.wo.cursorline == false)
  -- j only moves between entries
  local before = vim.api.nvim_win_get_cursor(0)[1]
  vim.api.nvim_feedkeys("j", "x", false)
  local after = vim.api.nvim_win_get_cursor(0)[1]
  check("j jumps to the next entry", after == before + 1 and ds.entries[2].line == after)
  vim.api.nvim_win_set_cursor(0, { 1, 0 })
  vim.api.nvim_exec_autocmds("CursorMoved", { buffer = ds.buf })
  check("cursor snaps to an entry", ds.entries[ds.idx].line == vim.api.nvim_win_get_cursor(0)[1])
  local sl2 = require("arasaka.statusline").render()
  check("menu status line: seal + name only", sl2:find("ARASAKA", 1, true) and not sl2:find("NVIM", 1, true), sl2)
  -- narrow
  vim.cmd("vsplit")
  vim.cmd("vertical resize 60")
  local w60 = vim.api.nvim_get_current_win()
  D.open()
  local narrow = vim.api.nvim_buf_get_lines(ds.buf, 0, -1, false)
  local maxw = 0
  for _, s in ipairs(narrow) do
    maxw = math.max(maxw, vim.fn.strdisplaywidth(s))
  end
  check("60 columns: fits without overflow", maxw <= 60, maxw)
  vim.api.nvim_win_close(w60, true)
  -- small terminal 80x24: menu still complete
  vim.o.columns, vim.o.lines = 80, 24
  D.open()
  local small = table.concat(vim.api.nvim_buf_get_lines(ds.buf, 0, -1, false), "\n")
  check(
    "80x24: menu complete",
    small:find("Find file") and small:find("Quit"),
    #vim.api.nvim_buf_get_lines(ds.buf, 0, -1, false)
  )
  vim.o.columns, vim.o.lines = 160, 50
  -- key f runs :Files (stubbed), the menu leaves no trace
  D.open()
  local called
  local F = require("arasaka.finder")
  local real_files = F.files
  F.files = function() called = true end
  vim.api.nvim_feedkeys("f", "x", false)
  F.files = real_files
  check("key f runs :Files", called == true)
  vim.cmd("edit " .. T .. "/mru/a.lua")
  check("menu buffer gone after opening a file", ds.buf == nil)
  check("line numbers back after the menu", vim.wo.number == true and vim.wo.relativenumber == true)
  local jl = vim.fn.getjumplist()[1]
  local dash_in_jumps = false
  for _, j in ipairs(jl) do
    if j.bufnr and vim.fn.bufexists(j.bufnr) == 1 and vim.bo[j.bufnr].filetype == "arasaka-dash" then
      dash_in_jumps = true
    end
  end
  check("no menu trace in the jump list", not dash_in_jumps)

  ----------------------------------------------------------------- extra modules
  local MT = require("arasaka.mdtable")
  local out = MT.format_lines({ "|a|bb|", "|:-|-:|", "| naïve | 荒坂 |", "|x|`a|b`|" })
  check(
    "table aligned",
    out[1] == "| a     |    bb |"
      and out[2] == "| :---- | ----: |"
      and out[3] == "| naïve |  荒坂 |"
      and out[4] == "| x     | `a|b` |",
    vim.inspect(out)
  )
  local GS = require("arasaka.gitsigns")
  local h = GS.parse("@@ -0,0 +1,2 @@\n@@ -5 +7 @@\n@@ -9,2 +10,0 @@\n")
  check(
    "git signs: parser",
    h[1][1] == "add" and h[1][3] == 2 and h[2][1] == "change" and h[3][1] == "delete",
    vim.inspect(h)
  )
  local FM = require("arasaka.format")
  vim.cmd("enew")
  vim.api.nvim_buf_set_lines(0, 0, -1, false, { "a", "b", "c", "d" })
  vim.api.nvim_win_set_cursor(0, { 4, 0 })
  FM.apply(0, "a\nB\nc\nd\ne\n")
  check(
    "format diff applies only changes",
    table.concat(vim.api.nvim_buf_get_lines(0, 0, -1, false), ",") == "a,B,c,d,e" and vim.fn.line(".") == 4
  )
  -- stylua with a config (only where stylua is installed)
  if vim.fn.executable("stylua") == 1 then
    write(T .. "/fmt/stylua.toml", 'indent_type = "Spaces"\nindent_width = 2\n')
    write(T .. "/fmt/x.lua", "local   a={1,2}\n")
    vim.cmd("edit " .. T .. "/fmt/x.lua")
    vim.cmd("write")
    check("format on save (stylua)", vim.api.nvim_buf_get_lines(0, 0, 1, false)[1] == "local a = { 1, 2 }")
    write(T .. "/noconf/y.lua", "local   a={1,2}\n")
    vim.cmd("edit " .. T .. "/noconf/y.lua")
    vim.cmd("write")
    check("no config: not formatted", vim.api.nvim_buf_get_lines(0, 0, 1, false)[1] == "local   a={1,2}")
  end
  local RG = require("arasaka.rootguard")
  vim.cmd("edit /etc/hostname")
  check("root guard marks /etc/hostname", vim.b.arasaka_root == "ROOT")
  check("status line ROOT chip", require("arasaka.statusline").render():find("ROOT", 1, true) ~= nil)
  local RUN = require("arasaka.run")
  local c1 = RUN.command("/x/a.py", "python")
  local c2 = RUN.command(T .. "/fmt/x.c", "c")
  check("run: commands", c1[1] == "python3" and c2[1] == "sh" and c2[3]:find("gcc", 1, true), vim.inspect(c2))
  local P = require("arasaka.projects")
  local z = P.parse_zoxide("  22.0 /home/x/Projects\n   4.5 /home/x/a b\n")
  check("zoxide parser", #z == 2 and z[2].path == "/home/x/a b" and z[1].score == 22)
  local TO = require("arasaka.toast")
  TO.notify_ui("Test error toast", vim.log.levels.ERROR)
  check("toast as a float", #TO.active >= 1 and vim.api.nvim_win_is_valid(TO.active[#TO.active].win))
  TO.dismiss_all()

  -- save/load a session
  local SE = require("arasaka.session")
  check("session folder isolated", vim.startswith(SE.dir, "/tmp/"))
  vim.cmd("only")
  vim.cmd.cd(T .. "/tree")
  vim.cmd("edit " .. R .. "/A_file.lua")
  X.open({ mode = "side" })
  local sf = SE.save(true)
  check("session saved", sf and U.exists(sf))
  local stext = U.read_file(sf) or ""
  check("session without the explorer buffer", not stext:find("arasaka%-tree") and stext:find("A_file.lua", 1, true))
  vim.cmd("%bwipeout!")
  SE.load(T .. "/tree")
  check("session loaded", vim.api.nvim_buf_get_name(0) == R .. "/A_file.lua", vim.api.nvim_buf_get_name(0))

  -- :Cd still works
  vim.cmd("Cd " .. T .. "/tree/zz")
  check(":Cd with a path", vim.fn.getcwd() == T .. "/tree/zz")
  if os.getenv("ARASAKA_INTEGRATIONS") == "1" then
    local cd = require("arasaka.cd")
    local got
    -- the real index has many "downloads" folders (Steam, Proton ...): then :Cd shows a choice list;
    -- headless nobody answers it, so take the first (best ranked) entry
    local sel = vim.ui.select
    vim.ui.select = function(items, _, on_choice) on_choice(items[1]) end
    cd.resolve("downloads", function(d) got = d end)
    vim.ui.select = sel
    check(":Cd logic finds downloads via dirindex", got == U.home .. "/Downloads", got)
  end
end)

if not ok then
  results[#results + 1] = "FAIL    test run aborted: " .. tostring(err)
  failed = failed + 1
end
vim.fn.delete(T, "rf")
results[#results + 1] = ("TOTAL %d checks, %d failed"):format(#results, failed)
io.stdout:write(table.concat(results, "\n") .. "\n")
vim.cmd("qa!")
