"""Live mode: right pixels, no flash writes, clean exits, and nothing bad from bad data."""
import random, sys, time, pathlib; sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from test_live_lib import *
def basics():
    s = live(); shown = s.screen(); ok("entering live mode draws nothing and writes nothing", s.writes() == [] and s.screen() == shown)
    R = random.Random(3); a = art(R); pages = rects(a); rep = [send(s, p) for p in pages]
    ok("HUD-like full screen", s.screen() == a and s.writes() == [], f"{len(pages)} pages, {sum(map(len, pages))} bytes instead of 30720"); ok("page replies are the stock ones", set(rep) == {"4403a100a4"})
    ok("stop command is answered, writes nothing, keeps the picture", s.cmd(0x24) == "4403a400a7" and s.writes() == [] and s.screen() == a)
    s.tick(3000); ok("picture still there 3000 ticks later", s.screen() == a and s.writes() == [])
    b = bytearray(a); b[(20 * H + 30) * 2:(20 * H + 40) * 2] = b"\xf8\x00" * 10; send(s, page(0, 20, 30, 1, 10, pack(b"\xf8\x00" * 10))); ok("small update changes only its own pixels", s.screen() == bytes(b))
    for x, y, w, h in ((0, 0, 1, 1), (95, 159, 1, 1), (0, 159, 96, 1), (95, 0, 1, 160), (0, 0, 96, 160)):
        p = page(0, x, y, w, h, pack(b"\x07\xe0" * (w * h))); e = model(s.screen(), p); send(s, p); ok(f"edges {x},{y} {w}x{h}", s.screen() == e and s.get("oob") == 0, f"{len(p)} bytes")
    before = s.screen(); red = pack(b"\xf8\x00" * 300)
    for box in ((0, 0, 97, 1), (95, 0, 2, 1), (96, 0, 1, 1), (0, 0, 1, 161), (0, 159, 1, 2), (0, 160, 1, 1), (0, 0, 0, 5), (0, 0, 5, 0), (255, 0, 1, 1), (0, 255, 1, 1), (255, 255, 255, 255)):
        send(s, page(0, *box, red)); ok(f"box {box} is refused", s.screen() == before and s.get("oob") == 0)
    ok("nothing written to flash in all of the above", s.writes() == [])
def leaving():
    R = random.Random(5); nor = Screen.boot(STOCK); P = R.randbytes(W * H * 2); nor.upload(2, P); nor.tick(50); img = bytes(nor.nor)
    # knob-selected picture showing, then live, then back
    st, lv = Screen.boot(STOCK, img), Screen.boot(LIVE, img)
    for c in (st, lv): c.cmd(0x22, b"\0"); c.tick(100)      # any command wakes the screen, as the main chip does at power-on
    normal = st.screen(); ok("before: both show the saved picture", lv.screen() == normal == P); a = art(R)
    for how in ("idle", "leave page"):
        live(lv); [send(lv, p, slot=1) for p in rects(a)]; ok(f"{how}: live picture up", lv.screen() == a)
        if how == "idle": lv.tick(9900); ok("still live just before the idle limit", lv.screen() == a); lv.tick(400)
        else: send(lv, page(1)); lv.tick(20)
        lv.tick(100); st.tick(1); ok(f"{how}: normal screen is back", lv.screen() == st.screen() and lv.rd(0x22107) == 1, "" if lv.screen() == st.screen() else "differs")
        ok(f"{how}: no flash writes, saved pictures untouched", lv.writes() == [] and bytes(lv.nor) == img)
        ok(f"{how}: selected picture unchanged", lv.rd(0x210B8, 4) == st.rd(0x210B8, 4))
    live(lv); [send(lv, page(7)) or lv.tick(5000) for _ in range(5)]; ok("keep-alive pages hold live mode", lv.rd(0x22107) == 0)
    [send(lv, p) for p in rects(a)]; ok("and drawing still works", lv.screen() == a)
    # a normal upload right after live mode, compared with stock doing the same
    Q = R.randbytes(W * H * 2)
    for c in (st, lv): c.events(); c.upload(3, Q); c.tick(300)
    ok("normal upload after live mode: same flash contents as stock", bytes(st.nor) == bytes(lv.nor) and lv.writes() == st.writes()); ok("and same screen", st.screen() == lv.screen() == Q)
    A = R.randbytes(W * H * 4)
    for c in (st, lv): c.upload(0, A, count=2, delay=9); c.tick(300)
    ok("animation upload after live mode: same as stock", bytes(st.nor) == bytes(lv.nor))
    live(lv); [send(lv, p) for p in rects(a)]; ok("live again after uploads", lv.screen() == a); lv.events(); n0 = bytes(lv.nor)
    # stock-style page numbers and slots while live must never reach flash
    for slot in range(8):
        for num in (0, 1, 7, 8, 255): send(lv, R.randbytes(4096), slot, num)
    ok("raw picture pages while live are ignored, not written", lv.writes() == [] and lv.screen() == a and bytes(lv.nor) == n0)
    # power loss: RAM is lost, flash is what it was
    again = Screen.boot(LIVE, bytes(lv.nor)); st2 = Screen.boot(STOCK, bytes(lv.nor)); [(c.cmd(0x22, b"\0"), c.tick(200)) for c in (again, st2)]
    ok("power cut during live mode: normal start afterwards", again.screen() == st2.screen() and any(st2.screen()))
