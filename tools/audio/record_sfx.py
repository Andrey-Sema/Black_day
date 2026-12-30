#!/usr/bin/env python3
"""Cut the battle sounds out of real recordings (Freesound, CC0 only).

    python3 tools/audio/record_sfx.py              # download (cached), cut, write assets/audio
    python3 tools/audio/record_sfx.py --only=clash # only the sounds whose name starts so
    python3 tools/audio/record_sfx.py --credits    # the authors into both lists of credits

Nothing is synthesized: every sound is a piece of a recording (SOURCES), or two of them laid
together (a fall of a body and the rustle of its mail). The processing only calms them: the
piercing top is turned down, a take fades out in its own tail, and all takes of a bank are
brought to one loudness. Needs ffmpeg, numpy and scipy.
"""
import json
import subprocess
import sys
import urllib.request
from pathlib import Path
from typing import NamedTuple

import numpy as np
from scipy.signal import butter, sosfiltfilt

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "assets/audio"
CACHE = Path.home() / ".cache/black_day_sfx"
RATE = 44100
# When the recordings were taken (assets/CREDITS.md).
DATE = "2026-12-30"
PREVIEWS = "https://cdn.freesound.org/previews"

# Freesound id: (uploader's number in the address, author, title)
SOURCES = {
    109359: (1868848, "SoundCollectah", "wood breaking"),
    154465: (2592491, "lucaslara", "Hammering on Wood"),
    181177: (2417094, "jmdh", "Body falling to floor"),
    182112: (3371145, "PixelsphereStudios", "Shield / sword hits"),
    187767: (71257, "qubodup", "Cannon Shot"),
    205938: (3842302, "Twisted_Euphoria", "Arrow Impact"),
    244926: (3983630, "hnhnh", "fire-whoosh"),
    257996: (43, "xserra", "cello-D2"),
    260555: (3968707, "LookIMadeAThing", "Basic Fire Whoosh 2"),
    276874: (1989929, "lucabia", "Sword Hits"),
    321083: (1196020, "BenjaminNelan", "Wooden Click"),
    333907: (84709, "martian", "squad march"),
    346694: (2104797, "deleted_user_2104797", "Body fall_02"),
    347647: (6207707, "fennelliott", "musket"),
    347884: (1959192, "arcandio", "Razorback Archery"),
    361798: (3165091, "kermite607", "Bag of chainmail chunks"),
    369981: (1196518, "northern87", "Stone dropping to ground"),
    370203: (4682356, "nekoninja", "shield guard"),
    376646: (6972943, "DeadVDI", "Vikings in battle"),
    384919: (984733, "Ali_6868", "Crossbow Firing and Hitting Target"),
    417994: (7482766, "DylanTheFish", "Body fall"),
    448002: (7811934, "Kneeling", "cannon"),
    471095: (9856191, "spycrah", "Sword clash 1"),
    479922: (2524442, "craigsmith", "R01-04-Catapult Launch"),
    504626: (4437257, "leonelmail", "BODY FALL - V HVY - DIRT"),
    518791: (8913961, "Sonicquinn", "Foley Elements Wood Breaking"),
    522099: (11537497, "magnuswaker", "Concrete SMASH 2"),
    534956: (579267, "JoeDinesSound", "ARROW_WOOD_IMPACT_SINGLE_ARCHERY_01"),
    536087: (10912485, "EminYILDIRIM", "Leather Movement"),
    538795: (11519060, "bruno.auzet", "old musket bang"),
    541164: (9662992, "Resaural", "Distant Gunshot"),
    568790: (6371307, "Fenodyrie", "sword against sword"),
    621003: (5487341, "SamsterBirdies", "Cannon explosion sound 4"),
    639459: (2061858, "Garuda1982", "summer meadow with wind"),
    684749: (13091475, "Robhog", "Drawing Sword Sound 03"),
    708223: (14777969, "Mythmazter", "Arrow_Hit_1"),
    711657: (882799, "discofield", "Stone crash"),
    816095: (2520418, "CVLTIV8R", "Natural Native Flute with Lush Reverb"),
}


class Cut(NamedTuple):
    """A piece of a recording: seconds from the start, how long, dB against the first layer,
    seconds after the sound's start."""

    source: int
    start: float
    length: float
    gain: float = 0.0
    delay: float = 0.0


class Bank(NamedTuple):
    """Takes of one sound and how they are calmed: the loudest 50 ms in dB, where the top
    starts to fall (Hz), the lowest frequency kept."""

    takes: list
    level: float = -18.0
    top: float = 7000.0
    low: float = 60.0
    fade: float = 0.12


def rustle(start: float) -> Cut:
    """The mail and gear of a falling man."""
    return Cut(361798, start, 0.6, -13.0, 0.05)


