"""The things that stand round the houses (kit sheet "yard"): fences whose panels join into one
line, the well, carts, ricks, sheds, coops, the wash, an apple tree, wayside things - one
camera, light and palette with the houses (bake_homesteads.py).

    for each group:  <blender python> tools/art/bake_yard.py --raw=DIR --only=fences|farm|home|way
    python3 tools/art/bake_yard.py --pack=DIR [--preview=/tmp/y.png]
    python3 tools/art/pack_environment_atlas.py

A fence panel is PANEL field px long with its post at the west (or north) end; `<kind>_post`
closes a run. The trodden earth of the yards and paths (`path`, `worn`) is painted by the pack.
Units are field px at size 1; the foot is the middle of a prop's front.
"""
import json
import math
import random
import sys
from pathlib import Path

ART = Path(__file__).resolve().parent
sys.path.insert(0, str(ART))
import bake_homesteads as BHS  # noqa: E402  (options, palette and packing are shared)

CELL_W, CELL_H, FOOT = 92, 88, 20
COLUMNS = 4
SCALE = 3
PANEL = 24.0  # along x
PANEL_Y = 30.0  # of ground along y: 12 px on the screen (CAM_DEPTH .4)


def _bd():
    import homestead_houses as H
    from bd import build
    return H, build


# ----------------------------------------------------------------------------- fences ---

def _stake(b, M, x, y, h, r=.95, mat="oak"):
    b.log(M[mat], (x, y, 0), (x + b.rng.uniform(-.2, .2), y, h), r, 9)


def _wattle(b, M, a, c):
    n = 5
    for k in range(1, n):
        t = k / n
        b.log(M["oak"], (a[0] + (c[0] - a[0]) * t, a[1] + (c[1] - a[1]) * t, 0),
              (a[0] + (c[0] - a[0]) * t, a[1] + (c[1] - a[1]) * t, 9.2 + b.rng.uniform(-.5, .8)), .5, 7)
    nx, ny = (0, 1) if a[1] == c[1] else (1, 0)
    for row in range(9):
        z = 1.0 + row * .92
        points = []
        for k in range(n * 2 + 1):
            t = k / (n * 2)
            bow = math.sin((k + row % 2 * 2) * math.pi / 2) * .55
            points.append((a[0] + (c[0] - a[0]) * t + nx * bow, a[1] + (c[1] - a[1]) * t + ny * bow,
                           z))
        for p, q in zip(points, points[1:]):
            b.log(M["withy"], p, q, .5, 6)


def wattle_x(b, M):
    _stake(b, M, -PANEL / 2, 0, 10.5)
    _wattle(b, M, (-PANEL / 2, 0), (PANEL / 2, 0))


def wattle_y(b, M):
    _stake(b, M, 0, PANEL_Y, 10.5)
    _wattle(b, M, (0, PANEL_Y), (0, 0))


def wattle_post(b, M):
    _stake(b, M, 0, 0, 10.5)


def _pales(b, M, a, c, n):
    dx, dy = c[0] - a[0], c[1] - a[1]
    for z in (3.0, 7.6):
        b.beam(M["oak"], (*a, z), (*c, z), .8, .6)
    for k in range(n):
        t = (k + .5) / n
        x, y = a[0] + dx * t, a[1] + dy * t
        h = 9.4 + b.rng.uniform(-.5, .5)
        w = abs(dx) / n * .72 if dx else 1.4
        b.box(M["planks"], (x, y - .6, h / 2), (w, .6 if dx else abs(dy) / n * .6, h),
              (0, b.rng.uniform(-.03, .03), 0))
        b.box(M["yew"], (x, y - .6, h + .5), (w * .6, .6, 1.1))


def paling_x(b, M):
    _stake(b, M, -PANEL / 2, 0, 11.0, 1.1, "dark")
    _pales(b, M, (-PANEL / 2, 0), (PANEL / 2, 0), 8)


def paling_y(b, M):
    _stake(b, M, 0, PANEL_Y, 11.0, 1.1, "dark")
    _pales(b, M, (0, PANEL_Y), (0, 0), 7)


def paling_post(b, M):
    _stake(b, M, 0, 0, 11.0, 1.1, "dark")


def _stones(b, M, x0, x1, y0, y1):
    _, B = _bd()
    B.stone_block(b, M["stone"], M["mortar"], x0, x1, y0, y1, 0, 6.6, course=1.7)
    span_x = x1 - x0 > y1 - y0
    at = x0 if span_x else y0
    end = x1 if span_x else y1
    while at < end - .3:
        w = min(b.rng.uniform(2.2, 3.4), end - at)
        centre = (at + w / 2, (y0 + y1) / 2) if span_x else ((x0 + x1) / 2, at + w / 2)
        size = (w - .3, y1 - y0 + .7) if span_x else (x1 - x0 + .7, w - .3)
        b.box(M["stone"], (*centre, 7.4), (*size, 1.6), (0, 0, b.rng.uniform(-.06, .06)))
        at += w


