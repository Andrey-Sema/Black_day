"""Synthesize the startle sound of the countryside: a flock taking wing, wings beating fast
and fading as the birds climb away. Pure numpy noise, no samples.

python3 tools/art/make_flutter.py  ->  assets/audio/flutter.ogg (via ffmpeg)
"""
import subprocess
import tempfile
import wave
from pathlib import Path

import numpy as np

RATE = 44100
OUT = Path(__file__).resolve().parents[2] / "assets/audio/flutter.ogg"


def lowpass(signal, cutoff):
    """One-pole low-pass filter."""
    alpha = 1.0 - np.exp(-2.0 * np.pi * cutoff / RATE)
    out = np.empty_like(signal)
    acc = 0.0
    for i, value in enumerate(signal):
        acc += alpha * (value - acc)
        out[i] = acc
    return out


def bird(rng, start, length, beat):
    t = np.arange(int(length * RATE)) / RATE
    noise = rng.standard_normal(t.size)
    body = lowpass(noise, rng.uniform(1600, 2600)) - lowpass(noise, 300)
    # Each wing beat is a short swish; the beats slow a little as the bird climbs.
    phase = np.cumsum(beat * (1.0 - 0.25 * t / length)) / RATE
    swish = np.clip(np.sin(2 * np.pi * phase), 0, None) ** 3
    fade = np.exp(-t * rng.uniform(2.2, 3.4)) * np.minimum(1.0, t / 0.02)
    track = np.zeros(int((start + length) * RATE) + 1)
    track[int(start * RATE):int(start * RATE) + t.size] = body * swish * fade
    return track


def main():
    rng = np.random.default_rng(7)
    total = np.zeros(int(1.6 * RATE))
    for _ in range(7):
        b = bird(rng, rng.uniform(0.0, 0.25), rng.uniform(0.9, 1.25), rng.uniform(11, 16))
        total[:b.size] += b[:total.size] * rng.uniform(0.6, 1.0)
    total /= np.abs(total).max() * 1.25
    pcm = (total * 32767).astype(np.int16)
    with tempfile.TemporaryDirectory() as folder:
        path = Path(folder) / "flutter.wav"
        with wave.open(str(path), "wb") as out:
            out.setnchannels(1)
            out.setsampwidth(2)
            out.setframerate(RATE)
            out.writeframes(pcm.tobytes())
        subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", str(path), "-c:a",
                        "libvorbis", "-q:a", "4", str(OUT)], check=True)
    print("saved", OUT)


main()
