"""The houses of the countryside (tools/art/bake_homesteads.py bakes them): the village's homes
and workshops, one family with the painted courtyard of the keep - warm limestone, dark oak,
lime plaster, slate, terracotta and thatch, seen nearly in elevation - and every trade told by
its own shape and by goods drawn a little larger than life.

Units are field px (x east, y north, z up). The front wall stands at Y0, the foot of a house
is the middle of its front. A build returns its anchors: `smoke` and `chimney` (stacks),
`glow` (a fire's light), `axle` (a mill's sails).
"""
import math

import bake_citadel_upgrades as U

Y0, FACE = U.Y0, U.FACE


def screen(x, y, z):
    """World point to field px from the foot: north and up both go up the screen."""
    return [round(x, 2), round(-y * U.CAM_DEPTH - z * U.Z_SCALE * U.CAM_COS, 2)]


def _B():
    from bd import build
    return build


# ------------------------------------------------------------------------------- pieces ---

def roof(b, M, cover, x0, x1, y0, y1, wall, rise, overhang=3.0):
    rise *= .88
    if cover == "straw":
        thatch(b, M, x0, x1, y0, y1, wall, rise)
        return
    _B().gable_roof(b, M["underlay"], M[cover], x0, x1, y0, y1, wall, wall + rise,
                    overhang=overhang, kind="tile" if cover == "tile" else "slate",
                    ridge=M[cover], verge=M["dark"])


def thatch(b, M, x0, x1, y0, y1, wall, rise, overhang=3.4, thick=3.4):
    """One thick coat of straw with soft laps, rounded at the eave and the gables, and a
    scalloped ridge cap held down by crossed hazel rods."""
    if _B().gable_roof.__name__ == "fallen":  # the house after a fire (bake_homesteads)
        _B().gable_roof(b, M["underlay"], M["straw"], x0, x1, y0, y1, wall, wall + rise,
                        kind="thatch")
        return
    rng = b.rng
    seeds = [rng.uniform(0, 6.3) for _ in range(6)]
    yc = (y0 + y1) / 2
    gx0, gx1 = x0 - overhang, x1 + overhang
    slope = rise / (yc - y0)
    ye, ze = y0 - overhang, wall - overhang * slope * .75
    length = math.hypot(yc - ye, wall + rise - ze)
    ny, nz = -(wall + rise - ze) / length, (yc - ye) / length  # out of the south slope

    def point(x, v, lift):
        """On the south slope, `v` 0 at the eave and 1 at the ridge."""
        sag = -1.1 * math.sin(math.pi * (x - gx0) / (gx1 - gx0)) * v
        sweep = -.8 * math.sin(math.pi * v)
        return (x, ye + (yc - ye) * v + ny * (lift + sweep),
                ze + (wall + rise - ze) * v + nz * (lift + sweep) + sag)

    def swell(x, v):
        return (.5 * math.sin(x * .16 + seeds[0]) * math.sin(v * 5.0 + seeds[1])
                + .25 * math.sin(x * .47 + v * 7.0 + seeds[2])
                + .12 * math.sin(x * 1.9 + seeds[3] + v * 3.0) + rng.uniform(-.1, .1))

    def coat(v0, v1, rows, extra, scallop=0.0):
        cols = int((gx1 - gx0) / .9)
        verts, faces = [], []
        for i in range(cols + 1):
            t = i / cols
            x = gx0 + (gx1 - gx0) * t
            side = min(1.0, min(t, 1 - t) * (gx1 - gx0) / 2.6)
            round_x = math.sqrt(1 - (1 - side) ** 2)
            low = v0 + (scallop * abs(math.sin((x - gx0) * .38)) if scallop else 0.0)
            for j in range(rows + 1):
                q = j / rows
                v = low + (v1 - low) * q
                near = min(1.0, q * (v1 - low) * length / 2.4)
                round_v = math.sqrt(1 - (1 - near) ** 2) if not scallop else min(1.0, q * 6)
                lap = 0.0
                if not scallop:
                    course = v * 5.2 + .22 * math.sin(x * .5 + seeds[4]) + .1 * math.sin(x * 1.3)
                    lap = .95 * (1 - course % 1.0)
                high = (thick + extra + swell(x, v) + lap) * (.25 + .75 * round_x)
                verts.append(point(x, v, high * round_v if j else 0.0))
        step = rows + 1
        for i in range(cols):
            for j in range(rows):
                k = i * step + j
                faces.append((k, k + step, k + step + 1, k + 1))
        b.solid(M["straw"], verts, faces, .5)

    b.solid(M["underlay"], [(gx0 + .6, ye + .4, ze), (gx1 - .6, ye + .4, ze),
                            (gx1 - .6, yc, wall + rise), (gx0 + .6, yc, wall + rise),
                            (gx0 + .6, y1 + overhang, ze), (gx1 - .6, y1 + overhang, ze)],
            [(0, 1, 2, 3), (3, 2, 5, 4), (0, 3, 4), (1, 5, 2), (0, 4, 5, 1)])
    coat(0.0, 1.03, 34, 0.0)
    coat(.74, 1.05, 10, .9, .07)
    b.log(M["straw"], (gx0 + .8, yc, wall + rise + thick * .5),
          (gx1 - .8, yc, wall + rise + thick * .5), 3.0, 14)
    x = gx0 + 2.0
    while x < gx1 - 6.0:
        for a, c in ((.84, .97), (.97, .84)):
            b.beam(M["oak"], point(x, a, thick + 1.7), point(x + 4.6, c, thick + 1.7), .45)
        x += 4.6
    for v in (.84, .97):
        b.beam(M["oak"], point(gx0 + 2, v, thick + 1.8), point(gx1 - 2, v, thick + 1.3), .4)


def knees(b, M, span, y, z0, z1):
    """Short curved-looking braces under the head plate, clear of the windows."""
    for k, x in enumerate(span):
        for side in (-1, 1):
            if (k == 0 and side < 0) or (k == len(span) - 1 and side > 0):
                continue
            b.beam(M["dark"], (x + side * .6, y - .35, z1 - 6.4), (x + side * 3.8, y - .35, z1 - 1.8),
                   1.2, .9)
            if k in (0, len(span) - 1):
                b.beam(M["dark"], (x + side * .6, y - .35, z0 + 6.0),
                       (x + side * 3.8, y - .35, z0 + 1.6), 1.2, .9)


def body(b, M, x0, x1, y1, plinth, wall, posts=5, rails=(.48,), y0=Y0):
    """A timber-framed plaster box on a stone plinth."""
    B = _B()
    B.stone_block(b, M["stone"], M["mortar"], x0 - .5, x1 + .5, y0 - .5, y1, 0, plinth,
                  course=2.6)
    b.box(M["plaster"], ((x0 + x1) / 2, (y0 + y1) / 2, (plinth + wall) / 2),
          (x1 - x0, y1 - y0, wall - plinth))
    span = [x0 + .9 + k * (x1 - x0 - 1.8) / (posts - 1) for k in range(posts)]
    B.timber_frame(b, M["dark"], M["beam"], x0, x1, y0, plinth, wall, span, rails=rails,
                   braces=False)
    knees(b, M, span, y0, plinth, wall)
    return y0


def storey(b, M, x0, x1, y1, z0, z1, jetty, posts=6, rails=(.42,)):
    """A jettied upper storey; returns its face."""
    B = _B()
    y = Y0 - jetty
    b.box(M["dark"], ((x0 + x1) / 2, y + .5, z0 + .9), (x1 - x0 + 1.0, 2.6, 1.8))
    b.box(M["plaster"], ((x0 + x1) / 2, (y + y1) / 2, (z0 + z1) / 2),
          (x1 - x0, y1 - y, z1 - z0))
    span = [x0 + .9 + k * (x1 - x0 - 1.8) / (posts - 1) for k in range(posts)]
    B.timber_frame(b, M["dark"], M["beam"], x0, x1, y, z0 + 1.8, z1, span, rails=rails,
                   braces=False)
    knees(b, M, span, y, z0 + 1.8, z1)
    return y