def drystone_x(b, M):
    _stones(b, M, -PANEL / 2, PANEL / 2, -1.6, 1.6)


def drystone_y(b, M):
    _stones(b, M, -1.7, 1.7, 0, PANEL_Y)


def drystone_post(b, M):
    _stones(b, M, -1.9, 1.9, -1.9, 1.9)


# ------------------------------------------------------------------------- yard things ---

def well(b, M):
    H, B = _bd()
    B.round_ashlar(b, M["stone"], M["mortar"], 0, 4, 7.0, 7.0, 0, 7.0, course=2.3, long=(1.2, 2.2))
    b.log(M["cut"], (0, 4, 7.0), (0, 4, 8.2), 7.6, 22)
    b.log(M["void"], (0, 4, 8.1), (0, 4, 8.5), 5.4, 20)
    for k in (-1, 1):
        b.box(M["oak"], (k * 7.0, 4, 11.0), (1.5, 1.5, 22.0))
    b.log(M["oak"], (-7.0, 4, 16.5), (7.0, 4, 16.5), 1.3, 12)
    b.log(M["rope"], (-1.6, 4, 16.5), (1.6, 4, 16.5), 1.8, 12)
    b.log(M["rope"], (0, 2.4, 9.4), (0, 2.4, 16.0), .25, 6)
    b.log(M["oak"], (0, 2.4, 9.0), (0, 2.4, 12.0), 1.6, 12)
    b.log(M["iron"], (0, 2.4, 10.0), (0, 2.4, 10.6), 1.7, 12)
    b.beam(M["iron"], (7.0, 4, 16.5), (10.0, 4, 16.5), .6)
    b.beam(M["iron"], (10.0, 4, 16.5), (10.0, 4, 13.4), .6)
    H.roof(b, M, "tile", -8.0, 8.0, -1.5, 9.5, 21.0, 9.0, 1.2)
    b.log(M["oak"], (-11.0, -3.0, 0), (-11.0, -3.0, 3.4), 2.0, 12)


def cart_hay(b, M):
    H, B = _bd()
    for x, r in ((-9.0, 5.4), (9.5, 5.4)):
        H.wheel(b, M, x, -4.6, r, r)
    b.box(M["planks"], (0, 1, 7.4), (30.0, 9.0, 1.2))
    for z in (9.0, 11.6):
        b.box(M["oak"], (0, -4.0, z), (31.0, .8, .9))
    for k in range(7):
        b.beam(M["oak"], (-15.0 + k * 5, -4.0, 7.0), (-15.6 + k * 5.2, -5.2, 13.6), .8)
    for k in range(90):
        t = b.rng.random()
        B.ball(b, M["hay"], (b.rng.uniform(-15, 15) * (1 - t * .5), b.rng.uniform(-3.4, 3),
                             8.5 + t * 11.0), b.rng.uniform(1.5, 2.5))
    for y in (-2.0, 4.0):
        b.beam(M["oak"], (15.0, y, 7.0), (29.0, y, 2.0), 1.0)
    b.beam(M["yew"], (-13.0, -3.0, 11.0), (-19.0, -4.0, 23.0), .6)


def cart(b, M):
    H, B = _bd()
    b.box(M["planks"], (0, 1, 7.0), (22.0, 9.0, 1.2))
    for x in (-10.6, 10.6):
        b.box(M["planks"], (x, 1, 10.0), (.9, 9.0, 5.4))
    for z in (8.8, 11.2):
        b.box(M["planks"], (0, -3.6, z), (22.0, .9, 2.0))
    H.wheel(b, M, -1.0, -5.0, 6.2, 6.2)
    for y in (-2.0, 4.0):
        b.beam(M["oak"], (10.0, y, 7.4), (27.0, y, 1.2), 1.1)
    for x in (-6.0, 0.0, 5.5):
        B.ball(b, M["sack"], (x, 0.5, 11.4), 3.2)


