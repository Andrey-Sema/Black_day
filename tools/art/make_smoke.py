"""Puffs of smoke for chimneys and smouldering buildings (assets/art/vfx/fx_smoke_puffs.png):
eight ragged clouds, 64 px each, a row of light-to-shadow grey the painter tints.

    python3 tools/art/make_smoke.py
"""
from pathlib import Path

import numpy as np
from PIL import Image

OUT = Path(__file__).resolve().parents[2] / "assets/art/vfx/fx_smoke_puffs.png"
CELL = 64
COUNT = 8
FINE = 4


def puff(seed):
    rng = np.random.default_rng(seed)
    n = CELL * FINE
    y, x = np.mgrid[0:n, 0:n] / n * 2 - 1
    dense = np.zeros((n, n))
    light = np.zeros((n, n))
    lobes = [(0.0, 0.0, .72)]
    for _ in range(16):
        a, d = rng.uniform(0, 2 * np.pi), rng.uniform(.2, .6)
        lobes.append((np.cos(a) * d, np.sin(a) * d * .85, rng.uniform(.24, .46)))
    for cx, cy, r in lobes:
        q = ((x - cx) ** 2 + (y - cy) ** 2) / (r * r)
        body = np.clip(1 - q, 0, 1) ** 1.3
        # Each lobe is a ball lit from the upper left.
        shade = np.clip(.72 - .34 * ((x - cx) * .55 + (y - cy) * .83) / r, .3, 1.1)
        light = light * (1 - body * .3) + shade * body * .3
        dense = 1 - (1 - dense) * (1 - body * .42)
    noise = np.zeros((n, n))
    for cells, amount in ((6, .5), (12, .3), (24, .2)):
        grid = Image.fromarray((rng.random((cells, cells)) * 255).astype(np.uint8))
        noise += np.asarray(grid.resize((n, n), Image.BICUBIC), float) / 255 * amount
    edge = np.clip((.99 - np.hypot(x, y)) / .3, 0, 1)
    alpha = np.clip(1.5 * dense * (.35 + 1.1 * noise) - .1, 0, 1) * edge
    tone = np.clip(light / np.maximum(dense, .05), .55, 1.0)
    out = np.dstack([(.35 * tone + .65 * np.clip(1.02 - .22 * (x * .5 + y), 0, 1)) * 255] * 3 + [alpha * 255]).clip(0, 255).astype(np.uint8)
    return Image.fromarray(out, "RGBA").resize((CELL, CELL), Image.LANCZOS)


sheet = Image.new("RGBA", (CELL * COUNT, CELL))
for i in range(COUNT):
    sheet.paste(puff(40 + i), (CELL * i, 0))
sheet.save(OUT, optimize=True)
