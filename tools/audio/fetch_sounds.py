#!/usr/bin/env python3
"""Free sounds and music of Black Day: downloads them from OpenGameArt and converts them.

    python3 tools/audio/fetch_sounds.py [cache_dir]

Every source is CC0 or CC-BY (author and page in assets/CREDITS.md). The script trims the
silence, mixes effects down to mono (they are placed on the battlefield), evens out their
loudness inside a bank, and writes Ogg Vorbis files to assets/audio/. Needs ffmpeg and,
for the .7z packs, the py7zr module (pip install py7zr).
"""

import os
import re
import subprocess
import sys
import tempfile
import urllib.request
import zipfile

ROOT = os.path.normpath(os.path.join(os.path.dirname(__file__), "..", ".."))
OUT = os.path.join(ROOT, "assets", "audio")
OGA = "https://opengameart.org/sites/default/files/"

## Downloads: key -> file name on OpenGameArt (each one's page is in assets/CREDITS.md).
FILES = {
    "bangs": "25-CC0-bang-sfx.zip",
    "jc": "fantasy_sfx_pack_vol_1.7z",
    "clash": "sword_clash_-_starninjas_0.zip",
    "deaths": "exewinDeathSoundsPack.zip",
    "cannon_fire": "cannon_fire.ogg",
    "cannon_wall": "cannon_hit_wall_no_splash.ogg",
    "far_blast": "NenadSimic%20-%20Muffled%20Distant%20Explosion.wav",
    "wood": "100-CC0-wood-metal-SFX.zip",
    "creatures": "80-CC0-creature-SFX_0.zip",
    "horn": "theircoming3.ogg",
    "crowd": "crowd_shouting.ogg",
    "wind": "wind%20background%20noise%202.wav",
    "ui": "ui_wav.zip",
    "yells": "yelling%20sounds.zip",
    "inn": "Loop_The_Old_Tower_Inn.wav",
    "thieves": "Band%20of%20Thieves.mp3",
    "tavern": "dragontailtavern.ogg",
    "feast": "Kings_Feast.mp3",
    "orcs": "orcs_victorious_2024.ogg",
    "goblins": "quirky_goblins.ogg",
    "bagpipes": "bagpipeswithdrums.ogg",
    "raiders": "raiders_march_-_loop.ogg",
    "rejoicing": "Rejoicing.mp3",
    "defeat": "defeat.wav",
}

JC = "Fantasy SFX Pack Vol 1/Single_Fantasy SFX Pack Vol 1_"

