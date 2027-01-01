# Draws Beeline's home-screen tile (ios/BeeKingdom/Assets.xcassets/TileBeeline.imageset/tile.png):
# a cross of paper tiles on old-print paper, with the same shapes and colors as the game's
# (BeelineArt.swift). Run: python3 design/make-beeline-tile.py
from PIL import Image, ImageDraw, ImageFilter
from math import cos, sin, pi
import os

S = 512 * 4
INK, PAPER = (58, 48, 32), (252, 247, 234)
RED, ORANGE, YELLOW, GREEN, BLUE, PURPLE = (196, 38, 46), (245, 138, 31), (247, 213, 29), (44, 138, 62), (69, 166, 229), (106, 44, 154)

img = Image.new("RGB", (S, S), (233, 195, 92))
d = ImageDraw.Draw(img)
# honeycomb ground
R = S / 9
for row in range(-1, 9):
    for col in range(-1, 8):
        cx, cy = (col + (row % 2) / 2) * R * 3 ** 0.5, row * R * 1.5
        d.polygon([(cx + R * 0.93 * cos(k * pi / 3 - pi / 2), cy + R * 0.93 * sin(k * pi / 3 - pi / 2)) for k in range(6)], fill=(238, 205, 112))

def curve(a, b, c, e, n=40):
    return [tuple((1 - t) ** 3 * a[i] + 3 * (1 - t) ** 2 * t * b[i] + 3 * (1 - t) * t * t * c[i] + t ** 3 * e[i] for i in (0, 1)) for t in (k / n for k in range(n + 1))]
def circle(x, y, r): return [(x + r * cos(k * pi / 36), y + r * sin(k * pi / 36)) for k in range(72)]

def parts(shape):
    if shape == "comb": return [[(50 + 44 * cos(k * pi / 3 - pi / 2), 50 + 44 * sin(k * pi / 3 - pi / 2)) for k in range(6)]]
    if shape == "drop": return [curve((50, 4), (42, 24), (20, 42), (20, 64)) + curve((20, 64), (20, 83), (34, 95), (50, 95)) + curve((50, 95), (66, 95), (80, 83), (80, 64)) + curve((80, 64), (80, 42), (58, 24), (50, 4))]
    if shape == "daisy": return [circle(50 + 27 * cos(k * 2 * pi / 5 - pi / 2), 51 + 27 * sin(k * 2 * pi / 5 - pi / 2), 19) for k in range(5)] + [circle(50, 51, 18)]
    if shape == "sun": return [[(50 + (48, 23)[k % 2] * cos(k * pi / 8 - pi / 2), 50 + (48, 23)[k % 2] * sin(k * pi / 8 - pi / 2)) for k in range(16)]]
    if shape == "butterfly":
        out = []
        for s in (1, -1):
            at = lambda x, y: (50 + s * x, y)
            out.append(curve(at(2, 50), at(8, 24), at(30, 6), at(46, 14)) + curve(at(46, 14), at(54, 40), at(34, 58), at(2, 54)))
            out.append(curve(at(2, 50), at(32, 48), at(46, 72), at(31, 88)) + curve(at(31, 88), at(18, 98), at(6, 82), at(2, 62)))
        return out

def tile(cx, cy, size, shape, color):
    global img, d
    x, y = cx - size / 2, cy - size / 2
    sh = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    ImageDraw.Draw(sh).rounded_rectangle([x, y + size * 0.05, x + size, y + size * 1.05], radius=size * 0.16, fill=(70, 45, 5, 120))
    sh = sh.filter(ImageFilter.GaussianBlur(size * 0.04))
    img.paste(sh, (0, 0), sh)
    d = ImageDraw.Draw(img)
    d.rounded_rectangle([x, y, x + size, y + size], radius=size * 0.16, fill=PAPER, outline=(185, 166, 126), width=int(size * 0.015))
    pad = size * 0.13; u = (size - 2 * pad) / 100
    at = lambda p: (x + pad + p[0] * u, y + pad + p[1] * u)
    ps = [[at(q) for q in p] for p in parts(shape)]
    for p in ps:
        d.line(p + [p[0], p[1]], fill=INK, width=int(9 * u), joint="curve")
        for q in p: d.ellipse([q[0] - 4.5 * u, q[1] - 4.5 * u, q[0] + 4.5 * u, q[1] + 4.5 * u], fill=INK)
    for p in ps: d.polygon(p, fill=color)
    if shape == "daisy":
        for r, c in ((14.5, INK), (9, PAPER)): d.polygon([at(q) for q in circle(50, 51, r)], fill=c)
    if shape == "butterfly":
        d.rounded_rectangle([*at((45.5, 30)), *at((54.5, 80))], radius=4.5 * u, fill=INK)
        for s in (1, -1): d.line([at(q) for q in curve((50, 33), (50 + s * 2, 21), (50 + s * 6, 13), (50 + s * 13, 9))], fill=INK, width=int(4 * u), joint="curve")

size = S * 0.27; step = S * 0.28; c = S / 2
for dx, dy, shape, color in [(-1, 0, "comb", BLUE), (0, 0, "daisy", BLUE), (1, 0, "drop", BLUE), (0, -1, "daisy", RED), (0, 1, "daisy", PURPLE), (1, 1, "butterfly", PURPLE), (-1, -1, "sun", RED)]:
    tile(c + dx * step, c + dy * step, size, shape, color)

out = os.path.join(os.path.dirname(__file__), "../ios/BeeKingdom/Assets.xcassets/TileBeeline.imageset")
os.makedirs(out, exist_ok=True)
img.resize((512, 512), Image.LANCZOS).save(os.path.join(out, "tile.png"))