def cross_roof(b, M, cover, x0, x1, y0, y1, z, rise):
    """A roof whose ridge runs north, laid in courses, over the plaster gable that looks at
    the camera."""
    B = _B()
    mid, half = (x0 + x1) / 2, (x1 - x0) / 2
    B._prism(b, M["plaster"], [(x0 + 1.0, z), (x1 - 1.0, z), (mid, z + rise - 1.4)], y0 + .3, 1.6)
    if B.gable_roof.__name__ == "fallen":  # burnt out: the rafters alone
        U.porch_roof(b, M, M["burnt_tile"], x0, x1, y0, y1, z, rise)
        return
    angle = math.atan2(rise, half)
    slope = math.hypot(half + 1.5, rise * (half + 1.5) / half)
    rows = max(3, int(slope / 2.5))
    for side in (-1, 1):
        cx = mid + side * (half + 1.5) / 2
        b.box(M["underlay"], (cx, (y0 + y1) / 2, z + rise / 2 - rise * .75 / half - .6),
              (slope, y1 - y0 + 1.6, .9), (0, side * angle, 0))
        for r in range(rows):
            t = (r + .5) / rows  # 0 at the eave
            x = mid + side * (half + 1.5) * (1 - t)
            zz = z - rise * 1.5 / half + (rise + rise * 1.5 / half) * t + .7
            y = y0 - 1.4 - (r % 2) * 1.3
            while y < y1 + .5:
                w = 2.7 * b.rng.uniform(.9, 1.1)
                b.box(M[cover], (x, y + w / 2, zz), (slope / rows * 1.5, w - .25, .8),
                      (0, side * (angle - .1), 0))
                y += w
    b.log(M[cover], (mid, y0 - 1.8, z + rise + .9), (mid, y1 + .6, z + rise + .9), 1.2, 8)
    for side in (-1, 1):  # barge boards
        b.beam(M["dark"], (mid + side * (half + 1.7), y0 - 1.6, z - rise * 1.7 / half),
               (mid, y0 - 1.6, z + rise + .6), 1.7, .9)


def gable_front(b, M, cover, x0, x1, y, y1, wall, rise):
    """A gable that looks at the camera with its king post, collar and struts."""
    mid = (x0 + x1) / 2
    cross_roof(b, M, cover, x0, x1, y, y1, wall, rise)
    b.box(M["dark"], (mid, y - .3, wall + rise * .42), (1.6, 1.0, rise * .8))
    b.box(M["beam"], (mid, y - .2, wall + rise * .36), ((x1 - x0) * .6, .9, 1.3))
    for side in (-1, 1):
        b.beam(M["dark"], (mid + side * (x1 - x0) * .34, y - .2, wall + 1.0),
               (mid, y - .2, wall + rise * .62), 1.3, .9)


def dormer(b, M, cover, x, y, z, w=11.0, h=8.0, rise=6.0):
    """A small gabled window in the roof."""
    b.box(M["plaster"], (x, y + 5.0, z + h / 2), (w, 10.0, h))
    U.lit_window(b, M, x, y, z + h * .5, w=w * .42, h=h * .55, shutters=False)
    cross_roof(b, M, cover, x - w / 2 - .8, x + w / 2 + .8, y - 1.0, y + 12.0, z + h, rise)


def flower_box(b, M, x, y, z, w=6.0, flower="red"):
    B = _B()
    b.box(M["oak"], (x, y - 1.7, z), (w, 1.8, 1.4))
    for k in range(int(w * 1.6)):
        at = (x + b.rng.uniform(-.5, .5) * w, y - 1.9 - b.rng.uniform(0, .8),
              z + b.rng.uniform(.5, 1.7))
        B.ball(b, M[flower] if k % 2 else M["leaf_bright"], at, b.rng.uniform(.45, .7))


def garden(b, M, x, y, w, d, flower=None, tall=2.4):
    """A bed along the house: tufts of leaves, some in flower."""
    B = _B()
    b.box(M["soil"], (x, y, .4), (w, d, .8), (0, 0, 0))
    for k in range(int(w * 2.2)):
        px = x + b.rng.uniform(-.5, .5) * w
        py = y + b.rng.uniform(-.5, .5) * d
        h = b.rng.uniform(.4, 1.0) * tall
        B.ball(b, M["leaf"] if k % 3 else M["leaf_bright"], (px, py, h * .5), b.rng.uniform(.6, 1.1))
        if flower and k % 2:
            B.ball(b, M[flower], (px, py - .5, h + .5), .5)


def vine(b, M, x0, x1, y, z1, count=90, flower=None):
    """Ivy or a climbing rose up a wall."""
    B = _B()
    for k in range(count):
        t = b.rng.random()
        x = b.rng.uniform(x0, x1)
        z = z1 * t ** .8
        spread = 1 - .5 * t
        mid = (x0 + x1) / 2
        B.ball(b, M["leaf"] if k % 3 else M["leaf_bright"],
               (mid + (x - mid) * spread, y - .8 - b.rng.random(), z), b.rng.uniform(.6, 1.1))
        if flower and k % 5 == 0:
            B.ball(b, M[flower], (mid + (x - mid) * spread, y - 2.0, z), .55)


def bush(b, M, x, y, r, flower=None):
    B = _B()
    for k in range(34):
        a, q = k * 2.4, math.sqrt((k + .5) / 34)
        z = r * (.25 + 1.0 * math.sqrt(max(0.0, 1 - q * q)) * b.rng.uniform(.6, 1.1))
        at = (x + math.cos(a) * r * q * .9, y + math.sin(a) * r * q * .6, z)
        B.ball(b, M["leaf"] if k % 3 else M["leaf_bright"], at, r * b.rng.uniform(.17, .27))
        if flower and k % 3 == 0:
            B.ball(b, M[flower], (at[0], at[1] - r * .25, at[2] + .3), r * .1)


def awning(b, M, x0, x1, y, z, out=8.0, a="red", c="white"):
    """A striped cloth awning on a south face."""
    n = max(4, int((x1 - x0) / 2.4))
    w = (x1 - x0) / n
    for i in range(n):
        cloth = M[a] if i % 2 else M[c]
        x = x0 + (i + .5) * w
        b.box(cloth, (x, y - out / 2, z - out * .2), (w, out * 1.08, .5), (.38, 0, 0))
        b.box(cloth, (x, y - out + .3, z - out * .4 - 1.0), (w, .4, 2.0))
    for x in (x0 + .5, x1 - .5):
        b.box(M["oak"], (x, y - out + .6, (z - out * .4) / 2), (.8, .8, z - out * .4))