def haystack(b, M):
    _, B = _bd()
    b.log(M["yew"], (0, 6, 0), (0, 6, 29.0), .7, 8)
    for k in range(90):
        z = 22.0 * (k / 90) ** 1.1
        r = 9.0 * math.sin(min(1.0, (1.12 - z / 24)) * math.pi / 2) ** .8 * (1.0 if z > 5 else .9)
        a = k * 2.4
        B.ball(b, M["hay"], (math.cos(a) * r * .72, 6 + math.sin(a) * r * .6, z + 1.0),
               2.0 + r * .32)
    for k in range(3):
        a = 1.0 + k * 1.1
        b.log(M["rope"], (math.cos(a) * 1.5, 6 - 1.5, 26.0),
              (-math.cos(a) * 9.6, 6 - 8.0, 9.0), .28, 6)
    b.beam(M["yew"], (9.0, -3.0, 0), (6.5, .5, 17.0), .6)


def shed(b, M):
    H, B = _bd()
    B.stone_block(b, M["stone"], M["mortar"], -15.0, 15.0, 0, 13.0, 0, 3.0, course=2.0)
    b.box(M["planks"], (0, 6.8, 9.5), (29.0, 12.0, 13.0))
    B.boards(b, M["planks"], -14.5, 14.5, .6, 3.0, 16.0)
    H.roof(b, M, "straw", -15.0, 15.0, 0, 13.0, 16.0, 13.0)
    B.door(b, M, -5.0, 0, w=7.0, h=12.0)
    b.box(M["void"], (7.0, -.2, 10.0), (5.0, .8, 4.0))
    b.beam(M["yew"], (12.0, -3.0, 0), (13.5, -.6, 15.0), .6)
    H.wheel(b, M, 19.0, -1.0, 5.0, 5.0, .2)


def pigsty(b, M):
    H, B = _bd()
    b.box(M["planks"], (-9.0, 8.0, 5.0), (18.0, 10.0, 10.0))
    B.boards(b, M["planks"], -18.0, 0.0, 3.0, 0, 10.0)
    b.box(M["void"], (-9.0, 2.0, 3.6), (7.0, 1.2, 7.2))
    H.roof(b, M, "straw", -18.0, 0.0, 3.0, 14.0, 9.0, 9.0)
    b.box(M["oak"], (13.0, 2.0, 2.0), (12.0, 4.0, 3.6))
    b.box(M["bread_dark"], (13.0, 2.0, 3.8), (10.4, 2.6, .5))
    for k in range(9):
        B.ball(b, M["hay"], (-9 + b.rng.uniform(-5, 5), -.5 + b.rng.uniform(-2, 1), .6), 1.3)


def coop(b, M):
    H, B = _bd()
    for x in (-8.0, 8.0):
        for y in (1.0, 8.0):
            b.box(M["oak"], (x, y, 3.0), (1.3, 1.3, 6.0))
    b.box(M["planks"], (0, 4.5, 10.0), (18.0, 9.0, 8.0))
    B.boards(b, M["planks"], -9.0, 9.0, 0, 6.0, 14.0)
    b.box(M["void"], (-3.0, -.8, 9.6), (4.4, 1.0, 5.4))
    H.roof(b, M, "straw", -9.0, 9.0, 0, 9.0, 14.0, 9.0)
    b.beam(M["planks"], (-3.0, -1.0, 6.4), (-9.0, -7.5, .4), 3.0, .5)
    for k in range(5):
        t = (k + .5) / 5
        b.box(M["oak"], (-3.0 - 6 * t, -1.0 - 6.5 * t, 6.9 - 6 * t), (3.0, .6, .5))


def woodpile(b, M):
    _, B = _bd()
    for row in range(5):
        for k in range(8 - row % 2):
            x = -12.0 + k * 2.9 + (row % 2) * 1.4
            b.log(M["log"], (x, -1.0, 1.4 + row * 2.4), (x, 7.0, 1.4 + row * 2.4), 1.4, 10)
            b.log(M["yew"], (x, -1.2, 1.4 + row * 2.4), (x, -1.0, 1.4 + row * 2.4), 1.2, 10)
    for x in (-14.4, 11.4):
        b.box(M["oak"], (x, 3.0, 7.0), (1.2, 6.0, 14.0))
    b.log(M["log"], (20.0, -3.0, 0), (20.0, -3.0, 4.4), 3.4, 14)
    b.log(M["yew"], (20.0, -3.0, 4.4), (20.0, -3.0, 4.6), 3.1, 14)
    b.beam(M["yew"], (20.0, -3.2, 5.4), (26.0, -3.6, 10.0), .7)
    b.box(M["steel"], (19.6, -3.3, 5.6), (3.4, .8, 2.0), (0, -.5, 0))
    for k in range(7):
        b.beam(M["yew"], (14 + b.rng.uniform(0, 12), -7 + b.rng.uniform(-1, 1), .7),
               (17 + b.rng.uniform(0, 12), -6 + b.rng.uniform(-1, 1), .7), 1.2)


