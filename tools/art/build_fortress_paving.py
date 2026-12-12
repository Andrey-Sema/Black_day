"""Paint the tileable stone paving used by the gate road, the courtyard and the ring roads.

0.26.0: the old tile was a brick wall laid flat - long slabs in straight courses, each with a
cartoon bevel and its own green, pink or yellow tint, so the yards read as patchwork. Paving
in a castle yard is irregular flagstones and setts bedded in earth: stones of one limestone
with only a little variation, rounded worn tops lit by the battle's low south-western sun,
dark earth and moss in the joints, and broad patches where traffic and rain have darkened or
bleached them.

The stones are a weighted Voronoi diagram laid out on the ground (world units), so they stay
round after the game squashes the tile into the battle projection (the shader maps a tile to
246 x 106 projected px, 0.66 deep). Everything is periodic: the tile repeats without a seam.

The alpha channel is each stone's rank (0.1..0.95, joints 1.0). The ground shader lays a stone
only where its paving cover exceeds the rank, so a paved patch breaks up stone by stone into
the grass at its edges, with grass in the joints, instead of fading in as a translucent decal
(stonewatch_ground.gdshader, lay_stones).

Usage: python3 tools/art/build_fortress_paving.py [--preview=PATH]
"""
import sys
from pathlib import Path

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "assets/art/terrain/march/fortress_paving.png"
SIZE = (768, 384)
# The ground one tile covers (world units): the shader's 246 x 106 projected px, unsquashed.
WORLD = (246.0, 106.0 / 0.66)
SUPER = 2
# Stones about 8 units across (~1 m): a few large flags among smaller setts.
CELL = 8.0
JITTER = .86
JOINT = .2  # half the joint, world units
BEVEL = .8  # how far in from the joint a stone's worn edge rounds over
# Limestone of the walls (docs/art/ENVIRONMENT_PRODUCTION.md, material 01), a little cooler and
# darker where trodden; no green or pink stones.
STONES = np.array([(150, 137, 111), (143, 132, 110), (157, 143, 115), (138, 128, 108),
                   (148, 139, 120), (160, 147, 121), (133, 121, 99)], float)
EARTH = np.array((92, 81, 61), float)
MOSS = np.array((88, 92, 58), float)
# Towards the light: the bake's sun (.6, .48, -1) comes from the west and the camera's side.
LIGHT = np.array((-.6, .48, 1.0)) / np.linalg.norm((-.6, .48, 1.0))


def periodic_noise(rng, shape, octaves):
    """Smooth noise that tiles: a sum of waves with whole numbers of periods across the tile."""
    h, w = shape
    v, u = np.mgrid[0:h, 0:w]
    u = u / w * 2 * np.pi
    v = v / h * 2 * np.pi
    out = np.zeros(shape)
    for fu, fv, amp in octaves:
        for _ in range(3):
            a, b = rng.integers(-fu, fu + 1), rng.integers(-fv, fv + 1)
            out += amp * np.sin(a * u + b * v + rng.uniform(0, 2 * np.pi))
    return out / max(1e-6, np.abs(out).max())


def stones(rng, shape):
    """Per pixel: the nearest stone's index, the distance to its edge (world units) and the
    offset from its seed, for a weighted Voronoi diagram on the periodic ground tile."""
    h, w = shape
    nx, ny = round(WORLD[0] / CELL), round(WORLD[1] / CELL)
    sx, sy = WORLD[0] / nx, WORLD[1] / ny
    gx, gy = np.meshgrid(np.arange(nx), np.arange(ny))
    seeds = np.stack([(gx + .5 + rng.uniform(-.5, .5, gx.shape) * JITTER) * sx,
                      (gy + .5 + rng.uniform(-.5, .5, gy.shape) * JITTER) * sy], -1)
    # Additive weights: a few stones grow into large flags, the rest stay setts.
    weight = rng.choice([0.0, 0.0, 0.0, .9, 1.6, 2.6], size=gx.shape) * rng.uniform(.6, 1, gx.shape)
    v, u = np.mgrid[0:h, 0:w]
    px = (u + .5) / w * WORLD[0]
    py = (v + .5) / h * WORLD[1]
    cx = np.floor(px / sx).astype(int)
    cy = np.floor(py / sy).astype(int)
    best = np.full(shape, np.inf)
    second = np.full(shape, np.inf)
    index = np.zeros(shape, int)
    off = np.zeros(shape + (2,))
    for dy in range(-2, 3):
        for dx in range(-2, 3):
            ix, iy = cx + dx, cy + dy
            wrap_x, wrap_y = np.floor_divide(ix, nx), np.floor_divide(iy, ny)
            jx, jy = ix - wrap_x * nx, iy - wrap_y * ny
            seed = seeds[jy, jx] + np.stack([wrap_x * WORLD[0], wrap_y * WORLD[1]], -1)
            delta = np.stack([px, py], -1) - seed
            dist = np.hypot(delta[..., 0], delta[..., 1]) - weight[jy, jx]
            closer = dist < best
            second = np.where(closer, best, np.minimum(second, dist))
            best = np.where(closer, dist, best)
            index = np.where(closer, jy * nx + jx, index)
            off = np.where(closer[..., None], delta, off)
    return index, (second - best) / 2, off, nx * ny


