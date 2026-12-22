"""The live-drawing test program (built without USB code) against the emulated keyboard with the patched firmware."""
import sys, pathlib; sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import test_tool as T
from test_tool import *
def rebuild(q, page):
    """Collects 0x25 packets into the 4096-byte page they carry."""
    n, i = q[6], q[4] * 56; page[i:i + n] = q[8:8 + n]; return bytes(page) if q[4] == 73 else None
def show(tick_ms, out=None, args=("--short",), least=20):
    k = UsbKeyboard(PATCHED, tick_ms=tick_ms); k.wait(500); k.d.c.rx(k.d.c.frame(0x22, b"\0")); k.wait(1500); assert k.d.c.screen() == PICTURE; k.d.c.events()
    want = [None]; page = bytearray(4096); state = dict(dark=0, frames=0, pages=0, queued=0, most=0); pics = []
    def legal(q): return q[7] == 255 - (sum(q[:7]) & 255) and (q[0] == 0x25 and q[1:4] == bytes(3) and q[5] == 0 or q == sealed(prepare()))
    def on_send(k, n, q, raw):
        if q[0] == 0x25:
            state["dark"] += not k.m.lights
            pg = rebuild(q, page)
            if pg:
                page[:] = bytes(4096); state["pages"] += 1; state["queued"] += 1; state["most"] = max(state["most"], state["queued"]); assert pg[4] in (0, 1, 2), pg[:12]
                want[0] = None if pg[4] == 1 else model(want[0] or bytes(W * H * 2), pg)
        return q
    def on_wait(k, n, ms):
        """After every pause meant for the screen, it must show exactly what was sent, a little before the pause is over."""
        if ms < 60 or not want[0] or not state["queued"]: return ms
        k.wait(ms - 5); state["queued"] = 0
        if k.d.c.screen() != want[0]:
            late = 0
            while k.d.c.screen() != want[0] and late < 3000: k.wait(1); late += 1
            ok(f"picture {state['frames']}", False, f"not on the screen {ms} ms after it was sent, but after {ms - 5 + late}; {state}; last frames {[(f[0] - k.ms, hex(f[1])) for f in k.frames[-6:]]}")
        state["frames"] += 1; pics.append(want[0]); return 5
    c, t, s = T.run(k, "", args=args, also=legal, on_send=on_send, on_wait=on_wait); print(t)
    ok(f"tick {tick_ms} ms: runs to the end", c == 0, t[-300:])
    ok("every picture is on the screen before the next is sent", state["frames"] > least, str(state)); ok("never more than 8 pages waiting", state["most"] <= 8)
    ok("key lights: off once while live drawing starts, on during every update", state["dark"] == 0 and k.m.light_log.count(0) == 1, f"packets sent with the lights off: {state['dark']}")
    k.wait(3000); ok("afterwards: own picture back, lights on, nothing written to flash", k.d.c.screen() == PICTURE and k.m.lights and k.d.c.writes() == [] and k.mode == "app")
    c, t, s = T.run(k, "", args=args, also=legal); ok("runs a second time", c == 0)
    if out:
        import struct, zlib; z = [pics[0], pics[len(pics) // 2], pics[-1]]; S = 3; raw = b""
        for y in range(H * S):
            raw += b"\0"
            for p in z:
                for x in range(W * S): o = (x // S * H + y // S) * 2; v = p[o] << 8 | p[o + 1]; raw += bytes(((v >> 11) * 255 // 31, (v >> 5 & 63) * 255 // 63, (v & 31) * 255 // 31))
        ch = lambda a, b: struct.pack(">I", len(b)) + a + b + struct.pack(">I", zlib.crc32(a + b)); open(out, "wb").write(b"\x89PNG\r\n\x1a\n" + ch(b"IHDR", struct.pack(">IIBBBBB", 3 * W * S, H * S, 8, 2, 0, 0, 0)) + ch(b"IDAT", zlib.compress(raw)) + ch(b"IEND", b""))
def refuse():
    k = UsbKeyboard(); c, t, s = T.run(k, "", args=("--short",)); ok("original firmware: only questions are sent", c == 1 and "does not have the live-draw firmware" in t and only_questions(s), repr(t))
    k = UsbKeyboard(PATCHED, main_version=0x0108); c, t, s = T.run(k, "", args=("--short",)); ok("unknown main chip: only questions are sent", c == 1 and only_questions(s), repr(t))
if __name__ == "__main__": T.TOOL, what, *a = sys.argv[1:]; dict(show=lambda t, *o: show(int(t), *o), player=lambda t, *o: show(int(t), *(o or [None]), args=("--short", "--player"), least=6), refuse=refuse)[what](*a)