## Effects: output -> (file key, member of the archive or "", options).
## Options: "mean" — target mean volume in dB (peaks stay under -1 dB); "cut" — longest
## length in seconds (faded out); "mix" — (key, member, delay in seconds) laid over it;
## "stereo" — keep both channels (non-positional loops); "loop" — soft ends, no click
## where the loop starts again.
EFFECTS = {
    "musket_1": ("bangs", "shot_01.ogg", {}),
    "musket_2": ("bangs", "shot_02.ogg", {}),
    "musket_3": ("bangs", "shot_03.ogg", {}),
    "bow_1": ("jc", JC + "Bow_Arrow_Shoot_01.wav", {}),
    "bow_2": ("jc", JC + "Bow_Arrow_Shoot_02.wav", {}),
    "arrow_hit_1": ("jc", JC + "Bow_Arrow_Hit_01.wav", {}),
    "arrow_hit_2": ("jc", JC + "Bow_Arrow_Hit_02.wav", {}),
    "clash_1": ("jc", JC + "Sword_Hit_Metal_01.wav", {}),
    "clash_2": ("jc", JC + "Sword_Hit_Metal_02.wav", {}),
    "clash_3": ("jc", JC + "Sword_Hit_Metal_03.wav", {}),
    "clash_4": ("clash", "sword_clash.1.ogg", {"cut": 0.6}),
    "clash_5": ("clash", "sword_clash.4.ogg", {"cut": 0.6}),
    "clash_6": ("clash", "sword_clash.7.ogg", {"cut": 0.6}),
    "heavy_hit_1": ("jc", JC + "Heavy Sword_Hit_Metal_01.wav", {}),
    "heavy_hit_2": ("jc", JC + "Heavy Sword_Hit_Metal_02.wav", {}),
    "heavy_hit_3": ("jc", JC + "Heavy Sword_Hit_Metal_03.wav", {}),
    "splinter_1": ("wood", "wood_breaking_01.ogg", {}),
    "splinter_2": ("wood", "wood_breaking_02.ogg", {}),
    "death_1": ("deaths", "exewinDeathSoundsPack/1.ogg", {}),
    "death_2": ("deaths", "exewinDeathSoundsPack/2.ogg", {}),
    "death_3": ("deaths", "exewinDeathSoundsPack/4.ogg", {}),
    "death_4": ("deaths", "exewinDeathSoundsPack/5.ogg", {}),
    "death_5": ("deaths", "exewinDeathSoundsPack/8.ogg", {}),
    "death_6": ("deaths", "exewinDeathSoundsPack/10.ogg", {}),
    "cannon_1": ("cannon_fire", "", {"cut": 2.4, "mean": -18.0}),
    "cannon_2": ("bangs", "cannon_01.ogg", {"cut": 2.4, "mean": -18.0}),
    "catapult_1": ("wood", "wood_slam_01.ogg", {}),
    "catapult_2": ("wood", "wood_slam_02.ogg", {}),
    "impact_1": ("cannon_wall", "", {"mean": -17.0}),
    "impact_2": ("bangs", "bang_02.ogg", {"cut": 2.0, "mean": -17.0}),
    "impact_3": ("far_blast", "", {"cut": 2.5, "mean": -17.0}),
    "dragon_fire": (
        "jc",
        JC + "Fireball Launch_01.wav",
        {"mix": [("creatures", "roar_02.ogg", 0.0)], "mean": -17.0},
    ),
    "war_horn": ("horn", "", {"mean": -16.0}),
    "ambience_wind": ("wind", "", {"stereo": True, "mean": -30.0}),
    "battle_din": ("crowd", "", {"stereo": True, "mean": -24.0, "loop": True}),
    "ui_click": ("ui", "ui_wav/click_3.wav", {"mean": -18.0}),
    "ui_build": (
        "wood",
        "wood_hammer_01.ogg",
        {"mix": [("wood", "wood_hammer_02.ogg", 0.17)], "mean": -18.0},
    ),
    "shout_1": ("yells", "yelling sounds/1yell1.wav", {"cut": 1.0}),
    "shout_2": ("yells", "yelling sounds/1yell2.wav", {"cut": 1.0}),
    "shout_3": ("yells", "yelling sounds/2yell1.wav", {"cut": 1.0}),
    "shout_4": ("yells", "yelling sounds/2yell3.wav", {"cut": 1.0}),
    "shout_5": ("yells", "yelling sounds/3yell3.wav", {"cut": 1.0}),
    "shout_6": ("yells", "yelling sounds/3yell4.wav", {"cut": 1.0}),
}

## Music (stereo), roguish and playful medieval: output -> file key. Tracks made as
## seamless loops keep their ends.
LOOPS = ["music_quiet", "music_undead", "music_tension"]
MUSIC = {
    "music_quiet": "inn",
    "music_combat": "thieves",
    "music_barons": "tavern",
    "music_empire": "feast",
    "music_horde": "orcs",
    "music_undead": "goblins",
    "music_beasts": "bagpipes",
    "music_tension": "raiders",
    "music_victory": "rejoicing",
    "music_defeat": "defeat",
}

SFX_MEAN = -20.0
MUSIC_MEAN = -18.0
PEAK = -1.0