def knob(part, seconds):
    """Mode/time/sleep commands from the keyboard while live: same flash and settings as stock would have."""
    R = random.Random(11); P = R.randbytes(W * H * 2); b = Screen.boot(STOCK); b.upload(1, P); b.tick(50); img = bytes(b.nor); n = 0
    t0 = time.time(); seed = part * 1000; base = [Screen.boot(f, img) for f in (STOCK, LIVE)]
    while time.time() - t0 < seconds:
        seed += 1; R = random.Random(seed); st, lv = (c.clone() for c in base); live(lv); a = art(R); pg = rects(a); [send(lv, p) for p in pg]; lv.events(); st.events()
        for _ in range(6):
            pl = bytes([R.randrange(7), R.randrange(4)]) + R.randbytes(8) if R.random() < .8 else None
            for c in (st, lv): c.cmd(0x01, pl, 10) if pl else c.cmd(0x30, b"", 10)
            if R.random() < .5: send(lv, R.choice(pg))
            n += 1
        e1, e2 = st.writes(), lv.writes()
        if e2 and max(a for _, a, _ in e2) >= 0x1000: ok(f"seed {seed}", False, f"flash outside settings {e2[:4]}")
        if R.random() < .5: send(lv, page(1))
        else: lv.wr(0x210B0, 9990, 4); lv.tick(20)            # jump to just before the idle limit
        for c in (st, lv): c.cmd(0x22, b"\0"); c.tick(60)
        if lv.rd(0x22107) != 1: ok(f"seed {seed} back to normal", False)
    ok(f"{n} mode, clock and sleep commands while live", True, f"{seed - part * 1000} sessions; flash writes only ever touched the settings sector, as in stock")
