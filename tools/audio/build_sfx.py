#!/usr/bin/env python3
"""Synthesizes the order calls of Black Day (the horn or drum a squad answers with).

Every sound is made from sine waves and filtered noise, so the files are original and
reproducible: `python3 tools/audio/build_sfx.py`. Output: assets/audio/ack_*.wav (16-bit
mono, 22050 Hz). The other sounds and the music are recordings: tools/audio/fetch_sounds.py.
"""
import math
import random
import struct
import wave
from pathlib import Path

RATE = 22050
OUT = Path(__file__).resolve().parents[2] / "assets" / "audio"


def envelope(n, attack, release):
    out = []
    for i in range(n):
        t = i / RATE
        a = min(1.0, t / attack) if attack > 0 else 1.0
        r = math.exp(-t / release)
        out.append(a * r)
    return out


def tone(freq, seconds, attack=0.004, release=0.08, harmonics=(1.0,), glide=0.0):
    n = int(seconds * RATE)
    env = envelope(n, attack, release)
    phase = 0.0
    data = []
    for i in range(n):
        f = freq * (1.0 + glide * i / n)
        phase += 2 * math.pi * f / RATE
        value = sum(h * math.sin(phase * (k + 1)) for k, h in enumerate(harmonics))
        data.append(value * env[i])
    return data


def noise(seconds, release, seed, smooth=0.6):
    rng = random.Random(seed)
    n = int(seconds * RATE)
    env = envelope(n, 0.001, release)
    last = 0.0
    data = []
    for i in range(n):
        last = smooth * last + (1 - smooth) * rng.uniform(-1, 1)
        data.append(last * env[i])
    return data


def mix(*parts):
    n = max(len(p) for p, _ in parts)
    out = [0.0] * n
    for part, offset in parts:
        start = int(offset * RATE)
        for i, v in enumerate(part):
            if start + i < n:
                out[start + i] += v
            else:
                out.append(v)
    return out


def write(name, data, peak=0.7):
    top = max(1e-9, max(abs(v) for v in data))
    scale = peak / top
    path = OUT / name
    with wave.open(str(path), "wb") as f:
        f.setnchannels(1)
        f.setsampwidth(2)
        f.setframerate(RATE)
        f.writeframes(b"".join(struct.pack("<h", int(v * scale * 32767)) for v in data))
    print(path.relative_to(OUT.parents[1]))


def horn(freq, seconds):
    return tone(freq, seconds, 0.03, seconds * 0.6, (1.0, 0.55, 0.35, 0.2, 0.1))


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    write("ack_move.wav", mix((horn(392, 0.16), 0), (horn(523, 0.22), 0.13)), 0.55)
    drum = mix((noise(0.18, 0.05, 3, 0.9), 0), (tone(90, 0.2, 0.001, 0.07), 0))
    write("ack_attack.wav", mix((drum, 0), (horn(587, 0.14), 0.08), (horn(784, 0.2), 0.2)))
    write("ack_hold.wav", horn(262, 0.42), 0.55)


if __name__ == "__main__":
    main()
