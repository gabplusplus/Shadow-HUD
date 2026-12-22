"""Python side of the emulator in m0.c. Runs firmware files offline; it cannot reach the keyboard."""
import ctypes, pathlib, subprocess, struct, tempfile, hashlib
HERE = pathlib.Path(__file__).resolve().parent
def _lib():
    src = HERE / "m0.c"; tag = hashlib.sha256(src.read_bytes()).hexdigest()[:16]
    so = pathlib.Path(tempfile.gettempdir()) / f"shadowx_m0_{tag}.dylib"
    if not so.exists(): subprocess.run(["clang", "-O2", "-shared", "-o", str(so), str(src)], check=True)
    L = ctypes.CDLL(str(so)); P = ctypes.c_void_p; u32, u64 = ctypes.c_uint32, ctypes.c_uint64
    L.m_new.restype = L.m_clone.restype = P; L.m_clone.argtypes = L.m_free.argtypes = [P]
    for n in "flash ram io nor brk ev tx fb regs".split(): f = getattr(L, "m_" + n); f.restype = P; f.argtypes = [P]
    L.m_get.restype = u64; L.m_get.argtypes = [P, ctypes.c_int]; L.m_set.argtypes = [P, ctypes.c_int, u64]
    L.m_run.argtypes = [P, u64, u64, ctypes.c_int]; L.m_irq.argtypes = [P, u32]
    return L
L = _lib(); BASE = 0x01000200
class Fault(Exception): pass
G = dict(count=0, cycles=1, nev=2, ntx=3, lcd_bytes=4, lcd_hash=5, io_hash=6, fault=7, fault_addr=8, rom_calls=9, last_rom=10, oob=11, min_sp=12, in_irq=13, next_irq=14)
S = dict(irq_handler=0, irq_period=1, next_irq=2, idle_pc=3, idle_flag=4, clear_events=5, clear_tx=6, clear_lcd=7, spi_cost=8, cycles=9, min_sp=10, fault=11, uart_cost=12)
class Chip:
    def __init__(s, image=None, h=None):
        s.h = h or L.m_new(); s.hooks = {}; s._views()
        if image: s.flash[0x200:0x200 + len(image)] = image
        L.m_set(s.h, S["clear_lcd"], 0)
    def _views(s):
        v = lambda n, size: memoryview((ctypes.c_uint8 * size).from_address(getattr(L, "m_" + n)(s.h))).cast("B")
        s.flash, s.ram, s.io, s.nor, s.brk = v("flash", 0x60000), v("ram", 0x10000), v("io", 0x40000), v("nor", 0x800000), v("brk", 0x30000)
        s.r = (ctypes.c_uint32 * 16).from_address(L.m_regs(s.h)); s._fb = v("fb", 131072)
    def __del__(s):
        if s.h: L.m_free(s.h); s.h = None
    def clone(s): c = Chip(h=L.m_clone(s.h)); c.hooks = dict(s.hooks); return c
    def get(s, k): return L.m_get(s.h, G[k])
    def set(s, k, v=0): L.m_set(s.h, S[k], v)
    def hook(s, pc, fn): s.hooks[pc] = fn; s.brk[(pc - 0x01000000) >> 1] = 1
    def unhook(s, pc): s.hooks.pop(pc, None); s.brk[(pc - 0x01000000) >> 1] = 0
    def rd(s, a, n=1): return int.from_bytes(s.mem(a, n), "little")
    def wr(s, a, v, n=1): s.put(a, (v & (1 << 8 * n) - 1).to_bytes(n, "little"))
    def mem(s, a, n):
        if 0x20000 <= a < 0x30000: return bytes(s.ram[a - 0x20000:a - 0x20000 + n])
        if 0xc0000 <= a < 0x100000: return bytes(s.io[a - 0xc0000:a - 0xc0000 + n])
        return bytes(s.flash[a - 0x01000000:a - 0x01000000 + n])
    def put(s, a, b):
        if 0x20000 <= a < 0x30000: s.ram[a - 0x20000:a - 0x20000 + len(b)] = b
        elif 0xc0000 <= a < 0x100000: s.io[a - 0xc0000:a - 0xc0000 + len(b)] = b
        else: s.flash[a - 0x01000000:a - 0x01000000 + len(b)] = b
    def run(s, limit=50_000_000, cycles=0):
        """Run until return (0), instruction limit (2) or cycle target (4). A hook returning a value acts as the
        called function's return value; returning None continues with the original instruction; "stop" stops."""
        skip = 0
        while True:
            k = L.m_run(s.h, limit, cycles, skip); skip = 0
            if k == 1:
                x = s.hooks[s.r[15]](s)
                if x == "stop": return "stop"
                if x is None: skip = 1
                else: s.r[0] = x & 0xffffffff; s.r[15] = s.r[14] & ~1
            elif k == 3: raise Fault(f"fault {s.get('fault')} address {s.get('fault_addr'):#x} pc {s.r[15]:#x} lr {s.r[14]:#x}")
            else: return k
    def call(s, a, *args, sp=0x2fff0, limit=50_000_000):
        s.r[13] = sp
        for i, x in enumerate(args): s.r[i] = x
        s.r[14] = 0xfffffff1; s.r[15] = a & ~1
        if s.run(limit) != 0: raise Fault(f"did not return, pc {s.r[15]:#x}")
        return s.r[0]
    def events(s, clear=True):
        n = s.get("nev"); raw = ctypes.string_at(L.m_ev(s.h), 12 * n) if n else b""
        if clear: s.set("clear_events")
        return [({1: "erase", 2: "prog", 3: "read"}[t], a, l) for t, a, l in struct.iter_unpack("<3I", raw)]
    def tx(s):
        n = s.get("ntx"); b = ctypes.string_at(L.m_tx(s.h), n) if n else b""; s.set("clear_tx"); return b
    def screen(s):
        """What the LCD shows: 96x160 big-endian RGB565, column by column (same order as uploads)."""
        out = bytearray()
        for x in range(96):
            o = ((x + 0x12) * 256 + 1) * 2; col = bytes(s._fb[o:o + 320]); b = bytearray(320); b[0::2] = col[1::2]; b[1::2] = col[0::2]; out += b
        return bytes(out)
