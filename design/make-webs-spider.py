# Makes Webs' in-game pictures from the two paintings in design/webs (Canva image generator):
#   WebsSpider    the garden spider, cut out of its white paper so it sits on light or dark screens
#   WebsPainting  the web and lavender, for the Webs home screen
# Run: python3 design/make-webs-spider.py
from PIL import Image, ImageChops
import os, shutil

here = os.path.dirname(os.path.abspath(__file__))
assets = os.path.join(here, "..", "ios", "BeeKingdom", "Assets.xcassets")

def imageset(name, file):
    out = os.path.join(assets, name + ".imageset")
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "Contents.json"), "w") as f:
        f.write('{\n  "images" : [ { "filename" : "%s", "idiom" : "universal" } ],\n  "info" : { "author" : "xcode", "version" : 1 }\n}\n' % file)
    return os.path.join(out, file)

img = Image.open(os.path.join(here, "webs", "spider-painting.jpg")).convert("RGB")
# how far each pixel is from white is how solid it is; then take the white back out of its color
r, g, b = img.split()
low = ImageChops.darker(ImageChops.darker(r, g), b)
alpha = low.point(lambda v: 0 if v > 244 else min(255, int((244 - v) * 6)))
px, al = img.load(), alpha.load()
for y in range(img.height):
    for x in range(img.width):
        a = al[x, y]
        if 0 < a < 255:
            px[x, y] = tuple(max(0, min(255, int((c - (255 - a)) * 255 / a))) for c in px[x, y])
img.putalpha(alpha)
x0, y0, x1, y1 = alpha.point(lambda v: 255 if v > 60 else 0).getbbox()
side = max(x1 - x0, y1 - y0) + 8
cx, cy = (x0 + x1) // 2, (y0 + y1) // 2
img = img.crop((cx - side // 2, cy - side // 2, cx + side // 2, cy + side // 2)).resize((360, 360), Image.LANCZOS)
img.save(imageset("WebsSpider", "spider.png"))
shutil.copy(os.path.join(here, "webs", "tile-painting.jpg"), imageset("WebsPainting", "painting.jpg"))
print("wrote WebsSpider and WebsPainting")
