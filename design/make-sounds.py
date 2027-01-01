#!/usr/bin/env python3
"""Makes Bee Kingdom's sounds (ios/BeeKingdom/Sounds/*.wav), synthesized here so they're our own.

    python3 design/make-sounds.py
    python3 design/level-sounds.py   # then even out their loudness

Some are real recordings instead, from Kenney's free packs (kenney.nl, CC0), chosen on
design/sound-picker: the dice (die-1…die-6.wav, single clacks cut from "Casino Audio"), step
("Impact Sounds", impactWood_light_000) and turn ("Interface Sounds", confirmation_001).

Nectar and pollen are Freesound recordings (CC0), kept in design/sound-picker/orig/ and cut here
with ffmpeg: nectar, "Water Drip Free" by AardsReal (freesound.org/s/842164), whole; pollen,
"Plant_C4_01" by scholzi982 (freesound.org/s/566192), just its last 0.35 s, where the shake is.
Both are quiet recordings, so they're brought up to the same peak as the other sounds.

buzz   a bee flying to a meadow
hop    a bee hopping up a claim track: a short, higher buzz that rises as it hops
claim  a seal pressed down, then a little bell
win    a rising run of bells
flutter  a butterfly's wings, for a finished row in Flutterby: soft beats of air, no hum
"""
import os
import wave

import numpy as np

RATE = 22050
OUT = os.path.join(os.path.dirname(__file__), "..", "ios", "BeeKingdom", "Sounds")
rng = np.random.default_rng(7)


def t(seconds):
    return np.arange(int(RATE * seconds)) / RATE


def env(x, attack, decay):
    """Quick attack, exponential decay (decay = seconds to fall to about a third)."""
    a = np.minimum(1, x / max(attack, 1e-4))
    return a * np.exp(-x / decay)


def lowpass(signal, cutoff):
    alpha = 1 / (1 + RATE / (2 * np.pi * cutoff))
    out = np.zeros_like(signal)
    acc = 0.0
    for i, s in enumerate(signal):
        acc += alpha * (s - acc)
        out[i] = acc
    return out


def bell(freq, seconds, decay=0.5):
    x = t(seconds)
    partials = [(1, 1.0), (2.0, 0.45), (3.01, 0.22), (4.17, 0.12)]
    s = sum(a * np.sin(2 * np.pi * freq * k * x) * np.exp(-x * k / decay) for k, a in partials)
    return s * env(x, 0.004, 10)


def wood(freqs=(1650, 2600, 820), seconds=0.09, decay=0.018):
    x = t(seconds)
    s = sum(np.sin(2 * np.pi * f * x + rng.uniform(0, 6)) * w for f, w in zip(freqs, (1, 0.5, 0.7)))
    noise = lowpass(rng.normal(0, 1, len(x)), 3500) * 1.4
    return (s + noise) * env(x, 0.0008, decay)


def place(track, sound, at):
    i = int(at * RATE)
    track[i:i + len(sound)] += sound[: max(0, len(track) - i)]


