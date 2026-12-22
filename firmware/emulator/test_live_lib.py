"""Helpers shared by the live-mode and update tests."""
import random, sys, time, pathlib; sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from link import *
MARK = bytes([1, 0]) + (4096).to_bytes(2, "little") + b"HUD1"
def ok(name, cond, extra=""):
    print(("ok    " if cond else "FAIL  ") + name, extra)
    if not cond: sys.exit(1)
def model(img, pg):
    """What a page must do to the screen, from the written format only (not from the patch code)."""
    pg = pg[:4096].ljust(4096, b"\0"); n = pg[6] | pg[7] << 8
    if pg[:2] != b"HL" or n > 4084 or check(pg[4:12 + n]) != (pg[2] | pg[3] << 8) or pg[4]: return img
    x, y, w, h = pg[8:12]
    if not w or not h or x + w > W or y + h > H: return img
    px = bytearray(); d = pg[12:12 + n]; i = 0; need = w * h
    while len(px) < need * 2 and i < n:
        c = d[i]; i += 1
        if c < 128:
            k = min(c + 1, need - len(px) // 2)
            if i + 2 * k > n: break
            px += d[i:i + 2 * k]; i += 2 * k
        else:
            k = min(c - 126, need - len(px) // 2)
            if i + 2 > n: break
            px += d[i:i + 2] * k; i += 2
    out = bytearray(img)
    for j in range(len(px) // 2): o = ((x + j // h) * H + y + j % h) * 2; out[o:o + 2] = px[2 * j:2 * j + 2]
    return bytes(out)
def live(s=None): s = s or Screen.boot(LIVE); s.events(); s.cmd(0x23, MARK); return s
def send(s, pg, slot=0, num=1, ticks=4): return s.cmd(0x21, bytes([slot, num]) + pg[:4096].ljust(4096, b"\0"), ticks)
def art(R):
    """A made-up HUD-like picture: flat panels, bars and text-sized specks."""
    img = [[0x1082] * H for _ in range(W)]
    for _ in range(R.randrange(3, 9)):
        x, y, w, h, c = R.randrange(W), R.randrange(H), R.randrange(4, W), R.randrange(3, 40), R.randrange(65536)
        for a in range(x, min(W, x + w)):
            for b in range(y, min(H, y + h)): img[a][b] = c
    for _ in range(600): img[R.randrange(W)][R.randrange(H)] = R.choice((0xFFFF, 0xAD55, 0x5ACB))
    return b"".join(v.to_bytes(2, "big") for col in img for v in col)
