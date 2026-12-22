#!/usr/bin/env python3
"""Glass Points' wood: the dark, polished cherry board and the light maple table it sits on.

Writes ios/BeeKingdom/Assets.xcassets/WoodCherry.imageset/wood.jpg and WoodMaple.imageset/wood.jpg
(cherry 2048 square, maple 1536 × 3072 to fit a phone screen, so the grain stays fine) with their Contents.json. Made from smooth
noise, so they're our own; run again to change them.
"""
import json, os
import numpy as np
from PIL import Image, ImageFilter

N = 2048


def wood(seed, dark, light, lines, line_depth, tone_range):
    rng = np.random.default_rng(seed)

    def smooth_noise(cells_x, cells_y):
        """Random values on a coarse grid, smoothly scaled up to N x N."""
        g = rng.random((cells_y, cells_x))
        img = Image.fromarray((g * 255).astype(np.uint8)).resize((N, N), Image.BICUBIC)
        return np.asarray(img, dtype=np.float32) / 255

    y, x = np.mgrid[0:N, 0:N].astype(np.float32)
    # long, gently wandering growth lines across the wood
    warp = smooth_noise(3, 8) * 70 + smooth_noise(10, 30) * 10 + smooth_noise(24, 90) * 2.5
    phase = (y + warp) / N * 2 * np.pi * lines + smooth_noise(5, 4) * 9
    rings = (np.sin(phase) + 1) / 2
    rings = rings ** (1.5 + smooth_noise(6, 12) * 5)    # some lines crisp, some soft
    rings *= 0.35 + smooth_noise(8, 10) * 0.8           # and they fade in and out
    # fine fibres: noise stretched along the grain
    fib = rng.random((N, N // 24)).astype(np.float32)
    fib = Image.fromarray((fib * 255).astype(np.uint8)).resize((N, N), Image.BICUBIC).filter(ImageFilter.GaussianBlur(0.8))
    fib = np.asarray(fib, dtype=np.float32) / 255
    # broad changes of tone, like a few boards glued up
    tone = smooth_noise(2, 4)

    dark, light = np.array(dark, np.float32), np.array(light, np.float32)
    t = 0.5 + (tone - 0.5) * tone_range + (fib - 0.5) * 0.3
    col = dark + (light - dark) * np.clip(t, 0, 1)[..., None]
    col = col * (1 - np.clip(rings, 0, 1)[..., None] * line_depth)
    return Image.fromarray(np.clip(col, 0, 255).astype(np.uint8), "RGB")


def save(img, name):
    out = f"ios/BeeKingdom/Assets.xcassets/{name}.imageset"
    os.makedirs(out, exist_ok=True)
    img.save(f"{out}/wood.jpg", quality=86)
    json.dump({"images": [{"filename": "wood.jpg", "idiom": "universal"}],
               "info": {"author": "xcode", "version": 1}}, open(f"{out}/Contents.json", "w"), indent=2)
    print("wrote", out)


# the board: dark cherry
save(wood(7, dark=(0x30, 0x0e, 0x0c), light=(0x78, 0x2c, 0x24), lines=95, line_depth=0.26, tone_range=0.45), "WoodCherry")


def maple(seed=11, W=1536, H=3072):
    """Light bird's-eye maple, grain running down the screen: fine wavy lines, soft cross-figure
    and scattered little 'eyes', in a pale peach a shade lighter than the real wood."""
    rng = np.random.default_rng(seed)

    def noise(cx, cy):
        g = rng.random((cy, cx))
        img = Image.fromarray((g * 255).astype(np.uint8)).resize((W, H), Image.BICUBIC)
        return np.asarray(img, dtype=np.float32) / 255

    y, x = np.mgrid[0:H, 0:W].astype(np.float32)
    warp = noise(6, 4) * 60 + noise(16, 10) * 16 + noise(60, 30) * 3
    phase = (x + warp) / W * 2 * np.pi * 44 + noise(7, 5) * 5
    lines = ((np.sin(phase) + 1) / 2) ** (5 + noise(8, 6) * 14)
    lines *= 0.25 + noise(12, 16) * 0.9
    # the shimmering cross-figure of maple: soft bands across the grain
    figure = (np.sin((y + noise(5, 9) * 120) / H * 2 * np.pi * 70) + 1) / 2
    figure = Image.fromarray((figure * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(6))
    figure = np.asarray(figure, dtype=np.float32) / 255
    fib = rng.random((H // 20, W)).astype(np.float32)
    fib = Image.fromarray((fib * 255).astype(np.uint8)).resize((W, H), Image.BICUBIC).filter(ImageFilter.GaussianBlur(0.8))
    fib = np.asarray(fib, dtype=np.float32) / 255
    tone = noise(3, 5)

    dark, light = np.array((0xe2, 0xab, 0x7c), np.float32), np.array((0xf8, 0xdc, 0xbc), np.float32)
    t = 0.55 + (tone - 0.5) * 0.4 + (fib - 0.5) * 0.18 + (figure - 0.5) * 0.16
    col = dark + (light - dark) * np.clip(t, 0, 1)[..., None]
    warm = np.array((0xc4, 0x78, 0x46), np.float32)   # the grain lines and eyes: warm, not grey
    col = col + (warm - col) * (np.clip(lines, 0, 1)[..., None] * 0.42)

    # bird's eyes: small dark crescents with a pale heart, scattered unevenly
    eyes = Image.new("L", (W, H), 0)
    hearts = Image.new("L", (W, H), 0)
    from PIL import ImageDraw
    de, dh = ImageDraw.Draw(eyes), ImageDraw.Draw(hearts)
    density = noise(4, 6)
    for _ in range(1400):
        ex, ey = rng.integers(0, W), rng.integers(0, H)
        if rng.random() > density[ey, ex] ** 1.5: continue
        r = rng.uniform(4, 8)
        de.ellipse((ex - r, ey - r * 1.3, ex + r, ey + r * 1.3), fill=255)
        hx, hy = ex - r * 0.25, ey - r * 0.3
        dh.ellipse((hx - r * 0.4, hy - r * 0.5, hx + r * 0.4, hy + r * 0.5), fill=255)
    eyes = np.asarray(eyes.filter(ImageFilter.GaussianBlur(3)), dtype=np.float32) / 255
    hearts = np.asarray(hearts.filter(ImageFilter.GaussianBlur(2)), dtype=np.float32) / 255
    col = col + (warm - col) * eyes[..., None] * 0.3
    col = col + (np.array((0xfb, 0xe6, 0xcc), np.float32) - col) * hearts[..., None] * 0.35
    return Image.fromarray(np.clip(col, 0, 255).astype(np.uint8), "RGB")


# the table under everything: light bird's-eye maple
save(maple(), "WoodMaple")
