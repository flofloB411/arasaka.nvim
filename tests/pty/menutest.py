"""Interactive pty tests: nvim in a pseudo terminal, send keys/mouse, check the screen.
Run: python3 -I menutest.py <scratch-folder>   (creates xdg/ and proj/ there, removes proj/ at the end)
"""
import os, sys, json, time, shutil, subprocess
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from vtscreen import Term

SP = sys.argv[1]
HOME = os.path.expanduser("~")
XDG = os.path.join(SP, "xdg")
REPO = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))


def write_config():
    """Test config: only this repo (call after cleaning XDG)."""
    os.makedirs(XDG + "/config/nvim", exist_ok=True)
    with open(XDG + "/config/nvim/init.lua", "w") as f:
        f.write('dofile("%s/tests/minimal_init.lua")\n' % REPO)
PROJ = os.path.join(SP, "proj")
results = []


def check(name, cond, info=""):
    results.append(("OK    " if cond else "FAIL  ") + "  " + name + (f"  [{info}]" if info and not cond else ""))
    return cond


def env():
    return {"HOME": HOME, "USER": os.environ.get("USER", "test"), "TERM": "xterm-256color", "PATH": "/usr/local/sbin:/usr/local/bin:/usr/bin",
            "LANG": "C.UTF-8", "XDG_RUNTIME_DIR": "/run/user/%d" % os.getuid(), "ARASAKA_INTEGRATIONS": os.environ.get("ARASAKA_INTEGRATIONS", "0"), "ARASAKA_TOUR": "0", "ARASAKA_PROJECT_EXPLORER": "0", "XDG_DATA_HOME": XDG + "/data",
            "XDG_STATE_HOME": XDG + "/state", "XDG_CACHE_HOME": XDG + "/cache", "XDG_CONFIG_HOME": XDG + "/config",
            "_ZO_DATA_DIR": HOME + "/.local/share/zoxide", "GIT_CONFIG_NOSYSTEM": "1"}


def has(s):
    return lambda scr: any(s in l for l in scr.text())


def start(args=(), cwd=PROJ, wait_for=None, t=4, stdin_data=None, extra_env=None):
    argv = ["nvim", *args]
    if stdin_data is not None:
        argv = ["sh", "-c", "printf '%s' \"$0\" | nvim -", stdin_data]
    e = env()
    e.update(extra_env or {})
    term = Term(argv, e, cwd, 45, 150)
    term.pump(t, has(wait_for) if wait_for else None)
    return term


def row_of(scr, s):
    p = scr.find(s)
    return p[0] if p else -1


def dump(term, n=45):
    return "\n".join(term.screen.text()[:n])


def prepare():
    shutil.rmtree(XDG, ignore_errors=True)
    write_config()
    shutil.rmtree(PROJ, ignore_errors=True)
    for d in ("data/nvim/arasaka", "state", "cache"):
        os.makedirs(os.path.join(XDG, d), exist_ok=True)
    os.makedirs(PROJ + "/src")
    with open(PROJ + "/README.md", "w") as f:
        f.write("# Testproject\n\n| a | b |\n|-|-|\n| hello world | 1 |\n")
    with open(PROJ + "/src/main.py", "w") as f:
        f.write("def f(x: int) -> int:\n    return x\n\nprint('hello from main')\nf('wrong')\n")
    with open(PROJ + "/src/tool.sh", "w") as f:
        f.write("#!/bin/sh\necho hello\n")
    subprocess.run(["git", "init", "-q", PROJ])
    subprocess.run(["git", "-C", PROJ, "-c", "user.email=t@t", "-c", "user.name=t", "add", "README.md"])
    subprocess.run(["git", "-C", PROJ, "-c", "user.email=t@t", "-c", "user.name=t", "commit", "-qm", "init"])
    with open(XDG + "/data/nvim/arasaka/mru.txt", "w") as f:
        f.write(PROJ + "/README.md\n" + HOME + "/.config/nvim/init.lua\n")


def mouse_click(term, row, col):
    # SGR mouse: 1-based; press + release
    term.send(f"\x1b[<0;{col + 1};{row + 1}M", 0.05)
    term.send(f"\x1b[<0;{col + 1};{row + 1}m", 0.8)


