"""The towers the player builds into the walls, in the stone and under the roof of their castle.

    blender -b -t 4 -P tools/art/castles/wall_towers.py -- --plan=/tmp/crown.json
        --out=/tmp/crown_wall_towers.png [--density=2] [--samples=12] [--parts=arrow,near]
        [--weapons=1]

Each stands where a module of the curtain stood: a round drum from the ground, a cordon at
the wall walk, and a head that suits its weapon: a gallery under a roof for bows and
crossbows, an open deck for the cannon and the ballista. Every head has a worn state, and
all share one ruin. "near" is the near parapet of an open deck by itself: the game draws it
over the weapon. --weapons bakes the cannon and the ballista instead, facing east and west;
one picture serves every castle.
plan: plan.py's output for the castle; its look gives the stone and the roof.
"""
import json
import math
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
source = (HERE / "bake.py").read_text().split("\nmaterials()\nmasonry()", 1)[0]
W, H, FOOT = 176, 250, 44  # a cell, world px; the foot of the tower is FOOT above its bottom
CELLS = ("arrow", "crossbow", "cannon", "ballista", "arrow_worn", "crossbow_worn",
         "cannon_worn", "ballista_worn", "ruin", "near", "near_worn")
WEAPONS = ("cannon_east", "cannon_west", "ballista_east", "ballista_west")
ARGS = dict(a[2:].split("=", 1) for a in sys.argv if a.startswith("--") and "=" in a)
if "weapons" in ARGS:
    W, H, FOOT, CELLS = 120, 100, 40, WEAPONS
ONLY = ARGS["parts"].split(",") if "parts" in ARGS else list(CELLS)
source = source.replace("stage = Stage(1, 1, WIDTH, HEIGHT, HEIGHT - ORIGIN[1],",
                        f"stage = Stage({min(6, len(ONLY))}, {(len(ONLY) + 5) // 6}, {W}, {H}, {FOOT},")
G = {"__file__": str(HERE / "bake.py"), "__name__": "castle_bake"}
exec(compile(source, "bake.py", "exec"), G)
B, C, M, D, stage, paint, look = (G[k] for k in ("B", "C", "M", "D", "stage", "paint", "look"))

R = 31.0  # the drum: a little brother of the castle's own round towers
WALK = 80.0
SIDES = 16
DECK = 104.0  # the corbels of an open deck; its boards lie 7 higher


def ring_of(r):
    return B.circle(r, SIDES, phase=math.pi / SIDES)


def body(b, h, r=R):
    """The drum: battered plinth, coursed stone, a cordon at the wall walk, arrow slits."""
    B.round_ashlar(b, M["body"], M["mortar"], 0, 0, r + 5, r + .6, 0, 13, course=6.2,
                   long=(1.4, 2.2))
    B.round_ashlar(b, M["body"], M["mortar"], 0, 0, r, r - 1, 13, h, course=5.4, long=(1.4, 2.4))
    B.band(b, M["dressed"], B.circle(r - .6, 40), 13, 2.4, 1.0)
    B.band(b, M["dressed"], B.circle(r - .8, 40), WALK + 2, 2.2, 1.2)
    for a in (-2.1, -1.05):
        B.slit(b, M["void"], 0, 0, r, a, 50, h=10, w=2.0)


def parapet(b, ring, z, front, worn=False, merlon=7.6, high=7.0, wall=6.0, thick=3.6):
    """A breast wall with a merlon on every side of the ring: the near half (front) or the far.
    Shot has taken some of the merlons and bitten the wall of a worn one."""
    for i, p in enumerate(ring):
        p0, p1 = G["Vector"]((*p, 0)), G["Vector"]((*ring[(i + 1) % len(ring)], 0))
        if ((p0.y + p1.y) < -1) != front:
            continue
        run = p1 - p0
        t = run.normalized()
        out = G["Vector"]((t.y, -t.x, 0))
        at = (p0 + p1) / 2 - out * (thick / 2)
        gone = worn and i % 5 in (1, 2)
        tall = wall * (.45 if worn and i % 5 == 1 else 1)
        at.z = z + tall / 2
        B._oriented(b, M["dressed"], at, (run.length + 1.0, tall, thick), t, (0, 0, 1))
        if gone:
            if i % 5 == 2:  # the stump of the merlon, off true
                at.z = z + wall + 1.4
                B._oriented(b, M["body"], at, (merlon * .6, 3.0, thick), t, (.2, 0, 1))
            continue
        at.z = z + wall + high / 2
        B._oriented(b, M["dressed"], at, (merlon, high, thick), t, (0, 0, 1))
        at.z = z + wall + high + .7
        B._oriented(b, M["dressed"], at, (merlon + 1.4, 1.6, thick + 1.4), t, (0, 0, 1))


