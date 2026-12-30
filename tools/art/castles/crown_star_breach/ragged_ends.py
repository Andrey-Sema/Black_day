"""Local chipped faces for Crown/Star's existing open outer breaches (native bake pixels)."""
from __future__ import annotations

import random
from typing import Callable

import numpy as np
from PIL import Image

# The east curtain is at the atlas origin; the west inner curtain is 1536
# screen px left of it. Do not repaint the salient garden or tower foundations.
CENTERS = (-1, -1538)
DEPTH, SPAN, LIFT = 0.66, 64, 60
DENSITY = 1.5
OWNED_WIDTH = 68.0


def isolated(rgba: np.ndarray) -> list[list[tuple[int, int]]]:
    """Extract disconnected crystals of the existing Blender-painted rubble."""
    alpha = rgba[..., 3] >= 28
    h, w = alpha.shape
    seen: set[tuple[int, int]] = set()
    pieces = []
    for y, x in zip(*np.nonzero(alpha)):
        node = (int(y), int(x))
        if node in seen:
            continue
        island = [node]
        seen.add(node)
        for yy, xx in island:
            for dy, dx in ((1, 0), (0, 1), (-1, 0), (0, -1), (1, 1), (-1, -1), (-1, 1), (1, -1)):
                iy, ix = yy + dy, xx + dx
                if 0 <= iy < h and 0 <= ix < w and alpha[iy, ix] and (iy, ix) not in seen:
                    seen.add((iy, ix))
                    island.append((iy, ix))
        if 8 <= len(island) <= 420 and all(1 < yy < h - 2 and 1 < xx < w - 2 for yy, xx in island):
            pieces.append(island)
    return pieces


def extract(rgba: np.ndarray, piece: list[tuple[int, int]]) -> Image.Image | None:
    yy, xx = zip(*piece)
    a, b, c, d = min(xx), min(yy), max(xx) + 1, max(yy) + 1
    if c - a not in range(5, 31) or d - b not in range(3, 21):
        return None
    chunk = np.zeros((d - b, c - a, 4), dtype=np.uint8)
    for y, x in piece:
        chunk[y - b, x - a] = rgba[y, x]
    return Image.fromarray(chunk)


def grouped_rubble(
    patch: np.ndarray, rng: random.Random, inner: bool, donors: list
) -> np.ndarray:
    """Replace chains of tiny disconnected fragments with irregular local groups."""
    rubble = isolated(patch)
    if not rubble:
        return patch
    h, w = patch.shape[:2]
    local = [tile for p in rubble if len(p) >= 24 for tile in [extract(patch, p)] if tile is not None]
    if not local and not donors:
        return patch
    # Keep support and every big authored mesh. Remove only detached small debris from the
    # first and last thirds. This breaks the raster line without smoothing the actual wall.
    for piece in rubble:
        if len(piece) <= 36 and (max(p[0] for p in piece) < 22 or min(p[0] for p in piece) >= h - 19):
            for y, x in piece:
                patch[y, x] = 0
    out = Image.new("RGBA", (w, h))
    for top in (True, False):
        if inner and rng.random() < 0.47:
            continue
        bank = [p for p in rubble if 9 <= len(p) <= 180 and (max(q[0] for q in p) < 24 if top else min(q[0] for q in p) > h - 22)]
        if bank:
            mark = rng.choice(bank)
            sx = sum(q[1] for q in mark) / len(mark)
        else:
            sx = w * rng.uniform(0.24, 0.74)
        sx = max(19.0, min(w - 19.0, sx))
        base = rng.uniform(9, 17) if top else h - rng.uniform(9, 16)
        count = rng.choice([2, 2, 3, 4]) if not inner else rng.choice([2, 2, 3])
        for i in range(count):
            tiles = local + donors
            stone = rng.choice(tiles)
            target = rng.uniform(10.0, 22.0) if i == 0 else rng.uniform(7.0, 15.0)
            factor = target / stone.width
            if factor < 1:
                factor = 1
            factor = min(factor, 1.75)
            width = max(1, round(stone.width * factor))
            height = max(1, round(stone.height * factor))
            stone = stone.resize((width, height), Image.Resampling.LANCZOS)
            if rng.random() < 0.4:
                stone = stone.transpose(Image.Transpose.FLIP_LEFT_RIGHT)
            x = round(sx + rng.uniform(-10, 12) + (i % 2 - 0.5) * 12 - width / 2)
            y = round(base + rng.uniform(-5, 6) - height / 2)
            out.alpha_composite(stone, (x, y))
    detail = np.array(out)
    detail[22 : h - 19, :, 3] = 0
    detail[patch[..., 3] >= 240, 3] = 0
    return np.array(Image.alpha_composite(Image.fromarray(patch), Image.fromarray(detail)))