def fetch(cache, key):
    name = FILES[key]
    local = os.path.join(cache, urllib.request.url2pathname(name).replace(" ", "_"))
    if not os.path.exists(local):
        print("download", name)
        urllib.request.urlretrieve(OGA + name, local)
    return local


def unpack(cache, key):
    """The folder an archive is unpacked into (the file itself when it is not one)."""
    local = fetch(cache, key)
    if not local.endswith((".zip", ".7z")):
        return local
    folder = local + ".d"
    if not os.path.isdir(folder):
        if local.endswith(".zip"):
            with zipfile.ZipFile(local) as archive:
                archive.extractall(folder)
        else:
            import py7zr

            with py7zr.SevenZipFile(local) as archive:
                archive.extractall(folder)
    return folder


def source(cache, key, member):
    base = unpack(cache, key)
    if not member:
        return base
    for top, _dirs, names in os.walk(base):
        for name in names:
            path = os.path.join(top, name)
            if path.replace(os.sep, "/").endswith("/" + member) and "__MACOSX" not in path:
                return path
    sys.exit("missing %s in %s" % (member, FILES[key]))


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


## Trims the silence at both ends (and the tail past [cut]), fades the end out.
TRIM = (
    "silenceremove=start_periods=1:start_threshold=-50dB,areverse,"
    "silenceremove=start_periods=1:start_threshold=-55dB,areverse"
)


def effect(cache, work, name, key, member, options):
    inputs = ["-i", source(cache, key, member)]
    graph = "[0:a]aresample=44100[a0];"
    layers = ["[a0]"]
    for i, (other_key, other_member, delay) in enumerate(options.get("mix", []), start=1):
        inputs += ["-i", source(cache, other_key, other_member)]
        ms = int(delay * 1000)
        graph += "[%d:a]aresample=44100,adelay=%d|%d[a%d];" % (i, ms, ms, i)
        layers.append("[a%d]" % i)
    if len(layers) > 1:
        graph += "%samix=inputs=%d:normalize=0[m];[m]" % ("".join(layers), len(layers))
    else:
        graph += "[a0]"
    chain = [TRIM]
    if options.get("loop"):
        chain.append("afade=t=in:d=0.25,areverse,afade=t=in:d=0.25,areverse")
    if "cut" in options:
        cut = options["cut"]
        chain.append("atrim=0:%g,afade=t=out:st=%g:d=%g" % (cut, cut * 0.7, cut * 0.3))
    graph += ",".join(chain) + "[out]"
    raw = os.path.join(work, name + ".wav")
    channels = "2" if options.get("stereo") else "1"
    ffmpeg(*inputs, "-filter_complex", graph, "-map", "[out]", "-ac", channels, raw)
    encode(raw, os.path.join(OUT, name + ".ogg"), options.get("mean", SFX_MEAN), "5")


def music(cache, work, name, key):
    raw = os.path.join(work, name + ".wav")
    trim = ["-af", TRIM] if name not in LOOPS else []
    ffmpeg("-i", source(cache, key, ""), *trim, "-ac", "2", "-ar", "44100", raw)
    encode(raw, os.path.join(OUT, name + ".ogg"), MUSIC_MEAN, "4")


def encode(raw, out, mean_target, quality):
    mean, peak = levels(raw)
    gain = min(mean_target - mean, PEAK - peak)
    ffmpeg("-i", raw, "-af", "volume=%.2fdB" % gain, "-c:a", "libvorbis", "-q:a", quality, out)
    print("%-22s gain %+5.1f dB" % (os.path.basename(out), gain))


def main():
    cache = os.path.join(tempfile.gettempdir(), "black_day_audio")
    if len(sys.argv) > 1:
        cache = sys.argv[1]
    work = os.path.join(cache, "work")
    os.makedirs(work, exist_ok=True)
    for name, (key, member, options) in EFFECTS.items():
        effect(cache, work, name, key, member, options)
    for name, key in MUSIC.items():
        music(cache, work, name, key)


if __name__ == "__main__":
    main()
