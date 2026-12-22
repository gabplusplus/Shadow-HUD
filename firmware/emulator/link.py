"""Both chips together: USB packets -> main chip 1.08 code -> serial link -> screen chip -> LCD.
The main chip is started from its data tables only (no USB, keys or lights). Its scheduler and packet handlers are the
vendor's own code. Time is counted in main-chip scheduler ticks."""
from rig import *
MAIN = ROOT / "vendor/main_v108_DO_NOT_FLASH.bin"
class Main(Chip):
    @classmethod
    def boot(cls):
        m = cls(MAIN.read_bytes()); m.r[13] = 0x30000; m.r[15] = 0x1010400
        m.hook(0x1010408, lambda c: "stop"); m.run(); m.unhook(0x1010408)
        m.wr(0x20CC3, 1); m.set("clear_tx"); m.lights = 1; m.light_log = []
        m.hook(0x102ABF6, m._timer); return m
    def _timer(m, c):                                     # timer on/off; timer 1 runs the key lights and the normal key scan
        if m.r[0] == 1: m.lights = m.r[1]; m.light_log.append(m.r[1])
        return 0
    def usb(m, pkt):
        p = bytearray(pkt.ljust(64, b"\0")); p[7] = 255 - (sum(p[:7]) & 255); m.put(0x21A8C, bytes(p)); m.call(0x10237FC)
    def rx(m, data):
        n = m.rd(0x204F0, 4); m.put(0x21CCC + n, data); m.wr(0x204F0, n + len(data), 4); m.wr(0x21E50, 1); m.wr(0x21E51, 0)
class Keyboard:
    BYTES_PER_TICK = 200                                  # 2 Mbaud, if a tick is 1 ms
    def __init__(k, image, nor=None): k.m, k.s = Main.boot(), Screen.boot(image, nor); k.t = k.busy = 0; k.wire = b""; k.back = b""; k.log = []
    def usb(k, *pkts):
        for p in pkts: k.m.usb(p)
    def tick(k, n=1):
        for _ in range(n):
            k.t += 1
            if k.busy: k.busy -= 1                        # the main chip sends in its timer interrupt and waits for every byte
            else:
                k.m.call(0x102523E); out = k.m.tx()
                if out: k.wire += out; k.busy = len(out) // k.BYTES_PER_TICK; k.log.append((k.t, out[3], len(out)))
            part, k.wire = k.wire[:k.BYTES_PER_TICK], k.wire[k.BYTES_PER_TICK:]
            if part: k.s.rx(part)
            k.s.tick(); r = k.s.tx()
            if r: k.m.rx(r)
# ---- host side: what the Mac app will do ----
def check(b):
    a = c = 0
    for x in b: a += x; c += a
    return c & 0xFFFF
def pack(px):
    """Compress big-endian RGB565 pixels: n<128: n+1 pixels follow; n>=128: next pixel repeated n-126 times."""
    v = [px[i:i + 2] for i in range(0, len(px), 2)]; out = bytearray(); lit = []; i = 0
    def flush():
        for j in range(0, len(lit), 128): q = lit[j:j + 128]; out.append(len(q) - 1); out.extend(b"".join(q))
        lit.clear()
    while i < len(v):
        n = 1
        while i + n < len(v) and v[i + n] == v[i] and n < 129: n += 1
        if n >= 2: flush(); out.append(n + 126); out.extend(v[i])
        else: lit.append(v[i])
        i += n
    flush(); return bytes(out)
def page(op=0, x=0, y=0, w=0, h=0, data=b""):
    b = bytes([op, 0]) + len(data).to_bytes(2, "little") + bytes([x, y, w, h]) + data
    return b"HL" + check(b).to_bytes(2, "little") + b
def rects(img, x=0, y=0, w=W, h=H):
    """Split part of a full-screen image into pages of whole columns."""
    col = lambda cx: img[(cx * H + y) * 2:(cx * H + y + h) * 2]; out = []; a = x
    while a < x + w:
        b = a + 1; best = pack(col(a))
        while b < x + w:
            t = pack(b"".join(col(c) for c in range(a, b + 1)))
            if len(t) > 4084: break
            best = t; b += 1
        out.append(page(0, a, y, b - a, h, best)); a = b
    return out
def prepare(length=4096): return bytes([0xA5, 0, 1, 0]) + length.to_bytes(2, "little") + b"\0\0" + b"HUD1"
def packets(pg, slot=0):
    """USB packets for one page. Only the used part and the closing piece are sent."""
    need = [i for i in range(73) if i * 56 < len(pg)] + [73]; pg = pg.ljust(4096, b"\0"); out = []
    for i in need: d = pg[i * 56:i * 56 + 56]; out.append(bytes([0x25, slot, 0, 0]) + i.to_bytes(2, "little") + bytes([len(d), 0]) + d)
    return out
