"""Bake seamless tiles of woodland and rock seen from the battle camera.

blender -b -t 4 -P tools/art/bake_forest_tile.py

The far countryside past the farms is a forest (or a mountainside on a pass). One tile repeats
across it without a seam: the trees are scattered over one period of the tile and every tree
near an edge is copied a period over, and their materials use object space so the copies match.
Output: assets/art/environment/ground/forest*.png and crags.png, 2 px per screen px.
"""
import math
import random
import sys
from pathlib import Path

import bpy

sys.path.insert(0, str(Path(__file__).resolve().parent))
import env_kit as K  # noqa: E402

OUT = Path(__file__).resolve().parents[2] / "assets/art/environment/ground"
# One period on screen (game px): wide and shallow like the camera's view of the ground.
WIDTH, TALL = 384, 256
PERIOD_Y = TALL / K.DEPTH


def tree(rng, x, y, tones, kind):
    leaf = K.mottled(rng.choice(tones), .07, spread=(.4, 1.5), bump=1.0, rough=.95,
                     occlusion=1.0, local=True)
    height = rng.uniform(70, 110)
    blobs = []
    if kind == "pine":
        for i in range(5):
            r = 22 * (1 - i / 5) + 4
            blobs.append(K.blob("tier", (x, y, K.up(height * (.2 + i * .15))),
                                (r, r * .9, K.up(height * .12)), leaf, rng, lumps=.35, subdiv=2))
    else:
        for _ in range(5):
            u = rng.uniform(0, math.tau)
            r = rng.uniform(0, 14)
            s = rng.uniform(17, 26)
            blobs.append(K.blob("leaf", (x + math.cos(u) * r, y + math.sin(u) * r,
                                         K.up(height * rng.uniform(.5, .85))), s, leaf, rng,
                                lumps=.3, subdiv=2))
    for blob in blobs:
        K.leafy(blob, size=.25, strength=.05, subdiv=1, local=True)
    return blobs


def copies(x, y):
    """The tile-period copies of a point that can show in the tile (trees near its edges)."""
    for dx in (-WIDTH, 0, WIDTH):
        for dy in (-PERIOD_Y, 0, PERIOD_Y):
            cx, cy = x + dx - WIDTH / 2, y + dy - PERIOD_Y / 2
            # Crowns rise north (up the screen): trees rooted south of the tile reach into it.
            if -WIDTH / 2 - 60 < cx < WIDTH / 2 + 60 and -PERIOD_Y / 2 - 190 < cy < PERIOD_Y / 2 + 60:
                yield cx, cy


def ground_plane(color):
    bpy.ops.mesh.primitive_plane_add(size=1.0)
    plane = bpy.context.active_object
    plane.scale = (WIDTH * 4, PERIOD_Y * 4, 1)
    plane.data.materials.append(K.mottled(color, .05, spread=(.5, 1.2), local=False))


def forest(name, tones, floor, kind, count):
    scene = K.reset()
    rng = random.Random(name)
    ground_plane(floor)
    spots = [(rng.uniform(0, WIDTH), rng.uniform(0, PERIOD_Y)) for _ in range(count)]
    for i, (x, y) in enumerate(spots):
        for cx, cy in copies(x, y):
            # Same seed for every copy of a tree: the same shape a period away.
            tree(random.Random(i * 7919), cx, cy, tones, kind)
    render(scene, name)


def crags(name):
    scene = K.reset()
    rng = random.Random(name)
    ground_plane("6d6556")
    rocks = [(rng.uniform(0, WIDTH), rng.uniform(0, PERIOD_Y), rng.uniform(18, 46))
             for _ in range(26)]
    for i, (x, y, s) in enumerate(rocks):
        for cx, cy in copies(x, y):
            local = random.Random(i * 104729)
            rock = K.mottled(local.choice(["7a7466", "8a8373", "6a655a"]), .05,
                             spread=(.45, 1.3), bump=1.3, occlusion=.7, local=True)
            K.blob("crag", (cx, cy, K.up(s * .3)), (s, s * .8, K.up(s * .9)), rock, local,
                   lumps=.55, subdiv=2)
            if i % 3 == 0:
                tree(random.Random(i * 31), cx + 30, cy - 20, ["3d5a3a", "466343"], "pine")
    render(scene, name)


def render(scene, name):
    sheet = K.Sheet(1, 1, WIDTH, TALL, TALL / 2)
    sheet.camera_and_light(scene, samples=32)
    scene.render.film_transparent = False
    sheet.render(scene, OUT / f"{name}.png")


OUT.mkdir(parents=True, exist_ok=True)
forest("forest", ["4a6429", "56702f", "3f5826", "60763a", "6b7c36"], "232c1a", "oak", 58)
forest("forest_pine", ["2f4834", "35503a", "3d5a3a"], "1f281a", "pine", 70)
forest("forest_autumn", ["8a7a34", "9a6a32", "5b6a30", "a8843c", "7a5a2c"], "30291c", "oak", 58)
crags("crags")
