#!/usr/bin/env python3
"""Build the live-draw screen firmware. Works on files only: it never talks to the keyboard.

    python3 -I build.py            writes out/screen_v107_live.bin
"""
import hashlib, pathlib, struct, subprocess, sys, tempfile

HERE   = pathlib.Path(__file__).resolve().parent
VENDOR = HERE / "vendor/screen_v107.bin"
SOURCE = HERE / "patch/live_draw.s"
OUTPUT = HERE / "out/screen_v107_live.bin"
VENDOR_SHA256 = "5dae12b5c7303d94bd3d99a20aaf01b37edc22eeef6b790a58ea96deaaa0e3a1"

LOAD  = 0x01000200          # address of byte 0 of the image
APP   = 0x10000             # the app starts here; everything before it is the bootloader
LIMIT = 0x50000             # the bootloader erases this much from APP
CHUNK = 64                  # the bootloader receives the app in 64-byte pieces

# address, vendor bytes that must be there, routine that replaces them
HOOKS = [
    (0x010147DC, "734c6069", "hook_page"),      # ldr r4,=... ; ldr r0,[r4,#0x14]
    (0x01011A7C, "3e484030", "hook_progress"),  # ldr r0,=... ; adds r0,#0x40
    (0x0101274E, "90490120", "hook_finish"),    # ldr r1,=... ; movs r0,#1
]
# address, vendor bytes, new bytes. The version reply says 0.48 instead of 1.07: the Mac app can tell the patch is there, and
# the vendor app sees something older than 1.07 and offers the original again. Changed in place, so no new code runs for it.
EDITS = [
    (0x01012856, "07230b714871", "482008714b71"),
    # movs r3,#7 ; strb r3,[r1,#4] ; strb r0,[r1,#5]   ->   movs r0,#0x48 ; strb r0,[r1,#4] ; strb r3,[r1,#5]   (r3 is 0 here)
]

# The updater's checksum adds up bytes and does not count chunks: a lost 64-byte chunk of zeros would go unnoticed, everything
# after it would sit in the wrong place, and the screen would start that. So no chunk of the new image is all zeros: each one
# gets a single harmless mark, and any lost chunk makes the updater refuse the image and stay in update mode.
def mark(at):
    """Where to put the mark in the all-zero chunk that starts at this address, and its value."""
    if at < 0x01010400: return at, 0x01                                             # filler between two pieces of code, never read
    if 0x0101505C <= at < 0x01016BC8: return at + 1, 0x01                           # colour picture: black becomes blue 1 of 31
    if 0x0101942F <= at < 0x010195AF: return at + (0x0101942F + 3 - at) % 4, 0x01   # row 32 of a 30-row picture, never drawn
    if 0x0101B947 <= at < 0x0101C0C7: return at + (0x0101B947 - at) % 20, 0x80      # logo: one dot in the top row
    fail(f"all-zero chunk at {at:#x}")
def marks(image): return [mark(LOAD + o) for o in range(APP, len(image), CHUNK) if not any(image[o:o + CHUNK])]

def fail(msg): sys.exit("build failed: " + msg)

def bl(at, to):
    """Thumb BL instruction at address `at` calling address `to`."""
    d = to - (at + 4)
    if d & 1 or not -(1 << 24) <= d < 1 << 24: fail(f"call from {at:#x} to {to:#x} out of range")
    s, i1, i2 = d >> 24 & 1, d >> 23 & 1, d >> 22 & 1
    return struct.pack("<HH", 0xF000 | s << 10 | d >> 12 & 0x3FF,
                       0xD000 | (1 - (i1 ^ s)) << 13 | (1 - (i2 ^ s)) << 11 | d >> 1 & 0x7FF)

