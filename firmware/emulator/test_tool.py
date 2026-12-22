"""The real install tool (built without USB code) against the emulated keyboard, including everything that can go wrong."""
import sys, pathlib; sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import os, shutil, struct, subprocess, tempfile
from usb_keyboard import *
TOOL = None; QUESTIONS = {0x80, 0xAD, 0xB0}; DATA = {"install": 782, "restore": 775}
ART = art(random.Random(1)); PAGES = rects(ART); assert len(PAGES) <= 8
def chunks(img): a = img[0x10000:]; a += b"\xff" * (-len(a) % 64); return [a[i:i + 64] for i in range(0, len(a), 64)]
def run(k, cmd, say=None, files=ROOT, kill=None, on_send=None, on_wait=None, on_get=None, args=None, also=None):
    """Runs the tool to its end. Returns exit code (None if killed), its text and the packets it sent. Checks every packet."""
    a, b = os.pipe(), os.pipe(); say = cmd if say is None else say
    tmp = tempfile.TemporaryFile(); p = subprocess.Popen(["/bin/sh", "-c", 'exec "$0" "$@" 3>&%d 4<&%d' % (a[1], b[0]), TOOL, *(args or (cmd, "--files", str(files)))],
        stdin=subprocess.PIPE, stdout=tmp, stderr=subprocess.STDOUT, pass_fds=(a[1], b[0]))
    os.close(a[1]); os.close(b[0]); p.stdin.write((say + "\n").encode()); p.stdin.close()
    f = os.fdopen(a[0], "rb"); n = 0; sent = []; killed = False
    while True:
        c = f.read(1)
        if not c: break
        try:
            if c in b"SG" and getattr(k, "gone", False): f.read(64 if c == b"S" else 0); raise Unplugged()      # a connection does not outlive a replug
            if c == b"S":
                q = f.read(64); raw = k.plugged and k.m.rd(0x20506) == 1
                if on_send: q = on_send(k, n, q, raw)
                n += 1
                if q is not None:
                    known = q[0] in QUESTIONS and not any(q[1:7]) or q[:5] == bytes([0x30, 0x55, 0xAA, 0x55, 0xAA]) or q[0] == 0x31 or q[0] == 0xB1 or also and also(q)
                    if k.plugged and not raw and not known: raise Fault("data sent while the main chip takes commands: " + q[:8].hex())
                    sent.append((raw, q)); k.set(q)
                k.wait(1); os.write(b[1], b"\0")
                if kill == n: p.kill(); killed = True; break
            elif c == b"G": r = k.get(); k.wait(1); os.write(b[1], b"\0" + (on_get(r) if on_get else r))
            elif c == b"W":
                ms = struct.unpack("<I", f.read(4))[0]; k.wait(on_wait(k, n, ms) if on_wait else ms); os.write(b[1], struct.pack("<I", k.ms))
            elif c == b"O": k.gone = getattr(k, "gone", False) and not k.plugged; os.write(b[1], b"\0")
            elif c == b"Z": os.write(b[1], struct.pack("<I", getattr(k, "slept", 0)))      # how long the Mac has been asleep in all
            else: os.write(b[1], struct.pack("<I", k.ms))
        except Unplugged: os.write(b[1], b"\1" + (bytes(64) if c == b"G" else b""))
    p.wait(); f.close(); os.close(b[1]); tmp.seek(0); return None if killed else p.returncode, tmp.read().decode(), sent
def sealed(q): q = bytearray(q.ljust(64, b"\0")); q[7] = 255 - (sum(q[:7]) & 255); return bytes(q)
def only_questions(sent): return all(not raw and q[0] in QUESTIONS for raw, q in sent)
def works(k, image):
    """Correct flash, normal start, right version, key lights back, and drawing works for the patched one."""
    if not app_is(k.d, image) or k.mode != "app" or k.d.flash[0x120] != 0xFF: return "flash or start"
    k.wait(2000)
    if not k.m.lights: return "lights stayed off"
    k.set(usb(0xAD)); k.wait(150)
    if k.get()[1:3] != (b"\x48\0" if image == PATCHED else b"\x07\x01"): return "version"
    if image == PATCHED:
        k.d.c.events(); k.set(sealed(prepare())); k.wait(1000)
        for pg in PAGES:
            for q in packets(pg): k.set(sealed(q)); k.wait(1)
        k.wait(1500)
        if k.d.c.screen() != ART or k.d.c.writes(): return "live drawing"
    return "ok"