BANKS = {
    "clash": Bank(
        [
            [Cut(568790, 0.67, 0.6)],
            [Cut(276874, 1.80, 0.5)],
            [Cut(568790, 8.13, 0.5)],
            [Cut(276874, 0.96, 0.5)],
            [Cut(568790, 13.28, 0.55)],
            [Cut(276874, 5.35, 0.5)],
            [Cut(471095, 0.98, 0.6)],
            [Cut(568790, 4.43, 0.48)],
            [Cut(276874, 7.69, 0.5)],
            [Cut(568790, 10.22, 0.55)],
            [Cut(276874, 9.19, 0.5)],
            [Cut(568790, 16.14, 0.55)],
        ],
        top=5200.0,
        low=180.0,
    ),
    "heavy_hit": Bank(
        [
            [Cut(182112, 0.15, 0.48), Cut(181177, 1.13, 0.4, -7.0)],
            [Cut(182112, 0.65, 0.6), Cut(417994, 0.25, 0.5, -6.0)],
            [Cut(182112, 1.42, 0.46), Cut(181177, 6.81, 0.4, -7.0)],
            [Cut(182112, 1.89, 0.6), Cut(346694, 0.47, 0.4, -6.0)],
            [Cut(182112, 3.15, 0.6), Cut(181177, 1.97, 0.3, -7.0)],
        ],
        level=-17.0,
        top=4500.0,
    ),
    "splinter": Bank(
        [
            [Cut(109359, 1.03, 0.45)],
            [Cut(518791, 10.22, 0.45)],
            [Cut(518791, 2.27, 0.4)],
            [Cut(518791, 20.67, 0.45)],
        ],
        top=6000.0,
        low=80.0,
    ),
    "arrow_hit": Bank(
        [
            [Cut(205938, 0.05, 0.45)],
            [Cut(708223, 0.41, 0.35)],
            [Cut(384919, 0.73, 0.35)],
            [Cut(534956, 0.1, 0.5)],
        ],
        level=-20.0,
        top=6000.0,
    ),
    "bow": Bank(
        [
            [Cut(347884, 11.46, 0.4)],
            [Cut(347884, 29.84, 0.45)],
            [Cut(347884, 48.73, 0.4)],
            [Cut(384919, 0.0, 0.5)],
        ],
        level=-20.0,
        top=5000.0,
    ),
    "musket": Bank(
        [
            [Cut(538795, 0.27, 0.5), Cut(347647, 0.1, 1.4, -3.0, 0.02)],
            [Cut(347647, 0.0, 1.5)],
            [Cut(541164, 0.0, 1.8)],
            [Cut(538795, 0.27, 1.4), Cut(541164, 0.0, 1.8, -4.0, 0.03)],
        ],
        top=3800.0,
        fade=0.5,
    ),
    "cannon": Bank(
        [
            [Cut(187767, 0.0, 3.2)],
            [Cut(448002, 0.0, 3.0)],
            [Cut(621003, 0.0, 2.8)],
        ],
        level=-20.0,
        top=2600.0,
        low=60.0,
        fade=1.2,
    ),
    "catapult": Bank(
        [
            [Cut(479922, 1.78, 0.9)],
            [Cut(479922, 7.47, 0.9)],
            [Cut(479922, 17.02, 0.95)],
        ],
        top=4500.0,
        fade=0.3,
    ),
    "impact": Bank(
        [
            [Cut(711657, 0.0, 1.2)],
            [Cut(369981, 0.47, 0.8), Cut(522099, 0.0, 0.8, -6.0)],
            [Cut(522099, 0.0, 1.1)],
            [Cut(369981, 24.50, 0.8), Cut(711657, 0.0, 1.2, -5.0)],
        ],
        level=-20.0,
        top=3200.0,
        low=60.0,
        fade=0.35,
    ),
    "dragon_fire": Bank(
        [[Cut(260555, 0.0, 3.2)], [Cut(244926, 0.3, 3.0)]],
        top=3500.0,
        fade=1.0,
    ),
    # A man falls: the body and its gear, no cry.
    "death": Bank(
        [
            [Cut(417994, 0.24, 0.9), rustle(1.5)],
            [Cut(504626, 0.35, 1.0), rustle(7.27)],
            [Cut(346694, 0.46, 0.7), rustle(5.44)],
            [Cut(181177, 1.12, 1.2), rustle(8.65)],
            [Cut(181177, 6.80, 0.9), rustle(3.24)],
            [Cut(417994, 0.24, 0.9), Cut(536087, 0.33, 0.6, -8.0, 0.1)],
            [Cut(346694, 0.46, 0.7), Cut(536087, 1.78, 0.5, -8.0, 0.08)],
            [Cut(504626, 0.35, 1.0), Cut(536087, 3.78, 0.6, -8.0, 0.1)],
        ],
        level=-20.0,
        top=4000.0,
        fade=0.3,
    ),
    # How a squad answers: its steps, a drawn sword, shields set down.
    "ack_move": Bank(
        [[Cut(333907, 5.34, 1.65)], [Cut(333907, 11.53, 1.65)], [Cut(333907, 13.24, 1.7)]],
        level=-22.0,
        top=4500.0,
        fade=0.35,
    ),
    "ack_attack": Bank(
        [[Cut(684749, 0.0, 0.58)], [Cut(684749, 0.0, 0.58), Cut(361798, 7.04, 0.6, -8.0, 0.1)]],
        level=-22.0,
        top=5500.0,
        low=200.0,
    ),
    "ack_hold": Bank(
        [
            [Cut(370203, 0.0, 0.8)],
            [Cut(370203, 0.0, 0.8, 0.0, 0.0), Cut(536087, 0.33, 0.6, -4.0, 0.15)],
        ],
        level=-22.0,
        top=4000.0,
        fade=0.3,
    ),
    # The alarm: a wooden flute climbs D, E flat, E and sinks back, over a low bowed cello.
    "alarm": Bank(
        [[Cut(816095, 9.92, 5.3), Cut(257996, 0.2, 4.5, -9.0, 0.2)]],
        level=-19.0,
        top=5000.0,
        low=55.0,
        fade=1.4,
    ),
    "ui_click": Bank([[Cut(321083, 0.0, 0.086)]], level=-22.0, low=100.0, fade=0.02),
    "ui_build": Bank([[Cut(154465, 0.80, 1.0)]], level=-19.0, top=4500.0),
}
# Background loops: source, starts of the parts laid together (one part breathes too much in
# the din), seconds, mean dB, top (Hz). The end is laid over the start.
LOOPS = {
    "ambience_wind": (639459, (22.0,), 40.0, -32.0, 1800.0),
    "battle_din": (376646, (30.0, 75.0, 120.0), 40.0, -26.0, 1500.0),
}
CROSSFADE = 3.0
# These banks have one file without a number.
SINGLE = ("alarm", "ui_click", "ui_build")