def deck(b, h, worn, out=8.0):
    """A fighting deck on corbels, floored with weathered boards."""
    ring = B.machicolations(b, M["dressed"], M["void"], ring_of(R), h, out=out, drop=10.0,
                            spacing=7.0)
    z = h + 7
    B.outline_core(b, M["dressed"], ring, h + 2.2, z - 1.2, inset=.4)
    B.outline_core(b, M["dark"], B.grown(ring, -2.6), h + 3, z - .6, inset=0)
    r = R + out - 3.4
    y = -r
    while y < r:
        half = math.sqrt(max(0.0, r * r - min(abs(y), abs(y + 5.4)) ** 2)) - .6
        if half > 3:
            cut = b.rng.uniform(-.4, .4) * half
            for x0, x1 in ((-half, cut), (cut, half)):
                b.box(M["floor"], ((x0 + x1) / 2, y + 2.7, z - .4), (x1 - x0 - .5, 4.9, 1.4))
        y += 5.4
    if worn:
        rubble(b, z, r - 8, 9, 3.4)
    parapet(b, ring, z, False, worn)
    parapet(b, ring, z, True, worn)


def rubble(b, z, r, count, size):
    for _ in range(count):
        a, d, s = b.rng.uniform(0, math.tau), r * math.sqrt(b.rng.random()), \
            b.rng.uniform(.5, 1) * size
        b.box(M["body"], (math.cos(a) * d, math.sin(a) * d, z + s * .3), (s * 1.4, s, s * .8),
              [b.rng.uniform(-.5, .5) for _ in range(3)])


def cone(b, z, r, rise, cover, worn, over=4.0):
    kind = cover if cover in ("slate", "tile", "shingle") else "slate"
    if not worn:
        B.cone_roof(b, M["underlay"], M[cover], 0, 0, z, r, rise, kind=kind, overhang=over)
        b.box(M["gold"], (0, 0, z + rise + 1.4), (2.4, 2.4, 3.4))
        return
    # A stone went through the slates: the dark loft and its rafters show.
    laid = B._oriented
    holes = [(-2.0, .30, .34), (-.75, .62, .24)]  # bearing, share of the rise, half width

    def spared(b, mat, at, *more, **named):
        a, up = math.atan2(at.y, at.x), (at.z - z) / rise
        for bearing, middle, wide in holes:
            off = math.hypot((a - bearing) / wide, (up - middle) / (wide * .7))
            if off < 1 + b.rng.uniform(-.25, .25):
                return
        laid(b, mat, at, *more, **named)

    B._oriented = spared
    try:
        B.cone_roof(b, M["void"], M[cover], 0, 0, z, r, rise, kind=kind, overhang=over)
    finally:
        B._oriented = laid
    low, wide = z - over * rise / r, r + over
    for k in range(18):
        a = math.tau * k / 18
        b.log(M["beam"], (wide * math.cos(a) * .97, wide * math.sin(a) * .97, low + .8),
              (0, 0, z + rise - 1), .8, 6)


def gallery(b, h, r, tall, posts=10, wood=True):
    """An open storey under the roof: posts round a dark inside, a breast work between them."""
    B.band(b, M["dressed"], B.circle(r - 1, 40), h - 1, 3.0, 2.0)
    B.outline_core(b, M["void"], B.circle(r - 9, 20), h, h + tall, inset=0)
    B.outline_core(b, M["planks" if wood else "dressed"], B.circle(r - 1, 24), h, h + 7, inset=0)
    for k in range(posts):
        a = math.tau * (k + .5) / posts - math.pi / 2
        x, y = (r - 1.6) * math.cos(a), (r - 1.6) * math.sin(a)
        if wood:
            b.log(M["beam"], (x, y, h), (x, y, h + tall), 1.7, 8)
            for s in (-1, 1):  # the braces that carry the eave
                x1, y1 = (r - 1.6) * math.cos(a + s * .2), (r - 1.6) * math.sin(a + s * .2)
                b.log(M["beam"], (x, y, h + tall - 7), (x1, y1, h + tall), 1.0, 6)
        else:
            b.box(M["body"], (x, y, h + tall / 2), (6.0, 6.0, tall))
    ring = B.circle(r, 24)
    B.band(b, M["beam" if wood else "dressed"], ring, h + 6.4, 1.8, .8)
    return h + tall


