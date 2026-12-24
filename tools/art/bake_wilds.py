"""What stands in the glades of the woods: outcrops, a fallen oak, old stones, and a few places
with a story of their own (docs/art/COUNTRYSIDE.md). Sheet "wilds" of the countryside kit.

    for each name:  <blender python> tools/art/bake_wilds.py --raw=DIR --only=NAME
    python3 tools/art/bake_wilds.py --pack=DIR [--preview=FILE]
    python3 tools/art/pack_environment_atlas.py
"""
import json
import math
import sys
from pathlib import Path

ART = Path(__file__).resolve().parent
sys.path.insert(0, str(ART))
import bake_homesteads as BHS  # noqa: E402  (camera, materials, options and pack are shared)

CELL_W, CELL_H, FOOT = 150, 120, 34
SCALE = 3


def _bd():
    import homestead_houses as H
    from bd import build
    return H, build


def rock(b, M, x, y, r, high, mat="crag", moss=.5, z=0.0):
    """A weathered boulder: a faceted lump, flat-bottomed, moss lying on its shoulders."""
    rng = b.rng
    rows, sides = 8, 19
    phase = [rng.uniform(0, math.tau) for _ in range(6)]
    grit = [[1.0 + .13 * math.sin(k * math.tau / sides * 3 + phase[0] + i * .5)
             + .09 * math.sin(k * math.tau / sides * 5 + phase[1] - i * .9)
             + rng.uniform(-.045, .045) for k in range(sides)] for i in range(rows + 1)]
    lean = rng.uniform(-.18, .18)
    verts, faces = [], []
    for i in range(rows + 1):
        f = i / rows
        span = r * (1.0 - .12 * (1 - f)) * math.cos(f ** 1.5 * 1.25)
        for k in range(sides):
            a = k * math.tau / sides + .1 * i
            s = span * grit[i][k]
            verts.append((x + math.cos(a) * s + lean * f * high, y + math.sin(a) * s * .8,
                          z - .6 + (high + .6) * f * (.94 + .1 * grit[i][k])))
    for i in range(rows):
        for k in range(sides):
            n = (k + 1) % sides
            faces.append((i * sides + k, i * sides + n, (i + 1) * sides + n, (i + 1) * sides + k))
    faces.append(tuple(range(rows * sides, (rows + 1) * sides)))
    faces.append(tuple(range(sides - 1, -1, -1)))
    b.solid(M[mat], verts, faces)
    _, B = _bd()
    for _ in range(int(r * high * .5 * moss)):
        a, q = rng.uniform(0, math.tau), rng.random() ** .6 * .72
        f = .97 - q * q * .55
        B.ball(b, M["moss"], (x + math.cos(a) * r * q * .8 + lean * high * f,
                              y + math.sin(a) * r * q * .6, z + high * f), rng.uniform(.6, 1.5))


def grass(b, M, spots, tall=5.0, spread=3.0, count=9):
    for x, y in spots:
        for _ in range(count):
            px, py = x + b.rng.gauss(0, spread * .5), y + b.rng.gauss(0, spread * .4)
            b.log(M["blade" if b.rng.random() > .25 else "blade_dry"], (px, py, 0),
                  (px + b.rng.uniform(-1.6, 1.6), py, tall * b.rng.uniform(.5, 1.1)), .28, 4)


def fern(b, M, x, y, r=6.0):
    for k in range(9):
        a = k * math.tau / 9 + b.rng.uniform(-.2, .2)
        old = (x, y, .6)
        for q in range(1, 5):
            f = q / 4
            new = (x + math.cos(a) * r * f, y + math.sin(a) * r * f * .8,
                   .6 + r * (1.15 * f - .95 * f * f) * 1.1)
            w = 2.5 * (1.1 - f)
            side = (-math.sin(a) * w, math.cos(a) * w)
            b.solid(M["leaf_bright" if k % 2 else "leaf"],
                    [(old[0] - side[0], old[1] - side[1], old[2]), (old[0] + side[0], old[1] + side[1], old[2]),
                     (new[0], new[1], new[2] + .2), (old[0], old[1], old[2] - .3)],
                    [(0, 1, 2), (0, 2, 3), (1, 3, 2), (0, 3, 1)])
            old = new