_loaded: dict[tuple[int, int], np.ndarray] = {}


def load(source: int, channels: int = 1) -> np.ndarray:
    key = (source, channels)
    if key not in _loaded:
        user = SOURCES[source][0]
        path = CACHE / f"{source}.mp3"
        if not path.exists():
            CACHE.mkdir(parents=True, exist_ok=True)
            url = f"{PREVIEWS}/{source // 1000}/{source}_{user}-hq.mp3"
            with urllib.request.urlopen(url, timeout=60) as reply:
                path.write_bytes(reply.read())
        raw = subprocess.run(
            ["ffmpeg", "-v", "error", "-i", str(path), "-f", "f32le", "-ac", str(channels)]
            + ["-ar", str(RATE), "-"],
            capture_output=True,
            check=True,
        ).stdout
        _loaded[key] = np.frombuffer(raw, np.float32).reshape(-1, channels).astype(np.float64)
    return _loaded[key]


def db(value: float) -> float:
    return 10.0 ** (value / 20.0)


def calm(x: np.ndarray, top: float, low: float) -> np.ndarray:
    """A gentle fall above [top] (6 dB an octave forth and back) and nothing below [low]."""
    x = sosfiltfilt(butter(1, top, "low", fs=RATE, output="sos"), x, axis=0)
    return sosfiltfilt(butter(1, low, "high", fs=RATE, output="sos"), x, axis=0)


def loudest(x: np.ndarray, seconds: float = 0.05) -> float:
    """The level of the loudest [seconds] (RMS)."""
    n = min(len(x), int(seconds * RATE))
    total = np.cumsum(np.concatenate([[0.0], x[:, 0] ** 2]))
    return float(np.sqrt((total[n:] - total[:-n]).max() / n)) + 1e-9


def mix(take: list, bank: Bank) -> np.ndarray:
    span = max(cut.delay + cut.length for cut in take)
    out = np.zeros((int(span * RATE) + 1, 1))
    for cut in take:
        begin = int(cut.start * RATE)
        x = load(cut.source)[begin : begin + int(cut.length * RATE)].copy()
        # Every recording was made at its own level: gains are between equally loud pieces.
        x *= db(cut.gain) / loudest(x)
        rise = min(len(x), int(0.004 * RATE))
        fall = min(len(x), int(min(bank.fade, cut.length * 0.6) * RATE))
        x[:rise, 0] *= np.linspace(0.0, 1.0, rise)
        x[-fall:, 0] *= np.cos(np.linspace(0.0, np.pi / 2.0, fall)) ** 2
        at = int(cut.delay * RATE)
        out[at : at + len(x)] += x
    out = calm(out, bank.top, bank.low)
    out *= db(bank.level) / loudest(out)
    peak = np.abs(out).max()
    return out * min(1.0, db(-3.0) / peak)


