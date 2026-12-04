"""Twin towers that flank the keep's gate (0.20.0, a playtest: "draw the gate properly").

Seen from the battle camera the gate passage runs edge-on, so a bare vault read as a dark slot
in the wall. Two square towers now stand out in front of the gate, either side of the road,
joined by a crenellated arch over it: a battered plinth, coursed limestone with quoins, arrow
loops, a corbelled crenellated parapet and a slate pyramid roof with an iron finial. They stand
east of the gate's opening on screen, so the doors and the grate stay in sight. Damage takes
merlons, then the roof. bake_gatehouse.py builds them into every gatehouse cell; `palette`
holds its materials.
"""
import math

# Local footprint of one tower (world units): its centre sits this far along the wall from the
# road's axis, it stands this deep along the wall and this wide across it.
CENTER_Y = 47.0
DEPTH_Y = 32.0
LEFT_X, RIGHT_X = 30.0, 74.0
BODY_TOP = 118.0
# The arch over the road between the towers: its deck height and outer edge.
ARCH_TOP = 84.0
COURSE = 6.0
# Grey-blue slate (material 03) in three broad tone groups, not a blue wash or a checkerboard.
SLATE = [("58606c", "stone"), ("4f5762", "stone"), ("626a74", "stone")]
OAK = ("6e4a31", "wood")


def towers(c, palette, damage):
    arch(c, palette, damage)
    for side in (-1, 1):
        tower(c, palette, side * CENTER_Y, damage, side)


def arch(c, palette, damage):
    lime, quoins = palette["lime"], palette["quoins"]
    left, right = LEFT_X - 1.0, RIGHT_X - 6.0
    span = CENTER_Y - DEPTH_Y / 2 + 1.0
    c.box((left + right) / 2, 0, ARCH_TOP - 16.0, right - left, 2 * span, 16.0, palette["mortar"])
    for z in (ARCH_TOP - 16.0, ARCH_TOP - 10.0):
        course_y(c, -span, span, right, z, 6.0, 4.0 if z % 12 else 8.0, lime)
    c.ashlar((left + right) / 2, 0, ARCH_TOP - 4.0, right - left + 2.0, 2 * span, 4.0,
             lime[3], .45)
    for i in range(4):
        y = -span + 4.0 + i * (2 * span - 8.0) / 3
        if damage == 2 and i == 1:
            continue
        c.ashlar(right - 1.0, y, ARCH_TOP, 3.0, 6.0, 7.0, c.random.choice(lime), .5)
        c.ashlar(right - 1.0, y, ARCH_TOP + 7.0, 3.6, 6.6, 1.3, quoins[1], .3)


def tower(c, palette, cy, damage, side):
    north, south = cy - DEPTH_Y / 2, cy + DEPTH_Y / 2
    lime, quoins, dirt, mortar = (palette[k] for k in ("lime", "quoins", "dirt", "mortar"))
    # A battered plinth and the mortar core the facing courses wrap.
    c.ashlar((LEFT_X + RIGHT_X) / 2, cy, 0, RIGHT_X - LEFT_X + 5, DEPTH_Y + 5, 4.2,
             dirt[0], .9)
    c.ashlar((LEFT_X + RIGHT_X) / 2, cy, 4.0, RIGHT_X - LEFT_X + 2.6, DEPTH_Y + 2.6, 5.0,
             lime[3], .8)
    c.box((LEFT_X + RIGHT_X) / 2, cy, 8.5, RIGHT_X - LEFT_X - 1.0, DEPTH_Y - 1.0,
          BODY_TOP - 8.5, mortar)
    for y in (north - 2.6, south + 2.6):
        for _ in range(7):
            x = c.random.uniform(LEFT_X, RIGHT_X)
            r = c.random.uniform(1.3, 3.2)
            c.cone(x, y + c.random.uniform(-.6, .6), 0, r, r * .5, c.random.uniform(1.4, 3.4), 6,
                   c.random.choice(palette["moss"]), c.random.uniform(0, math.tau))
    row = 0
    z = 9.0
    while z < BODY_TOP - .5:
        height = min(COURSE, BODY_TOP - z)
        phase = 4.0 if row % 2 else 9.5
        shades = lime + dirt if row < 2 else lime
        course_x(c, LEFT_X + 1.4, RIGHT_X - 1.4, north, z, height, phase, shades)
        course_x(c, LEFT_X + 1.4, RIGHT_X - 1.4, south, z, height, phase + 2.5, shades)
        course_y(c, north + 1.4, south - 1.4, LEFT_X, z, height, phase, shades)
        course_y(c, north + 1.4, south - 1.4, RIGHT_X, z, height, phase + 3.0, shades)
        # Long and short quoins lock the corners.
        long_x = row % 2 == 0
        for x in (LEFT_X, RIGHT_X):
            for y in (north, south):
                w, d = (6.4, 3.2) if long_x else (3.2, 6.4)
                c.ashlar(x - math.copysign(w / 2 - 1.6, x), y - math.copysign(d / 2 - 1.6, y - cy),
                         z, w, d, height - .1, quoins[row % len(quoins)], .5)
        row += 1
        z += COURSE
    # A belt course at the wall walk, as on the curtain.
    belt(c, cy, ARCH_TOP - 4.0, 1.9, 1.0, lime[3])
    for z0 in (36.0, 66.0, 92.0):
        loops(c, cy, north, south, z0, palette)
    parapet(c, cy, north, south, damage, palette)
    if damage < 2:
        roof(c, cy, damage, palette)
    else:
        burnt_roof(c, cy, palette)