def save(name, s, peak=0.85):
    s = s / (np.max(np.abs(s)) or 1) * peak
    fade = min(len(s), int(0.01 * RATE))
    s[-fade:] *= np.linspace(1, 0, fade)
    data = (s * 32767).astype(np.int16)
    with wave.open(os.path.join(OUT, name + ".wav"), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(data.tobytes())


def buzz(seconds=1.9, flight=1.0):
    """Flies over while the bee is in the air (`flight`), then drifts off, fading out."""
    x = t(seconds)
    wobble = 1 + 0.035 * np.sin(2 * np.pi * 7 * x) + 0.02 * np.sin(2 * np.pi * 2.3 * x)
    freq = 205 * wobble * (1 + 0.12 * np.sin(np.pi * np.minimum(x, flight) / flight))   # rises as it flies over
    freq *= 1 - 0.06 * np.clip((x - flight) / (seconds - flight), 0, 1)               # then sinks away
    phase = 2 * np.pi * np.cumsum(freq) / RATE
    saw = sum(np.sin(k * phase) / k for k in range(1, 14))
    wings = 1 + 0.3 * np.sin(2 * np.pi * 47 * x)
    rise = np.minimum(1, x / 0.12)
    fall = np.where(x < flight * 0.8, 1, np.exp(-3.2 * (x - flight * 0.8) / (seconds - flight * 0.8)))
    return lowpass(saw * wings * rise * fall, 2600)


def hop(seconds=0.32):
    """The flying buzz, shorter and higher: it lifts as the bee hops up a step, then settles."""
    x = t(seconds)
    lift = np.sin(np.pi * np.clip(x / 0.2, 0, 1))                  # up and back down over the hop
    freq = 360 * (1 + 0.03 * np.sin(2 * np.pi * 9 * x)) * (1 + 0.22 * lift)
    phase = 2 * np.pi * np.cumsum(freq) / RATE
    saw = sum(np.sin(k * phase) / k for k in range(1, 10))
    wings = 1 + 0.3 * np.sin(2 * np.pi * 61 * x)
    shape = np.minimum(1, x / 0.025) * np.exp(-np.maximum(0, x - 0.12) / 0.07)
    return lowpass(saw * wings * shape, 3400)


def step():
    return wood(freqs=(980, 1500, 520), seconds=0.12, decay=0.03)


def claim():
    track = np.zeros(int(RATE * 1.3))
    x = t(0.25)
    thud = (np.sin(2 * np.pi * 95 * x) + 0.5 * np.sin(2 * np.pi * 150 * x)) * env(x, 0.002, 0.06)
    thud += lowpass(rng.normal(0, 1, len(x)), 900) * env(x, 0.001, 0.03) * 1.5
    place(track, thud * 1.3, 0)
    place(track, bell(1318.5, 1.0, 0.45) * 0.5, 0.12)
    place(track, bell(1975.5, 0.9, 0.4) * 0.35, 0.2)
    return track


def win():
    track = np.zeros(int(RATE * 2.2))
    for k, f in enumerate([783.99, 987.77, 1174.66, 1567.98]):   # G B D G
        place(track, bell(f, 1.6, 0.6) * (0.7 if k < 3 else 1), k * 0.13)
    place(track, bell(1975.53, 1.4, 0.5) * 0.4, 0.52)
    return track


def flutter(seconds=2.3):
    """Wings beating: each beat is a soft puff of air, the downstroke fuller than the upstroke. They
    start quick as it takes off, come in little bursts as it flies, and fade as it goes."""
    air = np.random.default_rng(11)   # its own, so the other sounds stay as they are
    track = np.zeros(int(RATE * seconds))
    at, beat = 0.02, 0
    while at < seconds - 0.15:
        far = at / seconds
        down = beat % 2 == 0
        x = t(0.075 if down else 0.05)
        noise = air.normal(0, 1, len(x))
        puff = lowpass(lowpass(noise, 1500 if down else 2600), 2200 if down else 3600)
        puff -= lowpass(puff, 260 if down else 600)               # air, not a thump
        puff /= np.max(np.abs(puff))
        shape = np.sin(np.pi * np.minimum(1, x / x[-1]) ** 0.6) ** 2   # swells and dies, no click
        burst = 0.62 + 0.38 * np.sin(2 * np.pi * 1.9 * at + 0.9)
        fade = min(1, 0.6 + at * 4) * (1 if far < 0.6 else max(0, 1 - (far - 0.6) / 0.4) ** 1.3)
        place(track, puff * shape * burst * fade * (1 if down else 0.55) * air.uniform(0.85, 1.1), at)
        at += (0.040 + 0.014 * far) * air.uniform(0.9, 1.1)       # about 12 whole beats a second, slowing
        beat += 1
    return track


def turn():
    track = np.zeros(int(RATE * 1.2))
    place(track, bell(1046.5, 1.0, 0.45), 0)
    place(track, bell(1568.0, 1.0, 0.5), 0.16)
    return track


def recording(name, source, start=None, end=None, peak_db=-2.0):
    """Cut a recording with ffmpeg (short fades so it doesn't click), mono 44.1 kHz, at `peak_db`."""
    import subprocess
    src = os.path.join(os.path.dirname(__file__), "sound-picker", "orig", source)
    cut = (["-ss", str(start)] if start is not None else []) + (["-to", str(end)] if end is not None else [])
    fades = "afade=t=in:d=0.02,areverse,afade=t=in:d=0.06,areverse"
    probe = subprocess.run(["ffmpeg", "-i", src, *cut, "-ac", "1", "-af", fades + ",volumedetect", "-f", "null", "-"],
                           capture_output=True, text=True).stderr
    top = float(probe.split("max_volume: ")[1].split(" dB")[0])
    subprocess.run(["ffmpeg", "-loglevel", "error", "-y", "-i", src, *cut, "-ac", "1", "-ar", "44100",
                    "-af", f"{fades},volume={peak_db - top}dB", "-c:a", "pcm_s16le",
                    os.path.join(OUT, name + ".wav")], check=True)


if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    save("buzz", buzz(), peak=0.5)
    save("hop", hop(), peak=0.5)
    save("claim", claim())
    save("win", win())
    save("flutter", flutter(), peak=0.5)
    recording("nectar", "nectar-water-drip-AardsReal-842164.mp3")
    recording("pollen", "pollen-plant-shaken-scholzi982-566192.mp3", start=1.15, end=1.5)
    print("wrote", sorted(os.listdir(OUT)))
