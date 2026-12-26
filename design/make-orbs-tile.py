# Draws Orbs' home-screen tile (ios/BeeKingdom/Assets.xcassets/TileOrbs.imageset/tile.png): a
# 3 x 3 x 3 block of small cubes seen at an angle on a night-blue ground, with a glowing red or
# blue orb inside some of them, three reds in a line. Run: python3 design/make-orbs-tile.py
from PIL import Image, ImageDraw, ImageFilter, ImageChops
import math, os

S = 1024
img = Image.new("RGB", (S, S))
d = ImageDraw.Draw(img)
top, bottom = (22, 30, 58), (6, 9, 20)
for y in range(S):
    t = y / S
    d.line([(0, y), (S, y)], fill=tuple(int(top[i] * (1 - t) + bottom[i] * t) for i in range(3)))

# the cube's spaces, turned and tilted, then flattened onto the tile
ay, ax = math.radians(32), math.radians(-24)
def see(x, y, z):
    x, z = x * math.cos(ay) + z * math.sin(ay), -x * math.sin(ay) + z * math.cos(ay)
    y, z = y * math.cos(ax) - z * math.sin(ax), y * math.sin(ax) + z * math.cos(ax)
    k = 9 / (9 - z)
    return (S / 2 + x * 178 * k, S / 2 - y * 178 * k, z)

R = range(-1, 2)
lines = ImageDraw.Draw(img)
E = (-1.5, -0.5, 0.5, 1.5)   # the small cubes' walls; the orbs sit between them
for a in E:
    for b in E:
        for p, q in (((-1.5, a, b), (1.5, a, b)), ((a, -1.5, b), (a, 1.5, b)), ((a, b, -1.5), (a, b, 1.5))):
            (x1, y1, _), (x2, y2, _) = see(*p), see(*q)
            lines.line([(x1, y1), (x2, y2)], fill=(52, 64, 94), width=3)

red, blue = (255, 60, 72), (70, 135, 255)
orbs = {(-1, 1, 1): red, (0, 0, 1): red, (1, -1, 1): red, (1, 1, -1): blue, (-1, -1, 0): blue, (0, 1, -1): blue, (1, 0, 0): blue, (-1, 0, -1): red}
glow = Image.new("RGB", (S, S))
g = ImageDraw.Draw(glow)
# the red line of three
(x1, y1, _), (x2, y2, _) = see(-1, 1, 1), see(1, -1, 1)
g.line([(x1, y1), (x2, y2)], fill=red, width=18)
for cell in sorted(orbs, key=lambda c: see(*c)[2]):
    x, y, z = see(*cell)
    r = 62 * 9 / (9 - z)
    g.ellipse([x - r, y - r, x + r, y + r], fill=orbs[cell])
img = ImageChops.add(img, glow.filter(ImageFilter.GaussianBlur(46)))
img = ImageChops.add(img, glow.filter(ImageFilter.GaussianBlur(14)))
core = Image.new("RGB", (S, S))
c = ImageDraw.Draw(core)
for cell in orbs:
    x, y, z = see(*cell)
    r = 34 * 9 / (9 - z)
    c.ellipse([x - r, y - r, x + r, y + r], fill=tuple(min(255, v + 150) for v in orbs[cell]))
img = ImageChops.add(img, core.filter(ImageFilter.GaussianBlur(16)))

out = os.path.join(os.path.dirname(__file__), "../ios/BeeKingdom/Assets.xcassets/TileOrbs.imageset/tile.png")
img.resize((512, 512), Image.LANCZOS).save(out)
print("wrote", os.path.normpath(out))