def paint(seed=1931):
    rng = np.random.default_rng(seed)
    h, w = SIZE[1] * SUPER, SIZE[0] * SUPER
    index, edge, off, count = stones(rng, (h, w))
    tone = STONES[rng.integers(0, len(STONES), count)] * rng.uniform(.93, 1.06, (count, 1))
    rank = rng.uniform(.1, .95, count)
    # Each stone sits a little out of level and is worn into a low dome.
    tilt = rng.normal(0, .045, (count, 2))
    inner = np.clip((edge - JOINT) / BEVEL, 0, 1)
    stone = edge > JOINT
    height = np.where(stone, np.sqrt(inner) * .9, 0.0)
    height += np.where(stone, (off * tilt[index]).sum(-1) * .25, 0.0)
    # Softened a little (periodically, so the tile still repeats): no hard ridge down a narrow
    # stone's middle, which read as a crack.
    for _ in range(2):
        height = (height + np.roll(height, 1, 0) + np.roll(height, -1, 0)
                  + np.roll(height, 1, 1) + np.roll(height, -1, 1)) / 5
    # Normals from the height field (world units per px on each axis).
    du = WORLD[0] / w
    dv = WORLD[1] / h
    gy, gx = np.gradient(height)
    normal = np.stack([-gx / du, -gy / dv, np.ones_like(height)], -1)
    normal /= np.linalg.norm(normal, axis=-1, keepdims=True)
    lit = np.clip(normal @ LIGHT, 0, 1)
    shade = .58 + .52 * lit
    # Broad wear: trodden darker, bleached lighter, a few stones' worth across.
    wear = periodic_noise(rng, (h, w), ((3, 2, 1.0), (7, 4, .45)))
    grain = rng.normal(0, 1, (h, w))
    colour = tone[index] * shade[..., None] * (1 + .07 * wear)[..., None]
    colour *= (1 + .035 * grain)[..., None]
    # A stone's rim stays darker where grit packs against it (occlusion beside the joint).
    colour *= (.86 + .14 * np.clip(inner * 2.2, 0, 1))[..., None]
    moss = np.clip(periodic_noise(rng, (h, w), ((9, 6, 1.0), (19, 12, .6))) * 1.4 - .25, 0, 1)
    joint = EARTH * (1 + .1 * grain)[..., None] * (1 - moss[..., None]) + MOSS * moss[..., None]
    soft = np.clip((edge - JOINT + .15) / .3, 0, 1)[..., None]
    colour = joint * (1 - soft) + colour * soft
    colour *= 1.08
    alpha = np.where(edge > JOINT * .6, rank[index], 1.0)
    rgba = np.concatenate([np.clip(colour, 0, 255), alpha[..., None] * 255], -1).astype(np.uint8)
    image = Image.fromarray(rgba, "RGBA")
    # The rank must not blend between stones: take it from the full-size picture by nearest.
    small = image.convert("RGB").resize(SIZE, Image.Resampling.LANCZOS)
    ranks = image.getchannel("A").resize(SIZE, Image.Resampling.NEAREST)
    small.putalpha(ranks)
    return small


def main():
    image = paint()
    image.save(OUT)
    for arg in sys.argv[1:]:
        if arg.startswith("--preview="):
            preview = Image.new("RGB", (SIZE[0] * 2, SIZE[1] * 2))
            for x in (0, SIZE[0]):
                for y in (0, SIZE[1]):
                    preview.paste(image.convert("RGB"), (x, y))
            preview.save(arg[len("--preview="):])


if __name__ == "__main__":
    main()
