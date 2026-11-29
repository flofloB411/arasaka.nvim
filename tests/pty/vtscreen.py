"""Small VT/xterm screen for pty tests (standard library only).

Understands what Neovim's TUI usually sends: CUP/CUx, EL/ED/ECH, DECSTBM,
IL/DL, SU/SD, RI, CHA/VPA, SGR (truecolor), alt screen; answers DA1 and
OSC 10/11 queries so nvim does not wait for replies. Cells keep their
character + foreground/background colour.
"""
import os, pty, select, time, re, struct, fcntl, termios, unicodedata

CSI_RE = re.compile(rb"\x1b\[([0-9;:?<>=!]*)([ -/]*)([@-~])")


def cwidth(ch):
    if unicodedata.combining(ch):
        return 0
    return 2 if unicodedata.east_asian_width(ch) in ("W", "F") else 1


class Screen:
    def __init__(self, rows, cols):
        self.rows, self.cols = rows, cols
        self.fg = self.bg = None
        self.reset()

    def reset(self):
        self.cells = [[(" ", None, None) for _ in range(self.cols)] for _ in range(self.rows)]
        self.y = self.x = 0
        self.top, self.bot = 0, self.rows - 1

    def blank(self):
        return (" ", None, self.bg)

    def put(self, ch):
        w = cwidth(ch)
        if w == 0:
            return
        if self.x + w > self.cols:
            self.x = 0
            self.lf()
        self.cells[self.y][self.x] = (ch, self.fg, self.bg)
        if w == 2 and self.x + 1 < self.cols:
            self.cells[self.y][self.x + 1] = ("", self.fg, self.bg)
        self.x += w

    def lf(self):
        if self.y == self.bot:
            self.scroll_up(1)
        elif self.y < self.rows - 1:
            self.y += 1

    def scroll_up(self, n):
        for _ in range(n):
            del self.cells[self.top]
            self.cells.insert(self.bot, [self.blank() for _ in range(self.cols)])

    def scroll_down(self, n):
        for _ in range(n):
            del self.cells[self.bot]
            self.cells.insert(self.top, [self.blank() for _ in range(self.cols)])

    def sgr(self, params):
        p = [int(x) if x.isdigit() else 0 for x in params.replace(":", ";").split(";")] if params else [0]
        i = 0
        while i < len(p):
            v = p[i]
            if v == 0:
                self.fg = self.bg = None
            elif v in (38, 48) and i + 4 < len(p) + 0 and p[i + 1] == 2:
                col = "#%02x%02x%02x" % tuple(p[i + 2:i + 5])
                if v == 38:
                    self.fg = col
                else:
                    self.bg = col
                i += 4
            elif v in (38, 48) and i + 2 < len(p) and p[i + 1] == 5:
                i += 2
            elif v == 39:
                self.fg = None
            elif v == 49:
                self.bg = None
            i += 1

    def csi(self, params, inter, final):
        priv = params.startswith(("?", ">", "<", "=", "!"))
        nums = [int(x) if x.isdigit() else 0 for x in params.lstrip("?><=!").split(";")] if params else []
        n = (nums[0] if nums and nums[0] else 1)
        if inter:
            return
        if final == "m" and not priv:
            return self.sgr(params)
        if priv:
            if final in "hl" and params in ("?1049", "?47", "?1047") and final == "h":
                self.reset()
            return
        if final == "H" or final == "f":
            r = nums[0] if len(nums) > 0 and nums[0] else 1
            c = nums[1] if len(nums) > 1 and nums[1] else 1
            self.y, self.x = min(self.rows, r) - 1, min(self.cols, c) - 1
        elif final == "A":
            self.y = max(0, self.y - n)
        elif final == "B":
            self.y = min(self.rows - 1, self.y + n)
        elif final == "C":
            self.x = min(self.cols - 1, self.x + n)
        elif final == "D":
            self.x = max(0, self.x - n)
        elif final == "G":
            self.x = min(self.cols, n) - 1
        elif final == "d":
            self.y = min(self.rows, n) - 1
        elif final == "K":
            m = nums[0] if nums else 0
            rng = range(self.x, self.cols) if m == 0 else range(0, self.x + 1) if m == 1 else range(self.cols)
            for c in rng:
                self.cells[self.y][c] = self.blank()
        elif final == "J":
            m = nums[0] if nums else 0
            if m == 2 or m == 3:
                for r in range(self.rows):
                    self.cells[r] = [self.blank() for _ in range(self.cols)]
            elif m == 0:
                for c in range(self.x, self.cols):
                    self.cells[self.y][c] = self.blank()
                for r in range(self.y + 1, self.rows):
                    self.cells[r] = [self.blank() for _ in range(self.cols)]
        elif final == "X":
            for c in range(self.x, min(self.cols, self.x + n)):
                self.cells[self.y][c] = self.blank()
        elif final == "r":
            self.top = (nums[0] if nums and nums[0] else 1) - 1
            self.bot = (nums[1] if len(nums) > 1 and nums[1] else self.rows) - 1
            self.y = self.x = 0
        elif final == "L":
            if self.top <= self.y <= self.bot:
                for _ in range(n):
                    del self.cells[self.bot]
                    self.cells.insert(self.y, [self.blank() for _ in range(self.cols)])
        elif final == "M":
            if self.top <= self.y <= self.bot:
                for _ in range(n):
                    del self.cells[self.y]
                    self.cells.insert(self.bot, [self.blank() for _ in range(self.cols)])
        elif final == "S":
            self.scroll_up(n)
        elif final == "T":
            self.scroll_down(n)
        elif final == "b" and self.x > 0:
            ch = self.cells[self.y][self.x - 1][0]
            for _ in range(n):
                self.put(ch)
        elif final == "@":
            row = self.cells[self.y]
            for _ in range(n):
                row.insert(self.x, self.blank())
                row.pop()
        elif final == "P":
            row = self.cells[self.y]
            for _ in range(n):
                row.pop(self.x)
                row.append(self.blank())

    def text(self):
        return ["".join(c[0] for c in row).rstrip() for row in self.cells]

    def find(self, s):
        for i, l in enumerate(self.text()):
            j = l.find(s)
            if j >= 0:
                return i, j
        return None

    def color_at(self, row, col_chars):
        """Colour of the cell (row, character index in the text string)."""
        line = self.cells[row]
        k = -1
        for c, cell in enumerate(line):
            if cell[0] != "":
                k += 1
            if k == col_chars:
                return cell[1], cell[2]
        return None, None


