# Cute cat faces at 32px. Hand-placed pixels, one base body, 12 face styles, 4 coats.
# Cute rules: big head, eyes set low and wide, highlight pixel, tiny mouth, blush.
from PIL import Image
BASE = [
 ".##..............##....",
 ".#p#............#p#....",
 ".#pp############pp#....",
 ".##################....",
 "####################...",
 "####################...",
 "####################...",
 "####################...",
 "####################...",
 "####################...",
 "###################s...",
 ".#################s....",
 "..################.....",
 "..################..ss.",
 "..################...s.",
 "..###############s...s.",
 "..###############s..s..",
 "..###############ssss..",
 "..#ww#######ww##s......",
]
COATS = {
 "orange": dict(body="#F59A3C", s="#D27A26", p="#FFB4A8", w="#FFE2C2", e="#2A1E1A", hi="#FFFFFF", blush="#FF8A72", m="#8A4A20", iris="#5FB86A"),
 "gray":   dict(body="#A29EB2", s="#827E96", p="#F2A9B8", w="#E6E2EE", e="#1E1B26", hi="#FFFFFF", blush="#F08FA8", m="#4C4858", iris="#6FB7E0"),
 "black":  dict(body="#38334A", s="#26222F", p="#C98AA0", w="#5A5470", e="#FFD86B", hi="#FFFFFF", blush="#B96A8A", m="#9A8CB8", iris="#FFD86B"),
 "cream":  dict(body="#F3E6CF", s="#D9C6A6", p="#F5A9A0", w="#FFF8EC", e="#2A2230", hi="#FFFFFF", blush="#F29C92", m="#8B7466", iris="#7BC8A4"),
}
# Each style: list of (dx,dy,key) for the LEFT eye from its anchor; mirrored for the right.
def mirror(px, w): return [(w-1-x, y, k) for x, y, k in px]
def blk(w, h, k="e"): return [(x, y, k) for y in range(h) for x in range(w)]
def with_hi(px, pts): d={(x,y):k for x,y,k in px}; [d.__setitem__(p,"hi") for p in pts]; return [(x,y,k) for (x,y),k in d.items()]
W_MOUTH = [(0,0,"m"),(2,0,"m"),(4,0,"m"),(1,1,"m"),(3,1,"m")]   # ω
NOSE = [(0,0,"p"),(1,0,"p")]
STYLES = {
 # name: (eye pixels, eye width, eye top row, inset from edge, mouth pixels, mouth row, blush)
 "Button eyes":     (with_hi(blk(2,2),[(0,0)]), 2, 6, 4, NOSE, 9, False),
 "Tall beans":      (with_hi(blk(2,3),[(0,0)]), 2, 5, 4, NOSE, 9, False),
 "Tiny dots":       (blk(1,1), 1, 7, 5, NOSE, 8, True),
 "Happy arcs":      ([(0,1,"e"),(1,0,"e"),(2,1,"e")], 3, 7, 3, W_MOUTH, 9, True),
 "Sleepy curves":   ([(0,0,"e"),(1,1,"e"),(2,1,"e"),(3,0,"e")], 4, 7, 2, [], 0, True),
 "Sparkle eyes":    (with_hi(blk(3,3),[(0,0),(2,2)]), 3, 5, 3, NOSE, 9, True),
 "Dots and ω":      (blk(1,1), 1, 6, 5, W_MOUTH, 8, False),
 "Buttons, ω, blush": (with_hi(blk(2,2),[(0,0)]), 2, 6, 4, W_MOUTH, 9, True),
 "Low and wide":    (with_hi(blk(2,2),[(0,0)]), 2, 8, 3, [], 0, False),
 "Green irises":    ([(0,0,"iris"),(1,0,"hi"),(0,1,"e"),(1,1,"e"),(0,2,"iris"),(1,2,"iris")], 2, 5, 4, NOSE, 9, True),
 "Squint > <":      ([(0,0,"e"),(1,1,"e"),(0,2,"e")], 2, 6, 4, W_MOUTH, 9, True),
 "Big saucers":     (with_hi([(x,y,"e") for y in range(4) for x in range(4) if (x,y) not in [(0,0),(3,0),(0,3),(3,3)]],[(1,1)]), 4, 5, 2, NOSE, 9, False),
}
HEAD_W = 20
def hexrgb(h): h=h.lstrip("#"); return tuple(int(h[i:i+2],16) for i in (0,2,4))+(255,)
def render(style, coat):
    eye, ew, top, inset, mouth, mrow, blush = STYLES[style]; c = COATS[coat]
    g = [list(r) for r in BASE]
    def put(x,y,k):
        if 0<=y<len(g) and 0<=x<len(g[0]): g[y][x]=k
    for x,y,k in eye: put(inset+x, top+y, k)
    for x,y,k in mirror(eye, ew): put(HEAD_W-inset-ew+x, top+y, k)
    if mouth:
        mw = max(x for x,_,_ in mouth)+1
        for x,y,k in mouth: put((HEAD_W-mw)//2+x, mrow+y, k)
    if blush:
        by = top + (2 if top < 7 else 1) + (1 if ew>=3 else 0)
        by = min(by, 9)
        for x in (1,2): put(x, by, "blush"); put(HEAD_W-1-x, by, "blush")
    key = {"#":c["body"],"s":c["s"],"p":c["p"],"w":c["w"],"e":c["e"],"hi":c["hi"],"blush":c["blush"],"m":c["m"],"iris":c["iris"]}
    im = Image.new("RGBA",(len(g[0]),len(g)),(0,0,0,0)); px = im.load()
    for y,row in enumerate(g):
        for x,k in enumerate(row):
            if k != ".": px[x,y] = hexrgb(key[k])
    # black coat: dark mouth/nose read poorly, keep; eyes already light
    return im
if __name__ == "__main__":
    import os
    S = 12; names = list(STYLES); coats = list(COATS)
    cw, ch = 23*S+24, 19*S+40
    sheet = Image.new("RGBA",(cw*len(coats)+24, ch*len(names)+24),(31,30,29,255))
    for i,n in enumerate(names):
        for j,co in enumerate(coats):
            im = render(n,co); slug = n.lower().replace(" ","-").replace(",","").replace(">","").replace("<","").replace("ω","w").strip("-")
            im.save(f"px/{slug}--{co}.png")
            big = im.resize((im.width*S, im.height*S), Image.NEAREST)
            sheet.alpha_composite(big,(24+j*cw, 24+i*ch))
    sheet.convert("RGB").save("sheet.png")
    print("ok", len(os.listdir("px")))
