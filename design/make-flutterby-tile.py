# Makes Flutterby's home-screen tile (ios/BeeKingdom/Assets.xcassets/TileFlutterby.imageset/tile.png)
# from design/flutterby/tile-painting.jpg, painted with the Canva image generator to match Bee
# Kingdom's old-print cards. The picture is cropped in on the butterfly, and its paper is brought to
# the beehive tile's. Run: python3 design/make-flutterby-tile.py
from PIL import Image
import numpy as np, os

here = os.path.dirname(os.path.abspath(__file__))
assets = os.path.join(here, "..", "ios", "BeeKingdom", "Assets.xcassets")

def paper(a):
    """The paper's color: the middle of what's light along the top edge."""
    top = a[: max(1, len(a) // 25)].reshape(-1, 3)
    return np.median(top[top.sum(axis=1) > 540], axis=0)

img = Image.open(os.path.join(here, "flutterby", "tile-painting.jpg")).convert("RGB")
S = img.width
x, y, side = (int(S * v) for v in (0.09, 0.02, 0.84))
a = np.asarray(img.crop((x, y, x + side, y + side)).resize((1024, 1024), Image.LANCZOS)).astype(np.float32)
bees = np.asarray(Image.open(os.path.join(assets, "TileBees.imageset", "tile.png")).convert("RGB")).astype(np.float32)
a = np.clip(a * (paper(bees) / paper(a)), 0, 255)
Image.fromarray(a.astype(np.uint8)).save(os.path.join(assets, "TileFlutterby.imageset", "tile.png"))
print("wrote the tile")
