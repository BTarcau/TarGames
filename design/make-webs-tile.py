# Makes Webs' home-screen tile (ios/BeeKingdom/Assets.xcassets/TileWebs.imageset/tile.png) from
# design/webs/tile-painting.jpg, painted with the Canva image generator to match Bee Kingdom's
# beehive. The web's fine lines fade at tile size, so they're darkened a little and the picture is
# cropped a touch. Run: python3 design/make-webs-tile.py
from PIL import Image, ImageFilter
import os

here = os.path.dirname(os.path.abspath(__file__))
img = Image.open(os.path.join(here, "webs", "tile-painting.jpg")).convert("RGB")
S = img.width
m = int(S * 0.03)
img = img.crop((m, m, S - m, S - m))
# deepen everything darker than the paper around it, which is the ink and the web
fine = img.filter(ImageFilter.MinFilter(3))
img = Image.blend(img, fine, 0.6).resize((1024, 1024), Image.LANCZOS)

out = os.path.join(here, "..", "ios", "BeeKingdom", "Assets.xcassets", "TileWebs.imageset")
os.makedirs(out, exist_ok=True)
img.save(os.path.join(out, "tile.png"))
with open(os.path.join(out, "Contents.json"), "w") as f:
    f.write('{\n  "images" : [ { "filename" : "tile.png", "idiom" : "universal" } ],\n  "info" : { "author" : "xcode", "version" : 1 }\n}\n')
print("wrote", os.path.normpath(out))