def outcrop(b, M):
    for x, y, r, h in ((-18, 8, 17, 25), (4, 12, 21, 36), (25, 6, 15, 20), (-33, 0, 10, 11),
                       (14, -5, 11, 12), (38, -2, 8, 7), (-8, -8, 7, 6)):
        rock(b, M, x, y, r, h)
    for _ in range(16):
        rock(b, M, b.rng.uniform(-46, 46), b.rng.uniform(-18, 0), b.rng.uniform(1.4, 3.4), 2.4, moss=0)
    for spot in ((-26, -10), (30, -12), (2, -16)):
        fern(b, M, *spot)
    grass(b, M, [(-44, -2), (46, 2), (20, -16), (-14, -16), (-38, 10)])


def boulders(b, M):
    for x, y, r, h in ((-9, 4, 12, 13), (10, 1, 9, 9), (21, -4, 5, 4), (-22, -3, 6, 5)):
        rock(b, M, x, y, r, h, moss=.8)
    fern(b, M, 2, -9, 5.5)
    grass(b, M, [(-27, 3), (27, 1), (12, -11), (-12, -11)])


def fallen_oak(b, M):
    """A giant thrown by a storm: its root plate on edge, the stem mossed over."""
    _, B = _bd()
    path = [(-30, 0, 8.5), (-12, 1, 8.0), (6, 0, 7.0), (24, -2, 6.0), (42, -3, 5.0)]
    for k, (p, q) in enumerate(zip(path, path[1:])):  # the stem thins evenly along its bend
        for part in range(5):
            f0, f1 = part / 5, (part + 1.15) / 5
            ends = [tuple(u + (v - u) * f for u, v in zip(p, q)) for f in (f0, f1)]
            b.log(M["bole"], *ends, 7.6 - (k + f0) * 1.05 + b.rng.uniform(-.12, .12), 18)
    b.log(M["bole"], path[-1], (58, -8, 11), 2.6, 9)
    b.log(M["bole"], path[-1], (60, 5, 6), 2.2, 9)
    b.log(M["bole"], (20, -2, 8), (30, -10, 20), 2.0, 9)
    b.log(M["bole"], (30, -10, 20), (28, -13, 29), 1.0, 7)
    b.log(M["bole"], (6, 0, 10), (0, 8, 24), 1.8, 9)
    for k in range(17):  # the root plate
        a = k * math.tau / 17 + b.rng.uniform(-.1, .1)
        r = b.rng.uniform(13, 21)
        tip = (-34 - b.rng.uniform(1, 6), math.cos(a) * r * .7, max(.4, 9 + math.sin(a) * r))
        b.log(M["bole"], (-31, math.cos(a) * 4, 9 + math.sin(a) * 4), tip, 1.5, 7)
        b.log(M["bole"], tip, (tip[0] + 1, tip[1] * 1.2, max(.2, tip[2] + b.rng.uniform(-4, 3))), .6, 6)
    for _ in range(46):
        a, r = b.rng.uniform(0, math.tau), b.rng.uniform(1, 11)
        B.ball(b, M["loam"], (-33.5 + b.rng.uniform(-1.5, 1), math.cos(a) * r * .75,
                              max(1.0, 9 + math.sin(a) * r)), b.rng.uniform(1.2, 2.8))
    for _ in range(90):
        t = b.rng.random()
        x = -26 + t * 64
        B.ball(b, M["moss"], (x, b.rng.uniform(-4, 3) * (1 - t * .5), 15.4 - t * 6.4 - b.rng.random()),
               b.rng.uniform(.7, 1.6))
    for x in (-18, -9, 3):
        for q in range(3):
            b.log(M["fungus"], (x + q * 1.6, -7.0 + x * .02, 5.5 + q * 1.7), (x + q * 1.6, -8.8, 5.6 + q * 1.7), 1.6, 9)
    fern(b, M, -14, -12, 6.5)
    fern(b, M, 14, -11, 5.5)
    grass(b, M, [(-42, -8), (34, -9), (50, -6), (0, -13)])


def standing_stones(b, M):
    for k in range(8):
        a = k * math.tau / 8 + .2
        x, y = math.cos(a) * 34, math.sin(a) * 25 + 4
        h = b.rng.uniform(17, 27)
        if k == 6:  # one has fallen
            b.box(M["crag"], (x, y - 4, 2.6), (22, 7, 5.4), (0, .04, .25))
            continue
        lean = b.rng.uniform(-.12, .12)
        b.box(M["crag"], (x, y, h * .48), (b.rng.uniform(6.5, 9), 5.0, h), (0, lean, b.rng.uniform(-.4, .4)))
        b.box(M["crag"], (x + lean * h * .9, y, h * .96), (5.2, 4.2, 3.4), (.1, lean + .2, .2))
        for _ in range(5):
            _, B = _bd()
            B.ball(b, M["moss"], (x + lean * h + b.rng.uniform(-3, 3), y - 1, h + b.rng.uniform(-.5, 1.4)), 1.1)
        grass(b, M, [(x - 4, y - 3), (x + 4, y - 3)], 4.0, 2.0, 6)
    b.box(M["crag"], (0, 3, 2.4), (17, 10, 4.6), (0, 0, .12))
    b.box(M["crag"], (0, 3, 5.2), (14.4, 8.2, 1.4), (0, 0, .12))


