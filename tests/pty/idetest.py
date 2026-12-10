"""Interactive pty tests for the IDE part (build, errors, gdb, REPL, pdb, indentation, e in zsh).
Run: python3 -I idetest.py <scratch-folder>
"""
import os, sys, shutil, subprocess
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from vtscreen import Term

SP = sys.argv[1]
HOME = os.path.expanduser("~")
XDG = os.path.join(SP, "ixdg")
REPO = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))


def write_config():
    """Test config: only this repo (call after cleaning XDG)."""
    os.makedirs(XDG + "/config/nvim", exist_ok=True)
    with open(XDG + "/config/nvim/init.lua", "w") as f:
        f.write('dofile("%s/tests/minimal_init.lua")\n' % REPO)
W = os.path.join(SP, "ide")
results = []


def check(name, cond, info=""):
    results.append(("OK    " if cond else "FAIL  ") + "  " + name + (f"  [{info}]" if info and not cond else ""))


def env():
    return {"HOME": HOME, "USER": os.environ.get("USER", "test"), "TERM": "xterm-256color", "PATH": "/usr/local/sbin:/usr/local/bin:/usr/bin",
            "LANG": "C.UTF-8", "XDG_RUNTIME_DIR": "/run/user/%d" % os.getuid(), "ARASAKA_INTEGRATIONS": os.environ.get("ARASAKA_INTEGRATIONS", "0"), "ARASAKA_TOUR": "0", "ARASAKA_PROJECT_EXPLORER": "0", "XDG_DATA_HOME": XDG + "/data",
            "XDG_STATE_HOME": XDG + "/state", "XDG_CACHE_HOME": XDG + "/cache", "XDG_CONFIG_HOME": XDG + "/config",
            "_ZO_DATA_DIR": HOME + "/.local/share/zoxide"}


def has(s):
    return lambda scr: any(s in l for l in scr.text())


def dump(t, n=45):
    return "\n".join(t.screen.text()[:n])


def nvim(args, cwd, wait):
    t = Term(["nvim", *args], env(), cwd, 45, 150)
    t.pump(5, has(wait))
    return t


def lua(t, code, wait=None, tm=2):
    t.send(":lua " + code + "\r", tm, has(wait) if wait else None)


