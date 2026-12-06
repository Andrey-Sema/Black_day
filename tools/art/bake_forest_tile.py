"""Bake seamless tiles of woodland and rock seen from the battle camera.

blender -b -t 4 -P tools/art/bake_forest_tile.py [-- --only=forest,forest_pine,forest_autumn,crags]
    [--out=DIR]

The far countryside past the farms is a forest (or a mountainside on a pass). One tile repeats
across it without a seam: the trees are scattered over one period of the tile and every tree
near an edge is copied a period over, and their materials use object space so the copies match.
Output: assets/art/environment/ground/forest*.png and crags.png, 2 px per screen px.
"""
import math
import random
import sys
from pathlib import Path

import bmesh
import bpy

sys.path.insert(0, str(Path(__file__).resolve().parent))
import env_kit as K  # noqa: E402

OUT = Path(__file__).resolve().parents[2] / "assets/art/environment/ground"
# One period on screen (game px): wide and shallow like the camera's view of the ground.
WIDTH, TALL = 384, 256
PERIOD_Y = TALL / K.DEPTH


def clump(name, rng, mat, lumps, tuft, freq):
    """A leafy clump as mesh data (no operators, no modifiers: a forest has thousands): an
    icosphere wobbled into a lumpy ball and broken into tufts. Copies of a tree a period
    over share these meshes, so the tile repeats exactly and memory stays small."""
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=3, radius=1.0)
    seed = rng.random() * 100
    a, b, c = (rng.uniform(0, math.tau) for _ in range(3))
    for v in bm.verts:
        n = v.co.normalized()
        wobble = (math.sin(n.x * 3.1 + seed) * math.sin(n.y * 2.7 + seed * .7)
                  * math.sin(n.z * 3.3 + seed * 1.3))
        tufts = abs(math.sin(n.x * freq + a) * math.sin(n.y * freq + b)
                    * math.sin(n.z * freq + c)) ** .6
        v.co = n * (1 + lumps * wobble + tuft * (tufts - .5) + rng.uniform(-.03, .03))
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    for poly in mesh.polygons:
        poly.use_smooth = True
    mesh.materials.append(mat)
    return mesh


def tree(rng, tones, kind):
    """One tree as its clumps (mesh, offset from the root, radii), built once and stood at
    every copy. Its crown is many small clumps, like the edge trees (bake_environment.crown)."""
    leaf = K.mottled(rng.choice(tones), .07, spread=(.42, 1.5), bump=1.0, rough=.95,
                     occlusion=1.0, local=True)
    height = rng.uniform(64, 96)
    parts = []
    if kind == "pine":
        for i in range(6):
            r = 15 * (1 - i / 6) + 3
            parts.append((clump("tier", rng, leaf, .35, .3, 15.0),
                          (rng.uniform(-1, 1), 0, K.up(height * (.18 + i * .13))),
                          (r, r * .9, K.up(height * .1))))
        return parts
    spread = rng.uniform(17, 24)
    for _ in range(rng.randint(9, 13)):
        u = rng.uniform(0, math.tau)
        r = rng.uniform(0, 1) ** .6 * spread
        size = rng.uniform(9, 15)
        parts.append((clump("leaf", rng, leaf, .22, .34, rng.choice((13.0, 15.0, 17.0))),
                      (math.cos(u) * r, math.sin(u) * r * .85, K.up(height * rng.uniform(.55, .85))),
                      (size, size, size * .85)))
    return parts


def bush(rng, tones):
    """Undergrowth between the trunks: the floor is never bare earth."""
    leaf = K.mottled(rng.choice(tones), .09, spread=(.5, 1.4), bump=1.0, rough=.95,
                     occlusion=1.0, local=True)
    parts = []
    for _ in range(rng.randint(2, 4)):
        size = rng.uniform(6, 11)
        parts.append((clump("bush", rng, leaf, .3, .3, 13.0),
                      (rng.uniform(-8, 8), rng.uniform(-5, 5), K.up(size * .5)),
                      (size, size * .85, K.up(size * .7))))
    return parts


