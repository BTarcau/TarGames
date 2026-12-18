# Draws Brick Smash's home-screen tile (ios/BeeKingdom/Assets.xcassets/TileSmash.imageset/tile.png):
# a night-blue field with rows of bricks, a ball with a trail and the paddle, in the flat style of
# the other TarGames tiles. Run: python3 design/make-smash-tile.py
from PIL import Image, ImageDraw, ImageFilter
import os

S = 512 * 2  # draw at twice the size, then scale down for smooth edges
img = Image.new("RGB", (S, S))
d = ImageDraw.Draw(img)
# background: diagonal deep-blue gradient
top, bottom = (40, 56, 140), (16, 22, 64)
for y in range(S):
    t = y / S
    d.line([(0, y), (S, y)], fill=tuple(int(top[i] * (1 - t) + bottom[i] * t) for i in range(3)))

colors = [(240, 68, 75), (247, 134, 42), (248, 201, 51), (53, 196, 106), (34, 195, 217)]
cols, bw, bh, gap = 6, 128, 56, 12
left = (S - (cols * bw + (cols - 1) * gap)) // 2
y0 = 170
missing = {(2, 3), (3, 1), (3, 4), (4, 2), (4, 3), (4, 0)}
for r, c0 in enumerate(colors):
    for c in range(cols):
        if (r, c) in missing:
            continue
        x, y = left + c * (bw + gap), y0 + r * (bh + gap)
        lighter = tuple(min(255, int(v + (255 - v) * 0.3)) for v in c0)
        d.rounded_rectangle([x, y, x + bw, y + bh], radius=12, fill=c0)
        d.rounded_rectangle([x + 8, y + 6, x + bw - 8, y + 16], radius=5, fill=lighter)

# ball trail and ball
bx, by = 560, 640
glow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
g = ImageDraw.Draw(glow)
for k in range(10):
    t = (k + 1) / 10
    tx, ty = bx - (10 - k) * 26, by + (10 - k) * 30
    rad = 10 + 16 * t
    g.ellipse([tx - rad, ty - rad, tx + rad, ty + rad], fill=(255, 255, 255, int(40 + 90 * t)))
g.ellipse([bx - 70, by - 70, bx + 70, by + 70], fill=(190, 212, 255, 90))
glow = glow.filter(ImageFilter.GaussianBlur(10))
img.paste(glow, (0, 0), glow)
d = ImageDraw.Draw(img)
d.ellipse([bx - 30, by - 30, bx + 30, by + 30], fill=(255, 255, 255))

# paddle
px, py, pw, ph = 330, 870, 300, 40
d.rounded_rectangle([px - 6, py - 6, px + pw + 6, py + ph + 6], radius=26, fill=(110, 130, 235))
d.rounded_rectangle([px, py, px + pw, py + ph], radius=20, fill=(238, 242, 255))

out = os.path.join(os.path.dirname(__file__), "..", "ios", "BeeKingdom", "Assets.xcassets", "TileSmash.imageset", "tile.png")
img.resize((512, 512), Image.LANCZOS).save(out)
print("wrote", os.path.normpath(out))