def ruin(b):
    """What stands of any of them once it is brought down: a ragged stump full of its stones."""
    B.round_ashlar(b, M["body"], M["mortar"], 0, 0, R + 5, R + .6, 0, 13, course=6.2,
                   long=(1.4, 2.2))
    B.round_ashlar(b, M["body"], M["mortar"], 0, 0, R, R - 1, 13, 56, course=5.4,
                   long=(1.4, 2.4))
    B.band(b, M["dressed"], B.circle(R - .6, 40), 13, 2.4, 1.0)
    for i in range(22):
        a = math.tau * i / 22
        tall = 56 + b.rng.uniform(2, 13) * (1.3 + math.sin(a * 2 + 1))
        b.box(M["body"], (math.cos(a) * (R - 4), math.sin(a) * (R - 4), (54 + tall) / 2),
              (R * .29, 7.5, tall - 54), (0, 0, a + math.pi / 2))
    B.outline_core(b, M["dark"], B.circle(R - 6, 20), 50, 57, inset=0)
    rubble(b, 57, R - 8, 34, 8)
    for x0, y0, x1, y1 in ((-20, 6, 12, -8), (4, 16, 22, -10)):
        b.log(M["beam"], (x0, y0, 60), (x1, y1, 68), 1.6, 8)


def cannon(b, side):
    """A long gun of dark iron with brass rings, on a field carriage of two spoked wheels."""
    z, axle = .6, 11.0
    for y in (-10.5, 10.5):
        spokes = [(math.tau * k / 10) for k in range(10)]
        rim = [(axle * math.cos(math.tau * k / 24), axle * math.sin(math.tau * k / 24))
               for k in range(24)]
        for k, (x, up) in enumerate(rim):
            x1, up1 = rim[(k + 1) % 24]
            b.beam(M["oak"], (x, y, z + 1 + axle + up), (x1, y, z + 1 + axle + up1), 2.0, 2.4)
            b.beam(M["iron"], (x * 1.1, y, z + 1 + axle + up * 1.1),
                   (x1 * 1.1, y, z + 1 + axle + up1 * 1.1), 2.5, .7)
        for a in spokes:
            b.log(M["oak"], (0, y, z + 1 + axle),
                  (axle * math.cos(a), y, z + 1 + axle + axle * math.sin(a)), .85, 6)
        b.log(M["iron"], (0, y - 2.4, z + 1 + axle), (0, y + 2.4, z + 1 + axle), 2.4, 12)
    b.log(M["iron"], (0, -11, z + 1 + axle), (0, 11, z + 1 + axle), 1.2, 8)
    for y in (-4.6, 4.6):  # the cheeks and the trail that rests on the boards
        b.beam(M["oak"], (side * 7, y, z + 1 + axle + 3), (side * -9, y, z + axle + 1), 6.0, 2.4)
        b.beam(M["oak"], (side * -8, y, z + axle), (side * -29, y * .5, z + 2.4), 4.4, 2.4)
    b.log(M["iron"], (side * -29, -3.4, z + 2.8), (side * -29, 3.4, z + 2.8), 1.5, 8)

    def on(x):  # a point of the bore: a little uphill
        return (side * x, 0, z + 1 + axle + 6.4 + x * .1)

    for x0, x1, r in ((-17, -4, 6.0), (-4, 12, 5.3), (12, 36, 4.5), (36, 41, 5.8)):
        b.log(M["gun"], on(x0), on(x1), r, 18)
    for x, r in ((-17, 6.8), (-4, 6.6), (12, 5.9), (35, 5.5), (40, 6.3)):
        b.log(M["brass"], on(x), on(x + 1.7), r, 18)
    b.log(M["void"], on(41), on(42.0), 3.3, 14)
    b.log(M["brass"], on(-20), on(-17), 2.4, 10)
    B.ball(b, M["brass"], on(-21.4), 2.7)
    b.log(M["iron"], (0, -8, z + 1 + axle + 5.6), (0, 8, z + 1 + axle + 5.6), 1.9, 10)
    for k, (x, up) in enumerate(((-3, 0), (0, 0), (3, 0), (-1.5, 2.6), (1.5, 2.6), (0, 5.2))):
        B.ball(b, M["gun"], (side * (-22) + x * 1.4, -17, z + 2.2 + up * 1.3), 2.0)


