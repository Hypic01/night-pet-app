# The picked cat on its picked body (D1 32px, D2 Tiny dots, D5 Bean on stubs),
# every frame the desktop pet needs, in 10 coats x 4 patterns (D4).
# Sleep frames use the Pixel Core pose (D17).
import os, sys
from PIL import Image
sys.path.insert(0, "../faces")
from pet import COATS, PATTERNS          # body, shade, ear pink, white, eye, blush, mouth
BODY = dict(bw=16, bh=7, legs=2, hw=11, hh=9)
W, H = 40, 28
SLEEP_ART = [
    "......................",
    "......................",
    "......................",
    "......................",
    "......................",
    ".............#.....#..",
    ".............#p...p#..",
    "............#########.",
    "............#########.",
    "......#####s#########.",
    "...########s#ee###ee#.",
    "..#########s#b##p##b#.",
    ".##########s#########.",
    ".##########s#########.",
    ".###################..",
    ".#sssssssssssss####...",
    ".#################....",
    "..###############.....",
    "..#ssssssssssss#......",
]
FRAMES = {
 "idle": {}, "breathe": dict(bh=8),
 "walk1": dict(lift={"nb", "ff"}), "walk2": dict(lift={"fb", "nf"}),
 "blink": dict(eyes="closed"),
 "sleep": {}, "sleep2": {},            # Pixel Core sleep pose (D17)
 "happy": dict(eyes="happy"),
 "held": dict(legs=4, tail="hang", eyes="surprised", mouth="open"),
 "dizzy": dict(eyes="x", mouth="wavy", blush=False),
 "squash": dict(legs=1, bw=18, bh=6, eyes="closed"),
 "yawn": dict(eyes="closed", mouth="yawn"),
 "pethead": dict(eyes="happy", sink=4),   # head pressed down under your hand
 "purr": dict(eyes="closed", bh=8),      # eyes shut, body puffed while you stroke its back
}

def sleep_art(frame, pattern):
    g = [list(row) for row in SLEEP_ART]
    if pattern == "tuxedo":
        for y in range(13, 18):
            for x in (15, 16, 17):
                if g[y][x] == "#":
                    g[y][x] = "w"
    if pattern == "tabby":
        for x in (14, 16, 18):
            g[8][x] = "s"
        for x, rows in ((3, (10, 11)), (6, (9, 10)), (9, (9, 10))):
            for y in rows:
                if g[y][x] == "#":
                    g[y][x] = "s"
    if frame == "sleep2":  # lift the upper rows and repeat row 13 for the breath in
        g = g[1:14] + [g[13][:]] + g[14:]
    return g

def draw(f, pattern):
    g = [["."] * W for _ in range(H)]
    if f in ("sleep", "sleep2"):
        for y, row in enumerate(sleep_art(f, pattern), start=9):
            g[y][7:29] = row
        return g

    o = {**BODY, **FRAMES[f]}
    BW, BH, L, HW, HH = o["bw"], o["bh"], o["legs"], o["hw"], o["hh"]
    def put(x, y, k):
        if 0 <= x < W and 0 <= y < H: g[y][x] = k
    def get(x, y): return g[y][x] if 0 <= x < W and 0 <= y < H else "."
    def rect(x0, y0, w, h, rnd=1):
        for y in range(y0, y0 + h):
            for x in range(x0, x0 + w):
                if min(x - x0, x0 + w - 1 - x) + min(y - y0, y0 + h - 1 - y) >= rnd: put(x, y, "#")
    ground = H - 1; bottom = ground - L; top = bottom - BH + 1; bx0 = 8
    # legs: far pair in shade, near pair in body color, walk lifts one diagonal pair
    lift = o.get("lift", set())
    for name, x, k in [("fb", bx0 + 3, "s"), ("ff", bx0 + BW - 4, "s"), ("nb", bx0 + 1, "#"), ("nf", bx0 + BW - 6, "#")]:
        h = L - (1 if name in lift else 0)
        for y in range(bottom + 1, bottom + 1 + h): put(x, y, k); put(x + 1, y, k)
        if h and k == "#" and pattern in ("socks", "tuxedo"): put(x, bottom + h, "w"); put(x + 1, bottom + h, "w")
    # tail
    tx = bx0
    if o.get("tail", "up") == "up":
        for y in range(top - 5, top + 2): put(tx, y, "#"); put(tx + 1, y, "#")
        put(tx - 1, top - 5, "#")
        if pattern == "tabby":
            for y in (top - 4, top - 2): put(tx, y, "s"); put(tx + 1, y, "s")
    else:  # hanging down while held
        for y in range(top + 1, bottom + 4): put(tx - 1, y, "#"); put(tx, y, "#")
        put(tx + 1, bottom + 4, "#")
    rect(bx0, top, BW, BH)
    for x in range(bx0 + 2, bx0 + BW - 2): put(x, bottom, "s")       # belly
    hx0 = bx0 + BW - HW + 3; hy0 = top - HH + o.get("sink", 3)
    rect(hx0, hy0, HW, HH)
    for ex, d in [(hx0 + 1, 1), (hx0 + HW - 2, -1)]:                # ears
        put(ex, hy0 - 1, "#"); put(ex, hy0 - 2, "#"); put(ex + d, hy0 - 1, "p")
    cx = hx0 + HW // 2
    if pattern == "tuxedo":                                          # white bib
        for y in range(hy0 + HH - 2, bottom):
            for x in (cx - 1, cx, cx + 1):
                if get(x, y) == "#": put(x, y, "w")
    if pattern == "tabby":                                           # back stripes and forehead mark
        for x in (bx0 + 3, bx0 + 6, bx0 + 9):
            for y in (top, top + 1):
                if get(x, y) == "#": put(x, y, "s")
        for x in (cx - 2, cx, cx + 2): put(x, hy0 + 1, "s")
    # face
    ey = hy0 + HH // 2; exl, exr = hx0 + 3, hx0 + HW - 4
    eyes = o.get("eyes", "dot")
    for x, d in [(exl, -1), (exr, 1)]:
        if eyes == "dot": put(x, ey, "e")
        elif eyes == "closed": put(x, ey, "e"); put(x + d, ey, "e")
        elif eyes == "happy": put(x - 1, ey, "e"); put(x, ey - 1, "e"); put(x + 1, ey, "e")
        elif eyes == "surprised": put(x, ey - 1, "e"); put(x, ey, "e")
        elif eyes == "x":
            for dx, dy in [(-1, -1), (1, -1), (0, 0), (-1, 1), (1, 1)]: put(x + dx, ey + dy, "e")
    put(cx, ey + 1, "p")
    if o.get("blush", True): put(hx0 + 1, ey + 1, "b"); put(hx0 + HW - 2, ey + 1, "b")
    m = o.get("mouth")
    if m == "open": put(cx, ey + 2, "m")
    if m == "yawn": put(cx - 1, ey + 2, "m"); put(cx, ey + 2, "p"); put(cx + 1, ey + 2, "m"); put(cx, ey + 3, "m")
    if m == "wavy": put(cx - 1, ey + 3, "m"); put(cx, ey + 2, "m"); put(cx + 1, ey + 3, "m")
    return g
