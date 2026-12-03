"""Whiten the paper in the Bee Kingdom meadow paintings.

Each Canva painting comes on slightly different cream paper. This finds the paper color
along each painting's border and scales the red, green and blue channels so that paper
becomes white. On the card the painting is then multiplied onto one shared paper color,
so every card has the same faded-yellow paper from edge to edge.

Safe to run again: a painting whose paper is already white is left as it is.

    python3 design/whiten-paper.py              # every painting in bees/art/meadows
    python3 design/whiten-paper.py 13-lilac-bush.jpg
"""
import sys
from pathlib import Path

import numpy as np
from PIL import Image

FOLDER = Path(__file__).resolve().parent.parent / "bees" / "art" / "meadows"
BAND = 0.04  # outer 4% of each side is sampled for the paper color


def paper_color(a):
    h, w, _ = a.shape
    bh, bw = max(1, int(h * BAND)), max(1, int(w * BAND))
    border = np.concatenate([
        a[:bh].reshape(-1, 3), a[-bh:].reshape(-1, 3),
        a[:, :bw].reshape(-1, 3), a[:, -bw:].reshape(-1, 3),
    ])
    light = border[border.sum(axis=1) > 600]  # skip any stem or leaf that reaches the edge
    if len(light) < 50:
        light = border
    return np.median(light, axis=0)


def whiten(path):
    img = Image.open(path).convert("RGB")
    a = np.asarray(img).astype(np.float32)
    paper = paper_color(a)
    scale = 255.0 / np.maximum(paper, 1)
    if np.all(np.abs(scale - 1) < 0.01):
        return f"{path.name}: already white"
    out = np.clip(a * scale, 0, 255).astype(np.uint8)
    Image.fromarray(out).save(path, quality=84, optimize=True)
    return f"{path.name}: paper #{''.join(f'{int(v):02x}' for v in paper)} -> white"


if __name__ == "__main__":
    names = sys.argv[1:]
    files = [FOLDER / n for n in names] if names else sorted(FOLDER.glob("*.jpg"))
    for f in files:
        print(whiten(f))
