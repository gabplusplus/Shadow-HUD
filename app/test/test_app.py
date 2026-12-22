"""The app's own code against the emulated keyboard. Never touches a real one.   test_app.py PROGRAM (day|scroll|faces|weather|cards|ended|never|nap|mute|frozen|other) [PNG]"""
import sys, pathlib; sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[2] / "firmware/emulator"))
import test_tool as T
from test_livetest import *
def session(what, seconds, events, image=PATCHED, png=None, shots=(3, 13, 24)):
    """`events`: {second: what happens to the keyboard}. Checks every packet and every picture."""
    k = UsbKeyboard(image, tick_ms=2); k.wait(500); k.d.c.rx(k.d.c.frame(0x22, b"\0")); k.wait(1500); assert k.d.c.screen() == PICTURE; k.d.c.events()
    want = [None]; page = bytearray(4096); st = dict(pictures=0, pages=0, dark=0, times=[]); pics = []; t0 = k.ms; todo = dict(events); fresh = [False]
    def legal(q): return q[7] == 255 - (sum(q[:7]) & 255) and (q[0] == 0x25 and q[1:4] == bytes(3) and q[5] == 0 or q == sealed(prepare()))
    def on_send(k, n, q, raw):
        if q[0] == 0x25 and k.plugged:
            if k.mode == "app": assert k.d.c.mem(0x210C1, 4) == bytes([0x48, 0x55, 0xFC, 0xDC]), "a page was sent to a screen that is not in live mode"; assert image == PATCHED
            st["dark"] += not k.m.lights; pg = rebuild(q, page)
            if pg:
                page[:] = bytes(4096); st["pages"] += 1; st["times"].append((k.ms - t0) / 1000); fresh[0] = True
                want[0] = None if pg[4] == 1 else model(want[0] or bytes(W * H * 2), pg)
        return q
    def on_wait(k, n, ms):
        for s in [s for s in todo if (k.ms - t0) / 1000 >= s]: old = k.plugged, k.mode; lost = todo.pop(s)(k) == "lost"; (k.plugged, k.mode) == old and s != 97 and not lost or want.__setitem__(0, None)
        if ms < 110 or not want[0] or not fresh[0] or k.mode != "app" or not k.plugged: return ms
        k.wait(ms - 5); fresh[0] = False
        if k.d.c.screen() != want[0]: ok(f"picture at {(k.ms - t0) / 1000} s", False, "not on the screen in time")
        st["pictures"] += 1; pics.append(((k.ms - t0) / 1000, want[0])); return 5
    c, t, s = T.run(k, "", args=(what, str(seconds)), also=legal, on_send=on_send, on_wait=on_wait); print(t); k.wait(3000)
    assert c == 0, t
    if png: save([next(p for w, p in pics if w >= x) for x in shots], png)
    st["pics"] = pics
    return k, t, st
