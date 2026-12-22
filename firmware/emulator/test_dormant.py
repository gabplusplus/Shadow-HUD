"""The way back: from power-on until the Mac sends a picture or asks for live drawing, the patched screen runs only original
code. So however broken the new code might be on the real chip, unplugging brings back a screen that can be restored."""
import sys, pathlib; sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import test_tool as T
from usb_keyboard import *
END = (len(VENDOR) + 15) & ~15; EDIT = {0x01012856, 0x01012858, 0x0101285A}          # the version number, changed in place
NEW = {0x01000200 + i for i in range(END, len(PATCHED), 2)}; CHANGED = {0x01000200 + (i & ~1) for i in range(len(VENDOR)) if VENDOR[i] != PATCHED[i]}
def watch(c, hits):
    for a in NEW | CHANGED: c.hook(a, lambda c: hits.append(c.r[15]))
def trace(seconds):
    """Break on every changed or added byte."""
    R = random.Random(seconds); t0 = time.time(); hits = []; n = 0
    ok("changed places", len(CHANGED) == 9 + 26 and EDIT < CHANGED, "9 in the code, 26 marks in fillers and pictures")
    for nor in (b"\xff" * len(PICTURES), PICTURES):       # from the first instruction of the app
        c = Screen(PATCHED); c.nor[:] = nor; c.resets = 0; watch(c, hits); c.hook(IDLE, lambda c: "stop" if c.ram[0] == 0 else None); c.r[13] = 0x30000; c.r[15] = RESET; c.run(); c.tick(1500)
    ok("power-on and idle: no new or changed code runs", not hits)
    while time.time() - t0 < seconds:                     # the whole keyboard, with everything the main chip can ask except uploads
        k = UsbKeyboard(PATCHED); watch(k.d.c, hits); k.wait(R.randrange(200, 3000))
        for _ in range(12):
            cmd = R.choice((0x01, 0x20, 0x22, 0x01, 0x30, 0x3E, 0x99)); k.d.c.rx(k.d.c.frame(cmd, R.choice((bytes(R.randrange(10)), R.randbytes(R.randrange(1, 10)))))); k.wait(R.randrange(3, 400)); n += 1
        ok("", False, f"new code ran: {hits[:3]}") if hits else None
        for _ in range(60):                               # the random commands can leave the main chip repeating itself for a while
            k.set(usb(0xAD)); k.wait(1000); r = k.get()
            if r[:3] == b"\xad\x48\0" and r[7] == 0: break
        ok("", False, "version") if r[:3] != b"\xad\x48\0" or set(hits) != EDIT else hits.clear()
        k.set(usb(0x30, 0x55, 0xAA, 0x55, 0xAA)); k.wait(3000); assert k.mode == "update" and not hits
    ok(f"clock, picture modes, sleep, unknown commands and update mode ({n} commands)", True, "no new code runs; the version question uses only the three edited instructions")
def ruined(part, parts):
    """Replace all of the new code by something that cannot work, use it, unplug, and restore with the real tool."""
    R = random.Random(part); size = len(PATCHED) - END
    kinds = {"erased": b"\xff" * size, "zeros": bytes(size), "endless loops": b"\xfe\xe7" * (size // 2), "illegal instructions": b"\x00\xde" * (size // 2), **{f"random bytes {i}": R.randbytes(size) for i in range(4)}}
    for name, code in list(kinds.items())[part::parts]:
        bad = PATCHED[:END] + code; k = UsbKeyboard(bad); k.wait(500); k.d.c.rx(k.d.c.frame(0x22, b"\0")); k.wait(1500)
        ok(f"{name}: starts and shows the saved picture", k.mode == "app" and k.d.c.screen() == PICTURE)
        k.set(T.sealed(prepare())); k.wait(1000)
        for q in packets(T.PAGES[0]): k.set(T.sealed(q)); k.wait(1)
        k.wait(1500); k.set(usb(0xAD)); k.wait(150); r = k.get(); answers = r[:3] == b"\xad\x48\0" and r[7] == 0
        c, t, s = T.run(k, "status"); hung = "no answer" in t; before = f"after live drawing: {k.mode}, {'hung' if hung else 'still answers'}"
        if hung: c, t, s = T.run(k, "restore"); ok(f"{name}: the tool says to unplug it", c == 1 and "Unplug the keyboard" in t)
        k.unplug(); k.wait(1000); k.power(); k.wait(R.choice((0, 300, 3000)))
        c, t, s = T.run(k, "restore"); ok(f"{name}: restored to the original after unplugging", c == 0 and T.works(k, VENDOR) == "ok", before if c == 0 else t)
if __name__ == "__main__": T.TOOL, what, *a = sys.argv[1:]; globals()[what](*map(int, a))
