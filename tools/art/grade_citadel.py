"""Tones the courtyard's painted buildings into the battle frame.

The ImageGen elevations in assets/art/fortress/citadel came in at different saturations
(0.33 .. 0.60 mean HSV saturation over opaque pixels); the hottest (houses, bakehouse,
market, tiltyard) jumped out of the meadow while the smithy, well and school, which sit at
~0.35, already read as part of the yard. The grade brings every sprite above TARGET_SAT down
to it (hue kept, so red tiles stay red and slate stays blue-grey), pulls the brightest plaster
a little under white and lets a little of the meadow's olive bounce light into every sprite,
the same air as the village houses (tools/art/paint_kit.py, grade()).

The grade always starts from the untouched originals in git (SOURCE_COMMIT), so running it
again gives the same files. A new or repainted sprite: commit the original, point
SOURCE_COMMIT at that commit and run the script.

    python3 tools/art/grade_citadel.py [--check]

--check prints the before/after saturation and writes nothing.
"""

import io
import os
import subprocess
import sys

import numpy as np
from PIL import Image, ImageEnhance

ROOT = os.path.normpath(os.path.join(os.path.dirname(__file__), "..", ".."))
DIR = "assets/art/fortress/citadel"
SOURCE_COMMIT = "a192fe1"  # last commit with the ungraded elevations
TARGET_SAT = 0.48  # mean saturation the hottest sprites come down to
MIN_FACTOR = 0.82  # never take more colour than this
CEIL = 0.965  # brightest value after the grade
AIR = (122, 116, 76)  # meadow bounce light, as in paint_kit.GRADE_AIR
AIR_SHARE = 0.025


def _original(name):
    blob = subprocess.run(["git", "show", f"{SOURCE_COMMIT}:{DIR}/{name}"], cwd=ROOT,
                          check=True, capture_output=True).stdout
    return Image.open(io.BytesIO(blob)).convert("RGBA")


def saturation(img):
    a = np.asarray(img, dtype=np.float32) / 255.0
    rgb = a[..., :3][a[..., 3] > 0.9]
    mx = rgb.max(axis=1)
    mn = rgb.min(axis=1)
    return float(np.mean((mx - mn) / np.maximum(mx, 1e-6)))


def grade(img):
    sat = saturation(img)
    factor = min(1.0, max(MIN_FACTOR, TARGET_SAT / sat)) if sat > 0 else 1.0
    alpha = img.getchannel("A")
    rgb = ImageEnhance.Color(img.convert("RGB")).enhance(factor)
    arr = np.asarray(rgb, dtype=np.float32) / 255.0
    arr = arr * CEIL
    air = np.array(AIR, dtype=np.float32) / 255.0
    arr = arr * (1.0 - AIR_SHARE) + air * AIR_SHARE
    out = Image.fromarray(np.clip(arr * 255.0 + 0.5, 0, 255).astype(np.uint8), "RGB")
    out = out.convert("RGBA")
    out.putalpha(alpha)
    return out, factor


def main():
    check = "--check" in sys.argv[1:]
    listing = subprocess.run(["git", "ls-tree", "--name-only", f"{SOURCE_COMMIT}:{DIR}"],
                             cwd=ROOT, check=True, capture_output=True, text=True).stdout
    for name in sorted(n for n in listing.split() if n.endswith(".png")):
        src = _original(name)
        out, factor = grade(src)
        print(f"{name:26s} sat {saturation(src):.3f} -> {saturation(out):.3f} (x{factor:.2f})")
        if not check:
            out.save(os.path.join(ROOT, DIR, name), optimize=True)


if __name__ == "__main__":
    main()