def sword_stone(b, M):
    """An old blade standing in a rock; daisies round it, nobody knows since when."""
    rock(b, M, 0, 3, 15, 11, moss=.8)
    rock(b, M, -13, -1, 6, 5)
    rock(b, M, 12, -2, 5, 3.4)
    z = 10.0
    b.box(M["blade_steel"], (1, 1, z + 9.0), (2.0, .7, 19.0), (0, .05, 0))
    b.box(M["brass"], (2.0, 1, z + 19.0), (9.6, 1.5, 1.5), (0, .05, 0))
    b.log(M["grip"], (2.05, 1, z + 19.6), (2.35, 1, z + 25.0), .75, 8)
    _bd()[1].ball(b, M["brass"], (2.4, 1, z + 26.0), 1.35)
    for _ in range(26):
        a, r = b.rng.uniform(0, math.tau), b.rng.uniform(17, 29)
        x, y = math.cos(a) * r, math.sin(a) * r * .7
        b.log(M["blade"], (x, y, 0), (x, y, 2.4), .25, 4)
        _bd()[1].ball(b, M["daisy"], (x, y, 2.8), .8)
    grass(b, M, [(-20, 2), (20, 4), (6, -9), (-6, -8)], 4.0)


def hill_door(b, M):
    """A green hill with a round door, one round window and a chimney: someone snug lives in it."""
    H, B = _bd()
    n, rings = 44, 12

    def top(x, y):
        d = math.hypot(x / 52.0, (y - 12) / 34.0)
        return max(0.0, 32.0 * (1 - d * d) ** .7) if d < 1 else 0.0
    front = -8.0
    verts, faces = [], []
    for i in range(rings + 1):
        for k in range(n + 1):
            x = -54 + 108 * k / n
            y = front + (46 - front) * (i / rings)
            verts.append((x, y, top(x, y) + (b.rng.uniform(-.4, .4) if i else 0)))
    for i in range(rings):
        for k in range(n):
            q = i * (n + 1) + k
            if max(verts[m][2] for m in (q, q + 1, q + n + 2, q + n + 1)) < .7:
                continue  # flat ground: the field's own grass
            faces.append((q, q + 1, q + n + 2, q + n + 1))
    b.solid(M["turf"], verts, faces, .5)
    base = len(range(n + 1))
    wall = [(-54 + 108 * k / n, front, top(-54 + 108 * k / n, front)) for k in range(n + 1)]
    b.solid(M["turf_dark"], wall + [(x, y, 0) for x, y, _ in wall],
            [(k, k + 1, base + k + 1, base + k) for k in range(n)], .5)

    def round_(mat, x, z, r, y, depth=1.0, sides=26):
        b.log(M[mat], (x, y, z), (x, y - depth, z), r, sides)
    for k in range(15):  # the ring of stones round the door
        a = k * math.tau / 15
        if math.sin(a) < -.75:
            continue
        b.box(M["stone"], (math.cos(a) * 10.4, front - .8, 9.4 + math.sin(a) * 10.4), (3.8, 2.6, 3.0),
              (0, -a + math.pi / 2, 0))
    round_("oak", 0, 9.4, 9.2, front, 1.4)
    round_("door_blue", 0, 9.4, 8.0, front - 1.2, .8)
    for x in (-4.8, -1.6, 1.6, 4.8):
        h = 2 * (64 - x * x) ** .5
        b.box(M["door_dark"], (x, front - 2.1, 9.4), (.3, .3, h * .94))
    B.ball(b, M["iron"], (5.4, front - 2.6, 9.0), .9)
    for x in (-23.0,):
        round_("oak", x, 10.5, 5.4, front + 1.0, 2.6)
        round_("glow_pane", x, 10.5, 4.3, front - 1.4, .5)
        b.box(M["oak"], (x, front - 2.2, 10.5), (.7, .5, 8.6))
        b.box(M["oak"], (x, front - 2.2, 10.5), (8.6, .5, .7))
        H.garden(b, M, x, front - 5.0, 15.0, 3.4, "red" if x > 0 else "gold", 3.4)
    for k in range(6):
        b.box(M["stone"], (b.rng.uniform(-1, 1), front - 5 - k * 3.6, .5), (7.0, 2.8, 1.0), (0, 0, b.rng.uniform(-.1, .1)))
    b.box(M["brick"], (30, 18, 27), (6.4, 6.0, 15.0))
    b.box(M["stone"], (30, 18, 35), (7.8, 7.2, 1.8))
    H.bush(b, M, -42, front - 2, 6.0, "rose")
    H.bush(b, M, 43, front - 1, 5.4)
    for x in (-13.0, 14.0):
        H.pot(b, M, x, front - 4.0, 1.1)
    H.bench(b, M, 38, front - 7.0, 9.0)
    grass(b, M, [(-30, 14), (12, 22), (-8, 16), (24, 6), (-46, 4), (47, 3)], 3.6, 5.0, 8)
    return {"smoke": H.screen(30, 18, 37)}


