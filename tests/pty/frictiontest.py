"""Friction catalog: everyday flows in a real pseudo terminal. Each one must end without a raw
Vim error (E123:), without "Press ENTER", without W12/swap questions, and show the expected result.
Run: python3 -I frictiontest.py <scratch-folder>
"""
import os, re, sys, json, time, signal, shutil
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from vtscreen import Term

SP = sys.argv[1]
HOME = os.path.expanduser("~")
XDG = os.path.join(SP, "fxdg")
W = os.path.join(SP, "fwork")
REPO = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
results = []
RAW = re.compile(r"\bE\d{2,4}: |Press ENTER|W1[0-9]: |\[O\]pen Read-Only|\[O\]K, \(L\)oad")


def check(name, cond, info=""):
    results.append(("OK    " if cond else "FAIL  ") + "  " + name + (f"  [{info}]" if info and not cond else ""))
    return cond


def env(extra=None):
    e = {"HOME": HOME, "USER": os.environ.get("USER", "test"), "TERM": "xterm-256color",
         "PATH": "/usr/local/sbin:/usr/local/bin:/usr/bin:/bin", "LANG": "C.UTF-8",
         "XDG_RUNTIME_DIR": "/run/user/%d" % os.getuid(), "ARASAKA_INTEGRATIONS": "0", "ARASAKA_TOUR": "0",
         "ARASAKA_PROJECT_EXPLORER": "0", "XDG_DATA_HOME": XDG + "/data", "XDG_STATE_HOME": XDG + "/state",
         "XDG_CACHE_HOME": XDG + "/cache", "XDG_CONFIG_HOME": XDG + "/config"}
    e.update(extra or {})
    return e


def has(s):
    return lambda scr: any(s in l for l in scr.text())


def text(t):
    return "\n".join(t.screen.text())


def dump(t, n=12):
    return "\n".join(l.rstrip() for l in t.screen.text()[-n:] if l.strip())


def start(args=(), wait=None, extra=None):
    t = Term(["nvim", *args], env(extra), W, 30, 120)
    t.pump(3, has(wait) if wait else None)
    return t


def flow(t, name, keys, expect=None, wait=1.0, cond=None):
    """send keys, then: no raw error on screen + the expected text (or condition) visible"""
    t.send(keys, wait, has(expect) if expect else None)
    scr = text(t)
    raw = RAW.search(scr)
    ok = raw is None and (expect is None or expect in scr) and (cond is None or cond())
    check(name, ok, (raw.group(0) if raw else "") + " | " + dump(t, 6))
    t.send("\x1b", 0.2)
    return ok


def write(p, s):
    os.makedirs(os.path.dirname(p), exist_ok=True)
    with open(p, "w") as f:
        f.write(s)