def stand(scene, parts, x, y):
    """Stands a tree's (or bush's) clumps at (x, y): new objects sharing its meshes."""
    for mesh, (dx, dy, dz), radii in parts:
        obj = bpy.data.objects.new(mesh.name, mesh)
        obj.location = (x + dx, y + dy, dz)
        obj.scale = radii
        scene.collection.objects.link(obj)


def copies(x, y):
    """The tile-period copies of a point that can show in the tile (trees near its edges)."""
    for dx in (-WIDTH, 0, WIDTH):
        for dy in (-PERIOD_Y, 0, PERIOD_Y):
            cx, cy = x + dx - WIDTH / 2, y + dy - PERIOD_Y / 2
            # Crowns rise north (up the screen): trees rooted south of the tile reach into it.
            # Shadows reach a long way: keep every tree whose shadow can fall in the tile.
            if (-WIDTH / 2 - 90 < cx < WIDTH / 2 + 90
                    and -PERIOD_Y / 2 - 200 < cy < PERIOD_Y / 2 + 80):
                yield cx, cy


def ground_plane(color):
    bpy.ops.mesh.primitive_plane_add(size=1.0)
    plane = bpy.context.active_object
    plane.scale = (WIDTH * 4, PERIOD_Y * 4, 1)
    plane.data.materials.append(K.mottled(color, .05, spread=(.5, 1.2), local=False))


def forest(name, tones, floor, kind, count, under):
    count = max(4, int(count * THIN))
    scene = K.reset()
    rng = random.Random(name)
    ground_plane(floor)
    # Trees on a jittered grid: the canopy closes without clumping into blobs and holes.
    columns = max(1, round(math.sqrt(count * WIDTH / PERIOD_Y)))
    rows = max(1, round(count / columns))
    spots = []
    for r in range(rows):
        for c in range(columns):
            spots.append(((c + .5 + rng.uniform(-.42, .42)) * WIDTH / columns,
                          (r + .5 + rng.uniform(-.42, .42)) * PERIOD_Y / rows))
    for i, (x, y) in enumerate(spots):
        # One tree, stood at every copy: the same shape a period away.
        parts = tree(random.Random(i * 7919), tones, kind)
        for cx, cy in copies(x, y):
            stand(scene, parts, cx, cy)
    shrubs = [(rng.uniform(0, WIDTH), rng.uniform(0, PERIOD_Y)) for _ in range(count)]
    for i, (x, y) in enumerate(shrubs):
        parts = bush(random.Random(i * 6007 + 3), under)
        for cx, cy in copies(x, y):
            stand(scene, parts, cx, cy)
    render(scene, name)