def stone_giants(b, M):
    """Three great hunched boulders round a cold camp fire, as if caught there by the dawn."""
    for x, y, r, h, lean in ((-24, 7, 12, 27, .16), (1, 14, 14, 33, .02), (25, 6, 12, 25, -.16)):
        rock(b, M, x, y, r, h * .72, moss=.55)                              # the back
        rock(b, M, x + lean * 26, y - 5, r * .48, h * .34, moss=.9, z=h * .62)    # the head
        rock(b, M, x + lean * 40, y - 8, r * .16, h * .10, moss=0, z=h * .70)     # the nose
        for side in (-1, 1):
            rock(b, M, x + side * r * .75 + lean * 14, y - 7, r * .34, h * .34, moss=.3)
    for k in range(9):
        a = k * math.tau / 9
        rock(b, M, math.cos(a) * 7, -12 + math.sin(a) * 4.4, 1.7, 1.9, moss=0)
    for k in range(5):
        a = k * 1.3
        b.log(M["charred"], (math.cos(a) * 5, -12 + math.sin(a) * 3, .6), (-math.cos(a) * 1, -12, 2.4), .8, 7)
    b.log(M["iron"], (0, -12, 3.0), (0, -12, 6.6), 3.6, 14)
    grass(b, M, [(-38, 0), (38, 0), (-12, 2), (13, 1)])


def lantern_post(b, M):
    """A lamp post in the middle of nowhere, and lit."""
    b.box(M["stone"], (0, 0, 1.2), (6.4, 5.6, 2.6))
    b.log(M["iron"], (0, 0, 2), (0, 0, 31), .95, 10)
    for z, r in ((4, 1.7), (17, 1.4), (30, 1.7)):
        b.log(M["iron"], (0, 0, z), (0, 0, z + 1.2), r, 10)
    b.beam(M["iron"], (-3.6, 0, 28.4), (3.6, 0, 28.4), .8)
    b.log(M["glow_pane"], (0, 0, 32), (0, 0, 39), 2.7, 6)
    for k in range(6):
        a = k * math.tau / 6
        b.log(M["iron"], (math.cos(a) * 2.7, math.sin(a) * 2.7, 31.6), (math.cos(a) * 3.2, math.sin(a) * 3.2, 39.4), .3, 5)
    for q in range(5):
        b.log(M["iron"], (0, 0, 39.2 + q), (0, 0, 40.3 + q), 3.9 - q * .8, 8)
    grass(b, M, [(-7, -1), (7, 1), (2, -6)], 4.0)
    return {"glow": _bd()[0].screen(0, 0, 35)}


def mushroom_ring(b, M):
    _, B = _bd()
    for k in range(17):
        a = k * math.tau / 17 + b.rng.uniform(-.08, .08)
        x, y = math.cos(a) * 24, math.sin(a) * 18
        s = b.rng.uniform(.8, 1.7)
        b.log(M["cream_pot"], (x, y, 0), (x, y, 3.2 * s), .75 * s, 8)
        for q in range(4):
            b.log(M["toadstool"], (x, y, (3.0 + q * .6) * s), (x, y, (3.65 + q * .6) * s), (2.5 - q * .62) * s, 12)
        for q in range(4):
            u = q * 1.7
            B.ball(b, M["daisy"], (x + math.cos(u) * 1.3 * s, y - .6 * s + math.sin(u) * .7 * s, 4.7 * s), .32 * s)
    rock(b, M, 0, 2, 6, 4, moss=1.4)
    grass(b, M, [(-12, 5), (12, 2), (3, -9), (-8, -6)], 3.4)