def normal():
    # no chunk of either file may be a command, should the main chip ever read one as such (only the clock command could match)
    for img in (PATCHED, VENDOR):
        bad = [c[0] for c in chunks(img) if c[7] == 255 - (sum(c[:7]) & 255)]; ok("firmware bytes cannot pass for an update or boot command", set(bad) <= {0x01, 0x28, 0x68}, str([hex(x) for x in bad]))
    k = UsbKeyboard(); c, t, s = run(k, "status"); ok("status, original", c == 0 and "Main chip: 1.09" in t and "1.07 (original" in t and only_questions(s), repr(t))
    c, t, s = run(k, "install", say="no"); ok("cancel changes nothing", c == 1 and only_questions(s) and k.mode == "app" and app_is(k.d, VENDOR))
    c, t, s = run(k, "restore"); ok("restore on the original does nothing", c == 0 and "already" in t and only_questions(s))
    t0 = k.ms; late = []; seen = {}
    def watch(k, n, q, raw):
        if raw: seen[n] = k.ms
        return q
    c, t, s = run(k, "install", on_send=watch); print(t); fr = [f for f in k.frames if f[1] == 0x3C]
    lag = max(f[0] - m for f, m in zip(fr, seen.values())); ok("install", c == 0 and works(k, PATCHED) == "ok", f"{(k.ms - t0) / 1000:.0f} s of keyboard time")
    ok("sent exactly the image, once", [q for raw, q in s if raw] == chunks(PATCHED) and len(fr) == 782, f"slowest chunk passed on after {lag} ms; the pause is 20 ms")
    ok("only the expected commands", [q[0] for raw, q in s if not raw and q[0] not in QUESTIONS] == [0x30, 0x31, 0xB1])
    c, t, s = run(k, "status"); ok("status, patched", c == 0 and "0.48 (live-draw" in t and only_questions(s))
    c, t, s = run(k, "install"); ok("second install does nothing", c == 0 and "already" in t and only_questions(s))
    c, t, s = run(k, "restore"); ok("restore", c == 0 and works(k, VENDOR) == "ok"); c, t, s = run(k, "status"); ok("status, original again", "1.07 (original" in t)
def refuse():
    k = UsbKeyboard(main_version=0x0108); c, t, s = run(k, "install"); ok("other main chip version", c == 1 and "1.08" in t and only_questions(s), repr(t))
    k = UsbKeyboard(); c, t, s = run(k, "install", on_get=lambda r: b"\xad\x09\x01" + r[3:] if r[0] == 0xAD else r); ok("unknown screen version", c == 1 and "1.09" in t and only_questions(s), repr(t))
    for name in ("out/screen_v107_live.bin", "vendor/screen_v107.bin"):
        for how in ("changed", "missing"):
            with tempfile.TemporaryDirectory() as d:
                d = pathlib.Path(d); (d / "out").mkdir(); (d / "vendor").mkdir()
                for f in ("out/screen_v107_live.bin", "vendor/screen_v107.bin"): shutil.copy(ROOT / f, d / f)
                if how == "missing": (d / name).unlink()
                else: x = bytearray((d / name).read_bytes()); x[70000] ^= 1; (d / name).write_bytes(x)
                for cmd in ("install", "restore"):
                    k = UsbKeyboard(); c, t, s = run(k, cmd, files=d); ok(f"{cmd} with {name} {how}: nothing sent", c == 1 and not s, repr(t.strip()[:60]))
    k = UsbKeyboard(); k.unplug(); c, t, s = run(k, "install"); ok("connection lost at the start", c != 0, repr(t.strip()[:60]))
    # screen that ignores the update command
    k = UsbKeyboard(); c, t, s = run(k, "install", on_send=lambda k, n, q, raw: None if q[0] == 0x30 else q); ok("update mode not entered", c == 1 and "Nothing was changed" in t and app_is(k.d, VENDOR) and k.mode == "app", repr(t.strip()[-60:]))