class Term:
    def __init__(self, argv, env, cwd, rows=40, cols=120):
        self.screen = Screen(rows, cols)
        self.pid, self.fd = pty.fork()
        if self.pid == 0:
            os.chdir(cwd)
            os.execvpe(argv[0], argv, env)
        fcntl.ioctl(self.fd, termios.TIOCSWINSZ, struct.pack("HHHH", rows, cols, 0, 0))
        self.buf = b""
        self.alive = True

    def _answer(self, data):
        if b"\x1b[c" in data or b"\x1b[0c" in data:
            os.write(self.fd, b"\x1b[?62;22c")
        if b"\x1b]11;?" in data:
            os.write(self.fd, b"\x1b]11;rgb:0000/0000/0000\x1b\\")
        if b"\x1b]10;?" in data:
            os.write(self.fd, b"\x1b]10;rgb:dede/dede/e5e5\x1b\\")

    def feed(self, data):
        self.buf += data
        b = self.buf
        i, n = 0, len(b)
        s = self.screen
        while i < n:
            c = b[i]
            if c == 0x1b:
                if i + 1 >= n:
                    break
                nx = b[i + 1]
                if nx == 0x5b:  # CSI
                    m = CSI_RE.match(b, i)
                    if not m:
                        if n - i < 64:
                            break
                        i += 2
                        continue
                    s.csi(m.group(1).decode(), m.group(2).decode(), m.group(3).decode())
                    i = m.end()
                elif nx in (0x5d, 0x50, 0x5f, 0x5e):  # OSC, DCS, APC, PM up to BEL/ST
                    j = i + 2
                    while j < n and b[j] != 0x07 and not (b[j] == 0x1b and j + 1 < n and b[j + 1] == 0x5c):
                        j += 1
                    if j >= n:
                        break
                    i = j + (1 if b[j] == 0x07 else 2)
                elif nx == 0x4d:  # RI
                    if s.y == s.top:
                        s.scroll_down(1)
                    else:
                        s.y = max(0, s.y - 1)
                    i += 2
                elif nx in (0x28, 0x29):
                    i += 3
                else:
                    i += 2
            elif c == 0x0d:
                s.x = 0
                i += 1
            elif c == 0x0a:
                s.lf()
                i += 1
            elif c == 0x08:
                s.x = max(0, s.x - 1)
                i += 1
            elif c < 0x20 or c == 0x7f:
                i += 1
            else:
                # UTF-8 character complete?
                ln = 1 if c < 0x80 else 2 if c < 0xe0 else 3 if c < 0xf0 else 4
                if i + ln > n:
                    break
                s.put(b[i:i + ln].decode("utf-8", "replace"))
                i += ln
        self.buf = b[i:]

    def pump(self, t=0.5, until=None):
        end = time.time() + t
        while time.time() < end:
            r, _, _ = select.select([self.fd], [], [], 0.05)
            if r:
                try:
                    data = os.read(self.fd, 65536)
                except OSError:
                    self.alive = False
                    return False
                if not data:
                    self.alive = False
                    return False
                self._answer(data)
                self.feed(data)
            if until and until(self.screen):
                return True
        return until(self.screen) if until else True

    def send(self, keys, t=0.6, until=None):
        os.write(self.fd, keys.encode() if isinstance(keys, str) else keys)
        return self.pump(t, until)

    def wait_exit(self, t=3):
        end = time.time() + t
        while time.time() < end:
            pid, st = os.waitpid(self.pid, os.WNOHANG)
            if pid:
                return True
            self.pump(0.1)
        return False

    def kill(self):
        try:
            os.kill(self.pid, 9)
            os.waitpid(self.pid, 0)
        except OSError:
            pass