def course_x(c, left, right, y, z, height, phase, shades):
    cuts = [left] + [left + phase + i * 10.5 for i in range(12)
                     if 2.5 < phase + i * 10.5 < right - left - 2.5] + [right]
    for a, b in zip(cuts, cuts[1:]):
        c.ashlar((a + b) / 2, y + c.random.uniform(-.25, .25), z + c.random.uniform(-.12, .12),
                 b - a - .24, 2.6, height - .14, c.random.choice(shades), .55)


def course_y(c, north, south, x, z, height, phase, shades):
    cuts = [north] + [north + phase + i * 9.5 for i in range(6)
                      if 2.5 < phase + i * 9.5 < south - north - 2.5] + [south]
    for a, b in zip(cuts, cuts[1:]):
        c.ashlar(x + c.random.uniform(-.25, .25), (a + b) / 2, z + c.random.uniform(-.12, .12),
                 2.6, b - a - .24, height - .14, c.random.choice(shades), .55)


def belt(c, cy, z, h, out, color):
    w = RIGHT_X - LEFT_X + 2 * out
    c.ashlar((LEFT_X + RIGHT_X) / 2, cy, z, w, DEPTH_Y + 2 * out, h, color, .4)


def loops(c, cy, north, south, z, palette):
    # Narrow arrow loops with a dressed surround on each face the camera can see.
    dark = ("1f1d1a", "stone")
    for y in (north - .9, south + .9):
        for x in ((LEFT_X + RIGHT_X) / 2 - 11, (LEFT_X + RIGHT_X) / 2 + 11):
            c.ashlar(x, y, z - 1.2, 4.6, 1.2, 14.4, palette["quoins"][1], .3)
            c.ashlar(x, y + math.copysign(.35, y - cy), z, 1.5, 1.0, 12.0, dark, .1)
            c.ashlar(x, y + math.copysign(.35, y - cy), z + 4.5, 4.2, 1.0, 1.3, dark, .1)
    for x in (LEFT_X - .9, RIGHT_X + .9):
        c.ashlar(x, cy, z - 1.2, 1.2, 4.6, 14.4, palette["quoins"][1], .3)
        c.ashlar(x + math.copysign(.35, x), cy, z, 1.0, 1.5, 12.0, dark, .1)


def parapet(c, cy, north, south, damage, palette):
    lime, quoins = palette["lime"], palette["quoins"]
    # Corbels carry the parapet out over the faces (machicolations between them).
    for x in [LEFT_X + 3 + 7.5 * i for i in range(10) if LEFT_X + 3 + 7.5 * i < RIGHT_X - 2]:
        for y in (north - 1.2, south + 1.2):
            c.ashlar(x, y, BODY_TOP - 6.0, 3.0, 3.4, 6.0, quoins[2], .4)
    for y in [north + 3 + 6.5 * i for i in range(5) if north + 3 + 6.5 * i < south - 2]:
        for x in (LEFT_X - 1.2, RIGHT_X + 1.2):
            c.ashlar(x, y, BODY_TOP - 6.0, 3.4, 3.0, 6.0, quoins[2], .4)
    belt(c, cy, BODY_TOP, 2.2, 2.4, lime[3])
    w, d = RIGHT_X - LEFT_X + 4.0, DEPTH_Y + 4.0
    x0, x1 = LEFT_X - 2.0, RIGHT_X + 2.0
    y0, y1 = north - 2.0, south + 2.0
    # The parapet's breast wall, then merlons around the walk.
    for x, y, ww, dd in (((x0 + x1) / 2, y0 + 1.3, w, 2.6), ((x0 + x1) / 2, y1 - 1.3, w, 2.6),
                         (x0 + 1.3, cy, 2.6, d - 5.2), (x1 - 1.3, cy, 2.6, d - 5.2)):
        c.ashlar(x, y, BODY_TOP + 2.2, ww, dd, 5.2, c.random.choice(lime), .45)
    merlons = []
    for i in range(6):
        x = x0 + 3.2 + i * (w - 6.4) / 5
        merlons += [(x, y0 + 1.4, 6.0, 2.8), (x, y1 - 1.4, 6.0, 2.8)]
    for i in range(1, 3):
        y = y0 + i * d / 3
        merlons += [(x0 + 1.4, y, 2.8, 6.0), (x1 - 1.4, y, 2.8, 6.0)]
    lost = {1: 2, 2: 5}.get(damage, 0)
    for index, (x, y, ww, dd) in enumerate(merlons):
        if lost and (index * 7 + int(cy)) % len(merlons) < lost:
            continue
        c.ashlar(x, y, BODY_TOP + 7.4, ww, dd, 6.6, c.random.choice(lime), .55)
        c.ashlar(x, y, BODY_TOP + 13.9, ww + .6, dd + .6, 1.4, quoins[1], .3)


