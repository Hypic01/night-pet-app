# The picked cat (D1 32px, D2 Tiny dots) with every frame the desktop pet needs,
# in 10 coat colors x 4 patterns (D4: coat is a user setting).
import os
from PIL import Image
from draw import BASE
COATS = {  # body, shade, ear pink, white, eye, blush, mouth
 "orange":    ("F59A3C","D27A26","FFB4A8","FFF3E6","2A1E1A","FF8A72","8A4A20"),
 "cream":     ("F3E6CF","D9C6A6","F5A9A0","FFFFFF","2A2230","F29C92","8B7466"),
 "white":     ("F7F5F2","D8D4CE","F5A9B4","FFFFFF","2A2230","F7A8B0","9A8F8A"),
 "gray":      ("A29EB2","827E96","F2A9B8","F4F2F8","1E1B26","F08FA8","4C4858"),
 "blue":      ("7E92AE","627592","E9A1B4","E8EEF6","1C2230","E58FA8","3E4860"),
 "black":     ("38334A","26222F","C98AA0","F1EEF6","FFD86B","B96A8A","9A8CB8"),
 "chocolate": ("7A4E36","5E3A27","E7A08E","F5E9DF","1E1410","E08A78","3A2418"),
 "mint":      ("9FDCC3","7DBFA6","F4A7B9","FFFFFF","1D2B26","F19AAE","3E6658"),
 "lavender":  ("BCA7E8","9C86CC","F4A9C8","FFFFFF","221A33","EE9CC0","5A4A80"),
 "pink":      ("F6B3C8","DD92AB","FF8FAE","FFFFFF","2E1A22","FF7F9F","8A4660"),
}
PATTERNS = ["socks", "solid", "tuxedo", "tabby"]
FRAMES = ["idle","walk1","walk2","blink","sleep","happy","held","dizzy","squash","yawn"]
EYES = [(5, 7), (14, 7)]
def base_grid(pattern):
    g = [list(r) for r in BASE]
    for x, y in EYES: g[y][x] = "e"
    g[8][9] = g[8][10] = "p"                                  # nose
    for x in (1, 2, 17, 18): g[8][x] = "b"                    # blush
    if pattern == "solid":
        g[18] = ["#" if c == "w" else c for c in g[18]]
    if pattern == "tuxedo":                                   # white bib on the chest
        for y, xs in {12: range(8, 12), 13: range(7, 13), 14: range(7, 13), 15: range(7, 13), 16: range(8, 12)}.items():
            for x in xs: g[y][x] = "w"
    if pattern == "tabby":                                    # forehead M and side stripes
        for x, y in [(7,4),(9,4),(10,4),(12,4),(9,5),(10,5),(2,13),(3,13),(2,15),(3,15),(14,13),(15,13),(14,15),(15,15)]:
            g[y][x] = "s"
        g[18] = ["#" if c == "w" else c for c in g[18]]
    return g
def closed_eyes(g):
    for (x, y), dx in zip(EYES, (-1, 1)): g[y][x] = g[y][x + dx] = "e"
def apply(g, f):
    if f in ("blink", "sleep", "yawn", "squash"): closed_eyes(g)
    if f == "walk1":
        for x in range(2, 6): g[18][x] = "."
    if f == "walk2":
        for x in range(12, 16): g[18][x] = "."
    if f == "happy":                                          # ^ ^
        for x, y in EYES: g[y][x] = "#"; g[y][x-1] = g[y-1][x] = g[y][x+1] = "e"
    if f == "held":                                           # surprised, mouth open, legs dangling
        for x, y in EYES: g[y-1][x] = "e"
        g[10][9] = g[10][10] = "m"
        g += [list("." * 23), list("." * 23)]
        for x in (3, 4, 12, 13): g[18][x] = "#"; g[19][x] = "#"; g[20][x] = "w"
    if f == "dizzy":                                          # x x
        for x, y in EYES:
            g[y][x] = "#"
            for dx, dy in [(-1,-1),(1,-1),(0,0),(-1,1),(1,1)]: g[y+dy][x+dx] = "e"
        g[10][8] = g[10][11] = "m"; g[9][9] = g[9][10] = "#"
    if f == "yawn":
        g[9][9] = g[9][10] = "m"; g[10][9] = g[10][10] = "p"
    if f == "squash":                                         # landing: shorter and wider
        del g[14]; del g[12]
        for row in g: row.insert(9, row[9]); row.insert(9, row[9])
    return g
def paint(g, coat):
    body, s, p, w, e, b, m = COATS[coat]
    key = {"#": body, "s": s, "p": p, "w": w, "e": e, "b": b, "m": m}
    im = Image.new("RGBA", (len(g[0]), len(g)), (0, 0, 0, 0)); px = im.load()
    for y, row in enumerate(g):
        for x, k in enumerate(row):
            if k != ".": h = key[k]; px[x, y] = (int(h[:2], 16), int(h[2:4], 16), int(h[4:], 16), 255)
    return im
if __name__ == "__main__":
    out = "../preview/assets/cat"; os.makedirs(out, exist_ok=True)
    for coat in COATS:
        for pat in PATTERNS:
            for f in FRAMES:
                im = paint(apply(base_grid(pat), f), coat)
                im.save(f"{out}/{coat}-{pat}.png" if f == "idle" else f"{out}/{coat}-{pat}-{f}.png")
    # review sheets: all frames for orange socks, and all coats x patterns idle
    S = 8
    a = Image.new("RGBA", (len(FRAMES) * (25*S+16) + 16, 21*S + 32), (31,30,29,255))
    for i, f in enumerate(FRAMES):
        im = paint(apply(base_grid("tuxedo"), f), "black"); a.alpha_composite(im.resize((im.width*S, im.height*S), Image.NEAREST), (16 + i*(25*S+16), 16))
    a.convert("RGB").save("cat-frames.png")
    S = 5
    b = Image.new("RGBA", (len(COATS) * (23*S+12) + 12, len(PATTERNS) * (19*S+12) + 12), (31,30,29,255))
    for i, coat in enumerate(COATS):
        for j, pat in enumerate(PATTERNS):
            im = paint(apply(base_grid(pat), "idle"), coat); b.alpha_composite(im.resize((im.width*S, im.height*S), Image.NEAREST), (12 + i*(23*S+12), 12 + j*(19*S+12)))
    b.convert("RGB").save("cat-coats.png")
    print(len(os.listdir(out)), "files")
