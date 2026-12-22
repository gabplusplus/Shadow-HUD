"""Stock features must behave the same with and without the patch: same LCD bytes, same flash traffic, same
replies, same RAM, after every step. The version reply is the one intended difference, and the marks that build.py puts
in all-zero chunks: these are taken out for the comparison, and `marks` shows what they change on the screen."""
import random, sys, tempfile, time, pathlib; sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from rig import *
_v, _l = STOCK.read_bytes(), LIVE.read_bytes(); CHUNKS = [o for o in range(0x10000, len(_v) - 63, 64) if not any(_v[o:o + 64])]
MARKS = [o + i for o in CHUNKS for i in range(64) if _l[o + i]]
def without_marks(image): b = bytearray(image); [b.__setitem__(i, 0) for i in MARKS]; return bytes(b)
def boot(image, nor=None):
    with tempfile.NamedTemporaryFile() as f: f.write(image); f.flush(); return Screen.boot(f.name, nor)
def state(c):
    ram = bytearray(c.ram[:0x3DC0]); ram[0x3560:0x35B4] = bytes(0x54)      # reply buffer, compared through tx instead
    return (c.get("lcd_hash"), c.get("lcd_bytes"), c.get("io_hash"), tuple(c.events()), bytes(ram), c.r[15])
def step(cs, name, fn):
    out = []
    for c in cs:
        try: r = fn(c)
        except Fault as e: r = "fault " + str(e).split(":")[0].split(" pc")[0]
        out.append(r)
    if out[0] != out[1]: raise SystemExit(f"DIFFERENT reply at {name}: {out}")
    if isinstance(out[0], str) and out[0].startswith("fault"): return out[0]      # stock hangs or crashes here, and so does the patch
    a, b = state(cs[0]), state(cs[1])
    if a != b:
        names = ["lcd", "lcd count", "io", "flash events", "ram", "pc"]; bad = [n for n, x, y in zip(names, a, b) if x != y]
        w = [hex(0x20000 + i) for i in range(len(a[4])) if a[4][i] != b[4][i]][:20]
        raise SystemExit(f"DIFFERENT at {name}: {bad} {w}")
    return out[0]
def pair(nor=None): return [Screen.boot(STOCK, nor), boot(without_marks(_l), nor)]

PIC = lambda R, n=W * H * 2: R.randbytes(n)
def fixed():
    R = random.Random(7); cs = pair(); step(cs, "power-on, blank picture flash", lambda c: ""); print("power-on: same")
    print("version replies (stock, patched):", [c.cmd(0x27) for c in cs])
    for c in cs: c.set("clear_lcd"); c.events()
    P = PIC(R); step(cs, "still picture", lambda c: c.upload(1, P)); step(cs, "picture shown", lambda c: c.tick(300))
    print("still picture upload: same; picture on screen:", cs[1].screen() == P)
    A = PIC(R, W * H * 2 * 3); step(cs, "animation", lambda c: c.upload(0, A, count=3, delay=5)); step(cs, "animation plays", lambda c: c.tick(200))
    print("3-frame animation: same")
    good = b"HUD1"
    for i in range(4):
        for bit in range(8):
            box = bytearray(good); box[i] ^= 1 << bit; q = PIC(R, 4096)
            step(cs, f"near-miss marker {box.hex()}", lambda c: (c.cmd(0x23, bytes([1, 0, 0, 16]) + bytes(box)), c.cmd(0x21, b"\x03\x01" + q), c.cmd(0x24))[1])
    print("32 near-miss live markers: all treated as the stock picture upload they are")
    for c in cs: c.upload(1, P); c.tick(20)
    nor = bytes(cs[0].nor); cs = pair(nor); step(cs, "power-on with saved pictures", lambda c: c.tick(100)); print("power-on with saved pictures: same")
def sweep(part, parts):
    R = random.Random(part); cs = pair()
    base = [c.clone() for c in cs]; seen, bad, n = set(), [], 0
    for cmd in range(part, 256, parts):
        if cmd in (0x3F, 0x27): continue
        for size in (0, 1, 5, 10, 14):
            cs = [c.clone() for c in base]; pl = PIC(R, size); r = step(cs, f"command {cmd:#x} size {size}", lambda c: c.cmd(cmd, pl, 6)); n += 1
            if r.startswith("fault"): bad.append(f"{cmd:#x}/{size}")
            elif r: seen.add(hex(cmd))
    print(f"sweep {part}: {n} commands same; answered: {sorted(seen)}; hang stock too: {bad}")