def paint(g, coat):
    body, s, p, w, e, b, m = COATS[coat]; key = {"#": body, "s": s, "p": p, "w": w, "e": e, "b": b, "m": m}
    im = Image.new("RGBA", (W, H), (0, 0, 0, 0)); px = im.load()
    for y in range(H):
        for x in range(W):
            k = g[y][x]
            if k != ".": h = key[k]; px[x, y] = (int(h[:2], 16), int(h[2:4], 16), int(h[4:], 16), 255)
    return im
if __name__ == "__main__":
    out = "../preview/assets/cat2"; os.makedirs(out, exist_ok=True)
    # one crop box for every frame so they line up (ground stays the bottom row)
    box = None
    for f in FRAMES:
        for pat in PATTERNS:
            b = paint(draw(f, pat), "orange").getbbox()
            box = b if box is None else (min(box[0], b[0]), min(box[1], b[1]), max(box[2], b[2]), max(box[3], b[3]))
    assert box == (7, 9, 29, 28), box
    for coat in COATS:
        for pat in PATTERNS:
            for f in FRAMES:
                im = paint(draw(f, pat), coat)
                im.crop(box).save(f"{out}/{coat}-{pat}.png" if f == "idle" else f"{out}/{coat}-{pat}-{f}.png")
                if f in ("idle", "sleep"): im.crop(im.getbbox()).save(f"{out}/{coat}-{pat}-{'icon' if f == 'idle' else 'iconsleep'}.png")
    S = 8; fs = list(FRAMES); bw, bh = box[2] - box[0], box[3] - box[1]
    sheet = Image.new("RGBA", (len(fs) * (bw * S + 12) + 12, 2 * (bh * S + 12) + 12), (31, 30, 29, 255))
    for j, (coat, pat) in enumerate([("orange", "socks"), ("black", "tuxedo")]):
        for i, f in enumerate(fs):
            im = paint(draw(f, pat), coat).crop(box)
            sheet.alpha_composite(im.resize((bw * S, bh * S), Image.NEAREST), (12 + i * (bw * S + 12), 12 + j * (bh * S + 12)))
    sheet.convert("RGB").save("frames-sheet.png")
    S = 5; sheet = Image.new("RGBA", (len(COATS) * (bw * S + 8) + 8, len(PATTERNS) * (bh * S + 8) + 8), (31, 30, 29, 255))
    for i, coat in enumerate(COATS):
        for j, pat in enumerate(PATTERNS):
            im = paint(draw("idle", pat), coat).crop(box)
            sheet.alpha_composite(im.resize((bw * S, bh * S), Image.NEAREST), (8 + i * (bw * S + 8), 8 + j * (bh * S + 8)))
    sheet.convert("RGB").save("coats-sheet.png")
    print("box", box, "size", bw, bh, "files", len(os.listdir(out)))
