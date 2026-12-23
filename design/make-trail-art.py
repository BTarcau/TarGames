# Makes Trail's pictures (ios/BeeKingdom/Assets.xcassets) from the paintings in design/trail, which
# came from the Canva image generator, painted to match Bee Kingdom:
#   TrailGround  the fall ground behind every Trail screen     TileTrail  the home-screen tile
#   TrailSoil    the board                                     TrailTwig  a wall
#   TrailWorm    the earthworm, head at the right, cut out of its white paper and evened to one
#                thickness all along; TrailWormArt (TrailLook.swift) bends it and tapers its ends
# Run: python3 design/make-trail-art.py
from PIL import Image
import os

here = os.path.dirname(os.path.abspath(__file__))
assets = os.path.join(here, "..", "ios", "BeeKingdom", "Assets.xcassets")

def painting(name):
    return Image.open(os.path.join(here, "trail", name + "-painting.jpg")).convert("RGB")

def save(img, name, file, **how):
    out = os.path.join(assets, name + ".imageset")
    os.makedirs(out, exist_ok=True)
    img.save(os.path.join(out, file), **how)
    with open(os.path.join(out, "Contents.json"), "w") as f:
        f.write('{\n  "images" : [ { "filename" : "%s", "idiom" : "universal" } ],\n  "info" : { "author" : "xcode", "version" : 1 }\n}\n' % file)

def straighten(img, tall, trim):
    """Each column of a long thin thing on white, stretched to the same height, without its ends."""
    dark = img.convert("L").point(lambda v: 255 if v < 215 else 0)
    x0, _, x1, _ = dark.getbbox()
    spans = {}
    for x in range(x0 + trim, x1 - trim):
        box = dark.crop((x, 0, x + 1, img.height)).getbbox()
        if box: spans[x] = (box[1], box[3])
    out = Image.new("RGB", (len(spans), tall))
    xs = sorted(spans)
    for i, x in enumerate(xs):
        # an average over the neighbours, so the edge doesn't jitter
        near = [spans[n] for n in range(x - 6, x + 7) if n in spans]
        top = sum(a for a, _ in near) / len(near) + 1
        low = sum(b for _, b in near) / len(near) - 1
        out.paste(img.transform((1, tall), Image.EXTENT, (x, top, x + 1, low), Image.BICUBIC), (i, 0))
    return out

save(painting("tile").resize((1024, 1024), Image.LANCZOS), "TileTrail", "tile.png")
save(painting("ground"), "TrailGround", "ground.jpg", quality=85)
save(painting("soil").crop((20, 20, 1060, 1060)), "TrailSoil", "soil.jpg", quality=88)
save(straighten(painting("worm"), 112, 16), "TrailWorm", "worm.png")

twig = straighten(painting("twig"), 60, 6)
twig = twig.resize((420, 60), Image.LANCZOS)
mask = Image.new("L", (1680, 240), 0)
from PIL import ImageDraw
ImageDraw.Draw(mask).rounded_rectangle((0, 0, 1679, 239), 90, fill=255)
twig.putalpha(mask.resize((420, 60), Image.LANCZOS))
save(twig, "TrailTwig", "twig.png")
print("wrote Trail's pictures")
