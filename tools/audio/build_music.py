#!/usr/bin/env python3
"""Composes and synthesizes the battle music of Black Day.

Every track is written here as notes and rendered from sine waves, plucked strings
(Karplus-Strong), filtered noise and formant pads, so the music is original and
reproducible: `python3 tools/audio/build_music.py`.

Output (16-bit mono, 22050 Hz) in assets/audio/:
  music_<faction>.wav  battle loop for each enemy faction (seamless: tails wrap around)
  music_tension.wav    loop while a ram works at the gate or the gate is nearly broken
  music_victory.wav    short fanfare when a battle is won
  music_defeat.wav     short lament when a battle is lost
"""
import math
import random
import struct
import wave
from pathlib import Path

RATE = 22050
OUT = Path(__file__).resolve().parents[2] / "assets" / "audio"


def hz(midi):
    return 440.0 * 2 ** ((midi - 69) / 12)


class Track:
    """A buffer of fixed length; a loop track wraps every tail back to its start."""

    def __init__(self, seconds, loop):
        self.data = [0.0] * int(seconds * RATE)
        self.loop = loop

    def add(self, start_seconds, samples, gain=1.0):
        n = len(self.data)
        start = int(start_seconds * RATE)
        for i, v in enumerate(samples):
            j = start + i
            if j >= n:
                if not self.loop:
                    break
                j %= n
            self.data[j] += v * gain


def env(n, attack, release, sustain=1.0):
    out = []
    for i in range(n):
        t = i / RATE
        a = min(1.0, t / attack) if attack > 0 else 1.0
        out.append(a * (sustain + (1 - sustain) * math.exp(-t / release)) * math.exp(-t / (release * 6)))
    return out


def brass(midi, seconds, bright=0.5):
    n = int(seconds * RATE)
    e = env(n, 0.06, seconds * 0.5, 0.6)
    f = hz(midi)
    out = []
    phase = 0.0
    for i in range(n):
        vibrato = 1 + 0.004 * math.sin(2 * math.pi * 5.2 * i / RATE) * min(1, i / (RATE * 0.3))
        phase += 2 * math.pi * f * vibrato / RATE
        v = math.sin(phase) + bright * 0.6 * math.sin(2 * phase) + bright * 0.35 * math.sin(3 * phase)
        v += bright * 0.18 * math.sin(4 * phase)
        out.append(v * e[i] * 0.5)
    fade = min(n, int(0.04 * RATE))
    for k in range(fade):
        out[n - 1 - k] *= k / fade
    return out


def pluck(midi, seconds, seed, damping=0.996):
    rng = random.Random(seed)
    period = max(2, int(RATE / hz(midi)))
    buffer = [rng.uniform(-1, 1) for _ in range(period)]
    out = []
    for i in range(int(seconds * RATE)):
        v = buffer[i % period]
        nxt = buffer[(i + 1) % period]
        buffer[i % period] = damping * 0.5 * (v + nxt)
        out.append(v * 0.6)
    return out


def flute(midi, seconds, seed):
    rng = random.Random(seed)
    n = int(seconds * RATE)
    e = env(n, 0.08, seconds * 0.6, 0.7)
    f = hz(midi)
    out = []
    phase = 0.0
    breath = 0.0
    for i in range(n):
        phase += 2 * math.pi * f * (1 + 0.006 * math.sin(2 * math.pi * 4.6 * i / RATE)) / RATE
        breath = 0.9 * breath + 0.1 * rng.uniform(-1, 1)
        out.append((math.sin(phase) + 0.12 * math.sin(2 * phase) + 0.25 * breath) * e[i] * 0.45)
    return out


def bell(midi, seconds):
    n = int(seconds * RATE)
    f = hz(midi)
    partials = ((1.0, 1.0, 1.6), (2.76, 0.5, 0.9), (5.4, 0.25, 0.5), (0.5, 0.35, 2.2))
    out = []
    for i in range(n):
        t = i / RATE
        out.append(sum(g * math.sin(2 * math.pi * f * r * t) * math.exp(-t / d) for r, g, d in partials) * 0.35)
    return out


