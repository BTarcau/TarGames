# Draws Flutterby's home-screen tile (ios/BeeKingdom/Assets.xcassets/TileFlutterby.imageset/tile.png):
# the butterfly on a big paper tile, with other tiles round it, the same shapes and colors as the game's
# (FlutterbyArt.swift). Run: python3 design/make-flutterby-tile.py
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
    if shape == "bee": return [[(48 + 40 * cos(k * pi / 36), 63 + 25 * sin(k * pi / 36)) for k in range(72)]]
    if shape == "spider": return [[(50 + 26 * cos(k * pi / 36), 65 + 28 * sin(k * pi / 36)) for k in range(72)], circle(50, 30.5, 15)]
    if shape == "sun":
        ray = lambda a: [(50 + o * cos(a) - w * sin(a), 50 + o * sin(a) + w * cos(a)) for o, w in ((49, 0), (33.5, 8), (33.5, -8))]
        return [circle(50, 50, 24)] + [ray(k * pi / 4) for k in range(8)]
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
    if shape == "bee":
        d.polygon([at(q) for q in ((84, 56), (99, 63), (84, 70))], fill=INK)
        for wx, wy, w, h, deg in ((66, 26, 25, 44, 38), (45, 23, 27, 46, 4)):
            a = deg * pi / 180
            for grow, c in ((4.5, INK), (0, PAPER)):
                d.polygon([at((wx + (w / 2 + grow) * cos(k * pi / 36) * cos(a) - (h / 2 + grow) * sin(k * pi / 36) * sin(a), wy + (w / 2 + grow) * cos(k * pi / 36) * sin(a) + (h / 2 + grow) * sin(k * pi / 36) * cos(a))) for k in range(72)], fill=c)
    if shape == "spider":
        for s in (1, -1):
            for leg in (((12, 42), (33, 24), (31, 4)), ((18, 48), (42, 38), (48, 20)), ((20, 62), (43, 62), (48, 80)), ((16, 74), (36, 80), (36, 97))):
                pts = [at((50 + s * q[0], q[1])) for q in leg]
                d.line(pts, fill=INK, width=int(6.5 * u), joint="curve")
                d.ellipse([pts[2][0] - 3.2 * u, pts[2][1] - 3.2 * u, pts[2][0] + 3.2 * u, pts[2][1] + 3.2 * u], fill=INK)
    for p in ps:
        d.line(p + [p[0], p[1]], fill=INK, width=int(9 * u), joint="curve")
        for q in p: d.ellipse([q[0] - 4.5 * u, q[1] - 4.5 * u, q[0] + 4.5 * u, q[1] + 4.5 * u], fill=INK)
    for p in ps: d.polygon(p, fill=color)
    if shape == "bee":
        for x0, x1 in ((44, 54), (64, 74)):
            edge = lambda x: 25 * (1 - ((x - 48) / 40) ** 2) ** 0.5
            xs = [x0 + k for k in range(x1 - x0 + 1)]
            d.polygon([at((x, 63 - edge(x))) for x in xs] + [at((x, 63 + edge(x))) for x in reversed(xs)], fill=INK)
        d.ellipse([*at((19, 53)), *at((29, 64))], fill=INK)
    if shape == "spider":
        for ex in (41, 52): d.ellipse([*at((ex, 23)), *at((ex + 7.5, 30.5))], fill=INK)
    if shape == "butterfly":
        d.rounded_rectangle([*at((45.5, 30)), *at((54.5, 80))], radius=int(4.2 * u), fill=INK)
        for s in (1, -1): d.line([at(q) for q in curve((50, 33), (50 + s * 2, 21), (50 + s * 6, 13), (50 + s * 13, 9))], fill=INK, width=int(4 * u), joint="curve")

c = S / 2; small = S * 0.25; step = S * 0.385
for dx, dy, shape, color in [(-1, 0, "spider", ORANGE), (1, 0, "bee", ORANGE), (0, -1, "butterfly", BLUE), (0, 1, "butterfly", PURPLE), (-1, -1, "sun", RED), (1, 1, "comb", GREEN)]:
    tile(c + dx * step, c + dy * step, small, shape, color)
tile(c, c, S * 0.5, "butterfly", ORANGE)

out = os.path.join(os.path.dirname(__file__), "../ios/BeeKingdom/Assets.xcassets/TileFlutterby.imageset")
os.makedirs(out, exist_ok=True)
img.resize((512, 512), Image.LANCZOS).save(os.path.join(out, "tile.png"))