def lance_rest(b, M):
    """A knight's lance, a dinted shield and a barber's basin for a helmet, left by the mill."""
    b.log(M["red_wood"], (-13, 1, 0), (6, 0, 39), .85, 9)
    for q in range(4):
        b.log(M["steel"], (6 + q * .5, 0, 39 + q * 1.2), (6.5 + q * .5, 0, 40.3 + q * 1.2), 1.1 - q * .27, 8)
    b.log(M["steel"], (-8.6, .8, 9), (-8.0, .8, 10.4), 2.5, 12)
    b.beam(M["oak"], (3, 3, 0), (5.4, 1, 37), 1.6)
    b.log(M["oak"], (9, 1, 7.6), (9.4, -.4, 8.0), 7.6, 20)
    b.log(M["shield_blue"], (9.3, -.3, 8.0), (9.6, -1.0, 8.2), 6.8, 20)
    b.log(M["brass"], (9.6, -.8, 8.2), (9.9, -2.4, 8.5), 1.8, 12)
    b.log(M["brass"], (-3, -5, .2), (-3, -5, .9), 4.7, 18)
    for q in range(4):
        b.log(M["brass"], (-3, -5, .8 + q * .8), (-3, -5, 1.7 + q * .8), 3.3 - q * .55, 16)
    grass(b, M, [(-16, 2), (17, 2), (2, -8)], 4.0)


def shrine(b, M):
    """A little roofed shrine with a candle and flowers at a woodland path."""
    H, B = _bd()
    b.box(M["stone"], (0, 0, 2), (15, 11, 4))
    b.box(M["stone"], (0, 1, 11), (10, 7, 15))
    b.box(M["void"], (0, -2.4, 13), (6, 1.2, 8))
    b.box(M["glow_pane"], (0, -2.8, 11), (1.0, .6, 3.4))
    for side in (-1, 1):
        for q in range(5):
            b.box(M["tile"], (side * (6.9 - q * 1.45), .6, 18.6 + q * 1.7), (2.6, 10.6, .8), (0, side * .85, 0))
    b.box(M["oak"], (0, .6, 26.2), (1.4, 11.0, 1.3))
    b.box(M["stone"], (0, -2, 30), (1.3, 1.2, 7.4))
    b.box(M["stone"], (0, -2, 31), (4.6, 1.2, 1.3))
    for x in (-5, 5):
        H.pot(b, M, x, -5.2, .9, z=0)
        for _ in range(7):
            B.ball(b, M["red" if x > 0 else "gold"], (x + b.rng.uniform(-1.4, 1.4), -5.6, b.rng.uniform(4, 6)), .7)
    grass(b, M, [(-11, 1), (11, 0), (1, -9)], 4.0)


NAMES = [outcrop, boulders, fallen_oak, standing_stones, sword_stone, hill_door, stone_giants,
         lantern_post, mushroom_ring, lance_rest, shrine]


