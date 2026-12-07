"""Derives the campaign map paintings of acts 6-9 from the approved act 1-5 paintings.

Each act gets its own land: crops of two source paintings (mirrored left to right only, never
upside down, so the light and the buildings stay upright), scaled at most 1.5x (Lanczos),
blended along a soft irregular seam and graded for the act's season and weather:
  6  the Tarn country: autumn lakes and fords (act 2 marsh + act 3 orchards), warm grade;
  7  the Fens: drowned reeds under fog (act 2 + act 4 shallows), grey-green, night fog banks;
  8  the Salt Coast: summer cliffs and harbour (act 4 mirrored + act 1 meadows), warm sun;
  9  the Dawn March: snowbound passes (act 5 + act 3 hills), snow on every lit slope, cold
     shadow and the first dawn glow from the east.
Edges are darkened (vignette) so the plaques and roads of RouteBoard read over the land.

    python3 tools/art/derive_act_maps.py [--only=6,9] [--preview=dir]
"""

import os
import sys

import numpy as np
from PIL import Image, ImageFilter

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
MAP_DIR = os.path.join(ROOT, "assets", "art", "ui", "map")
SIZE = (2090, 1100)


def load(act):
    return Image.open(os.path.join(MAP_DIR, "act_%d.png" % act)).convert("RGB")


def crop(img, fx, fy, scale, mirror=False):
    """A SIZE frame of [img] seen at [scale] (<= 1.5), optionally mirrored; [fx] and [fy]
    (0..1) place the cut between the left/top and right/bottom edges."""
    assert 1.0 <= scale <= 1.5
    w, h = SIZE[0] / scale, SIZE[1] / scale
    if mirror:
        img = img.transpose(Image.FLIP_LEFT_RIGHT)
    x, y = fx * (img.width - w), fy * (img.height - h)
    box = (x, y, x + w, y + h)
    return img.resize(SIZE, Image.LANCZOS, box=box)


def field(seed, cell):
    """Smooth value noise in 0..1 over the frame."""
    rng = np.random.default_rng(seed)
    gw, gh = SIZE[0] // cell + 3, SIZE[1] // cell + 3
    small = Image.fromarray((rng.random((gh, gw)) * 255).astype(np.uint8), "L")
    big = small.resize((gw * cell, gh * cell), Image.BICUBIC).crop((cell, cell, cell + SIZE[0], cell + SIZE[1]))
    return np.asarray(big, dtype=np.float32) / 255.0


def seam(a, b, mask):
    m = mask[..., None]
    return a * (1.0 - m) + b * m


def soft_mask(fn, seed, wobble=90.0, blur=60):
    """A mask from a function of (x, y) in px, its edge pushed about by noise and blurred."""
    ys, xs = np.mgrid[0:SIZE[1], 0:SIZE[0]].astype(np.float32)
    n = (field(seed, 160) - 0.5) * 2.0 * wobble + (field(seed + 1, 50) - 0.5) * wobble * 0.4
    hard = (fn(xs, ys) + n > 0).astype(np.float32)
    img = Image.fromarray((hard * 255).astype(np.uint8), "L").filter(ImageFilter.GaussianBlur(blur))
    return np.asarray(img, dtype=np.float32) / 255.0


def arr(img):
    return np.asarray(img, dtype=np.float32) / 255.0


def lum(a):
    return a[..., 0] * 0.3 + a[..., 1] * 0.59 + a[..., 2] * 0.11


def saturate(a, k):
    l = lum(a)[..., None]
    return l + (a - l) * k


def tint(a, color, share):
    return a * (1.0 - share) + np.array(color, dtype=np.float32) / 255.0 * share


def multiply(a, color):
    return a * (np.array(color, dtype=np.float32) / 255.0)


def vignette(a, strength=0.42):
    ys, xs = np.mgrid[0:SIZE[1], 0:SIZE[0]].astype(np.float32)
    dx = (xs / SIZE[0] - 0.5) * 2.0
    dy = (ys / SIZE[1] - 0.5) * 2.0
    d = np.clip(np.sqrt(dx * dx * 0.8 + dy * dy * 0.9) - 0.45, 0, 1)
    return a * (1.0 - strength * d * d)[..., None]


def greens_to(a, color, share):
    """Moves green-yellow foliage and grass towards [color] (autumn, sun-scorched)."""
    r, g, b = a[..., 0], a[..., 1], a[..., 2]
    green = np.clip((g - b) * 4.0 - np.abs(r - g) * 1.5, 0, 1) * share
    target = np.array(color, dtype=np.float32) / 255.0 * (lum(a)[..., None] / 0.42)
    return a * (1.0 - green[..., None]) + np.clip(target, 0, 1) * green[..., None]


def fog(a, seed, amount, color=(176, 184, 178)):
    n = field(seed, 220) * 0.7 + field(seed + 5, 70) * 0.3
    bank = np.clip((n - 0.38) * 2.2, 0, 1) * amount
    return tint(a, color, 1.0)[..., :] * bank[..., None] + a * (1.0 - bank[..., None])


