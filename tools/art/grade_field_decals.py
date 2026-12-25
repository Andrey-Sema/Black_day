#!/usr/bin/env python3
"""Turns the autumn-gold undergrowth of the painted field decals to summer green.

The decals (assets/art/terrain/landscape: meadow, hedgerow, reeds, limestone, ferns) were painted
with golden leaves; at battle zoom they read as yellow smears on the green meadow. Only the
yellow and orange foliage turns; stone, bark, blossom and berries keep their colour. The season
grade (BattlefieldDressing) still browns the decals in autumn.
The originals are read from git, so a second run gives the same files.

    python3 tools/art/grade_field_decals.py
"""
import io
import subprocess
from pathlib import Path

import numpy as np
from PIL import Image

SOURCE_COMMIT = "0a66375b"
FOLDER = "assets/art/terrain/landscape"
# How far each picture's gold goes to green.
SHARE = {"meadow": 0.85, "hedgerow": 0.8, "reeds": 0.6, "limestone": 0.85, "ferns": 0.45}
ROOT = Path(__file__).resolve().parents[2]


def grade(picture: np.ndarray, share: float) -> np.ndarray:
    rgb = picture[..., :3].astype(np.float32) / 255.0
    high, low = rgb.max(-1), rgb.min(-1)
    chroma = high - low
    saturation = chroma / np.maximum(high, 1e-4)
    red, green, blue = rgb[..., 0], rgb[..., 1], rgb[..., 2]
    # Hue in degrees for the red..yellow..green sector, the only one that turns.
    hue = np.where(
        red >= green,
        60.0 * (green - blue) / np.maximum(chroma, 1e-4),
        120.0 - 60.0 * (red - blue) / np.maximum(chroma, 1e-4),
    )
    leaf = np.clip((hue - 18.0) / 14.0, 0, 1) * np.clip((86.0 - hue) / 12.0, 0, 1)
    leaf *= np.clip((saturation - 0.3) / 0.2, 0, 1) * (blue <= green + 0.02) * share
    luma = rgb @ np.array([0.3, 0.59, 0.11], np.float32)
    green_leaf = np.stack([luma * 0.92, luma * 1.12, luma * 0.52], -1)
    out = rgb + (green_leaf - rgb) * leaf[..., None]
    result = picture.copy()
    result[..., :3] = np.clip(out * 255.0 + 0.5, 0, 255).astype(np.uint8)
    return result


def main() -> None:
    for name, share in SHARE.items():
        path = f"{FOLDER}/{name}.png"
        source = subprocess.run(
            ["git", "show", f"{SOURCE_COMMIT}:{path}"], cwd=ROOT, check=True, capture_output=True
        ).stdout
        picture = np.asarray(Image.open(io.BytesIO(source)).convert("RGBA"))
        Image.fromarray(grade(picture, share)).save(ROOT / path, optimize=True)
        print(path)


if __name__ == "__main__":
    main()