def ragged_lip(patch: np.ndarray, pristine: np.ndarray, rng: random.Random) -> np.ndarray:
    """Keep uneven, attached teeth of the previous standing bank.

    Main chooses an even/odd source only if the preceding along-wall module
    still stands. Do not apply this to ALL or the trailing edge: neither is a
    safe attachment. The opening begins 23 native pixels into the owner.
    """
    h, w = patch.shape[:2]
    additions = np.zeros_like(patch)
    x = round(w * rng.uniform(0.17, 0.30))
    for _ in range(rng.choice([3, 4, 4, 5])):
        width = rng.randrange(6, 13)
        high = rng.randrange(4, 16)
        low = max(4, high - rng.randrange(2, 8))
        for i in range(width):
            tx = x + i
            if not 12 < tx < w - 10 or not (pristine[0:2, tx, 3] > 166).all():
                continue
            toe = round(high + (low - high) * (i / max(1, width - 1)))
            toe += rng.choice([-1, 0, 0, 0, 1])
            for y in range(min(18, max(0, toe))):
                v = pristine[y, tx]
                if v[3] < 170 or patch[y, tx, 3] > 180:
                    continue
                # Light stone at the fresh edge; darker tiny liner below it.
                shade = 0.87 if y < toe - 3 else (1.10 if y < toe - 1 else 0.74)
                rgb = tuple(min(255, round(int(c) * shade)) for c in v[:3])
                additions[y, tx] = (*rgb, v[3])
        x += width + rng.choice([0, 0, 1, 2])
    return np.array(Image.alpha_composite(Image.fromarray(patch), Image.fromarray(additions)))



def refine(
    image: Image.Image,
    intact: Image.Image,
    cells: list,
    rect: Callable,
    number: int,
    state: str,
    origin: tuple[int, int],
) -> Image.Image:
    frame = np.array(image)
    reference = np.array(intact)
    # Work in a single cell row. Split front/rear shelves remain exact at y=469,
    # and stones added on either shelf are drawn from the same seeded object.
    select = {"even": 0, "odd": 1, "all": -1}[state]
    for side, center in enumerate(CENTERS):
        patches = []
        for place in range(2, 24):
            if place in (9, 16) or (select >= 0 and place % 2 != select):
                continue
            top = place * SPAN * DEPTH - LIFT
            bottom = top + SPAN * DEPTH
            # Draw localized native pixel patch, then enter only through cells' overlaps.
            xs = round((center - OWNED_WIDTH / 2 + origin[0]) * DENSITY)
            xe = round((center + OWNED_WIDTH / 2 + origin[0]) * DENSITY)
            ys = round((top + origin[1]) * DENSITY)
            ye = round((bottom + origin[1]) * DENSITY)
            w, h = xe - xs, ye - ys
            spans = []
            patch = np.zeros((h, w, 4), dtype=np.uint8)
            full = patch.copy()
            for cell in cells:
                x0, y0, x1, y1 = rect(cell, DENSITY)
                a, b, c, d = max(x0, xs), max(y0, ys), min(x1, xe), min(y1, ye)
                if a >= c or b >= d:
                    continue
                u, v = cell[4:6]
                take = np.s_[v + b - y0 : v + d - y0, u + a - x0 : u + c - x0]
                pos = np.s_[b - ys : d - ys, a - xs : c - xs]
                patch[pos] = frame[take]
                full[pos] = reference[take]
                spans.append((take, pos))
            if not spans or (patch[..., 3] < 32).mean() < 0.42:
                continue
            patches.append((place, patch, full, spans))
        donors = []
        for _, patch, _, _ in patches:
            for piece in isolated(patch):
                if 34 <= len(piece) <= 290:
                    tile = extract(patch, piece)
                    if tile is not None:
                        donors.append(tile)
        for place, patch, full, spans in patches:
            rng = random.Random(5249 * number + 139 * side + 1009 * place)
            cut = grouped_rubble(patch.copy(), rng, state == "all", donors)
            if state != "all":
                cut = ragged_lip(cut, full, rng)
            for take, pos in spans:
                frame[take] = cut[pos]
    return Image.fromarray(frame)