def snow(a, seed):
    """Snow on the lit, gentle ground: bright and smooth places whiten, dark woods stay dark."""
    l = lum(a)
    smooth = np.asarray(Image.fromarray((l * 255).astype(np.uint8), "L").filter(
        ImageFilter.GaussianBlur(3)), dtype=np.float32) / 255.0
    # Lit slopes face up-left: brighter than the ground just below-right of them.
    shifted = np.roll(np.roll(smooth, 4, axis=0), 4, axis=1)
    lit = np.clip((smooth - shifted) * 6.0 + 0.5, 0, 1)
    cover = np.clip((smooth - 0.16) * 3.2, 0, 1) * (0.55 + 0.45 * lit)
    cover *= 0.75 + 0.25 * field(seed, 40)
    cover = np.clip(cover * 1.15, 0, 0.92)
    white = np.array([232, 236, 242], dtype=np.float32) / 255.0
    shade = np.array([150, 166, 192], dtype=np.float32) / 255.0
    flake = white * (0.72 + 0.28 * lit[..., None]) + shade * (0.28 - 0.28 * lit[..., None])
    flake *= (0.82 + 0.3 * l[..., None])
    return a * (1.0 - cover[..., None]) + flake * cover[..., None]


def glow(a, cx, cy, radius, color, share):
    ys, xs = np.mgrid[0:SIZE[1], 0:SIZE[0]].astype(np.float32)
    d = np.sqrt((xs - cx) ** 2 + (ys - cy) ** 2) / radius
    k = np.clip(1.0 - d, 0, 1) ** 2 * share
    c = np.array(color, dtype=np.float32) / 255.0
    screen = 1.0 - (1.0 - a) * (1.0 - c)
    return a * (1.0 - k[..., None]) + screen * k[..., None]


def act_6():
    marsh = arr(crop(load(2), 0.7, 0.8, 1.24, mirror=True))
    orchard = arr(crop(load(3), 0.35, 0.3, 1.25))
    # Orchards and mills on the northern rise, the tarns and fords below them.
    m = soft_mask(lambda x, y: y - 430 - 0.08 * x, 61, 110, 70)
    a = seam(orchard, marsh, m)
    a = greens_to(a, (170, 128, 62), 0.42)
    a = saturate(a, 0.86)
    a = multiply(a, (250, 242, 228))
    a = fog(a, 66, 0.16, (196, 186, 160))
    return vignette(a)


def act_7():
    fen = arr(crop(load(2), 0.1, 1.0, 1.32))
    shallows = arr(crop(load(4), 0.0, 0.5, 1.4, mirror=True))
    m = soft_mask(lambda x, y: (x - 1250) * 0.9 + (y - 600) * 0.4, 71, 140, 90)
    a = seam(fen, shallows, m * 0.85)
    a = saturate(a, 0.62)
    a = greens_to(a, (112, 118, 74), 0.45)
    a = multiply(a, (196, 212, 204))
    a = fog(a, 77, 0.34, (150, 164, 158))
    a = fog(a, 78, 0.18, (120, 134, 132))
    return vignette(a, 0.55)


def act_8():
    coast = arr(crop(load(4), 1.0, 0.8, 1.22, mirror=True))
    meadow = arr(crop(load(1), 0.2, 1.0, 1.5, mirror=True))
    # The sea and its cliffs on the west (left after the mirror), meadows inland to the east.
    m = soft_mask(lambda x, y: x - 1500 + 0.12 * y, 81, 90, 80)
    a = seam(coast, meadow, m * 0.8)
    # Summer: the frost-grey turf of the cold coast turns to sun-dried grass.
    r, g, b = a[..., 0], a[..., 1], a[..., 2]
    grey_turf = np.clip(1.0 - np.abs(r - g) * 8.0, 0, 1) * np.clip((r - b) * 6.0, 0, 1)
    a = a * (1.0 - 0.45 * grey_turf[..., None]) + multiply(a, (236, 250, 170)) * 0.45 * grey_turf[..., None]
    a = saturate(a, 1.12)
    a = multiply(a, (255, 246, 226))
    a = glow(a, 200, 80, 900, (255, 214, 150), 0.22)
    return vignette(a)


def act_9():
    passes = arr(crop(load(5), 0.6, 0.3, 1.22, mirror=True))
    hills = arr(crop(load(3), 0.5, 1.0, 1.4, mirror=True))
    m = soft_mask(lambda x, y: (y - 760) - 0.15 * (x - 1000), 91, 100, 70)
    a = seam(passes, hills, m * 0.7)
    a = saturate(a, 0.55)
    a = snow(a, 93)
    a = np.clip((a - 0.5) * 1.12 + 0.53, 0, 1)
    a = multiply(a, (222, 230, 248))
    a = glow(a, SIZE[0] - 120, 60, 1100, (255, 186, 140), 0.38)
    a = fog(a, 97, 0.12, (214, 222, 236))
    return vignette(a, 0.5)


ACTS = {6: act_6, 7: act_7, 8: act_8, 9: act_9}


def main():
    only = list(ACTS)
    preview = None
    for arg in sys.argv[1:]:
        if arg.startswith("--only="):
            only = [int(s) for s in arg[7:].split(",")]
        elif arg.startswith("--preview="):
            preview = arg[10:]
    for act in only:
        a = ACTS[act]()
        img = Image.fromarray(np.clip(a * 255.0 + 0.5, 0, 255).astype(np.uint8), "RGB")
        if preview:
            img.resize((1045, 550), Image.LANCZOS).save(os.path.join(preview, "act_%d.png" % act))
        else:
            img.save(os.path.join(MAP_DIR, "act_%d.png" % act), optimize=True)
        print("act", act)


if __name__ == "__main__":
    main()