def save(z, out, S=3):
    import struct, zlib; raw = b""
    for y in range(H * S):
        raw += b"\0"
        for p in z:
            for x in range(W * S + 12): o = (x // S * H + y // S) * 2; v = p[o] << 8 | p[o + 1] if x < W * S else 0x8410; raw += bytes(((v >> 11) * 255 // 31, (v >> 5 & 63) * 255 // 63, (v & 31) * 255 // 31))
    ch = lambda a, b: struct.pack(">I", len(b)) + a + b + struct.pack(">I", zlib.crc32(a + b)); pathlib.Path(out).write_bytes(b"\x89PNG\r\n\x1a\n" + ch(b"IHDR", struct.pack(">IIBBBBB", len(z) * (W * S + 12), H * S, 8, 2, 0, 0, 0)) + ch(b"IDAT", zlib.compress(raw)) + ch(b"IEND", b""))
def steps(t): return [(float(l.split("s")[0]), l.split("s  ", 1)[1].split("(")[0].strip()) for l in t.splitlines() if " s  " in l]
def own(at, seen): return {at: lambda k: seen.append(k.d.c.screen() == PICTURE)}
def day(png=None):
    seen = []; k, t, st = session("day", 110, {**own(40, seen), 92: lambda k: k.unplug(), 97: lambda k: k.power()}, png=png); w = steps(t)
    ok("playing, stopped, playing again, unplugged, plugged in", [x[1] for x in w] == ["showing", "resting", "showing", "waiting", "showing"], str(w))
    ok("the gap between songs and a 3 s pause do not end it; a longer pause does after 10 s", 31.5 < w[1][0] < 34, f"stopped at 22 s, gone at {w[1][0]} s")
    ok("the keyboard's own picture is back", seen == [True])
    n = lambda a, b: sum(a <= x < b for x in st["times"]); ok("about one page a second while playing", 4 <= n(3.5, 8) <= 6 and 5 <= n(86.5, 92) <= 7, f"{n(3.5, 8)} in 4.5 s, {n(86.5, 92)} in 5.5 s")
    ok("resting: silent", n(35, 82) == 0); ok("key lights on during every update", st["dark"] == 0); ok("nothing written to flash", k.d.c.writes() == [] and bytes(k.d.nor) == PICTURES)
def scroll(png=None):
    k, t, st = session("scroll", 43, {}, png=png, shots=(4, 7, 10, 14, 18, 23, 38)); n = lambda a, b: sum(a <= x < b for x in st["times"]) / (b - a)
    title = lambda s: [b"".join(p[(x * H + 93) * 2:(x * H + 113) * 2] for x in range(W)) for w, p in st["pics"] if w <= s][-1]
    ok("a long title waits, passes, rests, passes again and stands still when paused", title(5) == title(22) == title(27) == title(38) and len({title(s) for s in (7, 10, 13, 16, 19, 31)} - {title(5)}) == 6)
    ok("5 to 6 steps a second while it moves, plus one for the clock", 5 <= n(7, 19) <= 8, f"{n(7, 19):.1f} pages a second"); ok("about one page a second while it rests", n(22, 27) <= 1.4, f"{n(22, 27):.1f}")
    ok("every picture was on the screen in time", st["pictures"] > 100, f"{st['pictures']} pictures, {st['pages']} pages"); ok("key lights on during every update", st["dark"] == 0); ok("nothing written to flash", k.d.c.writes() == [] and bytes(k.d.nor) == PICTURES)
def faces(png=None):
    """A clock, a photo, a missing file, a GIF in which everything changes, and a calm one, 10 s each; then a song."""
    k, t, st = session("faces", 72, {}, png=png, shots=(5, 14, 25, 33, 36, 46, 56, 70)); n = lambda a, b: sum(a <= x < b for x in st["times"]) / (b - a); s = [(l.split()[2], float(l.split()[1])) for l in t.splitlines() if l.startswith("at ")]
    ok("the set takes turns, the song covers it", [x[0] for x in s] == ["clock", "custom", "clock", "song", "custom"] and abs(s[1][1] - 10) < 1 and 51.5 < s[3][1] < 54, str(s)); at = lambda s: [p for x, p in st["pics"] if x <= s][-1]
    ok("the photo rests", at(14) == at(19) != at(9)); ok("the GIFs move", len({p for x, p in st["pics"] if 33 < x < 40}) >= 15 and len({p for x, p in st["pics"] if 43 < x < 50}) >= 10, f"{len({p for x, p in st['pics'] if 33 < x < 40})} and {len({p for x, p in st['pics'] if 43 < x < 50})} pictures in 7 s")
    ok("never more than about 6 pages a second", n(33, 40) <= 6.6 and n(43, 50) <= 6.6, f"{n(33, 40):.1f} and {n(43, 50):.1f}"); ok("without ending live drawing", [x[1] for x in steps(t)] == ["showing"])
    ok("every picture was on the screen in time", st["pictures"] > 60, f"{st['pictures']} pictures, {st['pages']} pages"); ok("key lights on during every update", st["dark"] == 0); ok("nothing written to flash", k.d.c.writes() == [] and bytes(k.d.nor) == PICTURES)
def weather(png=None):
    seen = []; k, t, st = session("weather", 95, own(88, seen), png=png, shots=(1, 12, 31, 46)); w = steps(t); at = lambda s: [p for x, p in st["pics"] if x <= s][-1]; n = lambda a, b: sum(a <= x < b for x in st["times"])
    ok("weather, song and weather again without ending live drawing, until the weather is too old", [x[1] for x in w] == ["showing", "resting"] and 74 < w[1][0] < 77, str(w))
    ok("the song takes over within 3 s, and the same weather returns 10 s after it stopped", at(4) != at(8) and at(29) != at(4) and at(33) == at(4)); ok("a new temperature is shown", at(47) != at(33) == at(44) and at(59) == at(47)); ok("the clock moves on with the minute", at(74) != at(59))
    ok("while nothing changes only the 8 s signal is sent", 2 <= n(50, 74) <= 5, f"{n(50, 74)} pages in 24 s"); ok("the keyboard's own picture is back", seen == [True])
    ok("key lights on during every update", st["dark"] == 0); ok("nothing written to flash", k.d.c.writes() == [] and bytes(k.d.nor) == PICTURES)
def cards(png=None):
    k, t, st = session("cards", 125, {}, png=png, shots=(5, 15, 25, 50, 75, 95, 110, 120)); s = [(l.split()[2], float(l.split()[1])) for l in t.splitlines() if l.startswith("at ")]
    want = [("rain", 0), ("weather", 10), ("event", 20), ("song", 30), ("event", 45), ("song", 55), ("focus", 70), ("over", 105), ("song", 115)]
    ok("rain, weather, event, song, reminder, focus timer and its end, in turn", [x[0] for x in s] == [x[0] for x in want] and all(-0.1 <= a[1] - b[1] < 1.6 for a, b in zip(s, want)), str(s))
    ok("without ending live drawing", [x[1] for x in steps(t)] == ["showing"]); ok("every picture was on the screen", st["pictures"] > 30, f"{st['pictures']} pictures, {st['pages']} pages")
    ok("key lights on during every update", st["dark"] == 0); ok("nothing written to flash", k.d.c.writes() == [] and bytes(k.d.nor) == PICTURES)
def ended():
    seen = []; k, t, st = session("ended", 40, own(35, seen)); w = steps(t); ok("a finished song that still says it plays goes away", [x[1] for x in w] == ["resting", "showing", "resting"] and w[2][0] < 22 and seen == [True], f"{w}, song over at 6 s")
def never():
    k, t, st = session("never", 20, {}); ok("something paused all along is never shown", [x[1] for x in steps(t)] == ["resting"] and st["pages"] == 0 and k.d.c.screen() == PICTURE, str(steps(t)))
def restart(k): k.d.nor = bytes(k.d.c.nor); k._restart(); k.d.c.rx(k.d.c.frame(0x22)); return "lost"          # the screen chip loses its power for a moment
def nap():
    """The Mac sleeps for a moment, which the app is not told (as in the night, or for less than a second), and then properly from 80 to 90 s."""
    seen = []; dark = lambda k: (k.d.c.rx(k.d.c.frame(0x30)), setattr(k, "slept", getattr(k, "slept", 0) + 80), "lost")[2]
    def off(k): k.slept = getattr(k, "slept", 0) + 80; return restart(k)
    k, t, st = session("nap", 110, {20.3: off, 50.3: dark, **own(84, seen), 86: restart, **own(89.5, seen)}); w = steps(t); n = lambda a, b: sum(a <= x < b for x in st["times"]); at = lambda a, b: [p for x, p in st["pics"] if a < x < b]
    ok("the app starts over after every sleep", [x[1] for x in w] == ["showing", "waiting", "showing", "waiting", "showing", "resting", "showing"], str(w)); ok("within 8 s", w[2][0] < 28.5 and w[4][0] < 58.5 and w[6][0] < 98.5)
    ok("the whole picture is there again", all(at(a, b) for a, b in ((w[2][0], 45), (w[4][0], 78), (w[6][0], 109)))); ok("asleep: the keyboard's own picture and not one page", seen == [True, True] and n(82, 92.9) == 0, f"{seen}, {n(82, 92.9)} pages")
    ok("nothing written to flash", k.d.c.writes() == [] and bytes(k.d.nor) == PICTURES)
def mute():
    """The screen's answers get lost for a while, but it works: this must not need the user."""
    def lose(k): get = k.get; k.get = lambda: bytes(64) if (r := get())[0] == 0xAD else r
    k, t, st = session("play", 110, {25: lose, 60: lambda k: delattr(k, "get")}); w = steps(t)
    ok("it stops, and goes on by itself once the screen answers", [x[1] for x in w] == ["showing", "stopped", "waiting", "showing"] and w[1][0] < 60 < w[3][0] < 85, str(w)); ok("nothing written to flash", k.d.c.writes() == [] and bytes(k.d.nor) == PICTURES)
def frozen():
    def freeze(k): k.mode = "dead"
    def replug(k): k.unplug(); k.gone = True; k.wait(1000); k.power()
    k, t, st = session("play", 110, {20: freeze, 75: replug})
    ok("a screen that stops answering ends live drawing", "stopped" in t and "stopped answering" in t, repr(t)); last = max(st["times"])
    ok("and it is not started again by itself, also after replugging", last < 60 and t.strip().splitlines()[-2].find("stopped") > 0 and k.d.c.writes() == [], f"last page at {last:.0f} s")
def other():
    k, t, st = session("play", 20, {}, image=VENDOR); ok("original firmware: nothing drawn, no pages sent", "stopped" in t and st["pages"] == 0 and k.d.c.writes() == [] and k.d.c.screen() == PICTURE, repr(t))
if __name__ == "__main__": T.TOOL, what, *a = sys.argv[1:]; globals()[what](*a)