def roof(c, cy, damage, palette):
    # A slate pyramid inside the parapet walk, its courses stepping in to an iron finial.
    x0, x1 = LEFT_X + 4.0, RIGHT_X - 4.0
    y0, y1 = cy - DEPTH_Y / 2 + 4.0, cy + DEPTH_Y / 2 - 4.0
    base, rise = BODY_TOP + 5.0, 44.0 if damage == 0 else 40.0
    cx = (x0 + x1) / 2
    steps = 9
    for i in range(steps):
        t0, t1 = i / steps, (i + 1) / steps
        shrink0, shrink1 = 1 - t0, 1 - t1
        z0, z1 = base + rise * t0, base + rise * t1
        hw0, hd0 = (x1 - x0) / 2 * shrink0, (y1 - y0) / 2 * shrink0
        hw1, hd1 = (x1 - x0) / 2 * shrink1, (y1 - y0) / 2 * shrink1
        ring = [(cx - hw0 - .6, cy - hd0 - .6, z0), (cx + hw0 + .6, cy - hd0 - .6, z0),
                (cx + hw0 + .6, cy + hd0 + .6, z0), (cx - hw0 - .6, cy + hd0 + .6, z0),
                (cx - hw1, cy - hd1, z1), (cx + hw1, cy - hd1, z1),
                (cx + hw1, cy + hd1, z1), (cx - hw1, cy + hd1, z1)]
        faces = [(3, 2, 1, 0), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6),
                 (3, 0, 4, 7)]
        c.solid(ring, faces, SLATE[(i * 3 // steps + (1 if cy > 0 else 0)) % len(SLATE)])
    # Hip ridges and the finial.
    top = base + rise
    for sx in (-1, 1):
        for sy in (-1, 1):
            corner = (cx + sx * (x1 - x0) / 2, cy + sy * (y1 - y0) / 2, base)
            ridge(c, corner, (cx, cy, top), palette["lead"])
    c.cone(cx, cy, top - .5, 1.2, .5, 6.0, 8, palette["iron"])
    c.cone(cx, cy, top + 5.2, .9, .1, 3.2, 8, palette["edge"])


def ridge(c, a, b, color):
    steps = 6
    for i in range(steps):
        t = (i + .5) / steps
        x, y, z = (a[k] + (b[k] - a[k]) * t for k in range(3))
        c.ashlar(x, y, z - .5, 1.5, 1.5, 1.4, color, .3)


def burnt_roof(c, cy, palette):
    # The roof is gone: charred rafters lean over the parapet walk.
    cx = (LEFT_X + RIGHT_X) / 2
    for dx, dy, h in ((-12, -6, 14), (9, 5, 10), (-3, 8, 7), (14, -7, 5)):
        c.box(cx + dx, cy + dy, BODY_TOP + 3, 2.2, 2.2, h, ("2f2620", "wood"))
    c.ashlar(cx, cy, BODY_TOP + 2.4, RIGHT_X - LEFT_X - 8, DEPTH_Y - 8, 1.0,
             ("3a332b", "stone"), .3)


def stumps(c, palette):
    # The breach: both towers fell to their plinths.
    for side in (-1, 1):
        cy = side * CENTER_Y
        c.ashlar((LEFT_X + RIGHT_X) / 2, cy, 0, RIGHT_X - LEFT_X + 5, DEPTH_Y + 5, 4.2,
                 palette["dirt"][0], .9)
        cx = (LEFT_X + RIGHT_X) / 2
        for x, y, h in ((-9, -7, 18), (-2, 8, 12), (7, -6, 22), (10, 7, 9)):
            c.ashlar(cx + x, cy + y, 3.8, 10, 10, h, c.random.choice(palette["lime"]), 1.0)