def laundry(b, M):
    _, B = _bd()
    for x in (-24.0, 0.0, 24.0):
        b.log(M["oak"], (x, 0, 0), (x, 0, 18.5), .8, 8)
    b.log(M["rope"], (-24.0, 0, 18.0), (0, 0, 17.4), .25, 6)
    b.log(M["rope"], (0, 0, 17.4), (24.0, 0, 18.0), .25, 6)
    x = -22.0
    for w, h, hue in ((6.5, 10.0, "white"), (4.0, 7.0, "red"), (7.5, 9.0, "white"), (6.5, 11.0, "white"),
                      (5.0, 7.5, "blue"), (6.0, 10.0, "gold_cloth")):
        for k in range(4):
            b.box(M[hue], (x + (k + .5) * w / 4, -.2 - (k % 2) * .6, 17.2 - h / 2), (w / 4 + .1, .4, h),
                  (.05, 0, .3 if k % 2 else -.3))
        x += w + 1.3
    b.log(M["straw_rope"], (12.0, -6.0, 0), (12.0, -6.0, 3.6), 3.0, 14)
    B.ball(b, M["white"], (12.0, -6.0, 3.6), 2.4)


def trough(b, M):
    b.box(M["stone"], (0, 0, 2.6), (24.0, 7.0, 5.2))
    b.box(M["water"], (0, 0, 5.3), (21.0, 4.6, .3))
    b.box(M["oak"], (13.0, 3.0, 8.0), (2.0, 2.0, 16.0))
    b.beam(M["oak"], (13.0, 3.0, 13.0), (6.0, 1.0, 11.4), 1.1)
    b.log(M["oak"], (-16.0, -2.0, 0), (-16.0, -2.0, 4.0), 2.1, 12)
    b.log(M["iron"], (-16.0, -2.0, 1.4), (-16.0, -2.0, 2.0), 2.25, 12)


def goods(b, M):
    import bake_citadel_upgrades as U
    _, B = _bd()
    b.box(M["planks"], (-8.0, 4.0, 4.0), (9, 8, 8))
    for z in (.8, 7.2):
        b.box(M["oak"], (-8.0, -.3, z), (9.4, .8, 1.4))
    b.beam(M["oak"], (-12.0, -.3, 1.4), (-4.0, -.3, 6.8), 1.3, .6)
    b.box(M["planks"], (-7.0, 5.0, 11.0), (7, 6, 6), (0, 0, .3))
    B.barrel(b, M, 6.0, 4.0, r=4.0, h=10.0)
    B.barrel(b, M, 14.5, 3.0, r=3.6, h=9.0)
    for x, y, s in ((0.0, -4.0, 2.9), (6.0, -5.0, 2.6)):
        U.grain_sack(b, M, x, y, s)


def barrow(b, M):
    H, B = _bd()
    b.solid(M["planks"], [(-8, -4, 5), (7, -4, 3.4), (7, 4, 3.4), (-8, 4, 5),
                          (-10, -5, 11), (10, -5, 9.4), (10, 5, 9.4), (-10, 5, 11)],
            [(3, 2, 1, 0), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)])
    H.wheel(b, M, 12.0, -1.0, 3.6, 3.6)
    for y in (-4.4, 4.4):
        b.beam(M["oak"], (12.0, y * .3, 3.6), (-19.0, y, 7.4), .9)
        b.box(M["oak"], (-8.0, y, 2.4), (1.0, 1.0, 4.8))
    for k in range(14):
        B.ball(b, M["soil" if k % 3 else "leaf"], (b.rng.uniform(-7, 7), b.rng.uniform(-3, 3),
                                                     b.rng.uniform(8.5, 11.5)), 2.0)


def dovecote(b, M):
    H, B = _bd()
    b.log(M["oak"], (0, 3, 0), (0, 3, 22.0), 1.5, 10)
    for k in (-1, 1):
        b.beam(M["oak"], (0, 3, 13.0), (k * 5.0, 3, 20.0), 1.1)
    b.log(M["dark"], (0, 3, 20.0), (0, 3, 21.4), 7.2, 8)
    b.log(M["plaster_cream"], (0, 3, 21.4), (0, 3, 32.0), 5.8, 8)
    for x in (-3.0, 3.0):
        for z in (24.0, 28.6):
            b.log(M["void"], (x, -2.8, z), (x, -2.2, z), 1.1, 12)
    b.log(M["dark"], (0, 3, 26.0), (0, 3, 26.5), 6.6, 8)
    B.cone_roof(b, M["underlay"], M["slate"], 0, 3, 32.0, 6.0, 10.0, overhang=1.6)
    for x, z in ((-5.0, 22.4), (4.4, 27.4)):
        B.ball(b, M["white"], (x, -4.0, z), 1.0)
        B.ball(b, M["white"], (x + .9, -4.2, z + 1.0), .6)


