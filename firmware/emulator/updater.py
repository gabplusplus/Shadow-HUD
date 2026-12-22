"""The screen chip across restarts: vendor bootloader and app, with internal flash that survives power cuts."""
import random, sys, time, pathlib; sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from test_live_lib import *
VENDOR, PATCHED = STOCK.read_bytes(), LIVE.read_bytes(); FLAG, APP = 0x01000120, 0x01010200
class Device:
    """Keeps flash across power cuts. RAM is lost."""
    def __init__(d, image, header=None): d.flash = bytearray(b"\xff" * 0x60000); d.flash[0x200:0x200 + len(image)] = image; d.nor = bytes(b"\xff" * 0x800000); d.log = []; d.c = None; d.go = False
    def _flash_ops(d, c, rd, page, area, wr):
        f = lambda a: a - 0x01000000
        def read(c): a, b, n = c.r[0], c.r[1], c.r[2]; c.put(b, bytes(d.flash[f(a):f(a) + n])); return 0
        def epage(c): a = c.r[0] & ~0xFFF if c.r[0] >= 0x01001000 else c.r[0]; d.log.append(("erase page", hex(c.r[0]))); d.erase(f(c.r[0]) & ~0xFF if f(c.r[0]) < 0x200 else f(c.r[0]) & ~0xFFF, 0x100 if f(c.r[0]) < 0x200 else 0x1000); return 0
        def earea(c): d.log.append(("erase area", hex(c.r[0]), hex(c.r[1]))); d.erase(f(c.r[0]), c.r[1]); return 0
        def prog(c):
            a, b, n = f(c.r[0]), c.mem(c.r[1], c.r[2]), c.r[2]; d.log.append(("write", a, n)) if a < 0x10000 else None
            if 0x200 <= a < 0xF000: raise Fault("write into the bootloader")
            for i, x in enumerate(b): d.flash[a + i] &= x
            return 0
        for a in rd: c.hook(a, read)
        for a in page: c.hook(a, epage)
        for a in area: c.hook(a, earea)
        for a in wr: c.hook(a, prog)
    def erase(d, a, n):
        if a < 0x10000 and a + n > 0x200 and not 0xF000 <= a: raise Fault("erase of the bootloader")
        d.flash[a:a + n] = b"\xff" * n
    def power_on(d):
        """Vendor bootloader from reset. Returns 'app' or 'update'."""
        c = d.c = Screen(); c.resets = 0; c.flash[:] = d.flash; c.nor[:] = d.nor
        d._flash_ops(c, (0x10023A0, 0x100251C, 0x100240A), (0x100234C, 0x1002558), (0x1002268,), (0x1002420, 0x1002580))
        d.state = None
        def stop(name):
            def h(c):
                if d.go: d.go = False; return None              # carry on from here once
                d.state = name; return "stop"
            return h
        c.hook(0x100098A, stop("update"))
        c.hook(0x1010200, stop("app")); c.hook(0x100047A, stop("reset"))
        for a in (0x1001A40,): c.hook(a, lambda c: 0)                  # millisecond delay
        c.r[13] = 0x30000; c.r[15] = 0x1000200; k = c.run(20_000_000)
        if k != "stop": raise Fault(f"bootloader stuck at {c.r[15]:#x}")
        return d.state
    def start_app(d):
        c = d.c; c.brk[:] = bytes(len(c.brk)); c.hooks.clear(); c.flash[:] = d.flash; c.nor[:] = d.nor
        d._flash_ops(c, (0x1014E1C,), (0x1014DC8,), (), (0x1014E88,))
        c.hook(IDLE, lambda c: "stop" if c.ram[0] == 0 else None); c.hook(0x1014506, lambda c: "stop"); c.run(); c.tick(20); return c
    def loop(d, n=8):
        for _ in range(n):
            if d.state != "update": return
            d.go = True; d.c.wr(0x20002, 1); d.c.run(20_000_000)
    def say(d, cmd, pl):
        """One bootloader command. Returns its reply."""
        c = d.c; f = c.frame(cmd, pl); c.put(0x20108, f); c.wr(0x20020, len(f), 4); c.wr(0x201C0, 1); c.wr(0x201C1, 0); c.tx(); d.loop(); return c.tx()[:4].hex()
    def enter_update(d):
        c = d.c; c.rx(c.frame(0x3F)); c.tick(6); d.nor = bytes(c.nor); return c.resets
    def install(d, image, cut=None, spoil=False):
        app = image[0x10000:]; app += b"\xff" * (-len(app) % 64); n = len(app) // 64; r = [d.say(0x3D, n.to_bytes(2, "little"))]
        for i in range(n):
            if i == cut: return "cut"
            r.append(d.say(0x3C, app[i * 64:i * 64 + 64]))
        if cut == n: return "cut"
        d.say(0x3B, ((sum(app) + spoil) & 0xFFFFFFFF).to_bytes(4, "little")); return d.state
def app_is(d, image):
    """Bootloader and app as in the file. The 512 unused bytes just before the app (zeros in the vendor file) end up erased
    after any update, the vendor's own included, because the bootloader erases from 0x01010000."""
    return bytes(d.flash[0x200:0x10000]) == image[:0xFE00] and bytes(d.flash[0x10200:0x200 + len(image)]) == image[0x10000:]
