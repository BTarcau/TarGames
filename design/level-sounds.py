#!/usr/bin/env python3
"""Evens out the loudness of Bee Kingdom's sounds (ios/BeeKingdom/Sounds/*.wav), in place.

    python3 design/level-sounds.py          # measure and level
    python3 design/level-sounds.py --check  # only measure

Run it after design/make-sounds.py. Loudness is measured the way ears hear it (ITU BS.1770
K-weighting) over the loudest tenth of a second, which is how hard a short sound lands. Every
sound is set to the same level, the step's, which is the quietest that can't be turned up
without clipping; the dice clacks are set a little lower, since a throw is several of them
and each is played softer or louder by how hard it hits.
"""
import os
import subprocess
import sys
import wave

import numpy as np

DIR = os.path.join(os.path.dirname(__file__), "..", "ios", "BeeKingdom", "Sounds")
TARGET = -19.8        # LUFS, loudest 100 ms
DICE_TARGET = -24.5   # LUFS, loudest 100 ms, for each clack
R = 48000


def biquad(x, b, a):
    y = np.zeros_like(x)
    x1 = x2 = y1 = y2 = 0.0
    for i, s in enumerate(x):
        o = b[0] * s + b[1] * x1 + b[2] * x2 - a[1] * y1 - a[2] * y2
        x2, x1, y2, y1 = x1, s, y1, o
        y[i] = o
    return y


def loudness(path):
    """BS.1770 K-weighted loudness of the loudest 100 ms, and the sample peak in dB."""
    raw = subprocess.run(["ffmpeg", "-loglevel", "error", "-i", path, "-ac", "1", "-ar", str(R), "-f", "f64le", "-"],
                         capture_output=True, check=True).stdout
    x = np.frombuffer(raw, dtype=np.float64)
    y = biquad(x, [1.53512485958697, -2.69169618940638, 1.19839281085285], [1, -1.69065929318241, 0.73248077421585])
    y = biquad(y, [1.0, -2.0, 1.0], [1, -1.99004745483398, 0.99007225036621])
    w = int(R * 0.1)
    c = np.cumsum(np.concatenate([[0], y ** 2, np.zeros(w)]))
    return -0.691 + 10 * np.log10(max((c[w:] - c[:-w]).max() / w, 1e-12)), 20 * np.log10(np.abs(x).max())


def gain(path, db):
    with wave.open(path) as f:
        params = f.getparams()
        s = np.frombuffer(f.readframes(params.nframes), dtype=np.int16).astype(np.float64)
    s = np.clip(np.round(s * 10 ** (db / 20)), -32768, 32767).astype(np.int16)
    with wave.open(path, "wb") as f:
        f.setparams(params)
        f.writeframes(s.tobytes())


if __name__ == "__main__":
    check = "--check" in sys.argv
    for name in sorted(os.listdir(DIR)):
        if not name.endswith(".wav"):
            continue
        path = os.path.join(DIR, name)
        level, peak = loudness(path)
        target = DICE_TARGET if name.startswith("die-") else TARGET
        change = target - level
        if check or abs(change) < 0.1:
            print(f"{name[:-4]:8s} {level:6.1f} LUFS  peak {peak:5.1f} dB")
            continue
        if peak + change > -0.3:
            sys.exit(f"{name}: turning it up {change:.1f} dB would clip; lower the target")
        gain(path, change)
        print(f"{name[:-4]:8s} {level:6.1f} -> {target:6.1f} LUFS  ({change:+.1f} dB)")
