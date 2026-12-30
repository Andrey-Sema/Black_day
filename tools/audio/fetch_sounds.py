#!/usr/bin/env python3
"""Free music of Black Day: downloads it from OpenGameArt and converts it.

    python3 tools/audio/fetch_sounds.py [cache_dir]

Every source is CC0 (author and page in assets/CREDITS.md). The script trims the silence,
evens out the loudness and writes Ogg Vorbis files to assets/audio/. Needs ffmpeg. The
sounds of the battle are cut by record_sfx.py.
"""

import os
import re
import subprocess
import sys
import tempfile
import urllib.request

ROOT = os.path.normpath(os.path.join(os.path.dirname(__file__), "..", ".."))
OUT = os.path.join(ROOT, "assets", "audio")
OGA = "https://opengameart.org/sites/default/files/"

## Output -> file name on OpenGameArt (each one's page is in assets/CREDITS.md).
MUSIC = {
    "music_quiet": "Loop_The_Old_Tower_Inn.wav",
    "music_tension": "raiders_march_-_loop.ogg",
    "music_victory": "Rejoicing.mp3",
    "music_defeat": "defeat.wav",
}
## Tracks made as seamless loops keep their ends.
LOOPS = ["music_quiet", "music_tension"]
MUSIC_MEAN = -18.0
PEAK = -1.0
TRIM = (
    "silenceremove=start_periods=1:start_threshold=-50dB,areverse,"
    "silenceremove=start_periods=1:start_threshold=-55dB,areverse"
)


def fetch(cache, name):
    local = os.path.join(cache, name)
    if not os.path.exists(local):
        print("download", name)
        urllib.request.urlretrieve(OGA + name, local)
    return local


def levels(path):
    log = subprocess.run(
        ["ffmpeg", "-hide_banner", "-i", path, "-af", "volumedetect", "-f", "null", "-"],
        capture_output=True,
        text=True,
    ).stderr
    mean = float(re.search(r"mean_volume: (-?[\d.]+) dB", log).group(1))
    peak = float(re.search(r"max_volume: (-?[\d.]+) dB", log).group(1))
    return mean, peak


def ffmpeg(*args):
    subprocess.run(["ffmpeg", "-hide_banner", "-loglevel", "error", "-y", *args], check=True)


def music(cache, work, name, file):
    raw = os.path.join(work, name + ".wav")
    trim = ["-af", TRIM] if name not in LOOPS else []
    ffmpeg("-i", fetch(cache, file), *trim, "-ac", "2", "-ar", "44100", raw)
    mean, peak = levels(raw)
    gain = min(MUSIC_MEAN - mean, PEAK - peak)
    out = os.path.join(OUT, name + ".ogg")
    ffmpeg("-i", raw, "-af", "volume=%.2fdB" % gain, "-c:a", "libvorbis", "-q:a", "4", out)
    print("%-22s gain %+5.1f dB" % (os.path.basename(out), gain))


def main():
    cache = os.path.join(tempfile.gettempdir(), "black_day_audio")
    if len(sys.argv) > 1:
        cache = sys.argv[1]
    work = os.path.join(cache, "work")
    os.makedirs(work, exist_ok=True)
    for name, file in MUSIC.items():
        music(cache, work, name, file)


if __name__ == "__main__":
    main()