def hives(b, M):
    H, _ = _bd()
    b.box(M["planks"], (0, 1, 4.0), (30.0, 7.0, 1.0))
    for x in (-13.0, 13.0):
        b.box(M["oak"], (x, 1, 1.8), (1.4, 5.0, 3.6))
    for x in (-10.0, 0.0, 10.0):
        H.skep(b, M, x, 1.0, 4.5, 1.25)


def stall(b, M):
    H, _ = _bd()
    for x in (-17.0, 17.0):
        for y in (-1.0, 10.0):
            b.box(M["oak"], (x, y, 11.0 + (y > 0) * 2), (1.4, 1.4, 22.0 + (y > 0) * 4))
    H.awning(b, M, -19.0, 19.0, 11.0, 27.0, 14.0, "red", "white")
    H.counter(b, M, 0.0, 0.0, 34.0, ("apple", "leafy", "pumpkin", "bread", "lavender"), 7.0)
    for k, x in enumerate((-22.0, 23.0)):
        H.pot(b, M, x, -2.0, 1.2, ("terracotta", "glaze")[k])


def pumpkins(b, M):
    _, B = _bd()
    for k, (x, y, r) in enumerate(((-10, 1, 3.4), (-2, -2, 4.0), (6, 2, 3.0), (12, -1, 3.6), (1, 5, 2.8))):
        for a in range(7):
            t = a * math.tau / 7
            B.ball(b, M["pumpkin"], (x + math.cos(t) * r * .5, y + math.sin(t) * r * .5, r * .75), r * .72)
        b.log(M["leaf"], (x, y, r * 1.3), (x + .6, y, r * 1.3 + 1.6), .45, 7)
    for k in range(26):
        B.ball(b, M["leaf" if k % 3 else "leaf_bright"],
               (b.rng.uniform(-17, 17), b.rng.uniform(-4, 7), b.rng.uniform(.3, 1.5)), b.rng.uniform(1.0, 1.8))


def apple_tree(b, M):
    _, B = _bd()
    b.log(M["log"], (0, 2, 0), (1.0, 2, 13.0), 1.9, 10)
    for x, z in ((-7, 21), (8, 20), (1, 24)):
        b.log(M["log"], (1.0, 2, 11.0), (x, 2, z), 1.0, 8)
    for k in range(520):
        t, a = b.rng.random(), b.rng.random() * math.tau
        u = b.rng.uniform(-1, 1)
        s = math.sqrt(1 - u * u) * (.72 + .28 * t)
        at = (math.cos(a) * s * 14.5, 2 + math.sin(a) * s * 9.0, 22.0 + u * 9.5)
        B.ball(b, M["leaf" if k % 3 else "leaf_bright"], at, b.rng.uniform(.9, 1.7))
        if k % 18 == 0 and math.sin(a) < 0:
            B.ball(b, M["apple"], (at[0], at[1] - 3.0, at[2]), .95)
    for x in (-8, 4, 9):
        B.ball(b, M["apple"], (x, -3.0, .5), .6)


# ----------------------------------------------------------------------------- wayside ---

def signpost(b, M):
    b.log(M["oak"], (0, 0, 0), (0, 0, 27.0), 1.2, 9)
    for z, d, w in ((22.0, 1, 15.0), (16.6, -1, 13.0)):
        b.solid(M["planks"], [(-2 * d, -1.8, z - 2), (w * d, -1.8, z - 2), ((w + 3) * d, -1.8, z),
                              (w * d, -1.8, z + 2), (-2 * d, -1.8, z + 2),
                              (-2 * d, -.8, z - 2), (w * d, -.8, z - 2), ((w + 3) * d, -.8, z),
                              (w * d, -.8, z + 2), (-2 * d, -.8, z + 2)],
                [(0, 1, 2, 3, 4)[::d], (5, 6, 7, 8, 9)[::-d], (0, 5, 6, 1), (1, 6, 7, 2), (2, 7, 8, 3),
                 (3, 8, 9, 4), (4, 9, 5, 0)])
    _rocks(b, M, 0, -1, 5, 2.4)


def _rocks(b, M, x, y, n, r):
    _, B = _bd()
    for k in range(n):
        a = k * math.tau / n + .4
        B.ball(b, M["stone"], (x + math.cos(a) * r, y + math.sin(a) * r * .8, .7), b.rng.uniform(1.0, 1.6))


