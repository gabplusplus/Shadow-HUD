"""The screen chip running a firmware image from power-on, driven one timer tick at a time."""
import sys, pathlib; sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from chip import *
ROOT = pathlib.Path(__file__).resolve().parent.parent
STOCK, LIVE = ROOT / "vendor/screen_v107.bin", ROOT / "out/screen_v107_live.bin"
IDLE, TICK, RESET = 0x10104B8, 0x10104F2, 0x1010200
W, H = 96, 160
class Screen(Chip):
    patience = 8_000_000                                  # instructions per tick; a full repaint takes about 1 million
    @classmethod
    def boot(cls, path, nor=None, ticks=20):
        s = cls(pathlib.Path(path).read_bytes())
        if nor is not None: s.nor[:] = nor
        s.hook(IDLE, lambda c: "stop" if c.ram[0] == 0 else None)
        s.hook(0x1014506, lambda c: "stop")               # chip reset (only used to enter update mode)
        s.r[13] = 0x30000; s.r[15] = RESET; s.resets = 0
        s.run(); s.tick(ticks); return s
    def clone(s): c = Screen(h=L.m_clone(s.h)); c.hooks = dict(s.hooks); c.resets = s.resets; return c
    def tick(s, n=1):
        for _ in range(n):
            if s.r[15] == 0x1014506: s.resets += 1; return
            L.m_irq(s.h, TICK)
            if s.run(s.patience) == 2: raise Fault("hang: no main loop pass within the limit")
    def rx(s, data):                                      # what the serial receive interrupt does
        n = s.rd(0x2004C, 4); s.put(0x224FC + n, data); s.wr(0x2004C, n + len(data), 4); s.wr(0x235B4, 1); s.wr(0x235B5, 0)
    @staticmethod
    def frame(cmd, payload=b""):
        b = bytes([cmd]) + payload; b = (len(b) + 1).to_bytes(2, "little") + b; return b"\x55" + b + bytes([sum(b) & 255])
    def cmd(s, cmd, payload=b"", ticks=4):
        s.rx(s.frame(cmd, payload)); s.tick(ticks); return s.tx().hex()
    # stock picture upload
    def upload(s, slot, pixels, count=1, delay=0, box=(0, 0, W, H), finish=True):
        n = len(pixels) // count
        s.cmd(0x23, bytes([count, delay]) + n.to_bytes(2, "little") + bytes(box))
        for f in range(count):
            for p in range((n + 4095) // 4096):
                s.cmd(0x21, bytes([slot if count == 1 else f, p + 1]) + pixels[f * n + p * 4096:min((f + 1) * n, f * n + p * 4096 + 4096)].ljust(4096, b"\0"))
        if finish: s.cmd(0x24)
    def writes(s): return [e for e in s.events() if e[0] != "read"]
