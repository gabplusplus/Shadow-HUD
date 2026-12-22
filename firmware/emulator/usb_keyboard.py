"""The whole keyboard as the Mac sees it over USB: 64-byte feature reports in and out, main chip 1.08 code, serial link,
screen chip (vendor bootloader or app). Survives power cuts and restarts. Nothing here opens a real USB device."""
import sys, pathlib; sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from updater import *
class Unplugged(Exception): pass
def _with_picture():
    s = Screen.boot(STOCK); p = art(random.Random(9)); [s.upload(i, p) or s.tick(60) for i in (1, 2, 3, 4, 5)]; return bytes(s.nor), p
PICTURES, PICTURE = _with_picture()                       # a used keyboard: the same picture saved in all five places
class UsbKeyboard:
    BYTES = 200                                           # serial bytes per millisecond
    SPEED = 60_000                                        # screen chip instructions per millisecond
    def __init__(k, image=VENDOR, main_version=0x0109, tick_ms=1, erase_ms=1500, program_ms=1, restart_ms=150):
        k.d = Device(image); k.d.nor = PICTURES; k.ver, k.tick_ms, k.erase_ms, k.program_ms, k.restart_ms = main_version, tick_ms, erase_ms, program_ms, restart_ms
        k.ms = 0; k.sent = []; k.plugged = True; k.frames = []; k.on_wire = k.on_reply = None; k.power()
    def power(k):                                         # plug in
        if hasattr(k, "mode") and k.mode != "update": k.d.nor = bytes(k.d.c.nor)
        k.m = Main.boot(); k.m.wr(0x20B74, 6)             # connected by cable
        k.m.hook(0x1026CE0, k._ep0); k.wire = b""; k.held = b""; k.busy = 0; k.plugged = True; k._restart()
    def unplug(k): k.plugged = False
    def _restart(k):
        """Screen chip reset. It hears nothing until its start-up code is done."""
        k.mode = k.d.power_on(); k.deaf = k.restart_ms + (k.erase_ms if k.mode == "update" else 0); k.held = b""
        if k.mode == "app": k.d.start_app()
        k.d.c.tx()
    def _ep0(k, c): k.reply = c.mem(c.r[1], c.r[2]); return 0
    # ---- what the Mac can do ----
    def set(k, pkt):
        if not k.plugged: raise Unplugged()
        assert len(pkt) == 64; k.sent.append(bytes(pkt)); k.m.put(0x21A8C, bytes(pkt)); k.m.call(0x10237FC)
    def get(k):
        """Runs the main chip's own report-read code (from 0x1026B1C to its return)."""
        if not k.plugged: raise Unplugged()
        k.reply = None; m = k.m; sp = 0x2FF00
        for i in range(5): m.wr(sp + 4 * i, 0, 4)
        m.wr(sp + 20, 0xFFFFFFF1, 4); m.r[13] = sp; m.r[15] = 0x1026B1C
        if m.run(200_000) != 0 or k.reply is None: raise Fault("report read did not finish")
        r = bytearray(k.reply)
        if r[0] == 0x80: r[1:3] = k.ver.to_bytes(2, "little")      # the keyboard here has 1.09; the emulated code is 1.08
        return bytes(r)
    def wait(k, ms):
        for _ in range(int(ms)): k._ms()
    # ---- one millisecond ----
    def _ms(k):
        k.ms += 1
        if not k.plugged: return
        if k.ms % k.tick_ms == 0:
            if k.busy: k.busy -= 1
            else:
                k.m.call(0x102523E); out = k.m.tx()
                if out:
                    k.frames.append((k.ms, out[3], len(out)))
                    if k.on_wire: out = k.on_wire(out)
                    k.wire += out; k.busy = len(out) // (k.BYTES * k.tick_ms)
        part, k.wire = k.wire[:k.BYTES], k.wire[k.BYTES:]
        if k.deaf: k.deaf -= 1; return                    # bytes sent now are lost
        c = k.d.c
        if k.mode == "dead": return
        if k.mode == "app":
            if part and 0x224FC + c.rd(0x2004C, 4) + len(part) > 0x30000: k.mode = "dead"; return     # hung: input ran over all memory
            if part: c.rx(part)
            if not c.get("in_irq"): L.m_irq(c.h, TICK)
            try: c.run(k.SPEED)
            except Fault: k.mode = "dead"; return         # crashed: nothing runs until the next power-on
                                                          # a repaint takes longer than a millisecond, as on the real chip
            if c.r[15] == 0x1014506: k.d.nor = bytes(c.nor); k._restart(); return
        else:
            k.held += part                                # the serial hardware holds a few bytes while flash is written
            if k.held and not getattr(k, "prog", 0):
                n = c.rd(0x20020, 4); c.put(0x20108 + n, k.held); c.wr(0x20020, n + len(k.held), 4); c.wr(0x201C0, 1); c.wr(0x201C1, 0); k.held = b""
            if getattr(k, "prog", 0): k.prog -= 1; return
            before = c.rd(0x201CE, 2); k.d.go = True; L.m_irq(c.h, 0x10009B6); c.run(20_000_000)
            if c.rd(0x201CE, 2) != before: k.prog = k.program_ms - 1
            if k.d.state == "reset": k._restart(); return
        r = c.tx()
        if r and k.on_reply: r = k.on_reply(r)
        if r: k.m.rx(r)
def usb(cmd, *params, tail=b""):
    p = bytearray(64); p[0] = cmd; p[1:1 + len(params)] = bytes(params); p[7] = 255 - (sum(p[:7]) & 255); p[8:8 + len(tail)] = tail; return bytes(p)
if __name__ == "__main__":
    k = UsbKeyboard(); k.wait(200)
    def ask(c, ms=100, **kw): k.set(usb(c, **kw)); k.wait(ms); return k.get()[:8].hex()
    print("80:", ask(0x80)); print("ad:", ask(0xAD)); print("b0 while app runs:", ask(0xB0)); print("ad again:", ask(0xAD)); print("mode", k.mode)
    k.set(usb(0x30, 0x55, 0xAA, 0x55, 0xAA)); k.wait(3000); print("mode", k.mode, "lights", k.m.lights); print("80:", ask(0x80)); print("b0:", ask(0xB0))