def sessions(part, seconds):
    t0 = time.time(); n = faults = k = 0; seed = part * 1000; blank = pair()
    while time.time() - t0 < seconds:
        seed += 1; R = random.Random(seed); cs = [c.clone() for c in blank]
        for k in range(40):
            t = R.random(); w = R.choice((1, 2, 4, 8, 20)); cmd, pl = None, b""
            if t < .30: cmd, pl = 0x01, bytes([R.randrange(7)]) + PIC(R, R.choice((9, 10, 11)))
            elif t < .50: cmd, pl = 0x01, bytes([R.randrange(7), R.randrange(4)]) + PIC(R, 8)
            elif t < .60: cmd, pl = 0x21, bytes([R.randrange(6), R.randrange(1, 9)]) + PIC(R, 4096)
            elif t < .72:
                n4 = R.choice((4096, 8000, 30720)); cmd, pl = 0x23, bytes([R.randrange(1, 4), R.randrange(256)]) + n4.to_bytes(2, "little") + bytes([R.randrange(96), R.randrange(160), R.randrange(97), R.randrange(161)])
            elif t < .82: cmd = 0x24
            elif t < .86: cmd, pl = 0x22, PIC(R, 3)
            elif t < .90: cmd = 0x30
            elif t < .94: pl = PIC(R, R.randrange(1, 30))
            fn = (lambda c: c.cmd(cmd, pl, w)) if cmd else (lambda c: (c.rx(pl), c.tick(w), c.tx().hex())[2]) if pl else (lambda c: c.tick(w * 5))
            r = step(cs, f"seed {seed} step {k}", fn); n += 1
            if isinstance(r, str) and r.startswith("fault"): faults += 1; break
        assert bytes(cs[0].nor) == bytes(cs[1].nor)
    print(f"sessions {part}: {seed - part * 1000} sessions, {n} steps, all the same; ended early because stock itself hung: {faults}; lowest stack {cs[0].get('min_sp'):#x} / {cs[1].get('min_sp'):#x}")
def marks(seconds):
    """The marks change nothing but a few pixels: the image with marks behaves the same as the one without."""
    assert len(CHUNKS) == len(MARKS) == 26 and all(any(_l[o:o + 64]) for o in range(0x10000, len(_l), 64))
    odd = bytearray(_l); odd[0x10140:0x10200] = random.Random(0).randbytes(192)      # is the filler really never used?
    t0 = time.time(); seed = n = 0; same = lambda c: state(c)[1:]; base = [boot(x) for x in (without_marks(_l), _l, bytes(odd))]
    while time.time() - t0 < seconds:
        seed += 1; R = random.Random(seed); cs = [c.clone() for c in base]
        for _ in range(40):
            cmd, pl = (1, bytes([R.randrange(7), R.randrange(4)]) + PIC(R, 9)) if R.random() < .5 else (1, bytes([R.randrange(7)]) + bytes(R.randrange(8) for _ in range(10))) if R.random() < .8 else (0x20, PIC(R, 8)); w = R.choice((1, 4, 20)); out = []
            for c in cs:
                try: r = c.cmd(cmd, pl, w)
                except Fault: r = None
                out.append(r)
            n += 1; assert out[0] == out[1] == out[2]
            if out[0] is None: break
            assert same(cs[0]) == same(cs[1]) == same(cs[2]), f"seed {seed}"
            a, b, o = (c.screen() for c in cs); assert b == o, "filler is used"
            for i in range(0, len(a), 2):
                if a[i:i + 2] != b[i:i + 2]:
                    assert a[i:i + 2] == b"\0\0", "a mark changed a pixel that was not black"
    dots = {(90, 0), (93, 0)}; shown = set(); shots = set()        # now every built-in screen, chosen through the variables that select it
    for screen, sub, eff, col in [(s, u, e, c) for s in range(7) for u in range(4) for e in (range(20) if s == 3 else (0, 1)) for c in (range(9) if (s, u) == (3, 3) else (0,))]:
        out = []
        for c in (base[0].clone(), base[1].clone()):
            for a, v in ((0x21088, 0), (0x22107, 1), (0x22129, 1), (0x21090, screen), (0x2108B + screen, sub), (0x21096, eff), (0x21099, col), (0x22136, 0xEE), (0x22137, 0), (0x22117, 1)): c.wr(a, v)
            c.tick(2); out.append(bytes(c.screen()))
        shots.add(out[0]); n += 1
        for i in range(0, len(out[0]), 2):
            x, y = i // 2 // H, i // 2 % H
            if out[0][i:i + 2] != out[1][i:i + 2]: assert out[0][i:i + 2] == b"\0\0" and (out[1][i:i + 2] == b"\0\1" or (screen, x, y) in ((6, 90, 0), (6, 93, 0))), (screen, x, y); shown.add((screen, x, y))
    assert {p[1:] for p in shown if p[0] == 6} == dots and len(shots) >= 38, (len(shots), sorted(p for p in shown if p[0] == 6))
    print(f"{len(shots)} built-in screens: {len(shown) - 2} pixels go from black to blue 1 of 31, and two dots appear in the top row of the logo")
    print(f"{n} steps, everything else the same; the filler is never used")
what, *a = sys.argv[1:]; dict(marks=marks, fixed=fixed, sweep=sweep, sessions=sessions)[what](*map(int, a))