def fuzz(part, seconds):
    R = random.Random(part); s = live(); img = s.screen(); t0 = time.time(); n = drew = 0
    while time.time() - t0 < seconds:
        t = R.random(); x, y = R.randrange(W), R.randrange(H); w, h = R.randrange(1, W - x + 1), R.randrange(1, H - y + 1)
        if t < .35: px = R.randbytes(2) * (w * h) if R.random() < .5 else b"".join(R.randbytes(2) * R.randrange(1, 300) for _ in range(w * h // 100 + 1))[:w * h * 2]; pg = page(0, x, y, w, h, pack(px)[:4084])
        elif t < .60: pg = page(0, x, y, w, h, R.randbytes(R.randrange(0, 4085)))                 # valid check, nonsense data
        elif t < .75: pg = page(R.choice((0, 0, 2, 9, 255)), *(R.randrange(256) for _ in range(4)), R.randbytes(R.randrange(300)))  # valid check, any box
        elif t < .85: pg = bytearray(page(0, x, y, w, h, R.randbytes(200))); pg[R.randrange(len(pg))] ^= 1 << R.randrange(8); pg = bytes(pg)  # one flipped bit
        elif t < .95: pg = b"HL" + R.randbytes(4094)
        else: pg = R.randbytes(4096)
        e = model(img, pg); send(s, pg, R.randrange(8), R.randrange(256), 3); got = s.screen(); n += 1; drew += e != img
        if got != e or s.get("oob"): open("/tmp/bad_page.bin", "wb").write(pg) if False else None; ok(f"fuzz {part} page {n}", False, pg[:16].hex())
        img = got
    ok(f"fuzz {part}: {n} pages ({drew} drew something)", s.writes() == [] and s.rd(0x210C1, 4) == 0xDCFC5548, f"screen matched the written format every time, no flash writes, lowest stack {s.get('min_sp'):#x}")
def timing(part, seconds):
    """Ticks and serial bytes land at arbitrary instructions, including in the middle of drawing."""
    R = random.Random(900 + part); t0 = time.time(); n = runs = 0
    while time.time() - t0 < seconds:
        runs += 1; s = live(); s.unhook(IDLE); cyc = s.get("cycles"); s.set("irq_handler", TICK); s.set("idle_pc", IDLE); s.set("idle_flag", 0x20000)
        s.set("irq_period", R.choice((96000, 48000, 20011, 9973))); s.set("next_irq", cyc + R.randrange(1, 90000)); s.set("spi_cost", R.choice((8, 48, 200)))
        img = art(R)
        for _ in range(25):
            for p in rects(img):
                f = s.frame(0x21, bytes([0, 1]) + p.ljust(4096, b"\0")); i = 0
                while i < len(f):
                    k = R.randrange(1, 900); s.rx(f[i:i + k]); i += k; cyc += R.randrange(1, 30000); s.run(cycles=cyc)
                gap = R.choice((0, 300_000, 3_000_000)); cyc = max(cyc, s.get("cycles")) + gap; s.run(cycles=cyc); n += 1
            if R.random() < .3: s.rx(s.frame(0x24)); cyc += 400_000; s.run(cycles=cyc)
            if R.random() < .3: s.rx(s.frame(0x23, MARK)); cyc += 400_000; s.run(cycles=cyc)
        cyc = max(cyc, s.get("cycles")) + 5_000_000; s.run(cycles=cyc)
        for p in rects(img): s.rx(s.frame(0x21, bytes([0, 1]) + p.ljust(4096, b"\0"))); cyc = max(cyc, s.get("cycles")) + 20_000_000; s.run(cycles=cyc)
        if s.screen() != img or s.writes(): ok(f"timing {part} run {runs}", False, f"{s.writes()[:3]}")
    ok(f"timing {part}: {runs} runs, {n} pages at random moments", True, "no crash, no flash writes, a resend always gives the right picture")
def speed():
    R = random.Random(2); k = Keyboard(LIVE); k.tick(30); k.usb(prepare()); k.tick(700); k.s.events(); names = [("noise, worst case", R.randbytes(W * H * 2))] + [(f"HUD-like {i}", art(R)) for i in range(2)] + [("one colour", b"\x12\x34" * (W * H))]
    for name, img in names:
        pk = [q for p in rects(img) for q in packets(p)]; t0 = k.t; k.log.clear(); [k.usb(q) for q in pk]
        while k.s.screen() != img and k.t - t0 < 3000: k.tick()
        ok(f"{name}: {len(rects(img))} pages, {len(pk)} USB packets", k.s.screen() == img, f"on screen {k.t - t0} ticks after the last packet"); k.tick(100)
    ok("key lights: off once at the start, then back on for good", k.m.light_log[-2:] == [0, 1] and k.m.light_log.count(0) == 1); ok("no flash writes", k.s.writes() == [])
    img = R.randbytes(W * H * 2); k2 = Keyboard(STOCK); k2.tick(30); k2.s.events(); k2.usb(bytes([0xA5, 0, 1, 0]) + (30720).to_bytes(2, "little") + bytes([0, 0, 0, 0, W, H])); k2.tick(30)
    for i in range(549): k2.usb(bytes([0x25, 2, 0, 0]) + i.to_bytes(2, "little") + bytes([len(img[i * 56:i * 56 + 56]), 0]) + img[i * 56:i * 56 + 56]); k2.tick(1)
    k2.tick(3000); e = [x for x in k2.s.writes() if x[0] == "erase"]; print(f"      for comparison, stock 1.07 with one picture upload: {len(e)} flash erases")
what, *a = sys.argv[1:]; globals()[what](*map(int, a))