def ballista(b, side):
    """A great crossbow lying on its stand: the bow spans the deck, the game draws the string."""
    z = .6
    for x, y in ((-14, -8), (-14, 8), (14, -8), (14, 8)):
        b.beam(M["oak"], (x, y, z + 1), (side * 3, y * .25, z + 15), 2.8, 2.8)
    b.log(M["iron"], (side * 3, 0, z + 10), (side * 3, 0, z + 17), 3.4, 12)
    b.beam(M["oak"], (side * -31, 0, z + 18), (side * 34, 0, z + 18), 5.0, 6.4)
    b.beam(M["dark"], (side * -24, 0, z + 20.8), (side * 34, 0, z + 20.8), 1.0, 2.0)
    for x in (-22, -8, 9, 31):
        b.box(M["iron"], (side * x, 0, z + 18), (2.0, 7.4, 6.0))
    for y in (-1, 1):  # limbs: laminated wood, thinner towards the horn tips
        limb = [(26, 2.5), (27, 9), (25, 16), (20.5, 23), (14.5, 28)]
        for k, (p, q) in enumerate(zip(limb, limb[1:])):
            b.beam(M["bow"], (side * p[0], y * p[1], z + 19), (side * q[0], y * q[1], z + 19),
                   4.6 - .7 * k, 4.8 - .7 * k)
        for k in (1, 2, 3):
            b.box(M["brass"], (side * limb[k][0], y * limb[k][1], z + 19), (4.4, 1.0, 5.0 - .5 * k))
        B.ball(b, M["iron"], (side * 14.5, y * 28, z + 19), 1.9)
    b.box(M["iron"], (side * 26, 0, z + 19), (6.4, 8.4, 7.0))
    for y in (-6.4, 6.4):  # the windlass
        for k in range(2):
            a = math.pi * k / 2 + .5
            dx, up = 7 * math.cos(a), 7 * math.sin(a)
            b.log(M["oak"], (side * -28 - dx, y, z + 18 - up), (side * -28 + dx, y, z + 18 + up),
                  .9, 6)
    b.log(M["rope"], (side * -28, -5, z + 18), (side * -28, 5, z + 18), 2.6, 12)


def build(b, cell):
    kind, worn = cell.removesuffix("_worn"), cell.endswith("_worn")
    cover = D["roof"]
    if kind == "ruin":
        ruin(b)
    elif kind == "near":
        parapet(b, B.grown(ring_of(R), 8.0), DECK + 7, True, worn)
    elif kind in ("cannon", "ballista"):
        body(b, DECK)
        deck(b, DECK, worn)
    elif kind == "arrow":
        body(b, 112)
        cone(b, gallery(b, 108, R + 3, 31), R + 1, 52, cover, worn)
    elif kind == "crossbow":
        body(b, 98)
        cone(b, gallery(b, 96, R + 3, 29, 9, False), R + 3, 36, cover, worn)


def main():
    G["materials"]()
    for name, colour, more in (
            # Boards gone grey, light enough for a gun to stand out on them.
            ("floor", "b3a88f", dict(cavity_reach=1.0, wear=.2)),
            ("gun", "3b4047", dict(vary=.05, wear=.5, rough=.45, metal=.4)),
            ("brass", "94713a", dict(vary=.08, wear=.5, rough=.42, metal=.5)),
            ("bow", "8a4b28", dict(vary=.1, wear=.3)),
            ("rope", "c2a878", dict(vary=.1, wear=.1))):
        M[name] = paint.material(name, colour, **dict(dict(vary=.2, mottle=(.85, 1.12),
                                                           cavity=.6), **more))
        M[name]["quiet"] = True
    for i, cell in enumerate(ONLY):
        b = B.Builder(seed=700 + CELLS.index(cell), offset=stage.cell(i), bevel=.35)
        if cell in WEAPONS:
            kind, facing = cell.split("_")
            side = 1 if facing == "east" else -1
            with b.scaled((0, 0, 0), 1.15 if kind == "cannon" else 1.08):
                (cannon if kind == "cannon" else ballista)(b, side)
        else:
            build(b, cell)
        G["done"](b)
    out = Path(ARGS["out"])
    for catcher in stage.catchers:  # the ground shadow is the game's own (TowerArt.cast)
        catcher.hide_render = True
    stage.catchers.clear()
    stage.bake(out, ink=False)
    look.finish(out, out, contrast=1.2, saturation=1.05)
    out.with_suffix(".json").write_text(json.dumps(dict(
        cells=ONLY, cell=[W, H], foot=FOOT, density=G["DENSITY"])))
    print("DONE", out)


main()
