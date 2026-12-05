"""Bake the environment kit: trees, field props, fences and landmark buildings.

blender -b -t 4 -P tools/art/bake_environment.py -- [--only=trees,small,fences,buildings,details]

Same oblique camera, afternoon sun and matte stonework recipe as the siege bakes
(bake_gatehouse.py), so the countryside and the walls read as one world. Every cell's origin
is the ground point under the prop; its shadow is baked with it (env_kit.bake_with_shadows).
The game reads the sheets through assets/art/environment/kit.json.
"""
import json
import math
import random
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import env_kit as K  # noqa: E402  (beside this script, run outside a package by Blender)

OUT = Path(__file__).resolve().parents[2] / "assets/art/environment"
ONLY = None
for arg in sys.argv:
    if arg.startswith("--only="):
        ONLY = arg[len("--only="):].split(",")

# Materials 01-06 of docs/art/ENVIRONMENT_PRODUCTION.md and the walls' bake palette.
LIMESTONE = ["afa990", "bcb497", "a29881", "cac1a2"]
OAK = "6e4a31"
DARK_OAK = "4c3626"
SLATE = ["58606c", "4f5762", "626a74"]
THATCH = "a68d56"
TERRACOTTA = "9a5c43"
PLASTER = "d4c8a8"
BARK = "4a3a2c"
SOIL = "6b5a42"
HAY = "c2a35c"
CANVAS = "cbbd98"
IRON = "3c3d3e"


def mat(color, scale=.2, **kw):
    return K.mottled(color, scale, **kw)


def stone(rng):
    return mat(rng.choice(LIMESTONE), .16, spread=(.55, 1.3), bump=.5)


# ---------------------------------------------------------------------------------- trees ---

def crown(sheet, rng, tone, center, spread, count, size, tuft=2.0, squash=.85, scale=.07):
    leaf = mat(tone, scale, spread=(.42, 1.5), bump=1.0, rough=.95, occlusion=1.0)
    for _ in range(count):
        u = rng.uniform(0, math.tau)
        r = rng.uniform(0, 1) ** .6
        pos = (center[0] + math.cos(u) * r * spread[0], center[1] + math.sin(u) * r * spread[1],
               center[2] + rng.uniform(-.5, .55) * spread[2])
        s = rng.uniform(*size)
        K.leafy(sheet.place(K.blob("leaf", pos, s, leaf, rng, lumps=.3, subdiv=3, squash=squash)),
                size=tuft, strength=.18)


def trunk(sheet, rng, height, radius, color=BARK, branches=3, reach=20):
    bark = mat(color, .3, grain=(.4, .4, 2.0), bump=.6)
    top = K.up(height)
    sheet.place(K.cylinder("trunk", (0, 0, 0), (0, 0, top), radius, radius * .55, bark))
    for a in range(branches):
        ang = a * math.tau / max(branches, 1) + rng.random()
        end = (math.cos(ang) * reach, math.sin(ang) * reach * .7, top + K.up(reach * .8))
        sheet.place(K.cylinder("branch", (0, 0, top * .8), end, radius * .45, radius * .2, bark))
    return top


def oak(sheet, rng, tone, height, width):
    top = trunk(sheet, rng, height * .45, 5.5, reach=width * .3)
    crown(sheet, rng, tone, (0, 0, K.up(height * .68)), (width * .42, width * .36,
          K.up(height * .45)), 12, (15, 23), tuft=rng.uniform(1.5, 3))


def beech(sheet, rng, tone, height, width):
    trunk(sheet, rng, height * .35, 4.5, reach=width * .2)
    crown(sheet, rng, tone, (0, 0, K.up(height * .66)), (width * .3, width * .3,
          K.up(height * .38)), 16, (13, 19), tuft=2.6, squash=.95)


def poplar(sheet, rng, tone, height):
    trunk(sheet, rng, height * .3, 3.2, branches=0)
    leaf = mat(tone, .08, spread=(.45, 1.45), bump=1.0, rough=.95, occlusion=1.0)
    for i in range(9):
        z = K.up(height * (.25 + i * .085))
        r = 12 * math.sin(math.pi * (i + 1) / 10) + 3
        K.leafy(sheet.place(K.blob("leaf", (rng.uniform(-2, 2), rng.uniform(-2, 2), z),
                                   (r, r, r * 1.5), leaf, rng, lumps=.25, subdiv=3)),
                size=2.2, strength=.16)


def pine(sheet, rng, tone, height):
    trunk(sheet, rng, height * .2, 3.4, color="5a3f2c", branches=0)
    needles = mat(tone, .1, spread=(.4, 1.4), bump=1.2, rough=.95, occlusion=1.0)
    tiers = 8
    for i in range(tiers):
        z0 = K.up(height * (.1 + i * .1))
        r = 25 * (1 - i / tiers) ** .9 + 4
        for _ in range(3):
            dx, dy = rng.uniform(-3, 3), rng.uniform(-3, 3)
            skirt = K.blob("tier", (dx, dy, z0 + K.up(height * .07)), (r, r * .9,
                           K.up(height * .09)), needles, rng, lumps=.35, subdiv=3)
            K.leafy(sheet.place(skirt), size=1.1, strength=.3)


def birch(sheet, rng, tone, height, width):
    trunk(sheet, rng, height * .5, 3.0, color="d9d4c4", branches=2, reach=width * .25)
    crown(sheet, rng, tone, (0, 0, K.up(height * .7)), (width * .32, width * .28,
          K.up(height * .4)), 11, (10, 15), tuft=3.5, scale=.09)


def willow(sheet, rng, tone, height, width):
    trunk(sheet, rng, height * .35, 6.0, branches=4, reach=width * .32)
    leaf = mat(tone, .08, spread=(.45, 1.45), bump=1.0, rough=.95, occlusion=1.0)
    for i in range(14):
        u = i / 14 * math.tau + rng.uniform(-.2, .2)
        x, y = math.cos(u) * width * .38, math.sin(u) * width * .3
        K.leafy(sheet.place(K.blob("drape", (x, y, K.up(height * .45)), (9, 9, 26), leaf, rng,
                                   lumps=.2, subdiv=3)), size=2.0, strength=.14)
    crown(sheet, rng, tone, (0, 0, K.up(height * .72)), (width * .25, width * .22,
          K.up(height * .2)), 7, (14, 18), tuft=2.0)


def dead_tree(sheet, rng, height, charred):
    color = "2e2622" if charred else "5d5045"
    bark = mat(color, .3, grain=(.4, .4, 2.0), bump=.7)
    top = K.up(height * .55)
    sheet.place(K.cylinder("trunk", (0, 0, 0), (0, 0, top), 5.0, 2.6, bark))

    def limb(start, angle, tilt, length, radius, depth):
        end = (start[0] + math.cos(angle) * math.sin(tilt) * length,
               start[1] + math.sin(angle) * math.sin(tilt) * length * .8,
               start[2] + K.up(math.cos(tilt) * length))
        sheet.place(K.cylinder("limb", start, end, radius, radius * .55, bark, sides=5))
        if depth > 0:
            for side in (-1, 1):
                limb(end, angle + side * rng.uniform(.4, .9), tilt + rng.uniform(-.1, .25),
                     length * .66, radius * .55, depth - 1)
    for i in range(3):
        limb((0, 0, top * rng.uniform(.75, 1)), i * 2.1 + rng.random(), rng.uniform(.4, .8),
             height * .3, 2.4, 2)


TREES = [
    ("oak", lambda s, r: oak(s, r, "5f7a32", 92, 66)),
    ("oak", lambda s, r: oak(s, r, "6b8436", 100, 72)),
    ("oak", lambda s, r: oak(s, r, "56702f", 86, 60)),
    ("oak_autumn", lambda s, r: oak(s, r, "9a8a3a", 96, 70)),
    ("beech", lambda s, r: beech(s, r, "5d7d38", 88, 58)),
    ("beech_autumn", lambda s, r: beech(s, r, "a8743a", 84, 54)),
    ("poplar", lambda s, r: poplar(s, r, "6f8a3c", 118)),
    ("poplar", lambda s, r: poplar(s, r, "7a9046", 104)),
    ("pine", lambda s, r: pine(s, r, "3d5a3a", 120)),
    ("pine", lambda s, r: pine(s, r, "466343", 100)),
    ("pine_snow", lambda s, r: pine(s, r, "b9c3c4", 110)),
    ("birch", lambda s, r: birch(s, r, "8ea24c", 96, 52)),
    ("birch_autumn", lambda s, r: birch(s, r, "c9a640", 90, 50)),
    ("willow", lambda s, r: willow(s, r, "7d9447", 80, 74)),
    ("dead", lambda s, r: dead_tree(s, r, 96, False)),
    ("charred", lambda s, r: dead_tree(s, r, 84, True)),
]


# --------------------------------------------------------------------------- small props ---

def bush(sheet, rng, tone, size):
    crown(sheet, rng, tone, (0, 0, K.up(size * .4)), (size * .5, size * .4, K.up(size * .3)),
          6, (size * .3, size * .45), tuft=3.0, squash=.8)


def haystack(sheet, rng, size):
    hay = mat(HAY, .12, spread=(.5, 1.3), grain=(.6, .6, 2.6), bump=1.2, occlusion=.6)
    stack = sheet.place(K.blob("stack", (0, 0, K.up(size * .55)), (size * .55, size * .5,
                                K.up(size * .7)), hay, rng, lumps=.1, subdiv=3))
    K.leafy(stack, size=1.2, strength=.08)
    sheet.place(K.cylinder("pole", (0, 0, 0), (0, 0, K.up(size * 1.45)), .9, .6, mat(OAK)))