def pad(midis, seconds, seed, vowel=(700, 1150)):
    """A sustained choir-like chord: detuned saws through two vowel resonators."""
    rng = random.Random(seed)
    n = int(seconds * RATE)
    e = env(n, seconds * 0.3, seconds, 1.0)
    for k in range(min(n, int(seconds * 0.3 * RATE))):
        e[n - 1 - k] *= k / (seconds * 0.3 * RATE)
    raw = [0.0] * n
    for midi in midis:
        for detune in (-0.004, 0.004):
            f = hz(midi) * (1 + detune + 0.001 * rng.uniform(-1, 1))
            phase = rng.random()
            for i in range(n):
                phase += f / RATE
                phase -= int(phase)
                raw[i] += (2 * phase - 1) * 0.25
    out = [0.0] * n
    for f0, gain in ((vowel[0], 1.0), (vowel[1], 0.6)):
        r = math.exp(-math.pi * 90 / RATE)
        c = 2 * r * math.cos(2 * math.pi * f0 / RATE)
        y1 = y2 = 0.0
        for i in range(n):
            y = (1 - r) * raw[i] + c * y1 - r * r * y2
            y2, y1 = y1, y
            out[i] += y * gain * e[i]
    return out


def drone(midi, seconds):
    n = int(seconds * RATE)
    f = hz(midi)
    out = []
    for i in range(n):
        t = i / RATE
        swell = 0.75 + 0.25 * math.sin(2 * math.pi * t / seconds)
        out.append((math.sin(2 * math.pi * f * t) + 0.4 * math.sin(2 * math.pi * 2.003 * f * t)) * 0.3 * swell)
    return out


def drum(pitch, seconds, seed, snap=0.3):
    rng = random.Random(seed)
    n = int(seconds * RATE)
    out = []
    phase = 0.0
    last = 0.0
    for i in range(n):
        t = i / RATE
        f = pitch * (1 + 1.6 * math.exp(-t / 0.02))
        phase += 2 * math.pi * f / RATE
        last = 0.5 * last + 0.5 * rng.uniform(-1, 1)
        out.append(math.sin(phase) * math.exp(-t / 0.16) + snap * last * math.exp(-t / 0.035))
    return out


def low_pass(data, amount):
    out = []
    last = 0.0
    for v in data:
        last += amount * (v - last)
        out.append(last)
    return out


def write(name, data, peak=0.8):
    top = max(1e-9, max(abs(v) for v in data))
    scale = peak / top
    with wave.open(str(OUT / name), "wb") as f:
        f.setnchannels(1)
        f.setsampwidth(2)
        f.setframerate(RATE)
        f.writeframes(b"".join(struct.pack("<h", int(max(-1, min(1, v * scale)) * 32767)) for v in data))
    print("assets/audio/" + name)


def theme(name, bpm, bars, melody, bass, chords, kit, lead, seed, extra=None):
    """[melody]: (beat, midi, beats) notes; [bass]: one root per bar; [chords]: one per bar."""
    beat = 60.0 / bpm
    track = Track(bars * 4 * beat, True)
    for start, midi, length in melody:
        seconds = length * beat
        if lead == "brass":
            sound = brass(midi, seconds * 1.05)
        elif lead == "flute":
            sound = flute(midi, seconds * 1.05, seed + int(start * 8))
        elif lead == "bell":
            sound = bell(midi, max(2.0, seconds * 2))
        else:
            sound = pluck(midi, seconds * 1.6, seed + int(start * 8))
        track.add(start * beat, sound, 0.9)
    for bar, root in enumerate(bass):
        for step in range(4):
            track.add((bar * 4 + step) * beat, pluck(root - 12 + (7 if step == 2 else 0), beat * 1.5, seed + bar * 4 + step, 0.993), 0.55)
    for bar, chord in enumerate(chords):
        track.add(bar * 4 * beat, pad(chord, 4 * beat * 1.15, seed + bar, (650, 1080)), 0.5)
    for bar in range(bars):
        for hit, pitch, gain, snap in kit:
            track.add((bar * 4 + hit) * beat, drum(pitch, 0.45, seed + bar * 16 + int(hit * 4), snap), gain)
    if extra:
        extra(track, beat)
    write(name, low_pass(track.data, 0.55))