def wayside_cross(b, M):
    H, B = _bd()
    b.box(M["stone"], (0, 0, 1.5), (13.0, 9.0, 3.0))
    b.box(M["stone"], (0, 0, 4.2), (8.0, 6.0, 2.6))
    b.box(M["cut"], (0, 0, 15.0), (3.2, 2.6, 20.0))
    b.box(M["cut"], (0, 0, 19.5), (13.0, 2.6, 3.0))
    for k in range(12):
        a = k * math.tau / 12
        b.box(M["cut"], (math.cos(a) * 4.4, 0, 19.5 + math.sin(a) * 4.4), (2.6, 1.6, 1.4), (0, -a - math.pi / 2, 0))
    H.vine(b, M, -4.0, 4.0, -1.8, 14.0, 40)
    for k, hue in enumerate(("rose", "white", "gold_cloth")):
        B.ball(b, M[hue], (-3.0 + k * 3, -5.2, 3.6), .9)


def milestone(b, M):
    H, _ = _bd()
    H.headstone(b, M["cut"], 0, 0, 6.6, 12.0, .04)
    for z in (5.0, 7.4):
        b.box(M["dark"], (.3, -.95, z), (3.4, .2, .6))
    _rocks(b, M, 0, -1, 4, 4.0)


def fallen_log(b, M):
    _, B = _bd()
    b.log(M["log"], (-22.0, 2, 3.4), (18.0, 0, 3.0), 3.4, 14)
    b.log(M["yew"], (18.0, 0, 3.0), (18.3, 0, 3.0), 2.9, 14)
    b.log(M["log"], (-6.0, 1, 5.0), (-10.0, -3, 13.0), 1.1, 8)
    for k in range(30):
        x = b.rng.uniform(-20, 14)
        B.ball(b, M["leaf" if k % 2 else "leaf_bright"], (x, b.rng.uniform(-1, 2), 6.2), b.rng.uniform(.7, 1.3))
    for k in range(5):
        x = 4 + k * 2.2
        b.log(M["white"], (x, -3.6, .5), (x, -3.6, 2.0 + k % 2), .4, 7)
        b.log(M["terracotta"], (x, -3.6, 2.0 + k % 2), (x, -3.6, 2.7 + k % 2), 1.1, 10)


def stumps(b, M):
    for x, y, r, h in ((-12, 3, 3.6, 5), (0, -1, 4.2, 4), (12, 4, 3.0, 6)):
        b.log(M["log"], (x, y, 0), (x, y, h), r, 14)
        b.log(M["yew"], (x, y, h), (x, y, h + .3), r * .88, 14)
        for k in range(5):
            a = k * 1.3
            b.log(M["log"], (x, y, 1.2), (x + math.cos(a) * r * 1.7, y + math.sin(a) * r * 1.4, 0), 1.0, 7)
    b.log(M["log"], (-18.0, -5, 1.8), (2.0, -7, 1.8), 1.8, 12)


def graves(b, M):
    H, B = _bd()
    for k, (x, y) in enumerate(((-16, 2), (-4, 5), (8, 1), (19, 4), (-9, -5), (3, -7))):
        lean = b.rng.uniform(-.12, .12)
        if k % 3 == 1:
            b.box(M["stone"], (x, y, 5.0), (1.8, 1.6, 10.0), (0, lean, 0))
            b.box(M["stone"], (x, y, 7.2), (6.4, 1.6, 1.8), (0, lean, 0))
        else:
            H.headstone(b, M["stone"], x, y, 5.4, 9.6, lean)
        b.box(M["soil"], (x, y - 4.0, .3), (5.4, 5.0, .7))
        for q in range(4):
            B.ball(b, M["leaf"], (x + b.rng.uniform(-3, 3), y - 1.6, .5), .9)


def broken_cart(b, M):
    H, _ = _bd()
    b.box(M["planks"], (0, 1, 6.0), (24.0, 9.0, 1.1), (0, .3, 0))
    for z in (8.0, 10.2):
        b.box(M["planks"], (0, -3.6, z), (23.0, .8, 1.8), (0, .3, 0))
    H.wheel(b, M, -8.0, -5.0, 6.0, 6.0)
    H.wheel(b, M, 21.0, -5.0, 5.4, 5.6, .3)
    b.beam(M["oak"], (10.0, 0, 3.0), (30.0, -4, .8), 1.0)
    for k in range(4):
        b.beam(M["planks"], (b.rng.uniform(8, 20), -9 + k, .6), (b.rng.uniform(20, 30), -8 + k, .6), 1.6)


