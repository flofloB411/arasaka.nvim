"""Visual preview: real pty screens (vtscreen) as HTML with colours.
Usage: python3 -I preview_menu.py <scratch folder> <target.html>
"""
import os, sys, html, shutil, subprocess
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from vtscreen import Term, cwidth

SP, OUT = sys.argv[1], sys.argv[2]
HOME = os.path.expanduser("~")
XDG = os.path.join(SP, "pxdg")
REPO = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))


def write_config():
    """Test configuration: only this repo (call after cleaning XDG)."""
    os.makedirs(XDG + "/config/nvim", exist_ok=True)
    with open(XDG + "/config/nvim/init.lua", "w") as f:
        f.write('dofile("%s/tests/minimal_init.lua")\n' % REPO)
PROJ = REPO  # read only: show explorer/files
ROWS, COLS = 44, 150


def env():
    return {"HOME": HOME, "USER": os.environ.get("USER", "test"), "TERM": "xterm-256color", "PATH": "/usr/local/sbin:/usr/local/bin:/usr/bin",
            "LANG": "en_US.UTF-8", "XDG_RUNTIME_DIR": "/run/user/%d" % os.getuid(), "ARASAKA_INTEGRATIONS": os.environ.get("ARASAKA_INTEGRATIONS", "0"), "ARASAKA_TOUR": "0", "ARASAKA_PROJECT_EXPLORER": "0", "XDG_DATA_HOME": XDG + "/data",
            "XDG_STATE_HOME": XDG + "/state", "XDG_CACHE_HOME": XDG + "/cache", "XDG_CONFIG_HOME": XDG + "/config",
            "_ZO_DATA_DIR": HOME + "/.local/share/zoxide"}


def has(s):
    return lambda scr: any(s in l for l in scr.text())


def to_html(scr):
    out = []
    for row in scr.cells:
        parts = []
        for ch, fg, bg in row:
            if ch == "":
                continue
            w = cwidth(ch)
            style = f"color:{fg or '#dedee5'};" + (f"background:{bg};" if bg else "")
            cls = "w2" if w == 2 else "c"
            parts.append(f'<span class="{cls}" style="{style}">{html.escape(ch) if ch != " " else "&nbsp;"}</span>')
        out.append('<div class="r">' + "".join(parts) + "</div>")
    return "\n".join(out)


def shot(args, keys, wait, cwd=PROJ, settle=1.2, extra_env=None):
    e = env()
    e.update(extra_env or {})
    t = Term(["nvim", *args], e, cwd, ROWS, COLS)
    t.pump(4, has(wait[0]) if wait else None)
    for k, w in keys:
        t.send(k, 8 if w else 0.6, has(w) if w else None)
    t.pump(settle)
    h = to_html(t.screen)
    t.send("\x1b\x1b:qa!\r", 0.5)
    t.kill()
    return h