def loop(source: int, starts: tuple, seconds: float, mean: float, top: float) -> np.ndarray:
    n, lap = int(seconds * RATE), int(CROSSFADE * RATE)
    whole = calm(load(source, 2), top, 60.0)
    parts = [whole[int(start * RATE) :][: n + lap] for start in starts]
    if len(parts[-1]) < n + lap:
        raise SystemExit(f"{source}: the recording is too short for its loop")
    x = np.sum(parts, axis=0)
    ramp = np.linspace(0.0, np.pi / 2.0, lap)[:, None]
    out = x[:n].copy()
    out[:lap] = x[:lap] * np.sin(ramp) + x[n:] * np.cos(ramp)
    out *= db(mean) / np.sqrt((out**2).mean())
    return np.clip(out, -0.9, 0.9)


def write(name: str, x: np.ndarray) -> None:
    subprocess.run(
        ["ffmpeg", "-v", "error", "-y", "-f", "f32le", "-ar", str(RATE), "-ac", str(x.shape[1])]
        + ["-i", "-", "-map_metadata", "-1", "-c:a", "libvorbis", "-q:a", "5"]
        + ["-fflags", "+bitexact", "-flags:a", "+bitexact", str(OUT / f"{name}.ogg")],
        input=x.astype(np.float32).tobytes(),
        check=True,
    )
    print(f"{name:16s} {len(x) / RATE:5.2f} s  peak {20 * np.log10(np.abs(x).max()):6.1f} dB")


def files_of(name: str) -> list[str]:
    if name in LOOPS or name in SINGLE:
        return [f"{name}.ogg"]
    return [f"{name}_{i + 1}.ogg" for i in range(len(BANKS[name].takes))]


def credits() -> list[dict]:
    """One row a recording, with the files that hold a piece of it."""
    used: dict[int, list[str]] = {}
    for name, bank in BANKS.items():
        for take, file in zip(bank.takes, files_of(name)):
            for cut in take:
                used.setdefault(cut.source, []).append(file)
    for name, row in LOOPS.items():
        used.setdefault(row[0], []).append(f"{name}.ogg")
    unused = set(SOURCES) - set(used)
    if unused:
        raise SystemExit(f"sources nobody uses: {sorted(unused)}")
    return [
        {
            "work": SOURCES[source][2],
            "author": SOURCES[source][1],
            "source": f"https://freesound.org/s/{source}/",
            "license": "CC0 1.0",
            "license_url": "https://creativecommons.org/publicdomain/zero/1.0/",
            "files": sorted(set(files)),
        }
        for source, files in sorted(used.items(), key=lambda item: SOURCES[item[0]][1].lower())
    ]


def write_credits() -> None:
    """The screen of authors (data/credits.json) and the list of assets (CREDITS.md)."""
    rows = credits()
    screen = ROOT / "data/credits.json"
    data = json.loads(screen.read_text(encoding="utf-8"))
    for section in data["sections"]:
        if section["title"] == "Sound effects":
            section["entries"] = rows
    screen.write_text(json.dumps(data, ensure_ascii=False, indent="\t") + "\n", encoding="utf-8")
    parts: dict[str, list[str]] = {}
    for row in rows:
        for file in row["files"]:
            parts.setdefault(file, []).append(f"{row['author']}, «{row['work']}», {row['source']}")
    notes = ROOT / "assets/CREDITS.md"
    lines = notes.read_text(encoding="utf-8").split("\n")
    mine = [i for i, line in enumerate(lines) if "tools/audio/record_sfx.py" in line]
    at = mine[0] if mine else next(i for i, line in enumerate(lines) if "music_quiet.ogg" in line)
    kept = [line for i, line in enumerate(lines) if i not in mine]
    new = [
        f"| `assets/audio/{file}` | {'; '.join(works)}; обработка `tools/audio/record_sfx.py`"
        f" | CC0 | {DATE} |"
        for name in [*BANKS, *LOOPS]
        for file in files_of(name)
        for works in [parts[file]]
    ]
    notes.write_text("\n".join(kept[:at] + new + kept[at:]), encoding="utf-8")


def main() -> None:
    if "--credits" in sys.argv:
        write_credits()
        return
    only = next((arg[7:] for arg in sys.argv if arg.startswith("--only=")), "")
    for name, bank in BANKS.items():
        if name.startswith(only):
            for take, file in zip(bank.takes, files_of(name)):
                write(file[:-4], mix(take, bank))
    for name, row in LOOPS.items():
        if name.startswith(only):
            write(name, loop(*row))


if __name__ == "__main__":
    main()