def stooks(sheet, rng):
    hay = mat(HAY, .15, spread=(.55, 1.3), grain=(.6, .6, 3.0), bump=1.0, occlusion=.5)
    for i in range(5):
        x, y = (i % 3 - 1) * 16 + rng.uniform(-3, 3), (i // 3) * 18 - 6
        sheet.place(K.cylinder("sheaf", (x, y, 0), (x, y, K.up(15)), 6.5, 1.0, hay, sides=9))


def scarecrow(sheet, rng):
    wood = mat(OAK, .3)
    sheet.place(K.cylinder("post", (0, 0, 0), (0, 0, K.up(40)), 1.1, .9, wood))
    sheet.place(K.cylinder("arms", (-13, 0, K.up(30)), (13, 0, K.up(31)), .9, .8, wood))
    coat = mat("5c4a3a", .3, bump=.8)
    sheet.place(K.box("coat", (0, 0, K.up(25)), (13, 5, K.up(14)), coat))
    sheet.place(K.box("sleeve", (0, 0, K.up(30)), (24, 4, K.up(4)), coat))
    sheet.place(K.blob("head", (0, 0, K.up(36)), 4.2, mat("b49a62", .3), rng, lumps=.1))
    sheet.place(K.cylinder("hat", (0, 0, K.up(39)), (0, 0, K.up(44)), 6.5, 1.5,
                           mat("3d3a33"), sides=10))


def boulder(sheet, rng, size, moss=False):
    rock = mat(rng.choice(LIMESTONE), .1, spread=(.5, 1.25), bump=1.2, occlusion=.5)
    for i in range(3 if size > 20 else 2):
        s = size * rng.uniform(.5, 1.0) * (1 if i == 0 else .55)
        pos = (rng.uniform(-size * .4, size * .4) if i else 0, rng.uniform(-6, 6) if i else 0,
               K.up(s * .3))
        sheet.place(K.blob("rock", pos, (s, s * .8, s * .7), rock, rng, lumps=.35, subdiv=2))
    if moss:
        bush(sheet, rng, "667a3a", size * .5)


def reeds(sheet, rng, tone):
    stem = mat(tone, .2, grain=(.5, .5, 3.0), bump=.6)
    head = mat("6b4a2e", .3)
    for _ in range(40):
        x, y = rng.gauss(0, 12), rng.gauss(0, 7)
        h = rng.uniform(22, 38)
        lean = (rng.uniform(-4, 4), rng.uniform(-2, 2))
        top = (x + lean[0], y + lean[1], K.up(h))
        sheet.place(K.cylinder("reed", (x, y, 0), top, .7, .35, stem, sides=4))
        if rng.random() < .35:
            sheet.place(K.cylinder("mace", top, (top[0], top[1], top[2] + K.up(5)), 1.1, 1.0,
                                   head, sides=5))


def stump(sheet, rng):
    sheet.place(K.cylinder("stump", (0, 0, 0), (0, 0, K.up(9)), 8, 7, mat(BARK, .3, bump=.7)))
    sheet.place(K.cylinder("ring", (0, 0, K.up(9)), (0, 0, K.up(9.4)), 6.8, 6.8,
                           mat("b08d5e", .5)))


def log_pile(sheet, rng):
    wood = mat("6a4f37", .3, grain=(2.5, .5, .5), bump=.6)
    for row, count in enumerate((4, 3, 2)):
        for i in range(count):
            y = (i - (count - 1) / 2) * 8
            z = K.up(4 + row * 7)
            sheet.place(K.cylinder("log", (-18, y + row * 1, z), (18, y + row * 1, z), 4, 4, wood,
                                   sides=9))


def cart(sheet, rng):
    wood = mat(OAK, .3, grain=(1.9, .23, .23))
    sheet.place(K.box("bed", (0, 0, K.up(14)), (40, 22, K.up(4)), wood))
    for side in (-1, 1):
        sheet.place(K.box("side", (0, side * 10.5, K.up(19)), (40, 1.5, K.up(8)), wood))
        sheet.place(K.cylinder("wheel", (2, side * 13, K.up(10)), (2, side * 14.8, K.up(10)),
                               10, 10, mat(DARK_OAK, .4), sides=12))
    sheet.place(K.cylinder("shaft", (20, -5, K.up(11)), (42, -6, K.up(6)), 1.2, 1.0, wood))
    sheet.place(K.cylinder("shaft", (20, 5, K.up(11)), (42, 6, K.up(6)), 1.2, 1.0, wood))
    hay = mat(HAY, .15, grain=(.6, .6, 2.6), bump=1.0, occlusion=.6)
    sheet.place(K.blob("load", (0, 0, K.up(24)), (17, 9, K.up(9)), hay, rng, lumps=.15))


def barrels(sheet, rng):
    wood = mat("7a5636", .3, grain=(.4, .4, 2.5), bump=.5)
    for x, y in ((-10, 2), (2, -4), (12, 4)):
        sheet.place(K.cylinder("barrel", (x, y, 0), (x, y, K.up(16)), 6, 6, wood, sides=12))
        for z in (3, 13):
            sheet.place(K.cylinder("hoop", (x, y, K.up(z)), (x, y, K.up(z + 1.2)), 6.3, 6.3,
                                   mat(IRON, .5), sides=12))
    sheet.place(K.box("crate", (-2, 12, K.up(6)), (14, 12, K.up(12)), mat(OAK, .3)))


def graves(sheet, rng):
    for i in range(5):
        x, y = (i % 3 - 1) * 18 + rng.uniform(-3, 3), (i // 3) * 16 - 6
        rock = stone(rng)
        sheet.place(K.box("slab", (x, y, K.up(7)), (8, 2.5, K.up(14)), rock, bevel=.8))
        sheet.place(K.box("mound", (x, y - 6, K.up(1)), (9, 12, K.up(2)), mat(SOIL, .2)))
    wood = mat(DARK_OAK, .3)
    sheet.place(K.box("cross", (24, 10, K.up(14)), (2, 2, K.up(28)), wood))
    sheet.place(K.box("bar", (24, 10, K.up(22)), (12, 2, K.up(2)), wood))


def campfire(sheet, rng):
    for i in range(9):
        a = i / 9 * math.tau
        sheet.place(K.blob("ring", (math.cos(a) * 10, math.sin(a) * 9, K.up(1.5)), 3.0,
                           stone(rng), rng, lumps=.2, subdiv=1))
    wood = mat("3a2a20", .3)
    for i in range(4):
        a = i / 4 * math.pi + .3
        sheet.place(K.cylinder("log", (math.cos(a) * -8, math.sin(a) * -7, K.up(1)),
                               (math.cos(a) * 8, math.sin(a) * 7, K.up(5)), 1.6, 1.4, wood))
    sheet.place(K.cylinder("ash", (0, 0, 0), (0, 0, K.up(.8)), 7, 6, mat("2f2b28", .3)))


def sheep(sheet, rng):
    wool = mat("ddd5c2", .25, bump=1.4, occlusion=.5)
    sheet.place(K.blob("body", (0, 0, K.up(9)), (10, 6, K.up(6)), wool, rng, lumps=.15))
    sheet.place(K.blob("head", (10, 0, K.up(10)), (3.4, 2.6, K.up(3)), mat("3b342e"), rng,
                       lumps=.05))
    for x in (-5, 5):
        for y in (-3, 3):
            sheet.place(K.cylinder("leg", (x, y, 0), (x, y, K.up(5)), .9, .9, mat("3b342e")))


def cow(sheet, rng):
    hide = mat("8a6a4a", .3, bump=.6, occlusion=.4)
    sheet.place(K.blob("body", (0, 0, K.up(15)), (17, 8, K.up(8)), hide, rng, lumps=.08))
    sheet.place(K.blob("patch", (-4, -3, K.up(18)), (7, 6, K.up(5)), mat("e6dccb"), rng,
                       lumps=.1))
    sheet.place(K.blob("head", (18, 0, K.up(17)), (5, 4, K.up(4.5)), hide, rng, lumps=.05))
    for x in (-10, 10):
        for y in (-4.5, 4.5):
            sheet.place(K.cylinder("leg", (x, y, 0), (x, y, K.up(9)), 1.6, 1.4, mat("4a3a2a")))


def beehives(sheet, rng):
    straw = mat("b99a58", .2, grain=(.6, .6, 3.0), bump=1.0, occlusion=.5)
    for x in (-14, 0, 14):
        sheet.place(K.box("bench", (x, 0, K.up(3)), (10, 10, K.up(6)), mat(OAK)))
        sheet.place(K.blob("skep", (x, 0, K.up(11)), (6, 6, K.up(7)), straw, rng, lumps=.05,
                           squash=1.0))


def well(sheet, rng):
    for i in range(10):
        a = i / 10 * math.tau
        sheet.place(K.box("ring", (math.cos(a) * 10, math.sin(a) * 10, K.up(6)),
                          (7, 7, K.up(12)), stone(rng), bevel=.6))
    wood = mat(OAK, .3)
    for x in (-10, 10):
        sheet.place(K.box("post", (x, 0, K.up(18)), (2, 2, K.up(24)), wood))
    sheet.place(K.cylinder("winch", (-10, 0, K.up(26)), (10, 0, K.up(26)), 1.6, 1.6, wood))
    roof(sheet, 0, 0, K.up(30), 26, 16, K.up(9), mat(THATCH, .15, grain=(.6, .6, 2.6),
                                                     bump=1.0))


SMALL = [
    ("bush", lambda s, r: bush(s, r, "5f7a32", 30)),
    ("bush", lambda s, r: bush(s, r, "6e8a3a", 24)),
    ("bush_flowering", lambda s, r: (bush(s, r, "6a7e36", 26),
                                     bush(s, r, "c9b04a", 12))),
    ("bush_autumn", lambda s, r: bush(s, r, "a0703a", 26)),
    ("haystack", lambda s, r: haystack(s, r, 26)),
    ("haystack", lambda s, r: haystack(s, r, 21)),
    ("stooks", stooks),
    ("stooks", stooks),
    ("scarecrow", scarecrow),
    ("boulder", lambda s, r: boulder(s, r, 26)),
    ("boulder", lambda s, r: boulder(s, r, 18, True)),
    ("boulder", lambda s, r: boulder(s, r, 12)),
    ("reeds", lambda s, r: reeds(s, r, "8a8a4a")),
    ("reeds", lambda s, r: reeds(s, r, "a09a5a")),
    ("stump", stump),
    ("log_pile", log_pile),
    ("cart", cart),
    ("barrels", barrels),
    ("graves", graves),
    ("campfire", campfire),
    ("sheep", sheep),
    ("cow", cow),
    ("beehives", beehives),
    ("well", well),
]


# ------------------------------------------------------------------------------- details ---
# Ground detail scattered over the field and the countryside: knee-high at most, so it never
# reads as cover. One cell is 40 x 40 screen px.

def blades(sheet, rng, tones, count, height, spread, lean=.35, dry=False):
    """A tuft of grass: thin tapering blades fanning out from one clump."""
    paints = [mat(t, .3, spread=(.6, 1.3), bump=.3, rough=.9) for t in tones]
    for _ in range(count):
        x, y = rng.gauss(0, spread), rng.gauss(0, spread * .6)
        h = height * rng.uniform(.55, 1.0)
        u = rng.uniform(0, math.tau)
        bend = h * lean * rng.uniform(.3, 1.0)
        top = (x + math.cos(u) * bend, y + math.sin(u) * bend * .6, K.up(h))
        sheet.place(K.cylinder("blade", (x, y, 0), top, .55 if not dry else .45, .08,
                               rng.choice(paints), sides=3))


def flowers(sheet, rng, petal, count=7):
    blades(sheet, rng, ["5e7a32", "6b8438"], 14, 9, 4)
    bloom = mat(petal, .4, bump=.2, rough=.7)
    eye = mat("ceac48", .4)
    for _ in range(count):
        x, y = rng.gauss(0, 4.5), rng.gauss(0, 3)
        h = rng.uniform(7, 12)
        sheet.place(K.cylinder("stem", (x, y, 0), (x, y, K.up(h)), .35, .3, mat("587236"), sides=3))
        sheet.place(K.blob("bloom", (x, y, K.up(h + .6)), (1.7, 1.7, K.up(.8)), bloom, rng,
                           lumps=.2, subdiv=1))
        if petal not in ("ceac48", "b3493a"):
            sheet.place(K.blob("eye", (x, y, K.up(h + 1.2)), .6, eye, rng, lumps=.1, subdiv=1))


def pebbles(sheet, rng, count, size):
    for _ in range(count):
        s = rng.uniform(.5, 1.0) * size
        pos = (rng.gauss(0, 6), rng.gauss(0, 4), K.up(s * .25))
        rock = mat(rng.choice(LIMESTONE + ["8c8676", "77705f"]), .3, spread=(.6, 1.2), bump=.9)
        sheet.place(K.blob("pebble", pos, (s, s * .8, K.up(s * .5)), rock, rng, lumps=.45))


def fern(sheet, rng, tone):
    leaf = mat(tone, .25, spread=(.6, 1.3), bump=.5)
    for i in range(7):
        u = i / 7 * math.tau + rng.uniform(-.2, .2)
        reach = rng.uniform(9, 13)
        tip = (math.cos(u) * reach, math.sin(u) * reach * .7, K.up(rng.uniform(4, 8)))
        mid = (tip[0] * .5, tip[1] * .5, K.up(7))
        sheet.place(K.cylinder("frond", (0, 0, 0), mid, 1.6, 1.4, leaf, sides=3))
        sheet.place(K.cylinder("frond", mid, tip, 1.4, .2, leaf, sides=3))


def thistle(sheet, rng):
    blades(sheet, rng, ["6b7a4a", "7a8a55"], 10, 10, 3, lean=.5)
    head = mat("8a4a8a", .4)
    for _ in range(3):
        x, y = rng.gauss(0, 2.5), rng.gauss(0, 1.5)
        h = rng.uniform(13, 17)
        sheet.place(K.cylinder("stalk", (x, y, 0), (x, y, K.up(h)), .5, .4, mat("6b7a4a"), sides=3))
        sheet.place(K.blob("head", (x, y, K.up(h + 1)), 1.6, head, rng, lumps=.3, subdiv=1))


def molehill(sheet, rng):
    sheet.place(K.blob("earth", (0, 0, 0), (7, 6, K.up(3.5)), mat(SOIL, .2, bump=1.4), rng,
                       lumps=.35, subdiv=2))


def mushrooms(sheet, rng):
    for _ in range(4):
        x, y = rng.gauss(0, 4), rng.gauss(0, 3)
        h = rng.uniform(2.5, 4.5)
        sheet.place(K.cylinder("stem", (x, y, 0), (x, y, K.up(h)), .7, .6, mat("ddd2b8"), sides=6))
        cap = mat(rng.choice(["b33a2a", "9a6a3c"]), .4, bump=.3)
        sheet.place(K.blob("cap", (x, y, K.up(h + .5)), (2.2, 2.2, K.up(1.2)), cap, rng,
                           lumps=.1, subdiv=1))


def twigs(sheet, rng):
    wood = mat(BARK, .3)
    for _ in range(5):
        a = (rng.gauss(0, 6), rng.gauss(0, 4), K.up(.6))
        u = rng.uniform(0, math.tau)
        b = (a[0] + math.cos(u) * 9, a[1] + math.sin(u) * 6, K.up(.8))
        sheet.place(K.cylinder("twig", a, b, .7, .4, wood, sides=4))


GREEN = ["5e7a32", "6b8438", "4f6a2c", "758c3e"]
DRY = ["a08a4c", "b39c58", "8c7a44"]
DETAILS = [
    ("grass", lambda s, r: blades(s, r, GREEN, 26, 11, 3.5)),
    ("grass", lambda s, r: blades(s, r, GREEN, 18, 8, 3)),
    ("grass", lambda s, r: blades(s, r, GREEN[1:] + ["8a9a4a"], 30, 13, 5)),
    ("grass", lambda s, r: blades(s, r, GREEN, 12, 7, 2)),
    ("dry_grass", lambda s, r: blades(s, r, DRY, 24, 12, 4, dry=True)),
    ("dry_grass", lambda s, r: blades(s, r, DRY + ["7a8a44"], 16, 9, 3, dry=True)),
    ("flowers", lambda s, r: flowers(s, r, "e0dbca")),
    ("flowers", lambda s, r: flowers(s, r, "ceac48")),
    ("flowers", lambda s, r: flowers(s, r, "8871ae")),
    ("flowers", lambda s, r: flowers(s, r, "b3493a", 5)),
    ("pebbles", lambda s, r: pebbles(s, r, 5, 2.4)),
    ("pebbles", lambda s, r: pebbles(s, r, 3, 4.0)),
    ("pebbles", lambda s, r: pebbles(s, r, 8, 1.6)),
    ("fern", lambda s, r: fern(s, r, "4f6a2c")),
    ("fern", lambda s, r: fern(s, r, "8a6a30")),
    ("thistle", thistle),
    ("molehill", molehill),
    ("mushrooms", mushrooms),
    ("twigs", twigs),
    ("snowy_grass", lambda s, r: blades(s, r, ["c8ccd0", "8a9a7a", "e0e4e8"], 18, 9, 3.5)),
    ("ash_grass", lambda s, r: blades(s, r, ["3a3530", "5a5048", "2a2622"], 16, 8, 3.5, dry=True)),
    ("reed_tuft", lambda s, r: blades(s, r, ["8a8a4a", "a09a5a", "6e7a3e"], 16, 22, 3, lean=.2)),
    ("rocks", lambda s, r: pebbles(s, r, 4, 5.5)),
]


# ------------------------------------------------------------------------------- fences ---

def hedge(sheet, rng, along):
    leaf = "587236"
    for i in range(5):
        t = (i - 2) * 9
        x, y = (t, rng.uniform(-1, 1)) if along else (rng.uniform(-1, 1), t * 1.5)
        crown(sheet, rng, leaf, (x, y, K.up(9)), (5, 4, K.up(4)), 2, (6.5, 9), tuft=3.0)


def wattle(sheet, rng, along):
    wood = mat("7a5c3e", .3, grain=(1.9, .23, .23) if along else (.23, 1.9, .23), bump=.7)
    span = 44 if along else 66
    for i in range(5):
        t = (i - 2) * span / 4
        x, y = (t, 0) if along else (0, t)
        sheet.place(K.cylinder("stake", (x, y, 0), (x, y, K.up(19)), 1.1, .8, mat(DARK_OAK)))
    for z in (5, 9, 13, 17):
        a, b = ((-span / 2, 0, K.up(z)), (span / 2, 0, K.up(z))) if along else \
            ((0, -span / 2, K.up(z)), (0, span / 2, K.up(z)))
        sheet.place(K.cylinder("weave", a, b, 1.2, 1.2, wood, sides=5))


def drystone(sheet, rng, along):
    span = 46 if along else 68
    t = -span / 2
    while t < span / 2:
        length = rng.uniform(7, 11)
        for z in (0, 4.2, 8.2):
            if z > 7 and rng.random() < .3:
                continue
            x, y = (t + length / 2, rng.uniform(-.4, .4)) if along else \
                (rng.uniform(-.4, .4), t + length / 2)
            size = (length, 7, K.up(4.2)) if along else (7, length, K.up(4.2))
            sheet.place(K.box("stone", (x, y, K.up(z + 2.1)), size,
                              mat(rng.choice(["8f8775", "9c937e", "7f7866"]), .16,
                                  spread=(.55, 1.2), bump=.8, occlusion=.5), bevel=1.2))
        t += length


def palisade(sheet, rng, along):
    wood = mat("6a4c32", .3, grain=(.4, .4, 2.0), bump=.6)
    span = 46 if along else 68
    t = -span / 2 + 2.5
    while t < span / 2:
        x, y = (t, 0) if along else (0, t)
        h = rng.uniform(26, 31)
        sheet.place(K.cylinder("stake", (x, y, 0), (x, y, K.up(h)), 2.6, 2.4, wood, sides=7))
        sheet.place(K.cylinder("tip", (x, y, K.up(h)), (x, y, K.up(h + 6)), 2.4, .2, wood,
                               sides=7))
        t += 5.0


FENCES = [
    ("hedge_x", lambda s, r: hedge(s, r, True)),
    ("hedge_y", lambda s, r: hedge(s, r, False)),
    ("wattle_x", lambda s, r: wattle(s, r, True)),
    ("wattle_y", lambda s, r: wattle(s, r, False)),
    ("drystone_x", lambda s, r: drystone(s, r, True)),
    ("drystone_y", lambda s, r: drystone(s, r, False)),
    ("palisade_x", lambda s, r: palisade(s, r, True)),
    ("palisade_y", lambda s, r: palisade(s, r, False)),
]


# ---------------------------------------------------------------------------- buildings ---

def prism(name, x, y, z, w, d, h, material, along=True, hip=0.0):
    """A gable roof: ridge along x (along=True) or along y, `hip` pulls the ridge ends in."""
    if along:
        r = w / 2 - hip
        verts = [(x - w / 2, y - d / 2, z), (x + w / 2, y - d / 2, z), (x + w / 2, y + d / 2, z),
                 (x - w / 2, y + d / 2, z), (x - r, y, z + h), (x + r, y, z + h)]
        faces = [(0, 1, 5, 4), (2, 3, 4, 5), (1, 2, 5), (3, 0, 4), (3, 2, 1, 0)]
    else:
        r = d / 2 - hip
        verts = [(x - w / 2, y - d / 2, z), (x + w / 2, y - d / 2, z), (x + w / 2, y + d / 2, z),
                 (x - w / 2, y + d / 2, z), (x, y - r, z + h), (x, y + r, z + h)]
        faces = [(1, 2, 5, 4), (3, 0, 4, 5), (0, 1, 4), (2, 3, 5), (3, 2, 1, 0)]
    obj = K.mesh_object(name, verts, faces, material)
    for poly in obj.data.polygons:
        poly.use_smooth = False
    return obj


def roof(sheet, x, y, z, w, d, h, material, along=True, hip=0.0):
    obj = prism("roof", x, y, z, w, d, h, material, along, hip)
    sheet.place(obj)
    return obj


def walls(sheet, rng, x, y, w, d, h, material, timber=False):
    sheet.place(K.box("walls", (x, y, h / 2), (w, d, h), material, bevel=.8))
    if timber:
        beam = mat(DARK_OAK, .3, grain=(1.9, .23, .23))
        front = y - d / 2 - .3
        for bx in range(int(-w / 2), int(w / 2) + 1, 12):
            sheet.place(K.box("post", (x + bx, front, h / 2), (2, .8, h), beam))
        sheet.place(K.box("rail", (x, front, h * .5), (w, .8, 1.8), beam))
        sheet.place(K.box("plate", (x, front, h - .9), (w, .8, 1.8), beam))


def door(sheet, x, y, h=K.up(16), w=8):
    sheet.place(K.box("door", (x, y - .2, h / 2), (w, 1.2, h), mat(DARK_OAK, .4,
                                                                    grain=(.23, .23, 1.9))))


def window(sheet, x, y, z, w=5, h=K.up(6)):
    sheet.place(K.box("window", (x, y - .2, z), (w, 1.2, h), mat("2a2622", .5)))
    sheet.place(K.box("sill", (x, y - .8, z - h / 2 - .6), (w + 2, 1.6, 1.2), mat(OAK)))


def chimney(sheet, rng, x, y, z, h):
    sheet.place(K.box("chimney", (x, y, z + h / 2), (6, 6, h), stone(rng), bevel=.5))


def cottage(sheet, rng, roof_mat, timber):
    wall_h = K.up(26)
    walls(sheet, rng, 0, 0, 58, 34, wall_h, mat(PLASTER, .15, spread=(.75, 1.12)), timber)
    sheet.place(K.box("plinth", (0, 0, 2), (60, 36, 4), stone(rng)))
    roof(sheet, 0, 0, wall_h, 66, 42, K.up(24), roof_mat)
    door(sheet, -12, -17)
    window(sheet, 8, -17, K.up(14))
    window(sheet, 21, -17, K.up(14))
    chimney(sheet, rng, 18, 6, wall_h, K.up(30))
    sheet.place(K.box("bench", (8, -21, K.up(3)), (12, 3, K.up(3)), mat(OAK)))
    log_pile_small(sheet, rng, -32, -6)


def log_pile_small(sheet, rng, x, y):
    wood = mat("6a4f37", .3, grain=(.5, 2.5, .5), bump=.6)
    for row, count in enumerate((3, 2)):
        for i in range(count):
            px = x + (i - (count - 1) / 2) * 6
            z = K.up(3 + row * 5)
            sheet.place(K.cylinder("log", (px, y - 9, z), (px, y + 9, z), 3, 3, wood, sides=8))


def barn(sheet, rng):
    wall_h = K.up(30)
    planks = mat("6e5038", .3, grain=(.23, .23, 1.9), bump=.6)
    sheet.place(K.box("walls", (0, 0, wall_h / 2), (84, 44, wall_h), planks, bevel=.6))
    sheet.place(K.box("plinth", (0, 0, 2.5), (86, 46, 5), stone(rng)))
    roof(sheet, 0, 0, wall_h, 92, 52, K.up(30), mat(THATCH, .15, grain=(.6, .6, 2.6), bump=1.1,
                                                     occlusion=.4), hip=8)
    sheet.place(K.box("doors", (6, -22.3, K.up(13)), (22, 1.2, K.up(26)),
                      mat(DARK_OAK, .4, grain=(.23, .23, 1.9))))
    sheet.place(K.box("brace", (6, -23, K.up(13)), (24, .8, 1.6), mat(OAK)))
    sheet.place(K.blob("hay", (-34, -30, K.up(8)), (12, 10, K.up(9)),
                       mat(HAY, .12, grain=(.6, .6, 2.6), bump=1.0, occlusion=.6), rng, lumps=.1))


def chapel(sheet, rng):
    lime = mat(LIMESTONE[1], .16, spread=(.6, 1.25), bump=.5)
    nave_h = K.up(38)
    sheet.place(K.box("nave", (8, 0, nave_h / 2), (70, 36, nave_h), lime, bevel=.8))
    roof(sheet, 8, 0, nave_h, 76, 42, K.up(28), mat(SLATE[0], .2, spread=(.7, 1.2)))
    sheet.place(K.cylinder("apse", (44, 0, 0), (44, 0, K.up(32)), 16, 16, lime, sides=14))
    sheet.place(K.cylinder("apse_roof", (44, 0, K.up(32)), (44, 0, K.up(48)), 18, 1,
                           mat(SLATE[1], .2), sides=14))
    tower_h = K.up(78)
    sheet.place(K.box("tower", (-34, 0, tower_h / 2), (22, 22, tower_h), lime, bevel=.8))
    sheet.place(K.box("belfry", (-34, -11.3, K.up(66)), (8, 1.2, K.up(12)), mat("231f1c")))
    sheet.place(K.cylinder("spire", (-34, 0, tower_h), (-34, 0, tower_h + K.up(40)), 15.5, .6,
                           mat(SLATE[2], .2), sides=4))
    sheet.place(K.box("cross", (-34, 0, tower_h + K.up(46)), (1.2, 1.2, K.up(10)), mat(IRON)))
    sheet.place(K.box("arm", (-34, 0, tower_h + K.up(48)), (6, 1.2, 1.2), mat(IRON)))
    door(sheet, -34, -11, K.up(18), 8)
    for wx in (0, 14, 28):
        window(sheet, wx, -18, K.up(24), 4, K.up(12))
    graves_small(sheet, rng)


def graves_small(sheet, rng):
    for i in range(4):
        x, y = -2 + i * 13, -36 + (i % 2) * 6
        sheet.place(K.box("slab", (x, y, K.up(5)), (6, 2, K.up(10)), stone(rng), bevel=.6))


def watchtower(sheet, rng):
    h = K.up(96)
    lime = mat(LIMESTONE[0], .16, spread=(.6, 1.25), bump=.5)
    sheet.place(K.cylinder("body", (0, 0, 0), (0, 0, h), 22, 19, lime, sides=16))
    sheet.place(K.cylinder("corbel", (0, 0, h), (0, 0, h + K.up(6)), 20, 23, lime, sides=16))
    for i in range(8):
        a = i / 8 * math.tau
        sheet.place(K.box("merlon", (math.cos(a) * 21, math.sin(a) * 21, h + K.up(10)),
                          (8, 8, K.up(8)), stone(rng), bevel=.5))
    sheet.place(K.cylinder("roof", (0, 0, h + K.up(8)), (0, 0, h + K.up(42)), 17, .5,
                           mat(SLATE[0], .2), sides=16))
    door(sheet, 0, -19.5, K.up(18), 9)
    for z in (40, 66):
        window(sheet, 6, -20.5, K.up(z), 3, K.up(8))


def foundry(sheet, rng):
    wall_h = K.up(32)
    walls(sheet, rng, -10, 0, 70, 40, wall_h, mat(LIMESTONE[2], .16, spread=(.55, 1.2),
                                                   bump=.5))
    roof(sheet, -10, 0, wall_h, 76, 46, K.up(22), mat(TERRACOTTA, .2, spread=(.7, 1.2)))
    sheet.place(K.box("open_front", (-14, -20.4, K.up(12)), (30, 1.2, K.up(22)),
                      mat("251c16", .5)))
    sheet.place(K.box("glow", (-14, -20.9, K.up(5)), (20, 1.0, K.up(6)),
                      mat("c8662a", .5, spread=(.9, 1.1))))
    stack_h = K.up(110)
    sheet.place(K.cylinder("stack", (34, 6, 0), (34, 6, stack_h), 11, 8,
                           mat("8d5a44", .2, spread=(.6, 1.2), bump=.5), sides=12))
    sheet.place(K.cylinder("soot", (34, 6, stack_h - K.up(14)), (34, 6, stack_h), 8.6, 8.2,
                           mat("2c2622", .3), sides=12))
    bell = mat("8c6a3a", .4, spread=(.8, 1.3))
    sheet.place(K.cylinder("bell", (-46, -30, 0), (-46, -30, K.up(16)), 10, 5, bell, sides=16))
    for x in (-58, -34):
        sheet.place(K.box("trestle", (x, -30, K.up(14)), (2, 2, K.up(28)), mat(OAK)))
    sheet.place(K.box("beam", (-46, -30, K.up(28)), (28, 2, 2), mat(OAK)))
    log_pile_small(sheet, rng, 22, -30)


def windmill(sheet, rng):
    lime = mat(LIMESTONE[3], .16, spread=(.6, 1.2), bump=.5)
    h = K.up(76)
    sheet.place(K.cylinder("body", (0, 0, 0), (0, 0, h), 22, 15, lime, sides=14))
    sheet.place(K.cylinder("cap", (0, 0, h), (0, 0, h + K.up(22)), 18, 2,
                           mat(THATCH, .15, grain=(.6, .6, 2.6), bump=1.0), sides=14))
    door(sheet, 0, -20.6, K.up(18), 9)
    window(sheet, 4, -17, K.up(48), 3, K.up(7))
    sheet.place(K.cylinder("hub", (0, -15, h - K.up(6)), (0, -22, h - K.up(6)), 3, 3,
                           mat(DARK_OAK)))


def ruin(sheet, rng):
    charred = mat("2d2723", .3, grain=(.4, .4, 2.0), bump=.7)
    for x, y, h in ((-26, -16, 30), (26, -16, 20), (-26, 16, 24), (26, 16, 12)):
        sheet.place(K.box("corner", (x, y, K.up(h / 2)), (7, 7, K.up(h)), stone(rng), bevel=.6))
    sheet.place(K.box("gable", (-26, 0, K.up(14)), (6, 30, K.up(28)), stone(rng), bevel=.6))
    sheet.place(K.box("wall", (0, -16, K.up(6)), (46, 6, K.up(12)), stone(rng), bevel=.6))
    for i in range(6):
        a = (rng.uniform(-20, 20), rng.uniform(-12, 12), K.up(2))
        b = (a[0] + rng.uniform(-18, 18), a[1] + rng.uniform(-10, 10), K.up(rng.uniform(6, 22)))
        sheet.place(K.cylinder("beam", a, b, 1.8, 1.6, charred, sides=5))
    for _ in range(14):
        sheet.place(K.blob("rubble", (rng.uniform(-30, 30), rng.uniform(-22, 22), K.up(1.5)),
                           rng.uniform(2, 4.5), stone(rng), rng, lumps=.3, subdiv=1))
    sheet.place(K.cylinder("ash", (0, 0, 0), (0, 0, K.up(.6)), 30, 28, mat("3a3430", .2)))


def round_tent(sheet, rng, cloth):
    fabric = mat(cloth, .2, spread=(.7, 1.15), bump=.4)
    sheet.place(K.cylinder("wall", (0, 0, 0), (0, 0, K.up(18)), 24, 24, fabric, sides=18))
    sheet.place(K.cylinder("cone", (0, 0, K.up(18)), (0, 0, K.up(46)), 26, 1, fabric, sides=18))
    sheet.place(K.cylinder("pole", (0, 0, K.up(46)), (0, 0, K.up(58)), .8, .6, mat(OAK)))
    sheet.place(K.box("flap", (0, -23.5, K.up(9)), (9, 1.2, K.up(18)), mat("3a3026")))
    sheet.place(K.box("pennant", (4, 0, K.up(55)), (8, .5, K.up(4)), mat("8a2f22", .3)))


def ridge_tent(sheet, rng, cloth):
    fabric = mat(cloth, .2, spread=(.7, 1.15), bump=.4)
    roof(sheet, 0, 0, 0, 52, 34, K.up(30), fabric)
    sheet.place(K.box("door", (0, -17.2, K.up(7)), (8, .6, K.up(12)), mat("2f271f")))
    for x in (-26, 26):
        sheet.place(K.cylinder("pole", (x, 0, 0), (x, 0, K.up(34)), .8, .7, mat(OAK)))


def beacon(sheet, rng):
    wood = mat("6a4c32", .3, grain=(.4, .4, 2.0), bump=.6)
    top = K.up(70)
    for x, y in ((-12, -10), (12, -10), (-12, 10), (12, 10)):
        sheet.place(K.cylinder("leg", (x * 1.4, y * 1.4, 0), (x, y, top), 2.2, 1.8, wood))
    for z in (20, 46):
        sheet.place(K.box("brace", (0, -12, K.up(z)), (28, 1.6, 1.6), wood))
    sheet.place(K.box("deck", (0, 0, top), (30, 26, K.up(3)), wood))
    basket = mat(IRON, .4)
    sheet.place(K.cylinder("basket", (0, 0, top + K.up(2)), (0, 0, top + K.up(12)), 7, 10,
                           basket, sides=10))
    sheet.place(K.blob("fuel", (0, 0, top + K.up(12)), (8, 8, K.up(5)), mat("2c221b", .3), rng,
                       lumps=.3))


def pier(sheet, rng):
    planks = mat("6e5440", .3, grain=(.23, 1.9, .23), bump=.6)
    for i in range(7):
        y = 70 - i * 22
        sheet.place(K.box("deck", (0, y, K.up(8)), (22, 21, K.up(2.4)), planks))
        for x in (-10, 10):
            sheet.place(K.cylinder("pile", (x, y, -K.up(8)), (x, y, K.up(10)), 1.8, 1.8,
                                   mat(DARK_OAK, .3)))
    for z in (1, 2):
        sheet.place(K.box("barrel", (6 * z - 9, -40, K.up(15)), (7, 7, K.up(10)),
                          mat("7a5636", .3)))


def rowboat(sheet, rng, color):
    hull = mat(color, .25, grain=(1.9, .23, .23), bump=.5)
    verts, faces = [], []
    stations = [(-24, 0), (-18, 7), (-6, 10), (8, 9.5), (20, 6), (26, 0)]
    for x, half in stations:
        verts += [(x, -half, K.up(6)), (x, -half * .55, 0), (x, half * .55, 0), (x, half, K.up(6))]
    n = len(stations)
    for i in range(n - 1):
        a, b = i * 4, (i + 1) * 4
        for k in range(3):
            faces.append((a + k, b + k, b + k + 1, a + k + 1))
    sheet.place(K.mesh_object("hull", verts, faces, hull))
    for x in (-8, 8):
        sheet.place(K.box("thwart", (x, 0, K.up(4.5)), (3, 17, 1), mat(OAK)))
    sheet.place(K.cylinder("oar", (-4, -9, K.up(5)), (6, -24, K.up(1)), .7, .7, mat(OAK)))


def cog(sheet, rng):
    hull = mat("5f4532", .25, grain=(1.9, .23, .23), bump=.5)
    verts, faces = [], []
    stations = [(-54, 0, 20), (-44, 14, 18), (-20, 19, 15), (12, 19, 15), (38, 15, 17),
                (56, 0, 21)]
    for x, half, top in stations:
        verts += [(x, -half, K.up(top)), (x, -half * .6, 0), (x, half * .6, 0),
                  (x, half, K.up(top))]
    for i in range(len(stations) - 1):
        a, b = i * 4, (i + 1) * 4
        for k in range(3):
            faces.append((a + k, b + k, b + k + 1, a + k + 1))
    sheet.place(K.mesh_object("hull", verts, faces, hull))
    sheet.place(K.box("deck", (0, 0, K.up(14)), (96, 30, 1), mat("7d6248", .3)))
    sheet.place(K.box("castle", (-42, 0, K.up(22)), (18, 26, K.up(12)), mat("6a4f3a", .3)))
    mast_top = K.up(130)
    sheet.place(K.cylinder("mast", (2, 0, K.up(14)), (2, 0, mast_top), 2.4, 1.6, mat(DARK_OAK)))
    sheet.place(K.cylinder("yard", (2, -26, K.up(112)), (2, 26, K.up(112)), 1.2, 1.2,
                           mat(DARK_OAK)))
    sail = mat(CANVAS, .2, spread=(.8, 1.1), bump=.3)
    verts = [(0, -25, K.up(111)), (0, 25, K.up(111)), (-6, 23, K.up(46)), (-6, -23, K.up(46))]
    sheet.place(K.mesh_object("sail", verts, [(0, 1, 2, 3)], sail))
    sheet.place(K.box("stripe", (-.6, 0, K.up(80)), (1, 50, K.up(10)), mat("8a2f22", .3)))


def bridge(sheet, rng):
    """A three-arched stone bridge, its road running east-west over a brook."""
    lime = [mat(c, .16, spread=(.6, 1.25), bump=.5) for c in LIMESTONE]
    deck = K.up(26)
    sheet.place(K.box("body", (0, 0, deck / 2), (176, 22, deck), lime[2], bevel=1.0))
    for x in (-58, 0, 58):
        # The dark mouth of an arch on the near face, under a ring of voussoirs.
        sheet.place(K.box("arch", (x, -11.3, K.up(8)), (30, 1.0, K.up(16)), mat("1f2422", .3)))
        for i in range(9):
            a = math.pi * i / 8
            sheet.place(K.box("voussoir", (x - math.cos(a) * 17, -11.6,
                                           K.up(16) + math.sin(a) * K.up(9)),
                              (5, 1.4, K.up(4)), rng.choice(lime), bevel=.4))
    for x in (-29, 29):
        sheet.place(K.box("cutwater", (x, -13, K.up(10)), (9, 6, K.up(20)), rng.choice(lime),
                          bevel=.6))
    for y in (-10, 10):
        x = -88
        while x < 88:
            length = rng.uniform(9, 14)
            sheet.place(K.box("parapet", (x + length / 2, y, deck + K.up(4)),
                              (length - .3, 3, K.up(8)), rng.choice(lime), bevel=.5))
            x += length
    sheet.place(K.box("road", (0, 0, deck + .5), (176, 17, 1), mat("a39478", .2)))


def standing_stones(sheet, rng):
    for i in range(9):
        a = i / 9 * math.tau
        x, y = math.cos(a) * 40, math.sin(a) * 30
        h = rng.uniform(22, 34)
        sheet.place(K.box("menhir", (x, y, K.up(h / 2)), (9, 6, K.up(h)),
                          mat("9a978c", .15, spread=(.5, 1.2), bump=1.0, occlusion=.4),
                          bevel=1.6))
    sheet.place(K.box("altar", (0, 0, K.up(4)), (16, 10, K.up(8)), stone(rng), bevel=1.0))


def camp_pens(sheet, rng):
    round_tent(sheet, rng, "8c7a5a")


BUILDINGS = [
    ("cottage", lambda s, r: cottage(s, r, mat(THATCH, .15, grain=(.6, .6, 2.6), bump=1.1,
                                                occlusion=.4), True)),
    ("cottage_slate", lambda s, r: cottage(s, r, mat(SLATE[0], .2, spread=(.7, 1.2)), False)),
    ("barn", barn),
    ("chapel", chapel),
    ("watchtower", watchtower),
    ("foundry", foundry),
    ("windmill", windmill),
    ("ruin", ruin),
    ("tent_round", lambda s, r: round_tent(s, r, CANVAS)),
    ("tent_ridge", lambda s, r: ridge_tent(s, r, "b5a684")),
    ("beacon", beacon),
    ("pier", pier),
    ("rowboats", lambda s, r: (rowboat(s, r, "6a5038"),)),
    ("cog", cog),
    ("bridge", bridge),
    ("standing_stones", standing_stones),
]


# --------------------------------------------------------------------------------- props ---
# Everyday life round the farms, the roads and the woods' edge: what the countryside's folk
# use and leave lying about. One cell is 96 x 96 screen px, like the small sheet.

def signpost(sheet, rng):
    wood = mat(OAK, .3, grain=(.23, .23, 1.9))
    sheet.place(K.cylinder("post", (0, 0, 0), (0, 0, K.up(40)), 1.3, 1.1, wood))
    board = mat("9a7a52", .3, grain=(1.9, .23, .23))
    for z, turn, length in ((34, .25, 16), (28, -.35, 14), (22, .1, 12)):
        sheet.place(K.box("arm", (math.cos(turn) * length / 2, math.sin(turn) * length / 2,
                                  K.up(z)), (length, 1.0, K.up(4)), board))
    sheet.place(K.blob("stones", (0, 0, K.up(1.5)), (5, 4, K.up(2)), stone(rng), rng, lumps=.3,
                       subdiv=1))


def wayside_cross(sheet, rng):
    wood = mat(DARK_OAK, .3, grain=(.23, .23, 1.9))
    sheet.place(K.box("base", (0, 0, K.up(3)), (14, 10, K.up(6)), stone(rng), bevel=.8))
    sheet.place(K.box("post", (0, 0, K.up(26)), (2.4, 2.4, K.up(40)), wood))
    sheet.place(K.box("bar", (0, 0, K.up(36)), (16, 2.4, K.up(2.4)), wood))
    roof(sheet, 0, 0, K.up(43), 9, 7, K.up(5), mat(SLATE[0], .2))
    for x in (-4, 4):
        sheet.place(K.blob("flowers", (x, -6, K.up(2)), (2.5, 2, K.up(2)),
                           mat(rng.choice(["c9b04a", "b84a3a", "e0dccb"]), .3), rng, subdiv=1))


def milestone(sheet, rng):
    rock = stone(rng)
    sheet.place(K.box("stone", (0, 0, K.up(9)), (8, 5, K.up(18)), rock, bevel=1.6))
    sheet.place(K.blob("cap", (0, 0, K.up(18)), (4, 2.5, K.up(2)), rock, rng, subdiv=1))
    bush(sheet, rng, "6e7a3a", 8)


def plough(sheet, rng):
    wood = mat(OAK, .3, grain=(1.9, .23, .23))
    sheet.place(K.cylinder("beam", (-20, 0, K.up(8)), (18, 0, K.up(14)), 1.6, 1.4, wood))
    for y in (-4, 4):
        sheet.place(K.cylinder("handle", (-14, 0, K.up(8)), (-26, y, K.up(20)), 1.0, .9, wood))
    sheet.place(K.box("share", (-10, 0, K.up(3)), (12, 3, K.up(5)), mat(IRON, .5)))
    sheet.place(K.cylinder("wheel", (18, -2, K.up(7)), (18, 2, K.up(7)), 7, 7, mat(DARK_OAK),
                           sides=10))


def wheelbarrow(sheet, rng):
    wood = mat(OAK, .3, grain=(1.9, .23, .23))
    sheet.place(K.box("tray", (0, 0, K.up(9)), (18, 12, K.up(6)), wood, bevel=.5))
    sheet.place(K.cylinder("wheel", (12, -1.5, K.up(5)), (12, 1.5, K.up(5)), 5, 5,
                           mat(DARK_OAK), sides=10))
    for y in (-4, 4):
        sheet.place(K.cylinder("handle", (-8, y, K.up(9)), (-20, y, K.up(6)), .9, .8, wood))
    sheet.place(K.blob("load", (0, 0, K.up(13)), (8, 5, K.up(3)), mat(SOIL, .3), rng,
                       subdiv=1))


def woodpile(sheet, rng):
    split = mat("8a6a46", .3, grain=(.5, 2.5, .5), bump=.6)
    for row, count in enumerate((5, 5, 4, 3)):
        for i in range(count):
            x = -20 + (i - (count - 1) / 2) * 7 + rng.uniform(-.4, .4)
            z = K.up(3.3 + row * 5.6)
            sheet.place(K.cylinder("billet", (x, -8, z), (x, 8, z), 3, 3, split, sides=5))
    sheet.place(K.cylinder("block", (14, 2, 0), (14, 2, K.up(8)), 6, 6, mat(BARK, .3)))
    sheet.place(K.cylinder("ring", (14, 2, K.up(8)), (14, 2, K.up(8.3)), 5.6, 5.6,
                           mat("b08d5e", .5)))
    sheet.place(K.cylinder("haft", (14, 2, K.up(9)), (22, -2, K.up(13)), .7, .7, mat(OAK)))
    sheet.place(K.box("head", (14, 2, K.up(9)), (4, 1, K.up(3)), mat(IRON, .5)))
    for _ in range(6):
        x, y = 14 + rng.uniform(-10, 10), rng.uniform(-8, 10)
        sheet.place(K.box("chip", (x, y, .4), (2.5, 1.2, .8), mat("b08d5e", .5)))


def trough(sheet, rng):
    wood = mat(OAK, .3, grain=(1.9, .23, .23))
    sheet.place(K.box("trough", (0, 0, K.up(6)), (30, 10, K.up(10)), wood, bevel=.5))
    sheet.place(K.box("water", (0, 0, K.up(10.2)), (27, 7, .3), mat("4a6a72", .2)))
    for x in (-12, 12):
        sheet.place(K.box("leg", (x, 0, K.up(2)), (3, 12, K.up(4)), mat(DARK_OAK)))
    sheet.place(K.blob("mud", (0, -6, .3), (20, 7, .5), mat("5a4a36", .3), rng, subdiv=1))


def fallen_log(sheet, rng):
    bark = mat(BARK, .3, grain=(2.5, .5, .5), bump=1.0)
    sheet.place(K.cylinder("log", (-30, -4, K.up(5)), (28, 6, K.up(4)), 5.5, 4.2, bark,
                           sides=10))
    sheet.place(K.cylinder("end", (28, 6, K.up(4)), (28.3, 6.05, K.up(4)), 4.0, 4.0,
                           mat("a88458", .4)))
    sheet.place(K.cylinder("branch", (-6, 0, K.up(8)), (-14, -12, K.up(16)), 1.3, .5, bark))
    for x in (-18, 4, 18):
        sheet.place(K.blob("moss", (x, 0, K.up(9)), (5, 3, K.up(1.5)), mat("5f7a32", .3), rng,
                           subdiv=1))
    fern_patch = mat("4f6a2c", .3, bump=.8)
    sheet.place(K.blob("fern", (-24, 9, K.up(3)), (7, 5, K.up(4)), fern_patch, rng, lumps=.4))


def broken_cart(sheet, rng):
    wood = mat("6a5038", .3, grain=(1.9, .23, .23))
    bed = sheet.place(K.box("bed", (0, 0, K.up(8)), (40, 22, K.up(4)), wood))
    bed.rotation_euler = (math.radians(12), math.radians(-8), math.radians(10))
    sheet.place(K.cylinder("wheel", (4, -14, K.up(10)), (4, -12.2, K.up(10)), 10, 10,
                           mat(DARK_OAK, .4), sides=12))
    fallen = sheet.place(K.cylinder("wheel", (22, 10, K.up(1)), (22, 10, K.up(2.8)), 10, 10,
                                    mat(DARK_OAK, .4), sides=12))
    fallen.rotation_euler = (0, 0, .4)
    for _ in range(3):
        x, y = rng.uniform(-24, 24), rng.uniform(-10, 14)
        sheet.place(K.box("plank", (x, y, .6), (12, 2.4, 1.2), wood))
    sheet.place(K.blob("sack", (-22, 8, K.up(3)), (5, 4, K.up(4)), mat(CANVAS, .3), rng,
                       subdiv=1))


def crates_sacks(sheet, rng):
    wood = mat(OAK, .3, grain=(1.9, .23, .23))
    for x, y, h in ((-12, 2, 12), (2, 4, 12), (-5, 0, 24)):
        sheet.place(K.box("crate", (x, y, K.up(h - 6)), (12, 11, K.up(12)), wood, bevel=.4))
    sack = mat(CANVAS, .3, bump=.8, occlusion=.4)
    for x, y in ((14, -2), (20, 6), (12, 8)):
        sheet.place(K.blob("sack", (x, y, K.up(5)), (5, 4.5, K.up(6)), sack, rng, lumps=.12,
                           subdiv=2))


def laundry_line(sheet, rng):
    wood = mat(OAK, .3)
    for x in (-30, 30):
        sheet.place(K.cylinder("pole", (x, 0, 0), (x, 0, K.up(30)), 1.0, .9, wood))
    sheet.place(K.cylinder("line", (-30, 0, K.up(28)), (30, 0, K.up(28)), .25, .25,
                           mat("3a332c")))
    cloths = ["e8e0cc", "b8a888", "7a8aa0", "a04a3a", "d8d0bc"]
    x = -25
    while x < 24:
        w = rng.uniform(6, 11)
        h = rng.uniform(9, 16)
        sheet.place(K.box("cloth", (x + w / 2, 0, K.up(28 - h / 2)), (w, .6, K.up(h)),
                          mat(rng.choice(cloths), .2)))
        x += w + rng.uniform(1, 3)
    sheet.place(K.box("basket", (14, -8, K.up(3)), (10, 7, K.up(6)),
                      mat("a08a58", .2, grain=(.6, .6, 2.6))))


def hen(sheet, rng, x, y):
    feathers = mat(rng.choice(["c4a070", "8a5a3a", "e8e0d0", "3a3030"]), .3, bump=.5)
    sheet.place(K.blob("hen", (x, y, K.up(4)), (3.2, 2.2, K.up(3)), feathers, rng, lumps=.1,
                       subdiv=1))
    sheet.place(K.blob("comb", (x + 2.6, y, K.up(6.5)), 1.0, mat("b8382a"), rng, subdiv=1))


def chicken_coop(sheet, rng, roofed=True):
    wood = mat("7a5a3c", .3, grain=(.23, .23, 1.9))
    sheet.place(K.box("coop", (-8, 4, K.up(10)), (22, 14, K.up(12)), wood, bevel=.4))
    if roofed:
        roof(sheet, -8, 4, K.up(16), 26, 18, K.up(8), mat(THATCH, .15, grain=(.6, .6, 2.6)))
    sheet.place(K.cylinder("ramp", (-2, -3, K.up(5)), (4, -12, 0), 1.4, 1.4, wood, sides=4))
    for x in range(-30, 32, 7):
        sheet.place(K.cylinder("stake", (x, -18, 0), (x, -18, K.up(9)), .6, .5, wood, sides=4))
    for _ in range(7):
        hen(sheet, rng, rng.uniform(-24, 26), rng.uniform(-16, -4))


def pig(sheet, rng, x=0.0, y=0.0):
    hide = mat("d8a890", .3, bump=.5, occlusion=.4)
    sheet.place(K.blob("body", (x, y, K.up(7)), (10, 6, K.up(5.5)), hide, rng, lumps=.06))
    sheet.place(K.blob("snout", (x + 10, y, K.up(6)), (3, 2.6, K.up(2.6)), hide, rng,
                       lumps=.04, subdiv=1))
    for lx in (-5, 5):
        for ly in (-3, 3):
            sheet.place(K.cylinder("leg", (x + lx, y + ly, 0), (x + lx, y + ly, K.up(3)),
                                   1.1, 1.0, hide))


def pigsty(sheet, rng, roofed=True):
    wood = mat("6a5038", .3, grain=(1.9, .23, .23))
    for y in (-14, 12):
        sheet.place(K.box("rail", (0, y, K.up(7)), (52, 1.6, K.up(1.6)), wood))
        sheet.place(K.box("rail", (0, y, K.up(3.5)), (52, 1.6, K.up(1.6)), wood))
    for x in (-26, 26):
        sheet.place(K.box("rail", (x, -1, K.up(7)), (1.6, 26, K.up(1.6)), wood))
        sheet.place(K.box("rail", (x, -1, K.up(3.5)), (1.6, 26, K.up(1.6)), wood))
    for x in (-26, -9, 9, 26):
        for y in (-14, 12):
            sheet.place(K.box("post", (x, y, K.up(5)), (2, 2, K.up(10)), wood))
    sheet.place(K.blob("mud", (0, -1, .3), (24, 12, .5), mat("5a4632", .3), rng, subdiv=1))
    sheet.place(K.box("shelter", (14, 6, K.up(7)), (18, 10, K.up(14)), wood))
    if roofed:
        roof(sheet, 14, 6, K.up(14), 22, 14, K.up(6), mat(THATCH, .15, grain=(.6, .6, 2.6)))
    pig(sheet, rng, -10, -4)
    pig(sheet, rng, 2, -8)


def horse(sheet, rng):
    coat = mat(rng.choice(["6a4a32", "8a6a4a"]), .25, bump=.5, occlusion=.4)
    dark = mat("2e2620", .3)
    sheet.place(K.blob("body", (0, 0, K.up(19)), (16, 6.5, K.up(7.5)), coat, rng, lumps=.05))
    sheet.place(K.cylinder("neck", (12, 0, K.up(22)), (19, 0, K.up(32)), 4.2, 3.0, coat))
    sheet.place(K.blob("head", (22, 0, K.up(31)), (5.5, 2.8, K.up(3)), coat, rng, lumps=.04))
    sheet.place(K.blob("mane", (15, 0, K.up(30)), (5, 1.6, K.up(4)), dark, rng, subdiv=1))
    sheet.place(K.cylinder("tail", (-16, 0, K.up(22)), (-20, 0, K.up(10)), 1.8, .8, dark))
    for x in (-11, 10):
        for y in (-3.5, 3.5):
            sheet.place(K.cylinder("leg", (x, y, 0), (x, y, K.up(14)), 1.5, 1.3, coat))


def goat(sheet, rng):
    for x, y, tone in ((-10, -2, "e0d8c4"), (12, 6, "7a6a58")):
        hide = mat(tone, .3, bump=.8)
        sheet.place(K.blob("body", (x, y, K.up(8)), (7, 3.6, K.up(4)), hide, rng, lumps=.1))
        sheet.place(K.blob("head", (x + 7, y, K.up(11)), (2.6, 1.8, K.up(2.4)), hide, rng,
                           subdiv=1))
        sheet.place(K.cylinder("horn", (x + 7, y, K.up(13)), (x + 5, y, K.up(16)), .6, .2,
                               mat("4a4036")))
        for lx in (-4, 4):
            sheet.place(K.cylinder("leg", (x + lx, y, 0), (x + lx, y, K.up(5)), .8, .7, hide))


def market_stall(sheet, rng):
    wood = mat(OAK, .3, grain=(.23, .23, 1.9))
    for x in (-20, 20):
        for y in (-8, 8):
            sheet.place(K.box("post", (x, y, K.up(14)), (2, 2, K.up(28)), wood))
    sheet.place(K.box("counter", (0, -6, K.up(10)), (42, 8, K.up(3)), wood))
    awning = mat(rng.choice(["a04a3a", "c8a24a", "5a6a8a"]), .2)
    roof(sheet, 0, 0, K.up(28), 48, 22, K.up(6), awning)
    goods = ["b84a3a", "c9b04a", "7a8a3a", "d8c8a8"]
    for i in range(6):
        sheet.place(K.blob("goods", (-16 + i * 6.5, -6, K.up(13)), (2.8, 2.6, K.up(2)),
                           mat(rng.choice(goods), .3), rng, subdiv=1))
    sheet.place(K.box("crate", (24, -10, K.up(5)), (8, 8, K.up(10)), wood))
    sheet.place(K.blob("sack", (-25, -10, K.up(4)), (4, 4, K.up(5)), mat(CANVAS, .3), rng,
                       subdiv=1))


def charcoal_mound(sheet, rng):
    earth = mat("3e3a32", .2, bump=1.4, occlusion=.6)
    mound = sheet.place(K.blob("mound", (0, 0, K.up(7)), (20, 16, K.up(12)), earth, rng,
                               lumps=.08, subdiv=3))
    K.leafy(mound, size=1.5, strength=.06)
    sheet.place(K.cylinder("vent", (0, 0, K.up(17)), (0, 0, K.up(19)), 2.2, 1.6,
                           mat("1e1a18")))
    log_pile_small(sheet, rng, 26, 4)
    sheet.place(K.cylinder("rake", (-22, -10, K.up(1)), (-6, -14, K.up(1)), .6, .6, mat(OAK)))


def pumpkins(sheet, rng):
    vine = mat("4f6a2c", .3, bump=.8)
    for _ in range(9):
        x, y = rng.uniform(-24, 24), rng.uniform(-12, 12)
        sheet.place(K.blob("leaf", (x, y, K.up(2)), (6, 4, K.up(2)), vine, rng, lumps=.3,
                           subdiv=1))
    for _ in range(6):
        x, y = rng.uniform(-22, 22), rng.uniform(-10, 10)
        r = rng.uniform(3.2, 5)
        sheet.place(K.blob("pumpkin", (x, y, K.up(r * .7)), (r, r, K.up(r * .75)),
                           mat(rng.choice(["bc7a33", "ca8d41", "b19d54"]), .2, bump=.6), rng,
                           lumps=.05, subdiv=2))


def dovecote(sheet, rng):
    wood = mat(OAK, .3)
    sheet.place(K.cylinder("pole", (0, 0, 0), (0, 0, K.up(36)), 1.6, 1.3, wood))
    sheet.place(K.box("house", (0, 0, K.up(40)), (14, 12, K.up(10)),
                      mat(PLASTER, .15, spread=(.75, 1.12)), bevel=.4))
    roof(sheet, 0, 0, K.up(45), 18, 16, K.up(7), mat(TERRACOTTA, .2))
    for x in (-3.5, 3.5):
        sheet.place(K.box("hole", (x, -6.2, K.up(41)), (2.4, .6, K.up(2.4)), mat("1e1a18")))
    for _ in range(3):
        sheet.place(K.blob("dove", (rng.uniform(-8, 8), rng.uniform(-8, -4), K.up(0.8)),
                           (1.6, 1.1, K.up(1)), mat("c8c4bc"), rng, subdiv=1))


def battle_debris(sheet, rng):
    wood = mat("7a5a3a", .3, grain=(1.9, .23, .23))
    for _ in range(5):
        x, y = rng.uniform(-26, 26), rng.uniform(-12, 12)
        a = rng.uniform(0, math.tau)
        l = rng.uniform(22, 32)
        sheet.place(K.cylinder("spear", (x, y, K.up(.6)),
                               (x + math.cos(a) * l, y + math.sin(a) * l * .6, K.up(.8)),
                               .6, .5, wood, sides=5))
    for x, y, tone in ((-12, 2, "6a2a24"), (10, -4, "3a4a6a")):
        sheet.place(K.cylinder("shield", (x, y, K.up(.4)), (x, y, K.up(1.6)), 6, 6,
                               mat(tone, .3), sides=12))
        sheet.place(K.cylinder("boss", (x, y, K.up(1.6)), (x, y, K.up(2.4)), 1.6, 1.4,
                               mat(IRON, .5)))
    for x in (-4, 18, 24):
        sheet.place(K.cylinder("arrow", (x, 8, 0), (x + 1.5, 7, K.up(10)), .3, .3, wood,
                               sides=4))
    sheet.place(K.blob("helm", (2, 10, K.up(2)), (3, 3, K.up(2.6)), mat("6a6a6a", .3, bump=.4),
                       rng, subdiv=1))


def tree_stumps(sheet, rng):
    for _ in range(4):
        x, y = rng.uniform(-26, 26), rng.uniform(-12, 12)
        r = rng.uniform(4.5, 7.5)
        h = rng.uniform(4, 8)
        sheet.place(K.cylinder("stump", (x, y, 0), (x, y, K.up(h)), r, r * .9,
                               mat(BARK, .3, bump=.7)))
        sheet.place(K.cylinder("ring", (x, y, K.up(h)), (x, y, K.up(h + .3)), r * .85, r * .85,
                               mat("b08d5e", .5)))
    sheet.place(K.cylinder("trunk", (-30, 14, K.up(4)), (10, 18, K.up(4)), 4, 3.5,
                           mat(BARK, .3, grain=(2.5, .5, .5))))
    for _ in range(8):
        x, y = rng.uniform(-26, 26), rng.uniform(-14, 14)
        sheet.place(K.box("chip", (x, y, .4), (2.5, 1.2, .8), mat("b08d5e", .5)))


def cairn(sheet, rng):
    rock = mat(rng.choice(LIMESTONE), .12, spread=(.5, 1.2), bump=1.0, occlusion=.5)
    for level, (count, radius) in enumerate(((7, 10), (5, 6.5), (3, 3.5), (1, 0))):
        for i in range(count):
            a = i / max(count, 1) * math.tau + level
            size = 4.2 - level * .6
            sheet.place(K.blob("stone", (math.cos(a) * radius, math.sin(a) * radius * .8,
                                         K.up(2.5 + level * 4.5)), size, rock, rng, lumps=.3,
                               subdiv=1))


PROPS = [
    ("signpost", signpost),
    ("wayside_cross", wayside_cross),
    ("milestone", milestone),
    ("plough", plough),
    ("wheelbarrow", wheelbarrow),
    ("woodpile", woodpile),
    ("trough", trough),
    ("fallen_log", fallen_log),
    ("broken_cart", broken_cart),
    ("crates_sacks", crates_sacks),
    ("laundry_line", laundry_line),
    ("chicken_coop", chicken_coop),
    ("pigsty", pigsty),
    ("horse", horse),
    ("goat", goat),
    ("pig", pig),
    ("market_stall", market_stall),
    ("charcoal_mound", charcoal_mound),
    ("pumpkins", pumpkins),
    ("dovecote", dovecote),
    ("battle_debris", battle_debris),
    ("tree_stumps", tree_stumps),
    ("cairn", cairn),
    ("hens", lambda s, r: [hen(s, r, r.uniform(-14, 14), r.uniform(-8, 8)) for _ in range(5)]),
]


SHEETS = {
    # name: (props, columns, cell width, cell height, foot)
    "trees": (TREES, 4, 160, 200, 30),
    "small": (SMALL, 6, 96, 96, 26),
    "fences": (FENCES, 4, 96, 80, 26),
    "buildings": (BUILDINGS, 4, 256, 256, 64),
    "details": (DETAILS, 8, 40, 40, 12),
    "props": (PROPS, 6, 96, 96, 26),
}


def bake(name):
    props, columns, cell_w, cell_h, foot = SHEETS[name]
    rows = math.ceil(len(props) / columns)
    scene = K.reset()
    sheet = K.Sheet(columns, rows, cell_w, cell_h, foot)
    catchers = []
    for index, (_, build) in enumerate(props):
        sheet.cell(index)
        rng = random.Random(1000 + index * 37 + len(name))
        build(sheet, rng)
        sheet.cell(index)
        # The plane spans the cell on screen: `foot` px south of the prop, the rest north.
        south, north = -foot / K.DEPTH * .95, (cell_h - foot) / K.DEPTH * .95
        catchers.append(sheet.place(K.shadow_catcher(
            "ground", (0, (south + north) / 2, 0), (cell_w * .98, north - south))))
    sheet.camera_and_light(scene, samples=40)
    K.bake_with_shadows(scene, sheet, OUT / f"{name}.png", catchers)
    return {
        "columns": columns, "cell": [cell_w, cell_h], "foot": foot,
        "props": [prop for prop, _ in props],
    }


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    index_path = OUT / "kit.json"
    kit = json.loads(index_path.read_text()) if index_path.exists() else {}
    for name in SHEETS:
        if ONLY is None or name in ONLY:
            kit[name] = bake(name)
    index_path.write_text(json.dumps(kit, indent=1, sort_keys=True) + "\n")


if __name__ == "__main__":
    main()