def assemble():
    """Return (code bytes, {symbol: offset}, [(offset, target offset)] calls still to be encoded)."""
    with tempfile.TemporaryDirectory() as t:
        obj = pathlib.Path(t) / "p.o"
        r = subprocess.run(["clang", "--target=thumbv6m-none-eabi", "-c", str(SOURCE), "-o", str(obj)],
                           capture_output=True, text=True)
        if r.returncode: fail(r.stderr)
        e = obj.read_bytes()
    shoff, = struct.unpack_from("<I", e, 32); entsize, count, names = struct.unpack_from("<HHH", e, 46)
    sec = [struct.unpack_from("<10I", e, shoff + i * entsize) for i in range(count)]
    data = lambda s: e[s[4]:s[4] + s[5]]
    text_at = lambda tab, off: tab[off:tab.index(b"\0", off)].decode()
    name = lambda s: text_at(data(sec[names]), s[0])
    by = {name(s): s for s in sec}
    text, tnum = data(by[".text"]), sec.index(by[".text"])
    for n in (".data", ".bss"):
        if n in by and by[n][5]: fail(f"unexpected {n} section")
    strtab, raw = data(by[".strtab"]), data(by[".symtab"])
    syms = [struct.unpack_from("<IIIBBH", raw, i) for i in range(0, len(raw), 16)]
    table = {text_at(strtab, s[0]): s[1] & ~1 for s in syms if s[5] == tnum and s[0]}
    calls = []
    for n, s in by.items():
        if not n.startswith(".rel") or not s[5]: continue
        if n != ".rel.text": continue
        for i in range(0, s[5], 8):
            off, info = struct.unpack_from("<II", e, s[4] + i); sym = syms[info >> 8]
            if info & 255 != 10 or sym[5] != tnum: fail(f"relocation type {info & 255} at {off:#x}")
            calls.append((off, sym[1] & ~1))
    return bytearray(text), table, calls

def build(vendor):
    if hashlib.sha256(vendor).hexdigest() != VENDOR_SHA256: fail("vendor/screen_v107.bin is not the 1.07 image")
    code, sym, calls = assemble()
    out = bytearray(vendor); out += b"\xff" * (-len(out) % 16)
    start = LOAD + len(out)
    if start & 3: fail("patch is not word aligned")
    for off, to in calls: code[off:off + 4] = bl(start + off, start + to)
    out += code
    out += b"\xff" * (-(len(out) - APP) % CHUNK)
    if len(out) - APP > LIMIT: fail("image too large")
    for at, expect, name in HOOKS:
        o = at - LOAD
        if vendor[o:o + 4].hex() != expect: fail(f"vendor code at {at:#x} is {vendor[o:o+4].hex()}")
        out[o:o + 4] = bl(at, start + sym[name])
    for at, old, new in EDITS:
        o, n = at - LOAD, len(old) // 2
        if vendor[o:o + n].hex() != old: fail(f"vendor code at {at:#x} is {vendor[o:o + n].hex()}")
        out[o:o + n] = bytes.fromhex(new)
    for at, value in marks(out): out[at - LOAD] = value
    if marks(out): fail("all-zero chunk left")
    if out[:APP] != vendor[:APP]: fail("bootloader changed")
    return bytes(out), start, len(code), {k: start + v for k, v in sym.items() if k.startswith("hook_")}

if __name__ == "__main__":
    vendor = VENDOR.read_bytes(); out, start, size, hooks = build(vendor)
    OUTPUT.parent.mkdir(exist_ok=True); OUTPUT.write_bytes(out)
    diff = [i for i in range(len(vendor)) if vendor[i] != out[i]]
    print(f"{OUTPUT.relative_to(HERE)}: {len(out)} bytes (vendor {len(vendor)})")
    print(f"  sha256   {hashlib.sha256(out).hexdigest()}")
    print(f"  app sum  {sum(out[APP:]) & 0xffffffff:#010x} over {(len(out) - APP) // CHUNK} chunks")
    print(f"  patch    {size} bytes at {start:#x}")
    print(f"  changed vendor bytes: {len(diff)}, at " + ", ".join(sorted({hex(LOAD + (i & ~1)) for i in diff})))
    for k, v in hooks.items(): print(f"  {k:14} {v:#x}")