def crags(name):
    """A mountainside: bedded outcrops stepped in two or three ledges, broken blocks and scree
    round them, tufts of dry grass and lichen in the cracks. No trees: the countryside plants
    those, so they cast their own shadows and are not printed into the tile."""
    scene = K.reset()
    rng = random.Random(name)
    ground_plane("5f5a4c")
    tones = ["8a8373", "7d7768", "958d7b", "6f6a5d", "a19884", "857c6a"]
    outcrops = [(rng.uniform(0, WIDTH), rng.uniform(0, PERIOD_Y), rng.uniform(18, 38))
                for _ in range(30)]
    for i, (x, y, s) in enumerate(outcrops):
        for cx, cy in copies(x, y):
            local = random.Random(i * 104729)
            rock = K.mottled(local.choice(tones), .07, spread=(.55, 1.3), bump=2.2,
                             grain=(1.0, 1.0, 6.0), occlusion=1.0, local=True)
            # Bedded stone: each ledge a little smaller and set back up the slope (north).
            tiers = local.randint(2, 3)
            for t in range(tiers):
                k = 1.0 - .28 * t
                K.crag("ledge", (cx + local.uniform(-3, 3), cy - t * s * .22, K.up(t * s * .2)),
                       (s * k, s * .7 * k, K.up(s * .32)), rock, local, flat_top=.35)
            for _ in range(local.randint(3, 6)):
                u = local.uniform(0, math.tau)
                r = s * local.uniform(.9, 1.6)
                b = s * local.uniform(.18, .42)
                K.crag("block", (cx + math.cos(u) * r, cy + math.sin(u) * r * .8, 0),
                       (b, b * .8, K.up(b * .6)), rock, local)
            lichen = K.mottled(local.choice(["8e8f5e", "a39d68", "77804e"]), .3, bump=.6,
                               local=True)
            for _ in range(2):
                u = local.uniform(0, math.tau)
                K.blob("lichen", (cx + math.cos(u) * s * .4, cy + math.sin(u) * s * .3,
                                  K.up(s * .5)), (s * .12, s * .09, K.up(1.0)), lichen, local,
                       lumps=.5, subdiv=1)
    # Scree fans and loose stones between the outcrops.
    for i in range(320):
        x, y = rng.uniform(0, WIDTH), rng.uniform(0, PERIOD_Y)
        for cx, cy in copies(x, y):
            local = random.Random(i * 7727)
            b = local.uniform(1.5, 5.5)
            stone = K.mottled(local.choice(tones), .2, spread=(.6, 1.25), bump=1.0, local=True)
            K.crag("scree", (cx, cy, 0), (b, b * .8, K.up(b * .45)), stone, local)
    # Dry grass in tufts, not flat mats.
    grass = [K.mottled(c, .15, spread=(.6, 1.3), bump=1.5, local=True)
             for c in ["6f7444", "7f7a4a", "5f6a3c"]]
    for i in range(90):
        x, y = rng.uniform(0, WIDTH), rng.uniform(0, PERIOD_Y)
        for cx, cy in copies(x, y):
            local = random.Random(i * 911)
            for _ in range(local.randint(3, 7)):
                K.blob("tuft", (cx + local.uniform(-9, 9), cy + local.uniform(-6, 6), 0),
                       (local.uniform(2.5, 5), local.uniform(2, 4), K.up(local.uniform(2, 4))),
                       local.choice(grass), local, lumps=.6, subdiv=1)
    render(scene, name)


def render(scene, name):
    sheet = K.Sheet(1, 1, WIDTH, TALL, TALL / 2)
    sheet.camera_and_light(scene, samples=32)
    scene.render.film_transparent = False
    sheet.render(scene, OUT / f"{name}.png")


THIN = 1.0  # --thin=F: a trial with a share of the trees
for arg in sys.argv:
    if arg.startswith("--thin="):
        THIN = float(arg[len("--thin="):])
    if arg.startswith("--out="):
        OUT = Path(arg[len("--out="):])  # a trial bake, outside the project
OUT.mkdir(parents=True, exist_ok=True)
ONLY = next((a[len("--only="):].split(",") for a in sys.argv if a.startswith("--only=")), None)
if ONLY is None or "forest" in ONLY:
    forest("forest", ["4a6429", "56702f", "3f5826", "60763a", "6b7c36"], "2c3a1f", "oak", 84,
           ["3f5224", "4a5c2a", "35481f"])
if ONLY is None or "forest_pine" in ONLY:
    forest("forest_pine", ["2f4834", "35503a", "3d5a3a"], "28331f", "pine", 96,
           ["33452a", "3c4f2c", "2c3d26"])
if ONLY is None or "forest_autumn" in ONLY:
    forest("forest_autumn", ["8a7a34", "9a6a32", "5b6a30", "a8843c", "7a5a2c"], "3a3120", "oak",
           84, ["6a5a2a", "5a5228", "74602c"])
if ONLY is None or "crags" in ONLY:
    crags("crags")
