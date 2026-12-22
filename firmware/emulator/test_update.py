"""Install and restore, using the vendor bootloader's own code: running app -> update mode -> receive -> reboot."""
import random, sys, time, pathlib; sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from updater import *
def full():
    R = random.Random(4); d = Device(VENDOR); ok("stock keyboard starts normally", d.power_on() == "app"); c = d.start_app(); P = R.randbytes(W * H * 2); c.upload(1, P); c.tick(100); ok("stock picture showing", c.screen() == P)
    ok("update command answered and chip restarts", d.enter_update() == 1); ok("bootloader waits for an image", d.power_on() == "update", str(d.log[-2:]))
    ok("patched image installed, chip restarts by itself", d.install(PATCHED) == "reset"); ok("bootloader and app are byte-for-byte the patched file", app_is(d, PATCHED) and d.flash[0x120] == 0xFF)
    ok("starts normally", d.power_on() == "app"); c = d.start_app(); c.cmd(0x22, b"\0"); c.tick(200); ok("saved picture is still there", c.screen() == P); ok("reports version 0.48", c.cmd(0x27)[:12] == "4405a7004800")
    a = art(R); live(c); [send(c, p) for p in rects(a)]; ok("live drawing works after a real install", c.screen() == a and c.writes() == [])
    ok("update mode can be entered while live", d.enter_update() == 1); ok("bootloader waits", d.power_on() == "update"); ok("vendor 1.07 installed", d.install(VENDOR) == "reset"); ok("bootloader and app are byte-for-byte the vendor file, rest erased", app_is(d, VENDOR) and set(d.flash[0x1C3B4:]) == {255})
    ok("starts normally", d.power_on() == "app"); c = d.start_app(); c.cmd(0x22, b"\0"); c.tick(200); ok("back to stock: picture and version", c.screen() == P and c.cmd(0x27)[:12] == "4405a7000701")
def cuts(part, seconds):
    """Power lost at any point of an install: the next power-on must wait for an image, never run half of one."""
    R = random.Random(part); t0 = time.time(); n = 0; total = (len(PATCHED) - 0x10000) // 64
    while time.time() - t0 < seconds:
        d = Device(VENDOR); d.power_on(); d.start_app(); d.enter_update(); d.power_on(); n += 1
        for _ in range(R.randrange(1, 3)):
            how = R.random()
            if how < .8: d.install(PATCHED, cut=R.choice((0, 1, total - 1, total, R.randrange(total))))
            else: assert d.install(PATCHED, spoil=True) == "reset" and d.flash[0x120] == 0xAA
            if d.power_on() != "update": ok(f"cut test {part}.{n}", False)
        img = R.choice((PATCHED, VENDOR)); assert d.install(img) == "reset" and app_is(d, img)
        if d.power_on() != "app": ok(f"cut test {part}.{n} final start", False)
    ok(f"cuts {part}: {n} interrupted or corrupted installs", True, "always back in update mode, and a second try always worked")
def selfcheck():
    """The bootloader's factory check of the image must not stop a changed image from starting."""
    n = 0
    for img in (VENDOR, PATCHED):
        for length in (0, 0xFFFFFFFF, len(VENDOR), len(PATCHED), 0x2474):
            for cache in (b"\xff" * 8, bytes(8), b"\xaa\x55\xaa\x55" + b"\0" * 4, b"\x12\x34\x56\x78\0\0\0\0"):
                d = Device(img); d.flash[0:16] = b"YC11" + bytes(4) + length.to_bytes(4, "little") + bytes(4); d.flash[0xF000:0xF008] = cache; n += 1
                if d.power_on() != "app": ok("self-check", False, f"length {length:#x} cache {cache.hex()}")
    ok(f"factory self-check: {n} combinations", True, "stock and patched both start every time")
what, *a = sys.argv[1:]; globals()[what](*map(int, a))