def main():
    prepare()
    # ---------------------------------------------------------------- main menu
    t = start(wait_for="Find file")
    s = t.screen
    t.pump(1.0, has("Quit"))
    check("main menu appears for nvim without arguments", has("Find file")(s) and has("New file")(s) and has("Quit")(s), dump(t, 10))
    check("seal (half blocks) visible", any("▄██" in l for l in s.text()))
    r = row_of(s, "▄██")
    seal_fg, seal_bg = s.color_at(r, s.text()[r].find("▄██") + 1)
    check("seal red (#d61f26) with dark strokes", seal_bg == "#d61f26" or seal_fg == "#040407", f"{seal_fg}/{seal_bg}")
    check("hint line: SPC + :help arasaka", has("SPC")(s) and has(":help arasaka")(s))
    check("status line: just the seal + ARASAKA", "ARASAKA" in s.text()[-2] and "NVIM" not in s.text()[-2], s.text()[-2])
    check("clean: no loading bar, no file list", not has("━━━")(s) and not has("RECENT FILES")(s) and not has("SYSTEM READY")(s))
    check("recent project listed", t.pump(3, lambda sc: any("proj  " in l or l.rstrip().endswith("proj") or " proj " in l for l in sc.text())), dump(t, 45))
    t.pump(1.5)  # projects load asynchronously and re-centre the menu once
    p1 = row_of(s, "▶")
    t.send("j", 0.5)
    p2 = row_of(s, "▶")
    check("j moves the selection to the next entry", p2 == p1 + 1 and "Find file" in s.text()[p2], f"{p1}->{p2}")
    t.send("\x1b[A", 0.5)
    check("arrow up goes back", row_of(s, "▶") == p1)
    # mouse: click on "Recent files"
    r = row_of(s, "Recent files")
    c = s.text()[r].find("Recent files")
    mouse_click(t, r, c)
    t.pump(2.0, has("README.md"))
    check("mouse click runs the entry (recent files picker)", has("README.md")(s), dump(t, 12))
    t.send("\x1b", 0.8)
    t.send(":qa\r", 1.5)
    check(":qa quits without a save dialog", t.wait_exit(3), dump(t, 3))
    t.kill()

    # ---------------------------------------------------------------- SPC prompt + commands
    t = start(wait_for="Find file")
    s = t.screen
    t.send(" ", 0.6)
    check("SPC opens the prompt at the bottom", s.text()[-1].startswith("›"), s.text()[-1])
    t.send("expl", 0.3)
    t.send("\t", 0.6)
    check("Tab completes the command name", "explorer" in s.text()[-1], s.text()[-1])
    t.send("\r", 1.5, has("EXPLORER"))
    check("SPC explorer opens the explorer", has("src")(s) and has("EXPLORER")(s), dump(t, 6))
    t.pump(2, has("?"))
    t.send("k" * 5, 0.3)
    t.send("l", 1.0, has("main.py"))
    check("l expands src", has("main.py")(s) and has("tool.sh")(s))
    check("git mark ? for untracked", any(l.replace("│", "").rstrip().endswith("?") for l in s.text()[:12]), dump(t, 8))
    t.send("/", 0.6)
    t.send("tool\r", 1.2, has("Filter /tool"))
    filt = [l for l in s.text()[:10] if l.strip()]
    check("filter shows only matches", any("tool.sh" in l for l in filt) and not any("main.py" in l for l in filt[:6]), "\n".join(filt[:6]))
    t.send("\x1b", 0.8)
    t.send("a", 1.0, has("LOCKED"))
    check("outside ~ (/tmp): LOCKED question before creating", has("LOCKED")(s), dump(t, 45))
    t.send("a", 0.8, has("New in"))
    t.send("new.txt\r", 1.5)
    check("a creates and opens a file", os.path.exists(PROJ + "/src/new.txt") or os.path.exists(PROJ + "/new.txt"), dump(t, 10))
    t.send(":Files\r", 3, has("file //"))
    check(":Files opens the fzf finder", has("FIND FILE")(s) and has("file //")(s), dump(t, 12))
    t.send("readme", 1.0)
    t.pump(0.5)
    t.send("\r", 3.0, lambda sc: "README.md" in sc.text()[-2] and not has("FIND FILE")(sc))
    check("finder opens README.md", has("# Testproject")(s))
    t.send(" g\r", 1.5, has("SEARCH TEXT"))
    t.send("hello from", 1.5, has("main.py:4"))
    check("SPC g (alias of :Grep) finds main.py:4", has("main.py:4")(s), dump(t, 12))
    t.pump(0.8)  # fzf reloads the list after each key – confirm only afterwards
    t.send("\r", 3.0, lambda sc: "src/main.py" in sc.text()[-2] and not has("SEARCH TEXT")(sc))
    check("match opens the file", "src/main.py" in s.text()[-2] and has("def f(x: int)")(s), s.text()[-2])
    if shutil.which("pyright-langserver", path=env()["PATH"]):  # optional tool, not on every machine
        ok = t.pump(25, lambda sc: any("✘" in l for l in sc.text()))
        check("pyright diagnostic ✘ in main.py", ok, dump(t, 8))
    t.send(" r\r", 2.5, has("DONE"))
    check("SPC r runs Python (output + exit code)", has("hello from main")(s) and (has("DONE // 0")(s) or has("FAILED // exit")(s)), dump(t, 45))
    t.send("q", 0.8)
    t.send(":Lazygit\r", 3, has("Status"))
    check(":Lazygit opens lazygit", has("LAZYGIT")(s) and (has("Status")(s) or has("Files")(s)), dump(t, 10))
    t.send("q", 1.5)
    check("lazygit closes with q", not has("LAZYGIT")(s))
    t.pump(1.0)
    t.send(" ?\r", 2.0, has("Search command"))
    check("SPC ? lists all commands", has("Files")(s) and has("Grep")(s), dump(t, 45))
    t.send("\x1b", 0.8)
    t.send(" set nonumber\r", 0.8)
    t.send(":echo &number\r", 0.6)
    check("SPC passes Vim commands through (set nonumber)", s.text()[-1].strip().startswith("0"), s.text()[-1])
    t.send(" zzqq\r", 1.0, has("Unknown command"))
    check("unknown word: friendly warning toast", has("Unknown command")(s) and has("WARNING")(s), dump(t, 6))
    # dirfind without its index (isolated cache) reads HOME live, twice (search + suggestions): ~3 s each
    # on a big home, so wait generously (the wait ends as soon as the toast is there)
    t.send(":Cd gibtsnichtxyz\r", 20.0, has("no folder"))
    check("errors as toast with ERROR chip", has("ERROR")(s) and has("no folder")(s), dump(t, 6))
    t.send(":qa!\r", 1)
    t.wait_exit(3)
    t.kill()

    # ---------------------------------------------------------------- :View + settings
    t = start(["README.md"], wait_for="Testproject")
    s = t.screen
    check("NORMAL in the status line", "NORMAL" in s.text()[-2], s.text()[-2])
    t.send(":View\r", 0.8, lambda sc: "VIEW" in sc.text()[-2])
    check(":View shows VIEW in the status line", "VIEW" in s.text()[-2], s.text()[-2])
    t.send("i", 0.5)
    check(":View is read-only (no insert)", "INSERT" not in s.text()[-2] or has("modifiable")(s), s.text()[-2])
    t.send("\x1b", 0.3)
    t.send(":View\r", 0.8, lambda sc: "NORMAL" in sc.text()[-2])
    check(":View again: NORMAL", "NORMAL" in s.text()[-2], s.text()[-2])
    t.send(":Settings\r", 1.0, has("Line numbers"))
    check(":Settings opens the settings float", has("SETTINGS")(s) and has("Line numbers")(s), dump(t, 20))
    r = row_of(s, "Line wrap")
    t.send("j", 0.4)
    # toasts (e.g. "No language server for markdown") can cover the ON/OFF column for a few seconds
    t.send(" ", 0.8, lambda sc: " ON " in sc.text()[r])
    t.pump(10, lambda sc: " ON " in sc.text()[r])
    check("Space toggles line wrap ON", " ON " in s.text()[r], s.text()[r])
    sj = json.load(open(XDG + "/data/nvim/arasaka/settings.json"))
    check("setting persistent (JSON)", sj.get("values", {}).get("wrap") is True, sj)
    t.send(" ", 0.6, lambda sc: " OFF " in sc.text()[r])
    t.pump(10, lambda sc: " OFF " in sc.text()[r])
    check("OFF again", " OFF " in s.text()[r], s.text()[r])
    t.send("\t", 1.0, has("Test keys"))
    check("Tab: KEYBOARD page with the drawn keyboard", has("Test keys")(s) and has("Bksp")(s), dump(t, 30))
    # summary line: all tools there, or the list of missing ones (depends on this machine)
    t.send("\t", 10, lambda sc: has("ALL TOOLS READY")(sc) or has("MISSING")(sc))
    check("Tab again: tool check", has("TOOL CHECK")(s) and has("lazygit")(s) and (has("ALL TOOLS READY")(s) or has("MISSING")(s)), dump(t, 45))
    t.send("q", 0.8)
    check("q closes the settings", not has("TOOL CHECK")(s))
    t.send(":qa!\r", 1); t.kill()

    # ---------------------------------------------------------------- start conditions
    t = start(["README.md"], wait_for="Testproject")
    check("nvim file: no main menu", has("Testproject")(t.screen) and not has("Find file")(t.screen))
    t.send(":qa!\r", 1); t.kill()
    t = start(stdin_data="from stdin", wait_for="from stdin")
    check("nvim - (stdin): no main menu", has("from stdin")(t.screen) and not has("Find file")(t.screen), dump(t, 3))
    t.send(":qa!\r", 1); t.kill()
    t = start(["-c", "echo 'cmd'"], t=2.5)
    check("nvim -c: no main menu", not has("Find file")(t.screen))
    t.send(":qa!\r", 1); t.kill()
    t = start(["src"], wait_for="main.py")
    t.pump(5, has("EXPLORER"))  # the folder is shown first, the explorer takes over a moment later
    check("nvim folder: explorer in full window", has("main.py")(t.screen) and has("EXPLORER")(t.screen), dump(t, 5))
    t.send(":qa!\r", 1); t.kill()
    t = start(["/etc/hostname"], wait_for="ROOT")
    check("root guard: ROOT chip + warning", has("ROOT")(t.screen) and has("SudoWrite")(t.screen), dump(t, 6))
    t.send(":qa!\r", 1); t.kill()
    t = start(wait_for="Find file")
    t.send("q", 1.0)
    check("q in the main menu quits Neovim", t.wait_exit(3))
    t.kill()

    # ---------------------------------------------------------------- tour, projects, tabs
    shutil.rmtree(XDG + "/data/nvim/arasaka/tour_done", ignore_errors=True)
    t = start(extra_env={"ARASAKA_TOUR": "1"})
    t.pump(4, lambda sc: has("INTRODUCTION")(sc) and has("1/5")(sc))
    check("first start shows the introduction", has("INTRODUCTION")(t.screen) and has("1/5")(t.screen), dump(t, 30))
    t.send("l", 1.0, has("2/5"))
    check("introduction: l turns the page", has("2/5")(t.screen))
    t.send("q", 0.6)
    check("introduction: q closes, main menu stays", not has("INTRODUCTION")(t.screen) and has("Find file")(t.screen))
    t.send(":qa!\r", 1); t.kill()
    t = start(wait_for="Find file", extra_env={"ARASAKA_TOUR": "1"}, t=3)
    check("introduction only once", not has("INTRODUCTION")(t.screen), dump(t, 10))
    t.send(":qa!\r", 1); t.kill()
    t = start(wait_for="Find file", extra_env={"ARASAKA_PROJECT_EXPLORER": "1"})
    side_tree = lambda sc: any(0 <= l.find("▸") < 3 and "src" in l[:12] for l in sc.text())
    t.pump(4, lambda sc: side_tree(sc) and has("Find file")(sc))
    check("project_explorer on: explorer at the side", side_tree(t.screen) and has("Find file")(t.screen), dump(t, 8))
    t.pump(2, lambda sc: "ARASAKA" in sc.text()[-2])
    check("focus stays in the main menu", "ARASAKA" in t.screen.text()[-2], t.screen.text()[-2])
    t.send(":qa!\r", 1); t.kill()
    t = start(wait_for="Find file", t=3)
    check("explorer not opened by default (clean start)", not side_tree(t.screen), dump(t, 8))
    t.send(":qa!\r", 1); t.kill()
    hist = json.load(open(XDG + "/data/nvim/arasaka/projects_history.json"))
    check("project history saved", PROJ in hist and hist[PROJ]["count"] >= 2, hist)
    t = start(["README.md", "src/main.py"], wait_for="Testproject")
    t.send(":bnext\r", 0.8)
    check("tab bar shows both files", "README.md" in t.screen.text()[0] and "main.py" in t.screen.text()[0], t.screen.text()[0])
    t.send(":qa!\r", 1); t.kill()
    t = start(["README.md"], wait_for="Testproject")
    check("one file: no tab bar", "README.md" not in t.screen.text()[0] or "Testproject" in t.screen.text()[0], t.screen.text()[0])
    t.send(":qa!\r", 1); t.kill()

    shutil.rmtree(PROJ, ignore_errors=True)
    fails = sum(1 for r in results if r.startswith("FAIL"))
    print("\n".join(results))
    print(f"TOTAL {len(results)} checks, {fails} failed")


main()