def counter(b, M, x, y, w, goods, z=5.6):
    """A stall table with crates of goods."""
    B = _B()
    b.box(M["oak"], (x, y, z), (w, 5.0, 1.0))
    for k in (-1, 1):
        b.box(M["oak"], (x + k * (w / 2 - 1), y, z / 2), (1.1, 4.0, z))
    step = w / len(goods)
    for i, name in enumerate(goods):
        cx = x - w / 2 + (i + .5) * step
        b.box(M["planks"], (cx, y, z + 1.2), (step - .6, 4.2, 1.5))
        for k in range(5):
            B.ball(b, M[name], (cx + (k % 3 - 1) * step * .26, y - 1.0 + (k // 3) * 1.8,
                                z + 2.3 + (k // 3) * .7), step * .19)


def bench(b, M, x, y, w=10.0):
    b.box(M["oak"], (x, y, 3.2), (w, 2.6, .9))
    for k in (-1, 1):
        b.box(M["oak"], (x + k * (w / 2 - 1.2), y, 1.4), (1.0, 2.0, 2.8))


def wheel(b, M, x, y, z, r, lean=0.0):
    """A spoked cartwheel facing the camera."""
    B = _B()
    B.disc(b, M["iron"], x, y, z, r, .6, sides=22, lean=lean)
    B.disc(b, M["oak"], x, y - .35, z, r * .92, .6, sides=22, lean=lean)
    B.disc(b, M["void"], x, y - .7, z, r * .72, .35, sides=22, lean=lean)
    for k in range(4):
        a = k * math.pi / 4 + .2
        dx, dz = math.cos(a) * r * .74, math.sin(a) * r * .74
        b.beam(M["oak"], (x - dx, y - 1.0, z - dz), (x + dx, y - 1.0, z + dz), .8, .5)
    B.disc(b, M["oak"], x, y - 1.2, z, r * .2, .6, sides=12, lean=lean)


def skep(b, M, x, y, z=0.0, s=1.0):
    """A straw beehive."""
    for k, r in enumerate((3.0, 3.1, 2.8, 2.2, 1.3)):
        b.log(M["straw_rope"], (x, y, z + k * 1.35 * s), (x, y, z + (k * 1.35 + 1.25) * s), r * s,
              14)
    b.box(M["void"], (x, y - 3.0 * s, z + 1.0 * s), (1.4 * s, .6, 1.2 * s))


def pot(b, M, x, y, s=1.0, mat="terracotta", z=0.0):
    for k, r in enumerate((1.3, 2.1, 2.4, 2.1, 1.3, 1.6)):
        b.log(M[mat], (x, y, z + k * .95 * s), (x, y, z + (k * .95 + .97) * s), r * s, 14)
    b.log(M["void"], (x, y, z + 5.6 * s), (x, y, z + 5.8 * s), 1.1 * s, 12)


def headstone(b, mat, x, y, w, h, lean=0.0):
    """A round-topped slab, leaning a little."""
    r = w / 2
    points = [(-r, 0.0), (r, 0.0)]
    points += [(r * math.cos(k * math.pi / 8), h - r + r * math.sin(k * math.pi / 8))
               for k in range(9)]
    _B()._prism(b, mat, [(x + px + pz * lean, pz) for px, pz in points], y - .8, 1.6)


def hay(b, M, x, y, s):
    for k in range(26):
        t = b.rng.random()
        a = k * 2.4
        _B().ball(b, M["hay"], (x + math.cos(a) * s * 1.15 * (1 - t * .7),
                                y + math.sin(a) * s * .7 * (1 - t * .7), s * (.1 + t * 1.05)),
                  s * b.rng.uniform(.26, .42))


# -------------------------------------------------------------------------------- homes ---

def cottage_thatch(b, M):
    """A thatched cottage under a deep eave: a rose up the wall, flower boxes, a bench by
    the blue door, the garden's cabbages."""
    B = _B()
    M = dict(M, plaster=M["plaster_cream"])
    x0, x1, y1 = -28.0, 26.0, 21.0
    y = body(b, M, x0, x1, y1, 5.0, 29.0, posts=6)
    roof(b, M, "straw", x0, x1, y, y1, 29.0, 25.0)
    B.door(b, dict(M, dark=M["blue_paint"]), -9.0, y, w=7.5, h=14.0, z0=2.0)
    b.box(M["stone"], (-9.0, y - 2.4, 1.0), (10.0, 4.0, 2.0))
    U.lit_window(b, M, 5.0, y, 15.0, w=5.4, h=6.0)
    U.lit_window(b, M, 19.0, y, 15.0, w=5.0, h=6.0, shutters=False)
    U.lit_window(b, M, -21.0, y, 15.0, w=4.4, h=5.4, shutters=False)
    flower_box(b, M, 5.0, y, 9.0, 8.0)
    vine(b, M, 10.0, 16.0, y, 25.0, flower="rose")
    smoke = U.chimney(b, M, 16.0, 13.0, 40.0, 63.0, w=6.5)
    bench(b, M, -22.0, y - 5.0, 9.0)
    B.log_stack(b, M["log"], x1 + 6.0, 4.0, rows=(3, 2, 1), r=2.2, length=12)
    garden(b, M, 14.0, y - 9.0, 24.0, 5.0, "rose")
    bush(b, M, -31.0, y - 3.0, 5.0, "rose")
    return {"smoke": smoke}


def cottage_stone(b, M):
    """A stone cottage with a slate roof, a dormer, a porch over the green door and a
    lavender bed."""
    B = _B()
    M = dict(M, plaster=M["plaster_cream"])
    x0, x1, y1 = -27.0, 27.0, 21.0
    B.stone_block(b, M["stone"], M["mortar"], x0, x1, Y0, y1, 0, 24.0, course=2.9)
    roof(b, M, "slate", x0, x1, Y0, y1, 24.0, 24.0)
    B.door(b, dict(M, dark=M["shutter"]), -8.0, FACE, w=7.5, h=14.0)
    for k in (-1, 1):
        b.box(M["oak"], (-8.0 + k * 6.0, FACE - 5.0, 8.5), (1.3, 1.3, 17.0))
    cross_roof(b, M, "slate", -15.5, -.5, FACE - 6.5, FACE + 2.0, 17.0, 7.0)
    for x in (8.0, 20.0, -20.0):
        U.lit_window(b, M, x, FACE, 13.0, w=5.0, h=6.4, shutters=x != -20.0)
    flower_box(b, M, 8.0, FACE, 7.0, 7.0, "white")
    dormer(b, M, "slate", 10.0, 1.0, 26.0)
    smoke = U.chimney(b, M, -20.0, 12.0, 38.0, 60.0, w=6.5)
    vine(b, M, -29.0, -23.0, FACE, 24.0)
    B.barrel(b, M, 30.0, Y0 - 3.0, r=3.2, h=8.0)
    garden(b, M, 14.0, Y0 - 9.0, 24.0, 5.0, "lavender")
    return {"smoke": smoke}


def farmhouse(b, M):
    """A farmstead long house: the two-storey home under tiles, the byre beside it under
    thatch, its door open on the straw; a dung heap, a cart, milk churns."""
    B = _B()
    M = dict(M, plaster=M["plaster_ochre"])
    x0, xm, x1, y1 = -46.0, 0.0, 40.0, 23.0
    # the byre
    B.stone_block(b, M["stone"], M["mortar"], xm, x1, Y0 + 2.0, y1 - 2.0, 0, 9.0, course=2.7)
    b.box(M["planks"], ((xm + x1) / 2, (Y0 + y1) / 2 + .5, 15.0), (x1 - xm, y1 - Y0 - 5.0, 12.0))
    B.boards(b, M["planks"], xm, x1, Y0 + 2.4, 9.0, 21.0)
    roof(b, M, "straw", xm + 2.0, x1, Y0 + 2.0, y1 - 2.0, 21.0, 21.0)
    b.box(M["void"], (22.0, Y0 + .6, 8.5), (13.0, 1.6, 17.0))
    for k in (-1, 1):
        b.box(M["oak"], (22.0 + k * 7.2, Y0 - .2, 9.0), (1.7, 1.8, 18.0))
    b.box(M["oak"], (22.0, Y0 - .2, 18.0), (17.0, 1.8, 1.7))
    hay(b, M, 22.0, Y0 - 1.0, 4.0)
    # the home
    B.stone_block(b, M["stone"], M["mortar"], x0, xm, Y0, y1, 0, 17.0, course=2.8)
    y = storey(b, M, x0, xm, y1, 17.0, 34.0, 1.3, posts=6)
    roof(b, M, "tile", x0, xm, y, y1, 34.0, 23.0)
    for x in (-38.0, -23.0, -8.0):
        U.lit_window(b, M, x, y, 26.0, w=4.8, h=6.0, shutters=x != -8.0)
    flower_box(b, M, -23.0, y, 20.6, 7.0)
    B.door(b, M, -27.0, FACE, w=7.5, h=13.5)
    U.lit_window(b, M, -12.0, FACE, 8.5, w=5.0, h=5.4)
    U.lit_window(b, M, -39.0, FACE, 8.5, w=4.6, h=5.0, shutters=False)
    smoke = U.chimney(b, M, -36.0, 14.0, 46.0, 68.0, w=6.5)
    U.cart(b, M, 38.0, Y0 - 13.0, lambda: [B.ball(b, M["hay"], (34.0 + k * 2.6, Y0 - 13.0, 7.6),
                                                  3.0) for k in range(4)])
    for k, x in enumerate((2.0, 6.0)):
        b.log(M["steel"], (x, Y0 - 4.0 - k, 0), (x, Y0 - 4.0 - k, 5.0), 1.6, 12)
        b.log(M["steel"], (x, Y0 - 4.0 - k, 5.0), (x, Y0 - 4.0 - k, 6.6), 1.0, 12)
    B.log_stack(b, M["log"], x0 - 6.0, 6.0, rows=(3, 2, 1), r=2.2, length=12)
    garden(b, M, -24.0, Y0 - 10.0, 26.0, 5.0)
    return {"smoke": smoke}


# ------------------------------------------------------------------------------- trades ---

def smithy(b, M):
    """The village forge: stone, a broad hearth stack, the fire in an arched mouth, the
    anvil under a lean-to, a horseshoe on the sign, a wheel waiting for its tyre."""
    B = _B()
    x0, x1, y1 = -36.0, 14.0, 21.0
    B.stone_block(b, M["stone"], M["mortar"], x0, x1, Y0, y1, 0, 25.0, course=3.0)
    roof(b, M, "slate", x0, x1, Y0, y1, 25.0, 21.0)
    hx = -15.0
    B.arched_opening(b, M, hx, FACE, 18.0, 19.0, leaves=False)
    b.box(M["stone"], (hx, FACE - 2.0, 3.0), (15.0, 2.0, 6.0))
    b.box(M["ember"], (hx, FACE - 1.8, 6.6), (12.0, 1.2, 1.4))
    for dx, h in ((-3.6, 6.0), (0.0, 9.0), (3.6, 6.5)):
        U.flame(b, M["ember"], hx + dx, FACE - 2.4, 6.4, 5.0, h, .06)
        U.flame(b, M["glow"], hx + dx, FACE - 2.9, 6.6, 2.4, h * .6, .06)
    B.door(b, M, 4.0, FACE, w=7.0, h=13.5)
    U.lit_window(b, M, -31.0, FACE, 13.0, w=4.4, h=5.4, shutters=False)
    smoke = U.chimney(b, M, hx, 10.0, 34.0, 68.0, w=11.0)
    # the lean-to
    lx = x1 + 27.0
    for x in (x1 + 13.0, lx - 1.0):
        b.box(M["oak"], (x, Y0 - 4.0, 8.5), (1.6, 1.6, 17.0))
    b.box(M["dark"], (x1 + 13.0, 14.0, 9.0), (26.0, 1.2, 18.0))
    B.gable_roof(b, M["underlay"], M["tile"], x1 + 1.0, lx, Y0 - 5.0, 15.0, 17.0, 25.0,
                 overhang=1.5, kind="tile", ridge=M["tile"], verge=M["dark"])
    U.tool_rack(b, M, x1 + 14.0, 13.0, 16.0)
    ax, ay = x1 + 11.0, Y0 - 9.0
    with b.scaled((ax, ay, 0), 1.9):
        B.anvil(b, M, ax, ay)
    wheel(b, M, lx - 4.0, Y0 - 7.0, 6.6, 5.4, .2)
    B.barrel(b, M, -3.0, Y0 - 6.0, r=2.8, h=4.6)
    front = U.signboard(b, M, x0 - 5.0, FACE, 20.0, 8.0, 8.0, side=-1)
    for k in range(9):
        a = math.pi * (-.15 + k * 1.3 / 8)
        b.box(M["steel"], (x0 - 5.0 + math.cos(a) * 2.4, front, 20.0 + math.sin(a) * 3.0),
              (1.1, .5, 1.3))
    B.log_stack(b, M["log"], x0 - 4.0, Y0 - 2.0, rows=(2, 1), r=2.0, length=9)
    return {"smoke": smoke, "glow": screen(hx, Y0 - 3, 9.0)}


def bakery(b, M):
    """The bakery: a big domed brick oven with its own stack, loaves on the counter under a
    striped awning, flour sacks, a pretzel for a sign."""
    B = _B()
    M = dict(M, plaster=M["plaster_ochre"])
    x0, x1, y1 = -40.0, 12.0, 21.0
    B.stone_block(b, M["stone"], M["mortar"], x0, x1, Y0, y1, 0, 16.0, course=2.8)
    y = storey(b, M, x0, x1, y1, 16.0, 31.0, 1.2)
    roof(b, M, "tile", x0, x1, y, y1, 31.0, 22.0)
    for x in (-32.0, -14.0, 4.0):
        U.lit_window(b, M, x, y, 24.0, w=4.6, h=5.6, shutters=x != -14.0)
    flower_box(b, M, -14.0, y, 19.0, 7.0)
    B.door(b, M, -33.0, FACE, w=7.0, h=13.0)
    b.box(M["void"], (-10.0, FACE + .4, 9.5), (22.0, 1.0, 8.0))
    b.box(M["lit"], (-10.0, FACE + .1, 9.5), (21.0, .4, 7.0))
    awning(b, M, -22.0, 3.0, FACE, 17.5, 7.5)
    counter(b, M, -10.0, FACE - 3.0, 22.0, ("bread", "bread_dark", "bread", "bread_dark"), 5.4)
    smoke = U.chimney(b, M, -30.0, 13.0, 42.0, 62.0, w=6.0)
    # the oven
    ox, oy = 28.0, 6.0
    B.round_ashlar(b, M["stone"], M["mortar"], ox, oy, 14.0, 14.0, 0, 8.0, course=2.6)
    dome = [(8.0 + 15.0 * math.sin(k * math.pi / 14), 14.0 * math.cos(k * math.pi / 14))
            for k in range(7)]
    for (za, ra), (zc, rc) in zip(dome, dome[1:]):
        B.round_ashlar(b, M["brick"], M["mortar"], ox, oy, ra, rc, za, zc, course=2.0,
                       long=(1.2, 1.9))
    B.arched_opening(b, M, ox, oy - 13.6, 9.0, 8.5, z0=6.0, leaves=False, stone="cut")
    b.box(M["ember"], (ox, oy - 14.2, 7.6), (7.0, .8, 1.6))
    U.flame(b, M["glow"], ox, oy - 14.6, 7.4, 4.0, 5.0)
    b.box(M["stone"], (ox, oy - 15.6, 5.6), (13.0, 3.0, 1.2))
    B.stone_block(b, M["brick"], M["mortar"], ox - 3.0, ox + 3.0, oy + 4.0, oy + 10.0, 14.0, 42.0,
                  course=1.9)
    chimney = screen(ox, oy + 7.0, 45.0)
    b.beam(M["oak"], (ox + 12.0, oy - 15.0, 0), (ox + 14.0, oy - 13.0, 22.0), .7)
    b.box(M["planks"], (ox + 14.0, oy - 13.2, 23.5), (4.0, .7, 5.0))
    for k, (x, dy) in enumerate(((-24.0, -6.0), (-28.5, -8.0), (44.0, -7.0))):
        U.grain_sack(b, M, x, Y0 + dy, 2.8 - k * .2)
    # the pretzel
    front = U.signboard(b, M, x0 - 6.0, y, 26.0, 9.0, 8.0, side=-1)
    for dx, dz, r in ((-1.9, .6, 1.9), (1.9, .6, 1.9), (0, -1.6, 1.7)):
        for k in range(10):
            a = k * math.tau / 10
            B.ball(b, M["bread"], (x0 - 6.0 + dx + math.cos(a) * r, front, 26.0 + dz
                                   + math.sin(a) * r), .55)
    return {"smoke": smoke, "chimney": chimney, "glow": screen(ox, oy - 14.0, 9.0)}


def tavern(b, M):
    """The inn: the largest house of the street, two jettied floors with a gabled wing,
    lanterns, a foaming mug for a sign, tables and barrels before the door."""
    B = _B()
    M = dict(M, plaster=M["plaster_cream"])
    x0, x1, y1 = -42.0, 42.0, 23.0
    B.stone_block(b, M["stone"], M["mortar"], x0, x1, Y0, y1, 0, 17.0, course=2.8)
    y = storey(b, M, x0, x1, y1, 17.0, 34.0, 1.4, posts=9)
    roof(b, M, "tile", x0, x1, y, y1, 34.0, 24.0)
    # the wing with its gable to the road
    wx0, wx1 = 12.0, 36.0
    wy = y - 3.0
    b.box(M["plaster"], ((wx0 + wx1) / 2, wy + 10.0, 26.0), (wx1 - wx0, 20.0, 22.0))
    B.timber_frame(b, M["dark"], M["beam"], wx0, wx1, wy, 16.0, 38.0,
                   [wx0 + .9, wx0 + 8.0, wx1 - 8.0, wx1 - .9], rails=(.4,))
    gable_front(b, M, "tile", wx0 - 1.0, wx1 + 1.0, wy, 24.0, 38.0, 19.0)
    for x in (19.0, 29.0):
        U.lit_window(b, M, x, wy, 28.0, w=4.8, h=6.6, shutters=False)
    flower_box(b, M, 24.0, wy, 22.0, 16.0)
    for x in (-34.0, -20.0, -6.0):
        U.lit_window(b, M, x, y, 26.5, w=4.8, h=6.0)
    flower_box(b, M, -20.0, y, 21.0, 8.0)
    B.arched_opening(b, M, -8.0, FACE, 10.0, 15.0)
    for x in (-32.0, -21.0, 18.0, 30.0):
        U.lit_window(b, M, x, FACE, 9.0, w=6.0, h=6.6, shutters=False)
    for x in (-15.5, -.5):
        b.box(M["iron"], (x, FACE - 1.6, 13.0), (.5, 3.0, .5))
        b.box(M["glow"], (x, FACE - 3.0, 11.0), (1.8, 1.8, 2.8))
    smoke = U.chimney(b, M, -30.0, 14.0, 46.0, 70.0, w=7.0)
    chimney = U.chimney(b, M, 2.0, 14.0, 48.0, 67.0, w=5.0)
    # the sign: a mug and its foam
    sx = x0 - 7.0
    front = U.signboard(b, M, sx, y, 26.0, 11.0, 11.0, side=-1)
    b.box(M["gold"], (sx - .6, front, 25.0), (4.4, .6, 5.6))
    for k in range(4):
        B.ball(b, M["white"], (sx - 2.4 + k * 1.2, front - .2, 28.4 + (k % 2) * .5), 1.0)
    b.box(M["gold"], (sx + 2.6, front, 25.2), (1.8, .5, 3.4))
    # the yard
    tx, ty = 14.0, Y0 - 11.0
    b.box(M["planks"], (tx, ty, 6.0), (18.0, 6.0, 1.1))
    for k in (-1, 1):
        b.box(M["oak"], (tx + k * 7.0, ty, 2.8), (1.2, 4.0, 5.6))
    bench(b, M, tx, ty - 5.0, 16.0)
    for k, x in enumerate((9.0, 14.0, 19.0)):
        b.log(M["oak"], (x, ty - .5, 6.5), (x, ty - .5, 8.8), .9, 10)
        B.ball(b, M["white"], (x, ty - .5, 9.0), .9)
    for x, z in ((-36.0, 0), (-30.6, 0), (-33.3, 5.6)):
        b.log(M["oak"], (x, Y0 - 10.0, z + 2.8), (x, Y0 - 3.0, z + 2.8), 2.7, 14)
        b.log(M["iron"], (x, Y0 - 9.4, z + 2.8), (x, Y0 - 8.6, z + 2.8), 2.85, 14)
        b.log(M["dark"], (x, Y0 - 10.1, z + 2.8), (x, Y0 - 9.9, z + 2.8), 2.2, 14)
    return {"smoke": smoke, "chimney": chimney}


def merchant(b, M):
    """The merchant's house: tall and narrow with a gable to the road, an arched shop, two
    painted floors with an oriel, a hoist in the gable, bales of dyed cloth and a strongbox."""
    B = _B()
    M = dict(M, plaster=M["plaster_rose"])
    x0, x1, y1 = -22.0, 22.0, 25.0
    B.stone_block(b, M["cut"], M["mortar"], x0, x1, Y0, y1, 0, 19.0, course=3.2)
    y = storey(b, M, x0, x1, y1, 19.0, 36.0, 1.4, posts=5, rails=())
    y = storey(b, M, x0, x1, y1, 36.0, 51.0, 2.8, posts=5, rails=())
    gable_front(b, M, "slate", x0 - 1.0, x1 + 1.0, y, y1, 51.0, 25.0)
    # the oriel
    b.box(M["dark"], (0, y - 2.2, 25.0), (14.0, 5.0, 2.0))
    b.box(M["plaster"], (0, y - 1.4, 34.0), (12.6, 5.0, 17.0))
    for x in (-3.4, 3.4):
        U.lit_window(b, M, x, y - 4.0, 34.5, w=4.6, h=9.0, shutters=False)
    cross_roof(b, M, "slate", -7.5, 7.5, y - 5.0, y + 1.0, 42.5, 6.0)
    for x in (-15.0, 15.0):
        U.lit_window(b, M, x, Y0 - 1.4, 28.5, w=5.0, h=7.0)
        U.lit_window(b, M, x, y, 44.5, w=4.6, h=6.0, shutters=False)
        flower_box(b, M, x, Y0 - 1.4, 22.4, 8.0, "white")
    # the hoist and its bale
    b.beam(M["beam"], (0, y, 70.0), (0, y - 9.0, 70.0), 2.0)
    b.box(M["iron"], (0, y - 8.0, 64.0), (.35, .35, 11.0))
    b.box(M["blue"], (0, y - 8.0, 57.0), (6.0, 4.0, 4.4))
    b.box(M["rope"], (0, y - 8.1, 57.0), (1.0, 4.2, 4.6))
    # the shop
    B.arched_opening(b, M, 8.0, FACE, 15.0, 15.0, leaves=False, stone="cut")
    b.box(M["lit"], (8.0, FACE - .8, 6.6), (13.0, .3, 10.0))
    B.arched_opening(b, M, -11.0, FACE, 9.0, 14.5, stone="cut")
    awning(b, M, -1.0, 17.5, FACE, 18.5, 8.0, "blue", "white")
    counter(b, M, 8.5, FACE - 4.0, 16.0, ("apple", "gold", "lavender"), 5.4)
    # bales of cloth, the strongbox, the scales over the door
    for k, (cloth, dx, z) in enumerate((("red", 0, 0), ("gold_cloth", 6.4, 0), ("blue", 3.2, 4.6),
                                        ("purple_cloth", 12.8, 0))):
        x = 23.0 + dx
        b.log(M[cloth], (x, Y0 - 11.0, z + 2.6), (x, Y0 - 3.0, z + 2.6), 2.7, 14)
        b.log(M["white"], (x, Y0 - 11.2, z + 2.6), (x, Y0 - 11.0, z + 2.6), 1.3, 12)
    b.box(M["oak"], (-25.0, Y0 - 7.0, 3.0), (9.0, 5.6, 6.0))
    for dx in (-3.0, 3.0):
        b.box(M["iron"], (-25.0 + dx, Y0 - 7.0, 3.0), (1.0, 5.9, 6.3))
    b.box(M["gold"], (-25.0, Y0 - 10.0, 4.0), (1.8, .5, 1.8))
    front = U.signboard(b, M, x0 - 6.0, Y0 - 1.4, 30.0, 10.0, 9.0, side=-1)
    sx = x0 - 6.0
    b.box(M["gold"], (sx, front, 32.2), (6.6, .4, .7))
    b.box(M["gold"], (sx, front, 30.6), (.7, .4, 5.4))
    for k in (-1, 1):
        B.disc(b, M["gold"], sx + k * 2.8, front, 28.8, 1.4, .4, sides=12)
    smoke = U.chimney(b, M, 14.0, 20.0, 58.0, 86.0, w=5.5)
    b.log(M["iron"], (0, y, 75.0), (0, y, 86.0), .35, 6)
    b.solid(M["gold"], [(-5.0, y, 82.0), (5.5, y, 83.0), (5.5, y, 86.0), (-1.0, y, 84.6)],
            [(0, 1, 2, 3)])
    return {"smoke": smoke}


def carpentry(b, M):
    """The carpenter's: an open-fronted shop of boards under tiles, a beam on the
    sawhorses, stacked planks, a new wheel and half a boat's worth of shavings."""
    B = _B()
    x0, xm, x1, y1 = -42.0, -14.0, 36.0, 21.0
    M = dict(M, plaster=M["plaster_cream"])
    y = body(b, M, x0, xm, y1, 5.0, 27.0, posts=4)
    b.box(M["dark"], ((xm + x1) / 2, 16.0, 13.0), (x1 - xm, 18.0, 26.0))
    b.box(M["void"], ((xm + x1) / 2, 6.4, 11.0), (x1 - xm - 3.0, 1.0, 21.0))
    roof(b, M, "tile", x0, x1, Y0, y1, 27.0, 21.0)
    for x in (xm + 1.0, 11.0, x1 - 1.0):
        b.box(M["oak"], (x, Y0 - .5, 13.0), (2.2, 2.2, 26.0))
        b.beam(M["oak"], (x + 1.0, Y0 - .5, 19.0), (x + 6.0, Y0 - .5, 25.5), 1.3)
    b.box(M["beam"], ((xm + x1) / 2, Y0 - .7, 25.8), (x1 - xm, 2.0, 2.2))
    B.door(b, M, -34.0, y, w=7.0, h=13.0, z0=2.0)
    U.lit_window(b, M, -22.0, y, 15.0, w=5.0, h=6.0)
    # inside: the bench, planks on the wall
    b.box(M["planks"], (-2.0, 2.0, 7.4), (18.0, 6.0, 1.4))
    for dx in (-7.0, 7.0):
        b.box(M["oak"], (-2.0 + dx, 2.0, 3.4), (1.6, 5.0, 6.8))
    for k in range(5):
        b.box(M["yew"], (16.0 + k * 3.4, 5.0, 10.0 + k % 2), (2.6, .8, 19.0 + (k % 3)))
    # the yard: a beam on sawhorses with the saw in it
    sy = Y0 - 11.0
    for x in (-4.0, 14.0):
        for side in (-1, 1):
            b.beam(M["oak"], (x + side * 3.0, sy - 1.0, 0), (x, sy, 6.4), 1.1)
    b.log(M["log"], (-13.0, sy, 8.4), (23.0, sy, 8.4), 2.5, 14)
    b.box(M["steel"], (6.0, sy - 1.2, 11.6), (.5, 7.0, 4.0), (0, .25, 0))
    b.box(M["oak"], (7.0, sy - 1.2, 15.0), (1.4, 1.2, 3.0), (0, .25, 0))
    for k in range(4):
        b.box(M["yew"], (34.0, sy + 2.0 - k * .3, .8 + k * 1.6), (20.0, 5.0 - k * .6, 1.2),
              (0, 0, .05 * (k % 2)))
    wheel(b, M, -25.0, Y0 - 5.0, 7.0, 6.2, .22)
    b.beam(M["yew"], (-38.0, Y0 - 9.0, 0), (-44.0, Y0 - 1.0, 24.0), 1.0)
    b.beam(M["yew"], (-34.0, Y0 - 9.0, 0), (-40.0, Y0 - 1.0, 24.0), 1.0)
    for k in range(6):
        t = (k + .7) / 6.5
        b.box(M["yew"], (-36.0 - 6.0 * t, Y0 - 9.0 + 8 * t, 24.0 * t), (4.6, .7, .8))
    smoke = U.chimney(b, M, -34.0, 13.0, 38.0, 58.0, w=6.0)
    return {"smoke": smoke}


def dyer(b, M):
    """The weaver's and dyer's: a thatched house with a loom window, vats of dye before it,
    and long cloths of every colour drying on the racks."""
    B = _B()
    M = dict(M, plaster=M["plaster_cream"])
    x0, x1, y1 = -46.0, 4.0, 19.0
    y = body(b, M, x0, x1, y1, 5.0, 29.0, posts=6)
    roof(b, M, "straw", x0, x1, y, y1, 29.0, 23.0)
    B.door(b, M, -36.0, y, w=7.0, h=13.5, z0=2.0)
    U.lit_window(b, M, -20.0, y, 14.5, w=13.0, h=8.0, shutters=False)
    U.lit_window(b, M, -4.0, y, 14.5, w=4.6, h=6.0)
    smoke = U.chimney(b, M, -34.0, 12.0, 38.0, 60.0, w=6.0)
    # the drying racks, two rows of hanging cloth
    for row, (ry, z, hues) in enumerate(((10.0, 34.0, ("purple_cloth", "gold_cloth", "red")),
                                         (-1.0, 25.0, ("blue", "white", "leafy_cloth")))):
        for x in (9.0, 28.0, 47.0):
            b.log(M["oak"], (x, ry, 0), (x, ry, z + 2.0), .9, 8)
        b.box(M["oak"], (28.0, ry, z), (41.0, 1.2, 1.2))
        for k, hue in enumerate(hues):
            cx = 13.8 + k * 13.6
            for s in range(5):
                b.box(M[hue], (cx - 4.4 + s * 2.2, ry - 1.0 - (s % 2) * .7, z - 9.0 + row),
                      (2.4, .6, 18.0 - row * 2 + (s % 2)), (0, 0, .25 if s % 2 else -.25))
    for x, hue in ((-23.0, "red"), (-13.0, "blue"), (-3.0, "gold_cloth")):
        vy = Y0 - 9.0
        b.log(M["oak"], (x, vy, 0), (x, vy, 5.4), 4.3, 18)
        b.log(M["iron"], (x, vy, 1.4), (x, vy, 2.1), 4.45, 18)
        b.log(M["iron"], (x, vy, 4.0), (x, vy, 4.6), 4.45, 18)
        b.log(M[hue], (x, vy, 5.2), (x, vy, 5.6), 3.7, 18)
        b.beam(M["oak"], (x + 1.0, vy, 5.0), (x + 3.4, vy + 1.0, 12.0), .7)
    for k in range(3):
        B.ball(b, M["white"], (-39.0 + k * 3.4, Y0 - 6.0 - (k % 2) * 2, 2.4), 2.6)
    return {"smoke": smoke}


def potter(b, M):
    """The potter's: a bottle kiln glowing at the mouth, shelves of red and glazed pots, a
    heap of clay and the wheel by the door."""
    B = _B()
    M = dict(M, plaster=M["plaster_ochre"])
    x0, x1, y1 = -44.0, 2.0, 19.0
    y = body(b, M, x0, x1, y1, 5.0, 28.0, posts=5)
    roof(b, M, "straw", x0, x1, y, y1, 28.0, 22.0)
    B.door(b, M, -35.0, y, w=7.0, h=13.0, z0=2.0)
    U.lit_window(b, M, -21.0, y, 14.5, w=5.0, h=6.0)
    U.lit_window(b, M, -7.0, y, 14.5, w=5.0, h=6.0, shutters=False)
    # the kiln
    kx, ky = 24.0, 8.0
    profile = ((0, 14.0), (12, 14.5), (20, 12.5), (28, 9.0), (36, 6.4), (46, 5.2), (54, 5.6))
    for (za, ra), (zc, rc) in zip(profile, profile[1:]):
        B.round_ashlar(b, M["brick"], M["mortar"], kx, ky, ra, rc, za, zc, course=2.0,
                       long=(1.2, 1.9))
    b.log(M["soot"], (kx, ky, 53.6), (kx, ky, 54.6), 4.6, 16)
    for z in (12.0, 28.0):
        b.log(M["iron"], (kx, ky, z), (kx, ky, z + 1.0), 14.9 if z < 20 else 9.4, 24)
    B.arched_opening(b, M, kx, ky - 14.6, 9.0, 11.0, leaves=False, stone="cut")
    b.box(M["ember"], (kx, ky - 15.4, 2.0), (7.0, 1.0, 2.0))
    U.flame(b, M["ember"], kx - 1.2, ky - 15.6, 2.0, 4.4, 7.0)
    U.flame(b, M["glow"], kx + .8, ky - 16.0, 2.0, 2.6, 5.0)
    # shelves of pots
    sx, sy = -13.0, Y0 - 5.0
    for z in (0.6, 8.6):
        b.box(M["planks"], (sx, sy, z), (24.0, 4.0, .9))
    for k in (-1, 1):
        b.box(M["oak"], (sx + k * 12.0, sy, 6.5), (1.2, 4.0, 13.0))
    for k in range(5):
        pot(b, M, sx - 9.4 + k * 4.7, sy, .82, ("terracotta", "glaze")[k % 2], 1.0)
        pot(b, M, sx - 9.4 + k * 4.7, sy, .7, ("glaze", "terracotta", "cream_pot")[k % 3], 9.0)
    pot(b, M, 7.0, Y0 - 9.0, 1.7)
    pot(b, M, 41.0, Y0 - 7.0, 1.9, "glaze")
    pot(b, M, 46.5, Y0 - 10.0, 1.2)
    b.log(M["oak"], (-29.0, Y0 - 9.0, 0), (-29.0, Y0 - 9.0, 5.0), 1.0, 8)
    b.log(M["stone"], (-29.0, Y0 - 9.0, 5.0), (-29.0, Y0 - 9.0, 6.0), 4.0, 18)
    pot(b, M, -29.0, Y0 - 9.0, .8, "cream_pot", 6.0)
    B.log_stack(b, M["log"], 42.0, 6.0, rows=(3, 2, 1), r=2.0, length=9)
    return {"smoke": U.chimney(b, M, -34.0, 12.0, 36.0, 55.0, w=5.5),
            "chimney": screen(kx, ky, 58.0), "glow": screen(kx, ky - 15, 5.0)}


def brewery(b, M):
    """The brewery: a round malt kiln under a tall cone with a white cowl, a timbered
    brewhouse, a copper kettle on the fire, great casks and hops climbing their poles."""
    B = _B()
    M = dict(M, plaster=M["plaster_cream"])
    x0, x1, y1 = -46.0, 8.0, 22.0
    B.stone_block(b, M["stone"], M["mortar"], x0, x1, Y0, y1, 0, 15.0, course=2.8)
    y = storey(b, M, x0, x1, y1, 15.0, 30.0, 1.2, posts=6)
    roof(b, M, "slate", x0, x1, y, y1, 30.0, 22.0)
    B.door(b, M, -22.0, FACE, w=14.0, h=12.5, leaves=2)
    for x in (-39.0, -22.0, -5.0):
        U.lit_window(b, M, x, y, 23.0, w=4.6, h=5.4, shutters=x == -22.0)
    U.lit_window(b, M, -39.0, FACE, 8.0, w=4.6, h=5.0, shutters=False)
    # the malt kiln
    kx, ky, r = 23.0, 10.0, 14.5
    B.round_ashlar(b, M["brick"], M["mortar"], kx, ky, r, r, 0, 30.0, course=2.2, long=(1.2, 2.0))
    B.cone_roof(b, M["underlay"], M["tile"], kx, ky, 30.0, r, 33.0, overhang=1.8)
    b.log(M["white"], (kx, ky, 59.0), (kx, ky, 66.0), 3.6, 14)
    b.solid(M["white"], [(kx + 3.6 * math.cos(k * math.tau / 12),
                          ky + 3.6 * math.sin(k * math.tau / 12), 66.0) for k in range(12)]
            + [(kx + 2.0, ky, 74.0)],
            [tuple(range(11, -1, -1))] + [(k, (k + 1) % 12, 12) for k in range(12)])
    b.box(M["void"], (kx - 1.0, ky - 3.6, 63.5), (4.0, 1.0, 4.6))
    B.door(b, M, kx, ky - r - .3, w=6.5, h=12.0)
    U.lit_window(b, M, kx, ky - r - .2, 22.0, w=3.6, h=4.4, shutters=False)
    # the kettle
    cx, cy = 3.0, Y0 - 11.0
    for k in range(3):
        a = k * math.tau / 3 + .5
        b.beam(M["iron"], (cx + math.cos(a) * 6.5, cy + math.sin(a) * 3.0, 0), (cx, cy, 19.0), .8)
    B.ball(b, M["copper"], (cx, cy, 7.4), 5.0)
    b.log(M["copper"], (cx, cy, 9.0), (cx, cy, 11.4), 4.7, 18)
    b.log(M["bread_dark"], (cx, cy, 11.3), (cx, cy, 11.6), 4.0, 18)
    for dx in (-2.4, .6, 2.8):
        U.flame(b, M["ember"], cx + dx, cy - 3.4, .4, 3.0, 4.6)
    # casks on their sides
    for x, z, s in ((-41.0, 0, 3.6), (-33.6, 0, 3.6), (-37.3, 6.2, 3.6)):
        b.log(M["oak"], (x, Y0 - 13.0, z + s), (x, Y0 - 4.0, z + s), s, 18)
        for yy in (-12.2, -9.0):
            b.log(M["iron"], (x, Y0 + yy, z + s), (x, Y0 + yy + .8, z + s), s + .16, 18)
        b.log(M["yew"], (x, Y0 - 13.2, z + s), (x, Y0 - 13.0, z + s), s * .84, 18)
        b.log(M["dark"], (x, Y0 - 14.2, z + s * .5), (x, Y0 - 13.0, z + s * .5), .5, 8)
    # hops
    for x in (43.0, 49.0):
        b.log(M["oak"], (x, Y0 - 2.0, 0), (x, Y0 - 2.0, 30.0), .5, 6)
        for k in range(20):
            B.ball(b, M["leaf"] if k % 3 else M["hop"],
                   (x + math.cos(k * 1.9) * 1.7, Y0 - 2.0 + math.sin(k * 1.9), 1.5 + k * 1.45),
                   b.rng.uniform(1.0, 1.7))
    return {"smoke": screen(kx, ky, 75.0), "glow": screen(cx, cy - 3, 3.0)}


def beekeeper(b, M):
    """The beekeeper's: a small thatched house among straw hives on benches, lavender and
    hollyhocks, honey in jars on the sill."""
    B = _B()
    M = dict(M, plaster=M["plaster_ochre"])
    x0, x1, y1 = -40.0, 2.0, 19.0
    y = body(b, M, x0, x1, y1, 5.0, 28.0, posts=5)
    roof(b, M, "straw", x0, x1, y, y1, 28.0, 23.0)
    B.door(b, M, -10.0, y, w=7.0, h=13.0, z0=2.0)
    U.lit_window(b, M, -25.0, y, 14.0, w=6.0, h=6.0)
    for k in range(3):
        b.log(M["honey"], (-27.2 + k * 2.2, y - 2.0, 10.6), (-27.2 + k * 2.2, y - 2.0, 12.8), .85, 10)
    smoke = U.chimney(b, M, -30.0, 12.0, 36.0, 57.0, w=6.0)
    for row, (by, z, xs) in enumerate(((10.0, 9.0, (12.0, 21.0, 30.0, 39.0)),
                                       (-6.0, 3.0, (16.0, 26.0, 36.0)))):
        b.box(M["planks"], ((xs[0] + xs[-1]) / 2, by, z), (xs[-1] - xs[0] + 9.0, 7.0, 1.1))
        for x in (xs[0] - 2.5, xs[-1] + 2.5):
            b.box(M["oak"], (x, by, z / 2), (1.3, 5.0, z))
        for x in xs:
            skep(b, M, x, by, z + .6, 1.25)
    for x in (-37.0, -17.0, 4.0):
        for k in range(6):
            b.log(M["leaf_dark"], (x + k * .5, y - 4.0, 0), (x + k * .5, y - 4.0, 6 + k * 1.6), .3, 6)
            B.ball(b, M[("rose", "white", "lavender")[k % 3]],
                   (x + k * .5, y - 4.4, 6 + k * 1.6), 1.0)
    garden(b, M, -26.0, Y0 - 11.0, 26.0, 5.0, "lavender")
    garden(b, M, 24.0, Y0 - 13.0, 34.0, 4.0, "lavender")
    return {"smoke": smoke}


# ------------------------------------------------------------------------------- stores ---

def granary(b, M):
    """A granary on staddle stones: boards, a hipped look from the deep tiled roof, steps,
    sacks of the new corn."""
    B = _B()
    x0, x1, y1, lift, wall = -24.0, 24.0, 17.0, 8.0, 27.0
    for sx in (x0 + 3, x0 + 17, x1 - 17, x1 - 3):
        for sy in (Y0 + 2, y1 - 3):
            b.log(M["stone"], (sx, sy, 0), (sx, sy, lift - 1.4), 1.6, 10)
            b.log(M["stone"], (sx, sy, lift - 1.8), (sx, sy, lift - .2), 3.3, 14)
    b.box(M["dark"], (0, (Y0 + y1) / 2, lift + .6), (x1 - x0 + 1, y1 - Y0 + 1, 1.4))
    b.box(M["planks"], (0, (Y0 + y1) / 2, (lift + wall) / 2), (x1 - x0, y1 - Y0, wall - lift - 1))
    B.boards(b, M["planks"], x0, x1, Y0, lift + 1.2, wall)
    for x in (x0 + .9, -7.0, 7.0, x1 - .9):
        b.box(M["dark"], (x, Y0 - .8, (lift + wall) / 2), (2.0, 1.4, wall - lift))
    roof(b, M, "tile", x0, x1, Y0, y1, wall, 22.0)
    dormer(b, M, "tile", 0.0, 1.0, wall + 2.0, 12.0, 8.0, 6.0)
    B.door(b, M, 0.0, Y0 - 1.0, w=8.5, h=13.0, z0=lift + 1.2)
    for k in range(4):
        b.box(M["oak"], (0.0, Y0 - 9.0 + k * 2.2, 1.2 + k * 2.2), (9.0, 2.4, .9))
    for x, dy, s in ((12.0, -5.0, 3.2), (18.0, -6.5, 3.0), (15.0, -9.5, 3.3), (-13.0, -6.0, 3.0)):
        U.grain_sack(b, M, x, Y0 + dy, s)
    b.beam(M["oak"], (-20.0, Y0 - 6.0, 0), (-22.0, Y0 - 1.0, 17.0), .6)
    for k in (-1, 0, 1):
        b.beam(M["iron"], (-22.0 + k * 1.1, Y0 - 1.0, 17.0), (-22.6 + k * 1.3, Y0 - .6, 21.5), .4)
    return {}


def great_barn(b, M):
    """The tithe barn: long, boarded and buttressed under thatch, its great doors open on
    the hay, a loaded wain before them."""
    B = _B()
    x0, x1, y1, wall = -48.0, 48.0, 25.0, 29.0
    B.stone_block(b, M["stone"], M["mortar"], x0, x1, Y0, y1, 0, 9.0, course=2.9)
    b.box(M["planks"], (0, (Y0 + y1) / 2, (9 + wall) / 2), (x1 - x0 - 1, y1 - Y0 - 1, wall - 9))
    B.boards(b, M["planks"], x0, x1, Y0, 9.0, wall)
    for x in (x0 + 1, -32.0, -15.0, 15.0, 32.0, x1 - 1):
        b.box(M["dark"], (x, Y0 - .8, (9 + wall) / 2), (2.2, 1.6, wall - 9))
        B.stone_block(b, M["stone"], M["mortar"], x - 1.9, x + 1.9, Y0 - 3.4, Y0, 0, 12.0,
                      course=2.8)
    b.box(M["beam"], (0, Y0 - .9, wall - .9), (x1 - x0 + 2, 1.8, 1.8))
    roof(b, M, "straw", x0, x1, Y0, y1, wall, 26.0, 3.4)
    b.box(M["void"], (0, Y0 - 1.0, 11.5), (23.0, 2.6, 23.0))
    for x, s in ((-6.0, 6.0), (4.0, 7.5)):
        hay(b, M, x, Y0 - 1.5, s)
    for side in (-1, 1):
        b.box(M["oak"], (side * 12.6, Y0 - 1.6, 12.0), (2.0, 2.4, 24.0))
        for k in range(4):
            b.box(M["planks"], (side * (15.0 + k * 2.6), Y0 - 3.4, 11.5), (2.4, .9, 22.0))
        b.beam(M["dark"], (side * 14.2, Y0 - 4.0, 2.0), (side * 23.6, Y0 - 4.0, 21.0), 1.6, .7)
    b.box(M["oak"], (0, Y0 - 1.6, 24.0), (28.0, 2.4, 2.0))
    U.cart(b, M, -30.0, Y0 - 13.0, lambda: [B.ball(b, M["hay"], (-35 + k * 3.2, Y0 - 13.0, 8.4),
                                                    3.7) for k in range(4)])
    hay(b, M, 33.0, Y0 - 11.0, 5.5)
    return {}


def post_mill(b, M):
    """A post mill: a boarded buck turning on its trestle, a gabled roof, the steps and the
    tail pole behind, flour sacks at its foot. The game turns the sails on its axle."""
    B = _B()
    for side in (-1, 1):
        b.beam(M["dark"], (side * 15.0, 2.0, 2.0), (0, 6.0, 21.0), 2.6)
        b.beam(M["dark"], (side * 8.0, -8.0, 2.0), (0, 6.0, 21.0), 2.6)
        B.stone_block(b, M["stone"], M["mortar"], side * 15.0 - 3.4, side * 15.0 + 3.4, -1.0, 5.0,
                      0, 4.0, course=2.0)
    b.box(M["dark"], (0, 2.0, 4.6), (31.0, 2.4, 2.4))
    b.log(M["dark"], (0, 6.0, 4.0), (0, 6.0, 24.0), 2.4, 12)
    x0, x1, y0, y1, z0, z1 = -13.0, 13.0, -5.0, 19.0, 22.0, 52.0
    b.box(M["planks"], (0, (y0 + y1) / 2, (z0 + z1) / 2), (x1 - x0, y1 - y0, z1 - z0))
    B.boards(b, M["pale_boards"], x0, x1, y0, z0, z1, width=(2.4, 3.2))
    for x in (x0 + .6, x1 - .6):
        b.box(M["dark"], (x, y0 - .9, (z0 + z1) / 2), (1.8, 1.4, z1 - z0))
    for z in (z0 + 1.0, z1 - 1.0):
        b.box(M["dark"], (0, y0 - .9, z), (x1 - x0 + 1.6, 1.5, 2.0))
    cross_roof(b, M, "slate", x0 - 1.0, x1 + 1.0, y0 - 1.0, y1 + 2.0, z1, 15.0)
    B.boards(b, M["pale_boards"], -7.0, 7.0, y0 - 1.0, z1, z1 + 7.0, width=(2.4, 3.2))
    U.lit_window(b, M, -6.5, y0 - .4, 32.0, w=3.6, h=4.4, shutters=False)
    hub = (0.0, y0 - 6.0, 50.0)
    b.log(M["dark"], (0, y0, 50.0), hub, 2.4, 12)
    b.box(M["iron"], hub, (4.6, 1.6, 4.6))
    b.beam(M["oak"], (11.0, 19.0, 24.0), (34.0, 14.0, 3.0), 1.8)
    for k in range(6):
        t = k / 6
        b.box(M["planks"], (14.0 + 14.0 * t, 8.0, 21.0 - 19.0 * t), (3.6, 7.0, .9))
    b.beam(M["oak"], (13.0, 4.6, 21.5), (29.0, 4.6, 1.0), 1.0)
    for x, dy in ((-24.0, -6.0), (-19.0, -8.0), (-22.0, -10.5)):
        U.grain_sack(b, M, x, Y0 + dy, 3.0)
    b.log(M["stone"], (24.0, Y0 - 9.0, 0), (24.0, Y0 - 9.0, 2.4), 6.0, 22)
    b.log(M["void"], (24.0, Y0 - 9.0, 2.2), (24.0, Y0 - 9.0, 2.6), 1.2, 12)
    return {"axle": screen(*hub)}


def chapel(b, M):
    """The village chapel: pale stone, a bell tower with a slate spire, buttressed bays of
    lancets, a rose window, yews and headstones."""
    B = _B()
    x0, xm, x1, y1, wall = -38.0, -18.0, 40.0, 19.0, 27.0
    B.stone_block(b, M["cut"], M["mortar"], xm, x1, Y0, y1, 0, wall, course=3.0)
    for x in (-9.0, 9.0, 27.0):
        B.lancet_window(b, M, x, FACE, 8.0, w=5.0, h=13.0, stone="cut", glass="stained")
    for x in (0.0, 18.0, 36.0):
        B.stone_block(b, M["cut"], M["mortar"], x - 2.0, x + 2.0, Y0 - 4.4, Y0, 0, 19.0, course=3.0)
        b.box(M["slate_slab"], (x, Y0 - 2.6, 20.2), (4.8, 5.4, 1.4), (.5, 0, 0))
    roof(b, M, "slate", xm, x1, Y0, y1, wall, 23.0, 2.4)
    top = 60.0
    B.stone_block(b, M["cut"], M["mortar"], x0, xm, Y0 - 1.0, 19.0, 0, top, course=3.0)
    cx = (x0 + xm) / 2
    for z in (24.0, 43.0, top):
        b.box(M["stone"], (cx, 8.5, z + .6), (xm - x0 + 2.0, 22.0, 1.6))
    b.box(M["void"], (cx, FACE - 1.2, 51.0), (9.0, 1.0, 12.0))
    U.bell(b, M, cx, FACE - 1.8, 55.0, 2.6)
    for k in (-1, 1):
        b.box(M["stone"], (cx + k * 5.4, FACE - 1.6, 51.0), (1.8, 1.6, 13.0))
    B.disc(b, M["stained_red"], cx, FACE - 1.0, 34.0, 4.6, .8)
    B.disc(b, M["stained"], cx, FACE - 1.4, 34.0, 2.4, .6)
    for k in range(4):
        a = k * math.pi / 4
        b.beam(M["stone"], (cx - math.cos(a) * 4.8, FACE - 1.9, 34 - math.sin(a) * 4.8 * B.ROUND),
               (cx + math.cos(a) * 4.8, FACE - 1.9, 34 + math.sin(a) * 4.8 * B.ROUND), .6, .4)
    B.arched_opening(b, M, cx, FACE - 1.0, 9.0, 15.0, stone="stone")
    B.pyramid_roof(b, M["underlay"], M["slate"], cx, 9.0, 10.6, top + 1.4, 34.0)
    b.box(M["gold"], (cx, 9.0, top + 40.0), (.9, .9, 9.0))
    b.box(M["gold"], (cx, 9.0, top + 41.4), (5.0, .9, .9))
    for k, x in enumerate((10.0, 20.0, 31.0)):
        y = Y0 - 13.0 - (k % 2) * 3.0
        headstone(b, M["stone"], x, y, 5.0, 9.4, b.rng.uniform(-.1, .1))
    return {}


VILLAGE = [cottage_thatch, cottage_stone, farmhouse, smithy, bakery, granary, great_barn,
           post_mill, tavern, carpentry, dyer, potter, chapel, merchant, brewery, beekeeper]
# Homes and workshops a night raid can burn down (CountrysideVillage._plunder).
BURNT = [cottage_thatch, cottage_stone, farmhouse, smithy, bakery, tavern, carpentry, dyer,
         potter, merchant, brewery, beekeeper]