def scale_line(root, steps, rhythm, start=0.0):
    notes = []
    at = start
    for step, length in zip(steps, rhythm):
        if step is not None:
            notes.append((at, root + step, length))
        at += length
    return notes


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    march = [(0, 70, 1.0, 0.2), (1, 140, 0.4, 0.8), (2, 70, 1.0, 0.2), (3, 140, 0.4, 0.8), (3.5, 140, 0.25, 0.8)]
    # Barons: D dorian march, horns over a snare-and-tom drum line.
    theme(
        "music_barons.wav", 112, 8,
        scale_line(62, [0, 2, 3, 5, 7, 5, 3, 2, 0, None, 9, 7, 5, 3, 2, 0] * 2, [1, 1, 1, 1, 2, 1, 1, 0.5, 1.5, 1, 1, 1, 1, 1, 1, 2] * 2),
        [50, 50, 48, 48, 46, 46, 45, 45], [[62, 65, 69], [62, 65, 69], [60, 64, 67], [60, 64, 67], [58, 62, 65], [58, 62, 65], [57, 61, 64], [57, 61, 64]],
        march, "brass", 11,
    )
    # Empire: C mixolydian, stately brass, timpani on one and three.
    theme(
        "music_empire.wav", 96, 8,
        scale_line(60, [0, 4, 7, 12, 10, 7, 5, 4, 2, 4, 5, 7, 5, 4, 2, 0] * 2, [1.5, 0.5, 1, 1, 1.5, 0.5, 1, 1, 1, 1, 1, 1, 1.5, 0.5, 1, 1] * 2),
        [48, 48, 46, 46, 53, 53, 43, 48], [[60, 64, 67], [60, 64, 67], [58, 62, 65], [58, 62, 65], [53, 57, 60], [53, 57, 60], [55, 59, 62], [60, 64, 67]],
        [(0, 55, 1.0, 0.1), (2, 55, 0.9, 0.1), (3.5, 82, 0.35, 0.6)], "brass", 23,
    )
    # Horde: E phrygian, fast war drums and a low drone, plucked lead.
    def horde_drone(track, beat):
        track.add(0, drone(40, 16 * 4 * beat / 2), 0.45)
        track.add(16 * 4 * beat / 2, drone(40, 16 * 4 * beat / 2), 0.45)
    theme(
        "music_horde.wav", 132, 8,
        scale_line(64, [0, 1, 0, 3, 5, 3, 1, 0, 7, 8, 7, 5, 3, 1, 0, None] * 2, [0.5, 0.5, 1, 0.5, 0.5, 0.5, 0.5, 1, 0.5, 0.5, 1, 0.5, 0.5, 0.5, 0.5, 1] * 2),
        [40, 40, 41, 40, 40, 40, 43, 41], [[52, 59, 64]] * 8,
        [(0, 60, 1.0, 0.25), (0.5, 60, 0.6, 0.25), (1, 95, 0.6, 0.5), (2, 60, 1.0, 0.25), (2.75, 95, 0.5, 0.5), (3, 60, 0.8, 0.25), (3.5, 95, 0.6, 0.5)],
        "pluck", 37, horde_drone,
    )
    # Undead: A minor, slow, tolling bells over a choir and a deep drone.
    def undead_drone(track, beat):
        half = 8 * 4 * beat / 2
        track.add(0, drone(33, half), 0.5)
        track.add(half, drone(32, half), 0.5)
    theme(
        "music_undead.wav", 72, 8,
        scale_line(69, [0, None, 3, 2, 0, None, -2, -4, 0, None, 3, 5, 3, 2, 0, None], [2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2]),
        [45, 45, 44, 44, 41, 41, 40, 40], [[57, 60, 64], [57, 60, 64], [56, 60, 63], [56, 60, 63], [53, 57, 60], [53, 57, 60], [52, 56, 59], [52, 56, 59]],
        [(0, 50, 0.9, 0.05), (2.5, 50, 0.4, 0.05)], "bell", 41, undead_drone,
    )
    # Beasts: G minor pentatonic, tribal toms and a breathy flute.
    theme(
        "music_beasts.wav", 120, 8,
        scale_line(67, [0, 3, 5, 7, 10, 7, 5, 3, 5, 7, 3, 0, -2, 0, None, None] * 2, [0.5, 0.5, 1, 0.5, 0.5, 1, 0.5, 0.5, 1, 1, 1, 1, 1, 2, 1, 1] * 2),
        [43, 43, 46, 46, 41, 41, 43, 43], [[55, 58, 62], [55, 58, 62], [58, 62, 65], [58, 62, 65], [53, 57, 60], [53, 57, 60], [55, 58, 62], [55, 58, 62]],
        [(0, 90, 0.9, 0.3), (0.75, 120, 0.5, 0.3), (1.5, 90, 0.7, 0.3), (2, 75, 0.9, 0.3), (3, 120, 0.6, 0.3), (3.5, 120, 0.5, 0.3)],
        "flute", 53,
    )
    # Tension: an ostinato in fifths that climbs every two bars, driving drums.
    beat = 60.0 / 144
    tension = Track(8 * 4 * beat, True)
    for bar in range(8):
        root = 40 + [0, 0, 1, 1, 3, 3, 1, 1][bar]
        for step in range(8):
            tension.add((bar * 4 + step * 0.5) * beat, pluck(root + (7 if step % 4 == 2 else 0), beat, 70 + bar * 8 + step, 0.992), 0.7)
        for hit in (0, 1, 2, 3):
            tension.add((bar * 4 + hit) * beat, drum(58, 0.4, 90 + bar * 4 + hit, 0.3), 1.0 if hit % 2 == 0 else 0.7)
        if bar % 2 == 1:
            for k in range(4):
                tension.add((bar * 4 + 3 + k * 0.25) * beat, drum(150, 0.2, 130 + bar * 4 + k, 0.9), 0.45)
        tension.add(bar * 4 * beat, brass(root + 24, 4 * beat * 0.95, 0.8), 0.35)
    write("music_tension.wav", low_pass(tension.data, 0.6))
    # Victory: a rising major fanfare and a held chord.
    beat = 60.0 / 108
    victory = Track(7.5, False)
    for start, midi, length in [(0, 60, 0.5), (0.5, 64, 0.5), (1, 67, 0.5), (1.5, 72, 1.5), (3, 71, 0.5), (3.5, 72, 0.5), (4, 76, 3)]:
        victory.add(start * beat, brass(midi, length * beat * 1.05, 0.9), 1.0)
        victory.add(start * beat, brass(midi - 12, length * beat * 1.05, 0.5), 0.5)
    victory.add(4 * beat, pad([60, 64, 67, 72], 3.5, 7, (700, 1200)), 0.8)
    for hit in (0, 1.5, 4):
        victory.add(hit * beat, drum(55, 0.8, 200 + int(hit * 2), 0.1), 1.0)
    write("music_victory.wav", low_pass(victory.data, 0.6))
    # Defeat: a slow descending horn over a dark chord.
    beat = 60.0 / 60
    defeat = Track(8.0, False)
    for start, midi, length in [(0, 69, 1.5), (1.5, 67, 0.5), (2, 65, 1), (3, 64, 1), (4, 62, 3)]:
        defeat.add(start * beat, brass(midi - 12, length * beat * 1.05, 0.3), 1.0)
    defeat.add(0, pad([50, 53, 57], 7.5, 9, (600, 1000)), 0.7)
    defeat.add(0, drum(48, 1.2, 300, 0.05), 0.9)
    defeat.add(4 * beat, drum(44, 1.5, 301, 0.05), 0.9)
    write("music_defeat.wav", low_pass(defeat.data, 0.5))


if __name__ == "__main__":
    main()