def plough(b, M):
    H, _ = _bd()
    b.beam(M["oak"], (-14.0, 0, 5.0), (18.0, 0, 7.0), 1.6)
    for y in (-2.4, 2.4):
        b.beam(M["oak"], (-10.0, y * .3, 4.0), (-24.0, y, 13.0), 1.1)
    b.solid(M["steel"], [(-9, -1, 0), (3, -1, 0), (-4, -3.4, 6), (-9, 1, 0), (3, 1, 0), (-4, 1, 6)],
            [(0, 1, 2), (3, 5, 4), (0, 3, 4, 1), (1, 4, 5, 2), (2, 5, 3, 0)])
    H.wheel(b, M, 17.0, -1.2, 4.0, 4.0)
    b.beam(M["iron"], (6.0, 0, 7.0), (4.0, 0, .4), 1.0)


def stooks(b, M):
    for x, y in ((-15, 4), (-2, 6), (11, 3), (-9, -3), (5, -4), (18, -3)):
        for k in range(12):
            a = k * math.tau / 12
            b.log(M["hay"], (x + math.cos(a) * 3.4, y + math.sin(a) * 2.6, 0),
                  (x + math.cos(a) * .7, y + math.sin(a) * .6, 9.0), 1.0, 6)
            b.log(M["hay"], (x + math.cos(a) * .7, y + math.sin(a) * .6, 9.0),
                  (x + math.cos(a) * 2.4, y + math.sin(a) * 1.8, 12.6), .8, 6)
        b.log(M["rope"], (x, y, 8.4), (x, y, 9.4), 1.7, 10)


GROUPS = {
    "fences": [wattle_x, wattle_y, wattle_post, paling_x, paling_y, paling_post, drystone_x,
               drystone_y, drystone_post],
    "farm": [cart_hay, cart, haystack, shed, pigsty, coop, trough, woodpile],
    "home": [well, laundry, goods, barrow, dovecote, hives, stall, pumpkins, apple_tree],
    "way": [signpost, wayside_cross, milestone, fallen_log, stumps, graves, broken_cart, plough,
            stooks],
}


# What the kit calls them (variants share a name).
NAMES = {"cart_hay": "cart", "coop": "chicken_coop", "laundry": "laundry_line",
         "goods": "crates_sacks", "barrow": "wheelbarrow", "hives": "beehives",
         "stall": "market_stall", "stumps": "tree_stumps"}


# ----------------------------------------------------------------------- bake and pack ---

