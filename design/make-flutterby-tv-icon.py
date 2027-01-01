#!/usr/bin/env python3
"""Makes the Apple TV icon and top shelf picture from design/flutterby/tile-painting.jpg:
the paper at the back and the painted butterfly and flowers floating over it.
Run from anywhere: python3 design/make-flutterby-tv-icon.py (needs Pillow and numpy)."""
import json, pathlib, shutil
import numpy as np
from PIL import Image

root = pathlib.Path(__file__).resolve().parent.parent
art = Image.open(root / "design/flutterby/tile-painting.jpg").convert("RGB")
out = root / "ios/FlutterbyTV/Assets.xcassets/App Icon.brandassets"
info = {"info": {"author": "xcode", "version": 1}}
px = np.asarray(art).astype(float)
paper = np.median(px[20:200, 400:640].reshape(-1, 3), axis=0)
# how far each point is from bare paper says how solid it is
solid = np.clip((np.abs(px - paper).max(axis=2) - 22) / 45, 0, 1)
cut = Image.fromarray(np.dstack([px, solid * 255]).astype("uint8"), "RGBA")

def back(w, h):
    y, x = np.mgrid[0:h, 0:w]
    edge = np.hypot((x / w - .5) * 1.2, (y / h - .5) * 1.2)[..., None]
    return Image.fromarray(np.clip(paper * (1.02 - 0.16 * edge ** 2), 0, 255).astype("uint8"), "RGB")

def front(w, h, box, high):
    """The painting's `box`, `high` of the height tall, in the middle."""
    piece = cut.crop(box)
    k = h * high / piece.height
    piece = piece.resize((round(piece.width * k), round(piece.height * k)), Image.LANCZOS)
    im = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    im.paste(piece, ((w - piece.width) // 2, (h - piece.height) // 2))
    return im

def write(path, data):
    path.mkdir(parents=True, exist_ok=True)
    (path / "Contents.json").write_text(json.dumps({**data, **info}, indent=2) + "\n")

def images(path, pics):
    write(path, {"images": [{"filename": f"{s}x.png", "idiom": "tv", "scale": f"{s}x"} for s in pics]})
    for s, im in pics.items(): im.save(path / f"{s}x.png")

if out.exists(): shutil.rmtree(out)
butterfly = (150, 20, 1260, 800)
def icon(name, w, h, scales):
    stack = out / f"{name}.imagestack"
    write(stack, {"layers": [{"filename": "Front.imagestacklayer"}, {"filename": "Back.imagestacklayer"}]})
    for layer, make in (("Front", lambda a, b: front(a, b, butterfly, .9)), ("Back", back)):
        write(stack / f"{layer}.imagestacklayer", {})
        images(stack / f"{layer}.imagestacklayer/Content.imageset", {s: make(w * s, h * s) for s in scales})
icon("App Icon", 400, 240, (1, 2))
icon("App Icon - App Store", 1280, 768, (1,))
for name, w in (("Top Shelf Image", 1920), ("Top Shelf Image Wide", 2320)):
    def shelf(s, w=w):
        im = back(w * s, 720 * s); f = front(w * s, 720 * s, (150, 0, 1260, 1000), 1); im.paste(f, (0, 0), f); return im
    images(out / f"{name}.imageset", {1: shelf(1), 2: shelf(2)})
write(out, {"assets": [
    {"filename": "App Icon - App Store.imagestack", "idiom": "tv", "role": "primary-app-icon", "size": "1280x768"},
    {"filename": "App Icon.imagestack", "idiom": "tv", "role": "primary-app-icon", "size": "400x240"},
    {"filename": "Top Shelf Image Wide.imageset", "idiom": "tv", "role": "top-shelf-image-wide", "size": "2320x720"},
    {"filename": "Top Shelf Image.imageset", "idiom": "tv", "role": "top-shelf-image", "size": "1920x720"}]})
write(out.parent, {})