def zeros(part, parts):
    """The updater cannot notice a missing chunk of zeros, because its checksum stays right. The original image has 26 of them;
    in the patched one each has a mark. Lose every one of them, in every place it can get lost, and stop the Mac at each of them.
    The tool must notice and repair it in the same run. "swallowed": the main chip counts the chunk but never passes it on. With
    the original, the vendor's file as it is, nothing could notice that, so there it is only avoided by giving the chip time."""
    img = PATCHED if part % 2 else VENDOR; cmd = "install" if part % 2 else "restore"; cs = chunks(img); n = 0
    todo = [(i, how) for i, c in enumerate(chunks(VENDOR)[:774]) if not any(c) for how in ("usb", "frame lost", "frame damaged", "reply lost", "asleep 700", "asleep 3500", "swallowed")[:7 if part % 2 else 6]]
    random.Random(0).shuffle(todo)
    for i, how in todo[part // 2::parts // 2]:
        k = UsbKeyboard(VENDOR if part % 2 else PATCHED); hit = []; kw = {}
        def once(): hit.append(1); return len(hit) == 1
        nth = lambda k: sum(f[1] == 0x3C for f in k.frames) == i + 1 and k.frames[-1][1] == 0x3C
        if how == "usb": count = []; kw["on_send"] = lambda k, _, q, raw: None if raw and (count.append(1) or len(count) == i + 1) and once() else q
        if how == "swallowed":                            # counted by the main chip but never passed on
            count = []
            def swallow(k, _, q, raw):
                if not raw or (count.append(1) or len(count) != i + 1) or not once(): return q
                k.set(q); k.m.wr(0x204F5, k.m.rd(0x204F5) & 0x7F); return None
            kw["on_send"] = swallow
        if how[:6] == "asleep": count = []; kw["on_send"] = lambda k, _, q, raw: (count.append(1) if raw else None, q)[1]; kw["on_wait"] = lambda k, _, ms: ms + (int(how[7:]) if len(count) == i + 1 and once() else 0)
        if how == "frame lost": k.on_wire = lambda b: b"" if nth(k) and once() else b
        if how == "frame damaged": k.on_wire = lambda b: b[:20] + b"\1" + b[21:] if nth(k) and once() else b
        if how == "reply lost": k.on_reply = lambda b: b"" if nth(k) and once() else b
        c, t, s = run(k, cmd, **kw); n += 1
        if not hit or c != 0 or works(k, img) != "ok" or "Trying again" not in t: ok(f"{cmd}: zero chunk {i}, {how}", False, f"hit {len(hit)} exit {c}\n{t}")
    ok(f"zeros {part}: {n} lost or delayed chunks", n > 0, "every one noticed and repaired")
def trouble(part, seconds):
    """Random hardware speeds and one or two random accidents, then a plain second run. The end must always be a good screen."""
    R = random.Random(part); t0 = time.time(); n = 0; tally = {}
    while time.time() - t0 < seconds:
        img, cmd = R.choice(((VENDOR, "install"), (PATCHED, "restore"))); goal = PATCHED if cmd == "install" else VENDOR
        k = UsbKeyboard(img, tick_ms=R.choice((1, 2)), erase_ms=R.choice((0, 300, 1500, 8000)), program_ms=R.randint(1, 6), restart_ms=R.choice((20, 150, 1500)))
        what = R.choice(("none", "kill", "cut", "asleep", "lost packet", "bad byte", "kill", "cut")); at = R.randrange(DATA[cmd] + 12); kw = {}; done = []
        if what == "kill": kw["kill"] = at + 1
        if what == "cut": kw["on_send"] = lambda k, i, q, raw: (k.unplug(), q)[1] if i == at else q
        if what == "lost packet": kw["on_send"] = lambda k, i, q, raw: None if i == at else q
        if what == "asleep": kw["on_wait"] = lambda k, i, ms: ms + (0 if i < at or done or done.append(1) else R.choice((700, 1600, 3500, 60000)))
        if what == "bad byte":
            def hit(out):
                if done or len(k.frames) < at: return out
                done.append(1); i = R.randrange(len(out)); return out[:i] + bytes([out[i] ^ 1 << R.randrange(8)]) + out[i + 1:]
            k.on_wire = hit
        c, t, s = run(k, cmd, **kw); k.on_wire = None; key = f"{what}: {'ok at once' if c == 0 else 'needed a second run'}"; tally[key] = tally.get(key, 0) + 1
        info = f"part {part} run {n} {cmd} {what} at {at} exit {c}\n{t}"
        if c == 0 and works(k, goal) != "ok": ok(info, False, "claimed success: " + works(k, goal))
        if c != 0:
            if k.mode == "app" and not app_is(k.d, img) and not app_is(k.d, goal): ok(info, False, "a damaged app was started")
            if what == "cut" or R.random() < .3: k.power(); k.wait(R.choice((0, 500, 5000)))
            else: k.wait(R.choice((0, 300, 2000, 10000)))
            cmd = R.choice(("install", "restore")); goal = PATCHED if cmd == "install" else VENDOR; c, t, s = run(k, cmd)
            if c != 0 or works(k, goal) != "ok": ok(info + f"--- second run: {cmd} exit {c}\n{t}", False, works(k, goal))
        n += 1
    ok(f"trouble {part}: {n} updates", n > 0, str(dict(sorted(tally.items()))))
if __name__ == "__main__": TOOL, what, *a = sys.argv[1:]; globals()[what](*map(int, a))