def bake():
    import bake_citadel_upgrades as U
    import env_kit as K
    import homestead_houses as H
    from bd import build, look, paint
    from bd.stage import Stage
    U.CAM_DEPTH, U.CAM_COS = BHS.CAM_DEPTH, (1 - BHS.CAM_DEPTH ** 2) ** .5
    K.DEPTH, K.COS = U.CAM_DEPTH, U.CAM_COS
    build.ROUND = 1 / (U.Z_SCALE * U.CAM_COS)
    U.screen = H.screen
    names = [f.__name__ for f in NAMES]
    stage = Stage(1, 1, CELL_W, CELL_H, FOOT, density=BHS.DENSITY, samples=BHS.SAMPLES)
    stage.scene.render.threads_mode = 'FIXED'
    stage.scene.render.threads = BHS.THREADS
    M = BHS.materials()
    mat = paint.material
    M["crag"] = mat("crag", "87816f", vary=.1, mottle=(.62, 1.15), mottle_scale=.14, cavity=.8,
                    wear=.45, bump=1.0)
    M["moss"] = mat("moss", "6d7c36", vary=.25, mottle=(.75, 1.2), cavity=.5, wear=0, soft=True)
    M["bole"] = mat("bole", "6a5642", vary=.08, grain=(2.4, .3, .3), cavity=.7, wear=.35)
    M["loam"] = mat("loam", "4e3b29", vary=.2, cavity=.7, wear=.1, soft=True)
    M["fungus"] = mat("fungus", "c9a878", vary=.12, cavity=.3, wear=.1)
    M["blade"] = mat("blade", "7d8c45", vary=.3, cavity=.2, wear=0, soft=True)
    M["blade_dry"] = mat("blade dry", "a9985c", vary=.25, cavity=.2, wear=0, soft=True)
    M["blade_steel"] = mat("old blade", "c3c9cd", vary=0, cavity=.2, wear=.6, rough=.25, metal=.7)
    M["brass"] = mat("brass", "b98f3e", vary=.05, cavity=.4, wear=.5, rough=.35, metal=.6)
    M["grip"] = mat("grip", "4d2f22", vary=.05, cavity=.4, wear=.2)
    M["daisy"] = mat("daisy", "ece7d6", vary=.05, cavity=.1, wear=0, soft=True)
    M["turf"] = mat("hill turf", "6b7a38", vary=0, mottle=(.7, 1.2), mottle_scale=.2, cavity=.4,
                    wear=0, bump=1.0, soft=True)
    M["turf_dark"] = mat("hill bank", "57602f", vary=0, mottle=(.6, 1.15), mottle_scale=.2,
                         cavity=.4, wear=0, bump=1.0, soft=True)
    M["door_blue"] = mat("round door", "4a6275", vary=.03, cavity=.5, wear=.35)
    M["door_dark"] = mat("round door joint", "2a3845", vary=0, cavity=0, wear=0)
    M["glow_pane"] = mat("lit pane", "f2c564", vary=.05, cavity=0, wear=0, rough=.3)
    M["toadstool"] = mat("toadstool", "a5402c", vary=.1, cavity=.3, wear=.1, rough=.5)
    M["red_wood"] = mat("lance wood", "8c3a2c", vary=.05, cavity=.3, wear=.4)
    M["shield_blue"] = mat("shield", "3d5a7a", vary=.05, cavity=.4, wear=.6)
    b = build.Builder(seed=1200 + names.index(BHS.ONLY), offset=stage.cell(0))
    anchors = NAMES[names.index(BHS.ONLY)](b, M) or {}
    b.finish(stage.inked, soft=stage.soft)
    stage.sheet.camera_and_light(stage.scene, samples=BHS.SAMPLES, sky_energy=.62)
    stage.scene.objects["Sun"].data.energy = 2.8
    stage.scene.objects["Fill"].data.energy = .5
    stage.ink(thickness=1.5, alpha=.7, color=(.09, .055, .03))
    path = Path(BHS.RAW) / f"{BHS.ONLY}.png"
    path.parent.mkdir(parents=True, exist_ok=True)
    K.bake_with_shadows(stage.scene, stage.sheet, path, stage.catchers, shadow=.5)
    look.finish(path, path, saturation=1.08)
    path.with_suffix(".json").write_text(json.dumps(anchors))


def pack():
    import bake_citadel_upgrades as U
    from PIL import Image
    shots, anchors = [], []
    for make in NAMES:
        source = Path(BHS.PACK) / f"{make.__name__}.png"
        if not source.exists():
            continue
        cell = BHS.shrink(U._grade(Image.open(source).convert("RGBA")), SCALE / BHS.DENSITY)
        box = cell.getchannel("A").point(lambda v: 255 if v > 5 else 0).getbbox()
        foot = ((cell.width / 2 - box[0]) / SCALE, (cell.height - FOOT * SCALE - box[1]) / SCALE)
        shots.append((make.__name__, cell.crop(box), foot))
        anchors.append(json.loads(source.with_suffix(".json").read_text()))
    if BHS.PREVIEW:
        per = 4
        sheet = Image.new("RGBA", (per * 450, -(-len(shots) // per) * 360), (98, 112, 60, 255))
        for i, (_, im, foot) in enumerate(shots):
            sheet.alpha_composite(im, (max(0, int((i % per) * 450 + 210 - foot[0] * SCALE)),
                                       max(0, int((i // per) * 360 + 290 - foot[1] * SCALE))))
        sheet.convert("RGB").save(BHS.PREVIEW)
        return
    kit_path = BHS.OUT_DIR / "kit.json"
    kit = json.loads(kit_path.read_text())
    BHS.shelve(kit, "wilds", shots, 1536, SCALE)
    kit["wilds"]["anchors"] = anchors
    kit_path.write_text(json.dumps(kit, indent=1, sort_keys=True) + "\n")


if __name__ == "__main__":
    pack() if BHS.PACK else bake()