def main():
    shutil.rmtree(XDG, ignore_errors=True)
    write_config()
    shutil.rmtree(W, ignore_errors=True)
    os.makedirs(W)
    # projects from the templates (through Neovim itself, headless)
    subprocess.run(["nvim", "--headless", "-c",
                    f"lua local T=require('arasaka.templates'); T.create('cpp','{W}/cpp'); T.create('python','{W}/pyp')",
                    "-c", "qa!"], env=env(), timeout=30)
    with open(W + "/pyp/src/pyp/deep.py", "w") as f:
        f.write("def f(x):\n    if x:\n        for i in range(3):\n            print(i)\n    return x\n\n\nprint('result', f(1))\n")

    # ---------------------------------------------------------------- C++: build + run
    t = nvim(["src/main.cpp"], W + "/cpp", "iostream")
    s = t.screen
    t.send(" r\r", 25, has("DONE"))
    t.pump(1.0, has("Hello, Arasaka!"))
    check("SPC r (Run) builds (CMake) and starts", has("Hello, Arasaka!")(s) and has("DONE // 0")(s), dump(t))
    t.send("q", 0.8)
    # arguments
    t.send(":Args\r", 1.0, has("Arguments"))
    t.send("User\r", 0.8)
    t.send(" r\r", 20, has("DONE"))
    check("program argument is passed", has("Hello, User!")(s), dump(t))
    t.send("q", 0.8)
    # compiler error
    t.send("gg/std::cout\rA\x1b", 0.5)
    t.send("o    error_here;\x1b:w\r", 1.0)
    # since 2.2.0 the bottom panel (PROBLEMS tab) replaces the quickfix window
    t.send(":Build\r", 20, has("7:5"))
    t.pump(2, has("✘"))
    check("compiler error: error list (PROBLEMS panel)", has("PROBLEMS")(s) and has("error_here")(s) and has("7:5")(s), dump(t))
    check("compiler error: ✘ in the code", has("✘")(s), dump(t))
    t.send(":Panel close\r", 0.5)
    t.send("dd:w\r", 0.8)
    t.send(":Build\r", 20, has("OK in"))
    check("after the fix: build OK", has("BUILD // OK")(s) or has("OK in")(s), dump(t))
    # debugger: breakpoint at line 6 (return 0), F5
    t.send(":6\r", 0.4)
    t.send("\x1b[20~", 0.6)  # F9
    check("F9 sets a breakpoint ●", has("●")(s), dump(t, 12))
    t.send("\x1b[15~", 25, has("(gdb)"))  # F5
    t.pump(6, has("Breakpoint 1"))
    check("F5 starts gdb (Termdebug) and stops at the breakpoint", has("(gdb)")(s) and has("Breakpoint 1")(s), dump(t))
    lua(t, "vim.fn.TermDebugSendCommand('quit')", None, 1.5)
    lua(t, "vim.fn.TermDebugSendCommand('y')", None, 2.5)  # gdb asks "Quit anyway?" while the program is stopped
    t.pump(2)
    t.send(":lua local c = vim.api.nvim_get_commands({}).Run or {}; vim.g.runcmd = c.desc or c.definition or 'none'\r", 0.5)
    t.send(":echo 'RUNCMD=' . g:runcmd\r", 1.5, has("RUNCMD=Run"))
    check("after gdb: our :Run is back", has("RUNCMD=Run the program")(s), s.text()[-1])
    t.send(":qa!\r", 1.5)
    t.kill()

    # ---------------------------------------------------------------- Python: indentation, REPL, pdb, pytest
    t = nvim(["src/pyp/deep.py"], W + "/pyp", "result")
    s = t.screen
    lua(t, "vim.ui.select({'alpha','beta'},{prompt='Test choice'},function(c) vim.g.choice = c end)", "q cancel")
    check("vim.ui.select as a red float", has("Test choice")(s) and has("1  alpha")(s) and has("q cancel")(s), dump(t))
    t.send("2", 0.6)
    t.send(":echo 'CHOICE=' . g:choice\r", 2, has("CHOICE=b"))
    check("digit 2 picks beta", has("CHOICE=beta")(s), s.text()[-1])
    t.send(":4\r", 1.0)
    guides = [l for l in s.text() if "│" in l and "print(i)" in l]
    check("indent guides visible", len(guides) == 1 and guides[0].count("│") >= 3, dump(t, 8))
    r = next((i for i, l in enumerate(s.text()) if "print(i)" in l), -1)
    line = s.text()[r]
    reds = [s.color_at(r, k)[0] for k, ch in enumerate(line) if ch == "│"]
    check("current block red (#d61f26)", "#d61f26" in reds, str(reds))
    t.send(":Repl\r", 8, has("In [1]"))
    check(":Repl starts ipython", has("In [1]")(s) or has("IPython")(s), dump(t))
    t.send(":8\r", 0.4)
    t.send(":ReplSend\r", 4, has("result 1"))
    check(":ReplSend sends the line (function still missing -> NameError)", has("NameError")(s) or has("result")(s), dump(t))
    t.send(":ReplSend file\r", 4, has("result 1"))
    check(":ReplSend file sends the file (multi-line)", has("result 1")(s), dump(t))
    t.send(":Repl\r", 0.8)
    t.send(" r\r", 6, has("DONE"))
    check("SPC r runs Python", has("result 1")(s) and has("DONE // 0")(s), dump(t))
    t.send("q", 0.6)
    t.send(":Test\r", 30, has("PYTEST //"))
    check(":Test: pytest passes", has("PYTEST // OK")(s) or has("OK in")(s), dump(t, 8))
    t.send(":Debug\r", 8, has("(Pdb)"))
    check(":Debug starts pdb", has("(Pdb)")(s), dump(t))
    t.send("q\r", 1.5)
    t.send("q", 0.6)
    t.send(":qa!\r", 1.5)
    t.kill()

    # the template refuses package names that hide a module
    out = subprocess.run(["nvim", "--headless", "-c", f"lua local _,e=require('arasaka.templates').create('python','{W}/json'); io.stdout:write(tostring(e))", "-c", "qa!"],
                         env=env(), capture_output=True, text=True, timeout=30)
    check("template: package name 'json' refused", "clashes" in out.stdout, out.stdout + out.stderr)
    # ---------------------------------------------------------------- e in zsh (this machine's own shell helper, skipped elsewhere)
    has_e = shutil.which("zsh") and subprocess.run(["zsh", "-ic", "whence -w e"], env=env(), capture_output=True, text=True, timeout=10).stdout.strip().endswith("function")
    if has_e:
        zenv = dict(env())
        # `e` searches $HOME with fd: on a big real home that takes minutes, so use an empty one
        # for the search and still read the real zsh startup files (ZDOTDIR)
        os.makedirs(SP + "/fakehome", exist_ok=True)
        zenv["ZDOTDIR"] = HOME
        zenv["HOME"] = SP + "/fakehome"
        t = Term(["zsh", "-i"], zenv, W, 40, 140)
        t.pump(3)
        t.send("e test_greet\r", 5, has("def test_greet"))
        check("e <name>: one match opens nvim", has("def test_greet")(t.screen), dump(t, 10))
        t.send(":qa!\r", 1.5)
        t.send("e gibtsnichtxyz987\r", 3, has("keine Datei"))
        check("e: error message", has("✘ e: keine Datei namens")(t.screen), dump(t, 40))
        t.send("e main\r", 4, has("e main>"))
        check("e: several matches -> choice, project files first", has("e main>")(t.screen) and has("./cpp/src/main.cpp")(t.screen), dump(t, 40))
        t.send("\x1b", 1)
        t.send("exit\r", 1)
        t.kill()

    shutil.rmtree(W, ignore_errors=True)
    fails = sum(1 for r in results if r.startswith("FAIL"))
    print("\n".join(results))
    print(f"TOTAL {len(results)} checks, {fails} failed")


main()