def main():
    shutil.rmtree(XDG, ignore_errors=True)
    write_config()
    os.makedirs(XDG + "/data/nvim/arasaka")
    with open(XDG + "/data/nvim/arasaka/mru.txt", "w") as f:
        for p in ("README.md", "lua/arasaka/dashboard.lua", "lua/arasaka/explorer.lua", "colors/arasaka.lua"):
            f.write(f"{PROJ}/{p}\n")
        f.write(HOME + "/.zshrc\n")
    shots = [
        ("Main menu", "nvim without arguments, 150×44", shot([], [], ["Find file"], settle=1.6)),
        ("Introduction", "first start (fresh data)", shot([], [], ["INTRODUCTION"], settle=1.6, extra_env={"ARASAKA_TOUR": "1"})),
        ("SPC prompt", "Space, typed expl, Tab", shot(["lua/arasaka/init.lua"], [(" ", None), ("expl", None), ("\t", "explorer")], ["arasaka.nvim"], settle=0.6)),
        (":Commands", "typed: repl", shot(["lua/arasaka/init.lua"], [(":Commands\r", "Search command"), ("repl", None)], ["arasaka.nvim"])),
        (":Keys", "the few added keys", shot(["lua/arasaka/init.lua"], [(":Keys\r", "PROMPT")], ["arasaka.nvim"])),
        ("Explorer + file", ":Explorer, folder lua expanded", shot(["lua/arasaka/settings.lua"], [(":Explorer\r", "lua"), ("gg", None), ("j", None), ("l", "arasaka")], ["DEFS"])),
        (":Settings", "", shot(["lua/arasaka/init.lua"], [(":Settings\r", "Line numbers")], ["arasaka.nvim"])),
        ("Tool check", ":Settings, Shift-Tab", shot(["lua/arasaka/init.lua"], [(":Settings\r", "Line numbers"), ("\x1b[Z", "TOOL CHECK")], ["arasaka.nvim"])),
        ("KEYBOARD: QWERTZ 100 %", ":Keyboard, key tester, [ pressed (AltGr + 8 go down)",
         shot(["lua/arasaka/init.lua"], [(":Keyboard\r", "Bksp"), ("G", None), ("\r", "TESTING"), ("[", "AltGr + 8")], ["arasaka.nvim"],
              extra_env={"XKB_DEFAULT_LAYOUT": "de"})),
        ("KEYBOARD: QWERTY 60 %", "layout us, drawing 60 %, tester: Ctrl-s",
         shot(["lua/arasaka/init.lua"], [(":lua require('arasaka.settings').set('kb_format', '60%')\r", None), (":Keyboard\r", "Bksp"),
                                         ("G", None), ("\r", "TESTING"), ("\x13", "Ctrl + s")], ["arasaka.nvim"],
              extra_env={"XKB_DEFAULT_LAYOUT": "us"})),
        ("Friction guard", ":Grpe, :!echo, /zzz – hints instead of errors",
         shot(["README.md"], [(":Grpe\r", "did you mean"), (":!echo hello from the shell\r", "hello from"), ("/zzz\r", "No match")], ["arasaka.nvim"])),
        ("Toggles", "QWERTZ: ü? lists them, üw toggles wrap", shot(["README.md"], [("ü?", "line wrap"), ("üw", "Line wrap")], ["arasaka.nvim"],
                                                                 extra_env={"XKB_DEFAULT_LAYOUT": "de"})),
        (":View", "README.md in reading view", shot(["README.md"], [(":View\r", "VIEW")], ["arasaka.nvim"])),
        ("Tab bar", "two files, language server lua-ls", shot(["lua/arasaka/tour.lua", "lua/arasaka/keys.lua"], [(":bnext\r", None), (":42\r", None)], ["Introduction"], settle=4.0)),
        ("Main menu narrow", "80×30", None),
    ]
    # IDE screens in a throw-away project (from the templates)
    ide = os.path.join(SP, "pide")
    shutil.rmtree(ide, ignore_errors=True)
    os.makedirs(ide)
    subprocess.run(["nvim", "--headless", "-c",
                    f"lua local T=require('arasaka.templates'); T.create('cpp','{ide}/arasaka_cpp'); T.create('python','{ide}/netrunner')",
                    "-c", "qa!"], env=env(), timeout=30)
    with open(ide + "/netrunner/src/netrunner/scan.py", "w") as f:
        f.write("from dataclasses import dataclass\n\n\n@dataclass\nclass Target:\n    name: str\n    ports: list[int]\n\n\n"
                "def scan(targets: list[Target]) -> dict[str, int]:\n    result = {}\n    for t in targets:\n        open_ = 0\n"
                "        for p in t.ports:\n            if p < 1024:\n                open_ += 1\n        result[t.name] = open_\n"
                "    return result\n\n\nprint(scan([Target('arasaka', [22, 80, 8080])]))\n")
    cpp = ide + "/arasaka_cpp"
    with open(cpp + "/src/main.cpp", "w") as f:
        f.write('#include <iostream>\n#include <string>\n#include <vector>\n\nint main(int argc, char* argv[]) {\n'
                '    std::vector<std::string> targets{"Arasaka", "Militech"};\n    for (const auto& t : targets) {\n'
                '        std::cout << "Target: " << t << "\\n";\n    }\n    return oops;\n}\n')
    shots.insert(5, ("C++: compiler error", ":Build – quickfix, ✘ in the code, toast",
                     shot(["src/main.cpp"], [(":Build\r", "error"), ("", None)], ["iostream"], cwd=cpp, settle=2.0)))
    subprocess.run(["sed", "-i", "s/return oops;/return 0;/", cpp + "/src/main.cpp"])
    shots.insert(6, ("C++: debugger", "F9 breakpoint line 8, F5 – gdb (Termdebug)",
                     shot(["src/main.cpp"], [(":8\r", None), ("\x1b[20~", "●"), ("\x1b[15~", "(gdb)"), ("", "Breakpoint 1")],
                          ["iostream"], cwd=cpp, settle=3.0)))
    shots.insert(7, ("Python: indent guides + REPL", "guides (current block red), :Repl ipython, :ReplSend file",
                     shot(["src/netrunner/scan.py"], [(":16\r", None), (":Repl\r", "In [1]"), (":ReplSend file\r", "arasaka")],
                          ["dataclass"], cwd=ide + "/netrunner", settle=2.0)))
    shots.insert(8, ("Explorer tree", "project, expanded (├ └ │)",
                     shot(["src/main.cpp"], [(":Explorer\r", "src"), (":lua require('arasaka.explorer').reveal()\r", None), ("gg", None), ("L", None)],
                          ["iostream"], cwd=cpp, settle=1.5)))
    global ROWS, COLS
    ROWS, COLS = 30, 80
    shots[-1] = (shots[-1][0], shots[-1][1], shot([], [], ["Find file"], settle=1.6))
    body = []
    for title, sub, h in shots:
        body.append(f'<h2><span class="chip">荒坂</span> {html.escape(title)} <small>// {html.escape(sub)}</small></h2><div class="scr">{h}</div>')
    page = f"""<!doctype html><html lang="en"><meta charset="utf-8"><title>arasaka.nvim – preview</title>
<style>
body{{background:#040407;color:#dedee5;font-family:'MesloLGS Nerd Font Mono','MesloLGS NF',monospace;margin:24px}}
h1{{color:#ff4a4a;font-size:20px}} h2{{color:#dedee5;font-size:15px;margin:28px 0 8px}} small{{color:#80808b}}
.chip{{background:#d61f26;color:#040407;padding:0 6px;font-weight:bold}}
.scr{{background:#000;border:1px solid #d61f26;display:inline-block;padding:6px;font-size:13px;line-height:15px}}
.r{{white-space:pre;height:15px}} .c{{display:inline-block;width:1ch}} .w2{{display:inline-block;width:2ch}}
p{{color:#80808b;max-width:1100px}}
</style>
<h1>荒坂 // arasaka.nvim – preview (real pty screens)</h1>
<p>Made with tests/pty/preview_menu.py: nvim runs in a pseudo terminal, vtscreen.py turns the output into characters and colours.
Browser font: MesloLGS Nerd Font Mono; CJK from the browser's fallback font. A real terminal may differ slightly in glyph widths and edges.</p>
{''.join(body)}
</html>"""
    with open(OUT, "w", encoding="utf-8") as f:
        f.write(page)
    shutil.rmtree(XDG, ignore_errors=True)
    print("written:", OUT)


main()
