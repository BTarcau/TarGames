"""Draw the Game Center achievement image for Bee Kingdom (design/gamecenter/achievement.png):
the honey hexagon badge from the Awards tab, with a bee, on the app's ivory paper. 1024x1024.

    python3 design/make-achievement-badge.py
"""
import math
from pathlib import Path
from PIL import Image, ImageDraw

S = 4  # supersample
W = 1024 * S
paper, honey, line, inner, ink = "#faf3e2", "#e9c35c", "#a57d24", "#f6dc8e", "#3a3020"
img = Image.new("RGB", (W, W), paper)
d = ImageDraw.Draw(img)
c = W / 2

def hexagon(r):
    return [(c + r * math.cos(math.radians(60 * i - 90)), c + r * math.sin(math.radians(60 * i - 90))) for i in range(6)]

d.polygon(hexagon(W * 0.44), fill=line)
d.polygon(hexagon(W * 0.415), fill=honey)
d.line(hexagon(W * 0.34) + [hexagon(W * 0.34)[0]], fill=inner, width=int(W * 0.012), joint="curve")

# a round striped bee, facing up
bw, bh = W * 0.15, W * 0.21
cy = c + W * 0.02
for side in (-1, 1):  # wings
    wx = c + side * W * 0.085
    d.ellipse([wx - W * 0.075, cy - W * 0.17, wx + W * 0.075, cy - W * 0.02], fill="#fffaf0", outline=line, width=int(W * 0.006))
body = [c - bw / 2, cy - bh / 2, c + bw / 2, cy + bh / 2]
mask = Image.new("L", (W, W), 0)
ImageDraw.Draw(mask).ellipse(body, fill=255)
stripes = Image.new("RGB", (W, W), "#f2b632")
sd = ImageDraw.Draw(stripes)
for k in range(3):
    y = cy - bh * 0.18 + k * bh * 0.2
    sd.rectangle([0, y, W, y + bh * 0.09], fill=ink)
img.paste(stripes, (0, 0), mask)
d.ellipse(body, outline=ink, width=int(W * 0.008))
hr = W * 0.05
d.ellipse([c - hr, cy - bh / 2 - hr * 1.5, c + hr, cy - bh / 2 + hr * 0.5], fill=ink)

out = Path(__file__).resolve().parent / "gamecenter" / "achievement.png"
img.resize((1024, 1024), Image.LANCZOS).save(out)
print("wrote", out)