def main():
    shutil.rmtree(XDG, ignore_errors=True)
    shutil.rmtree(W, ignore_errors=True)
    os.makedirs(XDG + "/config/nvim")
    with open(XDG + "/config/nvim/init.lua", "w") as f:
        f.write('dofile("%s/tests/minimal_init.lua")\n' % REPO)
    write(W + "/a.txt", "hello world\nsecond line\n")
    write(W + "/b.txt", "bee\n")
    write(W + "/c.txt", "sea\n")

    # ------------------------------------------------------------ typos and unknown commands
    t = start(["a.txt"], "hello world")
    flow(t, ":W saves (typo fixed)", "ggAX\x1b:W\r", cond=lambda: open(W + "/a.txt").read().startswith("hello worldX"))
    flow(t, ":Wq-style typo :WA saves all", ":WA\r")
    flow(t, ":Grpe -> did you mean :Grep", ":Grpe\r", "did you mean :Grep")
    flow(t, ":xyzzy -> points to :Commands", ":xyzzy\r", ":Commands lists all")
    flow(t, "unknown command stays in history", ":\x1b[A", cond=lambda: "xyzzy" in t.screen.text()[-1])
    # ------------------------------------------------------------ searching
    flow(t, "/ without match: hint, no E486", "/zzzq\r", "No match for zzzq")
    flow(t, "n after a failed search: hint", "n", "No match")
    flow(t, ":s without match: hint", ":s/qqqx/r/\r", "No match for qqqx")
    flow(t, ":s with a match still works", ":s/second/2nd/\r", cond=lambda: True)
    flow(t, "/ with a match moves the cursor", "gg/line\r", cond=lambda: "2:" in t.screen.text()[-2])
    # ------------------------------------------------------------ files and windows
    flow(t, "gf on a missing file: hint", "ggOmissing_file.txt\x1b0gf", "No file missing_file.txt")
    flow(t, "Ctrl-] without tags: hint", "\x1d", "No definition found")
    flow(t, ":close on the last window: hint", ":close\r", "last window")
    flow(t, ":!echo -> toast, no Press ENTER", ":!echo hi-from-shell\r", "hi-from-shell", wait=2.0)
    flow(t, ":!false -> exit code shown", ":!false\r", "exit 1", wait=2.0)
    t.send("u:w\r", 0.5)
    # external change while the buffer is modified: no W12 question
    t.send("ggOlocal edit\x1b", 0.4)
    time.sleep(1.1)
    with open(W + "/a.txt", "a") as f:
        f.write("outside edit\n")
    flow(t, "file changed outside + here: warning, no W12", ":checktime\r", "changed on disk and here", wait=1.5)
    flow(t, "  ...and the local edit is kept", "", cond=lambda: "local edit" in text(t))
    t.send(":e!\r", 0.6)
    # external change, buffer unmodified: silent reload
    time.sleep(1.1)
    with open(W + "/a.txt", "a") as f:
        f.write("second outside\n")
    flow(t, "file changed outside only: reloaded silently", ":checktime\r", "second outside", wait=1.5)
    os.remove(W + "/c.txt")
    t.send(":e c.txt\r", 0.6)
    flow(t, "new file buffer, :w creates it", "isea again\x1b:w\r", cond=lambda: os.path.exists(W + "/c.txt"))
    os.remove(W + "/c.txt")
    flow(t, "file deleted outside: warning", ":checktime\r", "was deleted on disk", wait=1.5)
    t.send(":qa!\r", 1)
    t.kill()

    # ------------------------------------------------------------ saving
    t = start([], "Find file")
    flow(t, ":w in the main menu: hint, no E382", ":w\r", "nothing to save here")
    flow(t, "Ctrl-s in the main menu: hint", "\x13", "nothing to save here")
    t.send(":enew\r", 0.5)
    t.send("inew text\x1b", 0.3)
    t.send(":w\r", 0.8, has("Save as"))
    check(":w without a name asks for one", has("Save as")(t.screen), dump(t, 3))
    flow(t, "  ...and saves under that name", "named.txt\r", cond=lambda: os.path.exists(W + "/named.txt"), wait=1.0)
    t.send(":e /etc/hostname\r", 1.0)
    flow(t, ":w on a root file: points to :SudoWrite", "ggAx\x1b:w\r", "SudoWrite", wait=1.0)
    flow(t, "Ctrl-s on a root file: points to :SudoWrite", "\x13", "SudoWrite")
    t.send(":e! | qa!\r", 1)
    t.kill()

    # ------------------------------------------------------------ quitting
    t = start(["b.txt"], "bee")
    t.send("q:", 1.0)
    check("q: quits like :q (no command-line window)", t.wait_exit(3), dump(t, 3))
    t.kill()
    t = start(["b.txt"], "bee")
    t.send(":Q\r", 1.0)
    check(":Q quits (typo fixed)", t.wait_exit(3), dump(t, 3))
    t.kill()

    # ------------------------------------------------------------ crash: swap file
    t = start(["b.txt"], "bee")
    t.send("ggOafter crash\x1b", 0.3)
    t.send(":preserve\r", 0.5)
    os.kill(t.pid, signal.SIGKILL)
    time.sleep(0.5)
    t = start(["b.txt"], "bee")
    t.pump(1.5, has("after a crash"))
    scr = text(t)
    check("reopen after a crash: no swap question", RAW.search(scr) is None, dump(t, 8))
    check("  ...unsaved changes restored", "after crash" in scr and "Restored unsaved changes" in scr, dump(t, 8))
    t.send("u", 0.5)
    check("  ...u goes back to the disk version", "after crash" not in "\n".join(t.screen.text()[:5]), dump(t, 6))
    t.send(":qa!\r", 1)
    t.kill()
    t = start(["b.txt"], "bee")
    check("  ...no swap question the next time", RAW.search(text(t)) is None and has("bee")(t.screen), dump(t, 6))
    t.send(":qa!\r", 1)
    t.kill()
    # the same file in two Neovims: no question either
    a = start(["b.txt"], "bee")
    b = start(["b.txt"], "bee")
    check("same file in two Neovims: no swap question", RAW.search(text(b)) is None, dump(b, 6))
    for x in (b, a):
        x.send(":qa!\r", 1)
        x.kill()

    # ------------------------------------------------------------ SPC prompt uses the same guard
    t = start(["b.txt"], "bee")
    flow(t, "SPC W saves (typo fixed)", "AZ\x1b \x15W\r", cond=lambda: open(W + "/b.txt").read().startswith("beeZ"))
    flow(t, "SPC Grpe -> did you mean", " \x15Grpe\r", "did you mean")
    flow(t, "SPC !echo -> toast", " \x15!echo spc-shell\r", "spc-shell", wait=2.0)
    t.send(":qa!\r", 1)
    t.kill()

    # ------------------------------------------------------------ keyboard: QWERTZ (de)
    write(W + "/p.txt", "one\n\ntwo\n\nthree\n")
    de = {"XKB_DEFAULT_LAYOUT": "de"}
    t = start(["p.txt"], "three", extra=de)
    flow(t, "qwertz: Ä jumps to the next paragraph", "ggÄ", cond=lambda: "2:" in t.screen.text()[-2])
    flow(t, "qwertz: üw toggles wrap", "üw", "Line wrap: on")
    flow(t, "qwertz: üw again", "üw", "Line wrap: off")
    flow(t, "qwertz: ü? lists the toggles", "ü?", "üw  line wrap")
    flow(t, "SPC uw toggles wrap too", " \x15uw\r", "Line wrap: on")
    t.send(" \x15uw\r", 0.6)
    flow(t, "SPC ff opens the file finder", " \x15ff\r", "FIND FILE", wait=2.0)
    t.pump(1.0, lambda sc: "FIND FILE" not in sc.text()[-2])
    check("  ...Esc closes it", "FIND FILE" not in t.screen.text()[-2], t.screen.text()[-2])
    flow(t, ":Keyboard shows the drawn QWERTZ keyboard", ":Keyboard\r", "Bksp", wait=1.5, cond=lambda: has("QWERTZ")(t.screen))
    flow(t, "  key tester: [ = AltGr + 8, tip ö", ":Keyboard\rG\r[", "AltGr + 8", wait=1.5)
    flow(t, "  key tester: ö = like [", "\x1b:Keyboard\rG\rö", "like [", wait=1.5)
    t.send("\x1bq", 0.5)
    t.send(":qa!\r", 1)
    t.kill()
    t = start(["p.txt"], "three", extra=dict(de, ARASAKA_KEY_DISPLAY="1"))
    t.send(":Toggle key_display\r", 0.8)
    flow(t, "key display shows the pressed keys", "Ä", "next paragraph", wait=0.6)
    t.send(":qa!\r", 1)
    t.kill()
    # ------------------------------------------------------------ keyboard: QWERTY (us)
    t = start(["p.txt"], "three", extra={"XKB_DEFAULT_LAYOUT": "us"})
    flow(t, "qwerty: \\w toggles wrap", "\\w", "Line wrap: on")
    flow(t, "qwerty: ö does nothing special", "ö", cond=lambda: True)
    flow(t, ":Keyboard shows QWERTY", ":Keyboard\r", "Bksp", wait=1.5, cond=lambda: has("QWERTY")(t.screen))
    t.send("q:qa!\r", 1)
    t.kill()

    shutil.rmtree(W, ignore_errors=True)
    fails = sum(1 for r in results if r.startswith("FAIL"))
    print("\n".join(results))
    print(f"TOTAL {len(results)} checks, {fails} failed")


main()
