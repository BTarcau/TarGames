# Draws Glass Points' home-screen tile (ios/BeeKingdom/Assets.xcassets/TileGlass.imageset/tile.png):
# a pale board with a few tinted glass pieces growing corner to corner from two home corners, each
# square bevelled like the real pieces. Run: python3 design/make-glass-tile.py
from PIL import Image, ImageDraw, ImageFilter
import os

S = 512 * 2
img = Image.new("RGB", (S, S))
d = ImageDraw.Draw(img)
top, bottom = (24, 120, 104), (10, 58, 74)  # deep sea-glass green, framed like the other tiles
for y in range(S):
    t = y / S
    d.line([(0, y), (S, y)], fill=tuple(int(top[i] * (1 - t) + bottom[i] * t) for i in range(3)))

N, cell = 8, 92
ox = oy = (S - N * cell) // 2
board = Image.new("RGBA", (S, S), (0, 0, 0, 0))
b = ImageDraw.Draw(board)
b.rounded_rectangle([ox - 14, oy - 14, ox + N * cell + 14, oy + N * cell + 14], radius=40, fill=(246, 244, 239, 255))
for i in range(N + 1):
    v = i * cell
    b.line([(ox, oy + v), (ox + N * cell, oy + v)], fill=(224, 219, 208, 255), width=3)
    b.line([(ox + v, oy), (ox + v, oy + N * cell)], fill=(224, 219, 208, 255), width=3)
shadow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
ImageDraw.Draw(shadow).rounded_rectangle([ox - 14, oy + 6, ox + N * cell + 14, oy + N * cell + 34], radius=40, fill=(20, 40, 80, 70))
shadow = shadow.filter(ImageFilter.GaussianBlur(18))
img.paste(shadow, (0, 0), shadow)
img.paste(board, (0, 0), board)

emerald, ruby, amber, sapphire = (20, 160, 110), (210, 51, 74), (224, 154, 18), (47, 99, 214)
pieces = [
    (emerald, [(0, 0), (1, 0), (0, 1), (0, 2)]),
    (emerald, [(1, 3), (2, 3), (2, 4), (3, 4)]),
    (ruby, [(7, 0), (6, 0), (7, 1), (6, 2), (5, 2)][:3]),
    (ruby, [(6, 2), (5, 2), (5, 3), (4, 3)]),
    (amber, [(0, 7), (1, 7), (2, 7), (0, 6)]),
    (amber, [(3, 6), (4, 6), (4, 5)]),
    (sapphire, [(7, 7), (7, 6), (6, 7)]),
    (sapphire, [(6, 5), (6, 4), (7, 4), (6, 3)]),
]

def square(layer, x, y, col, cells):
    # one square of a welded piece: it runs into its neighbours with no gap; the bevel goes only
    # round the piece's outside edge, with a faint seam where squares meet
    g = ImageDraw.Draw(layer)
    t, r, b, l = (x, y - 1) in cells, (x + 1, y) in cells, (x, y + 1) in cells, (x - 1, y) in cells
    X0, Y0 = ox + x * cell, oy + y * cell
    X1, Y1 = X0 + cell, Y0 + cell
    x0, y0 = X0 + (0 if l else 3), Y0 + (0 if t else 3)
    x1, y1 = X1 - (0 if r else 3), Y1 - (0 if b else 3)
    bev = 22
    fx0, fy0 = X0 + (0 if l else bev), Y0 + (0 if t else bev)
    fx1, fy1 = X1 - (0 if r else bev), Y1 - (0 if b else bev)
    light = tuple(min(255, int(c + (255 - c) * 0.55)) for c in col)
    deep = tuple(int(c * 0.62) for c in col)
    g.rectangle([x0, y0, x1, y1], fill=col + (205,))
    if not t: g.polygon([(x0, y0), (x1, y0), (fx1, fy0), (fx0, fy0)], fill=light + (215,))
    if not l: g.polygon([(x0, y0), (fx0, fy0), (fx0, fy1), (x0, y1)], fill=light + (215,))
    if not b: g.polygon([(x0, y1), (fx0, fy1), (fx1, fy1), (x1, y1)], fill=deep + (200,))
    if not r: g.polygon([(x1, y0), (x1, y1), (fx1, fy1), (fx1, fy0)], fill=deep + (200,))
    if not t:
        for k in range(int(fy1 - fy0)):
            a = 0.3 * (1 - k / (fy1 - fy0)) ** 2
            g.line([(fx0, fy0 + k), (fx1, fy0 + k)], fill=tuple(int(c + (255 - c) * a) for c in col) + (205,))
    seam = tuple(int(c * 0.8) for c in col) + (215,)
    if r: g.line([(X1, fy0), (X1, fy1)], fill=seam, width=2)
    if b: g.line([(fx0, Y1), (fx1, Y1)], fill=seam, width=2)

glass = Image.new("RGBA", (S, S), (0, 0, 0, 0))
for col, cells in pieces:
    for (x, y) in cells:
        square(glass, x, y, col, set(cells))
img.paste(glass, (0, 0), glass)

out = os.path.join(os.path.dirname(__file__), "..", "ios", "BeeKingdom", "Assets.xcassets", "TileGlass.imageset")
os.makedirs(out, exist_ok=True)
img.resize((512, 512), Image.LANCZOS).save(os.path.join(out, "tile.png"))
with open(os.path.join(out, "Contents.json"), "w") as f:
    f.write('{\n  "images" : [ { "filename" : "tile.png", "idiom" : "universal" } ],\n  "info" : { "author" : "xcode", "version" : 1 }\n}\n')
print("wrote", os.path.normpath(out))