def bake():
    import bake_citadel_upgrades as U
    import env_kit as K
    from bd import build, look, paint
    from bd.stage import Stage
    U.CAM_DEPTH, U.CAM_COS = BHS.CAM_DEPTH, (1 - BHS.CAM_DEPTH ** 2) ** .5
    K.DEPTH, K.COS = U.CAM_DEPTH, U.CAM_COS
    build.ROUND = 1 / (U.Z_SCALE * U.CAM_COS)
    makes = GROUPS[BHS.ONLY]
    rows = -(-len(makes) // COLUMNS)
    stage = Stage(COLUMNS, rows, CELL_W, CELL_H, FOOT, density=BHS.DENSITY, samples=BHS.SAMPLES)
    stage.scene.render.threads_mode = 'FIXED'
    stage.scene.render.threads = BHS.THREADS
    M = BHS.materials()
    M["withy"] = paint.material("withy", "76654c", vary=.25, cavity=.6, wear=.2)
    M["water"] = paint.material("trough water", "4c6470", vary=0, cavity=0, wear=0, rough=.12)
    M["leafy"] = paint.material("greens", "7f9a4a", vary=.15, cavity=.4, wear=0)
    M["pumpkin"] = paint.material("pumpkin", "c0702a", vary=.12, cavity=.4, wear=.1, rough=.6)
    M["yew"] = paint.material("cut wood", "a98a60", vary=.12, cavity=.5, wear=.2)
    M["sack"] = paint.material("cart sack", "b8a274", vary=.08, cavity=.5, wear=.1)
    for i, make in enumerate(makes):
        b = build.Builder(seed=300 + i, offset=stage.cell(i))
        make(b, M)
        b.finish(stage.inked, soft=stage.soft)
    stage.sheet.camera_and_light(stage.scene, samples=BHS.SAMPLES, sky_energy=.62)
    stage.scene.objects["Sun"].data.energy = 2.8
    stage.scene.objects["Fill"].data.energy = .5
    stage.ink(thickness=1.8, alpha=.8, color=(.09, .055, .03))
    path = Path(BHS.RAW) / f"{BHS.ONLY}.png"
    path.parent.mkdir(parents=True, exist_ok=True)
    K.bake_with_shadows(stage.scene, stage.sheet, path, stage.catchers, shadow=.5)
    look.finish(path, path, cell=(CELL_W * BHS.DENSITY, CELL_H * BHS.DENSITY), saturation=1.08)


def _earth(size, colour, alpha, seed):
    """Trodden earth with a ragged, soft edge: stamped in a chain it makes a path."""
    import numpy as np
    from PIL import Image, ImageFilter
    rng = np.random.default_rng(seed)
    w, h = size
    s = 4
    noise = np.zeros((h * s, w * s), np.float32)
    for cell, amount in ((12, .5), (6, .3), (3, .2)):
        small = Image.fromarray((rng.random((h * s // (cell * s // 2) + 2,
                                             w * s // (cell * s // 2) + 2)) * 255).astype(np.uint8))
        noise += np.asarray(small.resize((w * s, h * s), Image.BICUBIC), np.float32) / 255 * amount
    y, x = np.mgrid[0:h * s, 0:w * s]
    d = np.hypot((x / (w * s) - .5) * 2, (y / (h * s) - .5) * 2)
    cover = np.clip((1.02 - d - (noise - .5) * .9) / .42, 0, 1)
    tone = .84 + noise * .34 + (rng.random(noise.shape) - .5) * .06
    rgb = np.clip(np.asarray(colour, np.float32)[None, None] * tone[..., None], 0, 255)
    out = Image.fromarray(np.dstack([rgb, cover * alpha * 255]).astype(np.uint8), "RGBA")
    grit = random.Random(seed)
    from PIL import ImageDraw
    draw = ImageDraw.Draw(out)
    for _ in range(int(w * h / 26)):
        px, py = grit.uniform(.2, .8) * w * s, grit.uniform(.25, .75) * h * s
        r = grit.uniform(.35, .8) * s
        light = grit.randint(-24, 34)
        draw.ellipse((px - r, py - r * .6, px + r, py + r * .6),
                     fill=(*[max(0, min(255, int(c + light))) for c in colour], int(alpha * 200)))
    out = out.filter(ImageFilter.GaussianBlur(s * .22))
    return BHS.shrink(out, SCALE / s)


def _weathered(cell):
    """Grey-brown old wood: the ink on so thin a thing would make a black bar of it."""
    import numpy as np
    from PIL import Image
    a = np.asarray(cell, np.float32).copy()
    solid = a[..., 3:4] > 200
    grey = a[..., :3] @ np.array([.3, .55, .15])
    rgb = a[..., :3] * .62 + grey[..., None] * np.array([1.06, .98, .84]) * .38
    a[..., :3] = np.where(solid, np.clip(rgb * 1.32 + 24, 0, 255), a[..., :3])
    return Image.fromarray(a.astype(np.uint8), "RGBA")


def pack():
    import bake_citadel_upgrades as U
    from PIL import Image
    cw, ch = CELL_W * SCALE, CELL_H * SCALE
    shots = []
    for group, makes in GROUPS.items():
        source = Path(BHS.PACK) / f"{group}.png"
        if not source.exists():
            continue
        grid = BHS.shrink(U._grade(Image.open(source).convert("RGBA")), SCALE / BHS.DENSITY)
        for i, make in enumerate(makes):
            x, y = (i % COLUMNS) * cw, (i // COLUMNS) * ch
            cell = grid.crop((x, y, x + cw, y + ch))
            if group == "fences" and not make.__name__.startswith("drystone"):
                cell = _weathered(cell)
            box = cell.getchannel("A").point(lambda v: 255 if v > 5 else 0).getbbox()
            foot = ((cw / 2 - box[0]) / SCALE, (ch - FOOT * SCALE - box[1]) / SCALE)
            shots.append((NAMES.get(make.__name__, make.__name__), cell.crop(box), foot))
    for k in range(3):
        shots.append(("path", _earth((26, 13), (134, 112, 78), .8, 40 + k), (13.0, 6.5)))
    for k in range(2):
        shots.append(("worn", _earth((92, 34), (128, 110, 76), .62, 50 + k), (46.0, 17.0)))
    if BHS.PREVIEW:
        per = 7
        z = 3
        sheet = Image.new("RGBA", (per * 210, -(-len(shots) // per) * 200), (104, 116, 62, 255))
        for i, (_, im, foot) in enumerate(shots):
            im = im.resize((im.width * z // SCALE, im.height * z // SCALE))
            sheet.alpha_composite(im, (max(0, int((i % per) * 210 + 105 - foot[0] * z)),
                                       max(0, int((i // per) * 200 + 160 - foot[1] * z))))
        sheet.convert("RGB").save(BHS.PREVIEW)
        return
    kit_path = BHS.OUT_DIR / "kit.json"
    kit = json.loads(kit_path.read_text())
    BHS.shelve(kit, "yard", shots, 1536, SCALE)
    kit_path.write_text(json.dumps(kit, indent=1, sort_keys=True) + "\n")


if __name__ == "__main__":
    pack() if BHS.PACK else bake()
