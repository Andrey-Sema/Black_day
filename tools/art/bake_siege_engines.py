"""Siege engines seen from the side, the front and the back (docs/art/SIEGE_ENGINES.md).

    python tools/art/bake_siege_engines.py --out=/tmp/engines [--only=ram] [--samples=48]

Runs under Blender 5 (or the `bpy` wheel). One sheet per engine and view, two rows of cells:
ROLL frames of rolling wheels, then the strike (and an empty arm coming back). The game cuts the same cells (SiegeEngineViews);
an engine's front is the way it travels: `side` faces the left like the painted engines, `front`
comes down the screen, `back` goes up it.
"""
import math
import sys
from functools import partial
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import bpy  # noqa: E402,F401  (first: it brings bmesh)
from bd import build as B, look, paint, stage  # noqa: E402

GUTTER = 40  # game px
DENSITY = 2.5  # sheet px per game px
SIDE, FRONT, BACK = 0.0, math.pi / 2, -math.pi / 2
VIEWS = {"side": SIDE, "front": FRONT, "back": BACK}
ROLL = 4  # an eighth of a turn, the wheels have eight spokes
SWING = 8
# The ram's log, back (+) and forward (-), over the strike: MarchFortress.ram_shift reads it.
SHIFTS = [12 - 29 * i / (SWING - 1) for i in range(SWING)]
# The catapult's arm from cocked to thrown (SiegeEngineArt.arm_angle, radians).
ARMS = [-.22 - 1.97 * i / (SWING - 1) for i in range(SWING)]


def materials():
    wood = dict(vary=.18, grain=(.3, .3, 3.0), cavity=.6, wear=.4, scan="planks", scan_size=16)
    return {
        "oak": paint.material("engine oak", "8f5a30", **wood),
        "dark": paint.material("engine dark", "633d24", **wood),
        "roof": paint.material("engine roof", "77512f", **dict(wood, vary=.26)),
        "log": paint.material("engine log", "87603a", vary=.05, grain=(.4, 3, 3), cavity=.5,
                              wear=.2, scan="logs", scan_size=16),
        "hide": paint.material("engine hide", "8c7a5a", vary=.14, mottle=(.7, 1.12),
                               cavity=.7, wear=.15),
        "iron": paint.material("engine iron", "55524d", vary=.1, cavity=.5, wear=.5, rough=.55),
        "rope": paint.material("engine rope", "b59a63", vary=.12, cavity=.7, wear=.2),
        "void": paint.material("engine void", "1e1813", vary=0, cavity=.2, wear=0),
        "planks": paint.material("engine floor", "7d5a38", **wood),
        "stone": paint.material("engine stone", "9b9484", vary=.1, cavity=.6, wear=.4, bump=.5),
        "bone": paint.material("engine bone", "cbbd98", vary=.08, cavity=.5, wear=.3),
        "bronze": paint.material("engine bronze", "8a6a35", vary=.06, mottle=(.72, 1.1), cavity=.5,
                                 wear=.5, rough=.5, metal=.25),
        "red": paint.material("engine red", "8e2f25", vary=.05, cavity=.5, wear=.15),
    }


def wheel(b, m, x, y, r, roll, width=3.6):
    """A spoked wheel in the plane of travel, its axle along y."""
    face = 1 if y > 0 else -1
    rim = 16
    for i in range(rim):
        a = 2 * math.pi * (i + .5) / rim + roll
        c, s = math.cos(a), math.sin(a)
        B._oriented(b, m["dark"], (x + c * (r - 1.1), y, r + s * (r - 1.1)),
                    (2 * math.pi * r / rim * 1.04, width, 2.2), (-s, 0, c), (0, 1, 0),
                    .35 + .3 * (i % 2))
        B._oriented(b, m["iron"], (x + c * (r + .1), y, r + s * (r + .1)),
                    (2 * math.pi * r / rim * 1.06, width * .8, .7), (-s, 0, c), (0, 1, 0), .5)
    for i in range(8):
        a = 2 * math.pi * i / 8 + roll
        c, s = math.cos(a), math.sin(a)
        b.beam(m["oak"], (x, y, r), (x + c * (r - 1.6), y, r + s * (r - 1.6)), 1.5, 1.5, .55)
    b.log(m["iron"], (x, y - face * .5, r), (x, y + face * (width * .5 + 1.4), r), 2.3, 10, .4)


def straps(b, m, x, y, z, count=2):
    for i in range(count):
        b.box(m["iron"], (x, y, z + i * 3), (1.1, .8, 1.1), variation=.9)


def ram(b, m, roll, shift, strike):
    hx, hy = 38, 13
    for y in (-hy, hy):
        b.beam(m["oak"], (-hx - 3, y, 10), (hx + 3, y, 10), 4.4, 4.4)
        for x in (-hx + 3, 0, hx - 3):
            b.beam(m["oak"], (x, y, 11), (x, y, 27), 3.8, 3.8)
            b.box(m["iron"], (x, y + math.copysign(2.1, y), 12), (5, .8, 5), variation=.5)
        for x, lean in ((-hx + 5, 12), (2, 12)):
            b.beam(m["dark"], (x, y, 13), (x + lean, y, 26), 2.4, 2.4)
        for x in (-25, 25):
            wheel(b, m, x, y + math.copysign(6.4, y), 10.0, roll)
    for x in (-hx, 0, hx):
        b.beam(m["dark"], (x, -hy, 9), (x, hy, 9), 3.6, 3.6)
        b.beam(m["oak"], (x, -hy - 3, 27), (x, hy + 3, 27), 3.2, 3.2)
    # The roof: boards from eave to ridge, hides nailed over the front half, an iron ridge.
    eave, top, out, ends = 24.0, 44.0, hy + 4.5, hx + 7.0
    slope = math.hypot(out, top - eave)
    for face in (-1, 1):
        up = (0, -face * out, top - eave)
        count = 17
        step = 2 * ends / count
        for i in range(count):
            x = -ends + step * (i + .5)
            short = b.rng.uniform(-1.6, 1.0)
            mid = .5 - short / slope / 2
            at = (x, face * out * (1 - mid), eave + (top - eave) * mid)
            B._oriented(b, m["roof"], at, (step * .95, slope + short, 1.7), (1, 0, 0), up)
        for share in (.22, .74):
            at = (0, face * (out * (1 - share) + .8), eave + (top - eave) * share + 1.0)
            B._oriented(b, m["dark"], at, (2 * ends + 1, 2.2, 1.5), (1, 0, 0), up)
        for x, wide, share, tall in ((-30, 17, .5, .82), (-3, 15, .42, .66), (27, 13, .56, .6)):
            at = (x, face * (out * (1 - share) + 1.3), eave + (top - eave) * share + 1.5)
            B._oriented(b, m["hide"], at, (wide, slope * tall, .9), (1, face * .04, 0), up)
    b.beam(m["iron"], (-ends - 1, 0, top + .8), (ends + 1, 0, top + .8), 3.0, 2.0)
    for x in (-ends, ends):
        for face in (-1, 1):
            b.beam(m["oak"], (x, face * (out + 1), eave - .8), (x, 0, top + .4), 3.0, 3.0)
        b.beam(m["dark"], (x, -hy - 3, 29), (x, hy + 3, 29), 2.4, 2.4)
    b.box(m["red"], (-ends - 1.7, 0, 33), (.7, 9, 9), (math.pi / 4, 0, 0), .6)
    # The log under it, hung on ropes from the ridge.
    z = 18.0
    b.log(m["log"], (-46 + shift, 0, z), (36 + shift, 0, z), 5.4, 14, .5)
    for x in (-40, -31, 28):
        b.log(m["iron"], (x + shift, 0, z), (x + 2.6 + shift, 0, z), 5.9, 14, .5)
    b.log(m["iron"], (-51 + shift, 0, z), (-44 + shift, 0, z), 6.4, 12, .7)
    b.solid(m["iron"], [(-51 + shift, 5.6, z + 5.6), (-51 + shift, -5.6, z + 5.6),
                        (-51 + shift, -5.6, z - 5.6), (-51 + shift, 5.6, z - 5.6),
                        (-60 + shift, 0, z)],
            [(0, 1, 2, 3), (0, 4, 1), (1, 4, 2), (2, 4, 3), (3, 4, 0)], .8)
    for x in (-26, 0, 24):
        for face in (-1, 1):
            b.log(m["rope"], (x, face * 1.5, top - 4), (x + shift, face * 5.3, z), .8, 6)
        b.log(m["rope"], (x - 1.4 + shift, 0, z), (x + 1.4 + shift, 0, z), 6.0, 12)


def wreck(b, m):
    """What is left of a burnt ram: the frame on one side, a fallen roof, a loose wheel."""
    rng = b.rng
    b.beam(m["dark"], (-40, 9, 3), (30, 13, 4), 4.4, 4.4, .1)
    b.beam(m["dark"], (-28, -13, 2.4), (38, -9, 5), 4.4, 4.4, .1)
    b.log(m["log"], (-44, 0, 6), (34, -3, 5), 5.2, 12, .1)
    b.log(m["iron"], (-50, 0, 6), (-43, 0, 6), 6.0, 12, .4)
    for i in range(15):
        x, y = rng.uniform(-40, 40), rng.uniform(-18, 16)
        turn = rng.uniform(-.9, .9)
        B._oriented(b, m["roof"] if i % 3 else m["dark"], (x, y, rng.uniform(4, 13)),
                    (4.6, rng.uniform(13, 25), 1.6), (math.cos(turn), math.sin(turn), .2),
                    (-math.sin(turn), math.cos(turn), rng.uniform(-.3, .5)), rng.uniform(0, .4))
    b.beam(m["dark"], (14, 11, 2), (20, 8, 24), 3.6, 3.6, .1)
    b.beam(m["dark"], (-20, 13, 2), (-15, 12, 17), 3.6, 3.6, .1)
    wheel(b, m, 27, -17, 9.5, .3)
    with b.turned((-30, -18, 0), 1.2):
        wheel(b, m, -30, -18, 9.5, .1)


def catapult(b, m, roll, arm, thrown):
    """The painted catapult's frame: a wheeled bed, two braced posts, the winch and the arm."""
    hx, hy = 34, 13
    for y in (-hy, hy):
        b.beam(m["oak"], (-hx - 4, y, 13), (hx + 4, y, 13), 5.4, 5.4)
        b.beam(m["oak"], (-6, y, 14), (-6, y, 40), 5.0, 5.0)
        b.beam(m["oak"], (-28, y, 15), (-8, y, 38), 3.8, 3.8)
        b.beam(m["oak"], (20, y, 15), (-4, y, 38), 3.8, 3.8)
        out = math.copysign(1, y)
        b.box(m["iron"], (-6, y + out * 2.6, 38), (7, .9, 6), variation=.6)
        b.box(m["iron"], (-6, y + out * 2.8, 14), (7, .9, 6), variation=.6)
        for x in (-hx, hx):
            b.box(m["iron"], (x, y + out * 2.9, 13), (4, .9, 6), variation=.6)
        for x in (-23, 23):
            wheel(b, m, x, y + out * 6.4, 9.0, roll)
        b.log(m["iron"], (15, y + out * 2, 21), (15, y + out * 5, 21), 3.2, 10, .4)
        for i in range(4):
            a = math.pi * i / 4 + arm
            c, s = math.cos(a) * 8, math.sin(a) * 8
            b.log(m["oak"], (15 - c, y + out * 4, 21 - s), (15 + c, y + out * 4, 21 + s), .9, 6)
    for x in (-hx, -12, 8, hx):
        b.beam(m["dark"], (x, -hy, 13), (x, hy, 13), 4.2, 4.2)
    b.beam(m["oak"], (-6, -hy - 3, 40), (-6, hy + 3, 40), 5.4, 5.4)
    b.log(m["hide"], (-7.5, -hy + 3, 42), (-7.5, hy - 3, 42), 4.2, 10)
    b.log(m["rope"], (15, -hy + 2, 21), (15, hy - 2, 21), 5.0, 12)
    b.log(m["rope"], (-6, -hy + 1, 18), (-6, hy - 1, 18), 5.4, 12)
    # The arm turns about the rope bundle; angles run like the game's: -.22 low behind, up over.
    direction = (math.cos(arm), 0, -math.sin(arm))
    joint = (-6, 0, 18)
    at = lambda r: tuple(j + d * r for j, d in zip(joint, direction))  # noqa: E731
    b.beam(m["dark"], at(-6), at(41), 4.6, 4.6, .6)
    for r in (9, 24, 34):
        b.beam(m["rope"], at(r), at(r + 2.4), 5.4, 5.4)
    b.log(m["iron"], at(39), at(45), 6.4, 12, .5)
    if not thrown:
        B.ball(b, m["hide"], at(47), 5.0)
        b.log(m["rope"], at(36), (15, 0, 21), .8, 6)


def trebuchet(b, m, roll, arm, thrown):
    """A counterweight engine: tall braced towers, a long tapered beam, a box of stone."""
    hx, hy, top = 40, 15, 60
    joint = (-4, 0, top)
    for y in (-hy, hy):
        out = math.copysign(1, y)
        b.beam(m["oak"], (-hx - 3, y, 9), (hx + 3, y, 9), 5.2, 5.2)
        b.beam(m["oak"], (-26, y, 10), (-5, y, top + 1), 4.6, 4.6)
        b.beam(m["oak"], (19, y, 10), (-3, y, top + 1), 4.6, 4.6)
        b.beam(m["dark"], (-19, y, 30), (11, y, 30), 3.4, 3.4)
        b.beam(m["dark"], (-4, y, 11), (-4, y, 31), 3.4, 3.4)
        b.beam(m["dark"], (-4, y + out * 10, 9), (-4, y, 38), 3.2, 3.2)
        b.box(m["iron"], (-4, y + out * 2.5, top), (9, .9, 9), variation=.6)
        for x in (-hx + 6, hx - 6):
            wheel(b, m, x, y + out * 5.8, 7.5, roll)
        for x, z in ((-26, 12), (19, 12), (-hx, 9), (hx, 9)):
            b.box(m["iron"], (x, y + out * 2.8, z), (6, .8, 5), variation=.6)
        for i in range(4):
            a = math.pi * i / 4 + arm * 2
            c, s = math.cos(a) * 9, math.sin(a) * 9
            b.log(m["oak"], (30 - c, y + out * 4, 17 - s), (30 + c, y + out * 4, 17 + s), 1, 6)
    for x in (-hx, -14, 10, hx):
        b.beam(m["dark"], (x, -hy - 2, 9), (x, hy + 2, 9), 4.2, 4.2)
    b.log(m["iron"], (-4, -hy - 4, top), (-4, hy + 4, top), 2.6, 12)
    b.log(m["rope"], (30, -hy + 2, 17), (30, hy - 2, 17), 4.4, 12)
    d = (math.cos(arm), 0, -math.sin(arm))
    at = lambda r: tuple(j + k * r for j, k in zip(joint, d))  # noqa: E731
    b.beam(m["oak"], at(-19), at(24), 6.0, 6.0, .4)
    b.beam(m["oak"], at(20), at(58), 4.2, 4.2, .55)
    for r in (-12, 8, 19, 23, 40):
        b.beam(m["rope"], at(r), at(r + 2.2), 7.0 if r < 22 else 5.2, 7.0 if r < 22 else 5.2)
    b.beam(m["iron"], at(56), at(61), 2.4, 2.4, .7)
    # The box hangs plumb from the short end, whatever the beam does.
    x, _, z = at(-18)
    for y in (-8, 8):
        b.beam(m["iron"], (x, y, z + 2), (x, y, z - 10), 1.8, 1.8, .5)
    b.log(m["iron"], (x, -9, z), (x, 9, z), 1.8, 8)
    b.box(m["dark"], (x, 0, z - 17), (19, 18, 15), variation=.5)
    for y in (-9.4, 9.4):
        for dx in (-7, 7):
            b.box(m["iron"], (x + dx, y, z - 17), (2.2, .8, 15.6), variation=.6)
    for i in range(7):
        B.ball(b, m["stone"], (x + b.rng.uniform(-6, 6), b.rng.uniform(-6, 6), z - 9), 3.4)
    tip = at(60)
    if thrown:
        b.log(m["rope"], tip, (tip[0] - 9, 0, tip[2] + 9), .8, 6)
    else:
        pouch = (tip[0] - 22, 0, max(6.0, tip[2] - 2)) if arm > .3 else (
            tip[0] + 15 * math.cos(arm + .9), 0, tip[2] - 15 * math.sin(arm + .9))
        b.log(m["rope"], tip, (pouch[0], -2, pouch[2]), .7, 6)
        b.log(m["rope"], tip, (pouch[0], 2, pouch[2]), .7, 6)
        B.ball(b, m["stone"], pouch, 5.6)


def ballista(b, m, roll, draw, loosed):
    """A great crossbow on a wheeled bed; `draw` 0..1 bends the arms and brings the cord back."""
    hx, hy = 27, 10
    for y in (-hy, hy):
        out = math.copysign(1, y)
        b.beam(m["oak"], (-hx, y, 11), (hx + 5, y, 11), 4.6, 4.6)
        for x in (-17, 17):
            wheel(b, m, x, y + out * 5.8, 9.5, roll)
        b.beam(m["dark"], (-12, y, 12), (-6, y * .5, 27), 3.4, 3.4)
        b.beam(m["dark"], (14, y, 12), (6, y * .5, 27), 3.4, 3.4)
        b.box(m["iron"], (-hx, y + out * 2.5, 11), (4, .8, 5), variation=.6)
    for x in (-hx, 0, hx + 4):
        b.beam(m["dark"], (x, -hy, 11), (x, hy, 11), 3.8, 3.8)
    b.box(m["dark"], (0, 0, 24), (17, 9, 7), variation=.4)
    z = 31.0
    b.beam(m["oak"], (-35, 0, z), (35, 0, z), 7.0, 5.5, .45)
    b.beam(m["iron"], (-33, 0, z + 3), (30, 0, z + 3), 2.2, 1.0, .7)
    for x in (-30, -8, 16):
        b.box(m["iron"], (x, 0, z), (2.6, 8.0, 6.6), variation=.6)
    # Springs in an iron frame, then two arms swept back as the cord is drawn.
    for face in (-1, 1):
        b.log(m["rope"], (-24, face * 9, z - 8), (-24, face * 9, z + 8), 3.6, 12)
        for up in (-8, 8):
            b.box(m["iron"], (-24, face * 9, z + up), (9, 8.6, 1.8), variation=.6)
    for up in (-8, 8):
        b.beam(m["oak"], (-24, -14, z + up), (-24, 14, z + up), 3.6, 3.0)
    ends = []
    for face in (-1, 1):
        sweep = -.18 + .75 * draw
        mid = (-24 + 13 * math.sin(sweep), face * (9 + 13 * math.cos(sweep)), z)
        end = (mid[0] + 15 * math.sin(sweep + .3), mid[1] + face * 15 * math.cos(sweep + .3), z)
        b.beam(m["oak"], (-24, face * 9, z), mid, 4.0, 4.0, .6)
        b.beam(m["oak"], mid, end, 3.0, 3.0, .6)
        b.beam(m["iron"], end, (end[0], end[1] + face * 1.6, z), 3.6, 3.6, .7)
        ends.append(end)
    cord = (-20 + 42 * draw, 0, z + 4)
    for end in ends:
        b.log(m["rope"], end, cord, .75, 6)
    b.box(m["iron"], (cord[0] + 2, 0, z + 4), (5, 5, 3), variation=.7)
    b.log(m["rope"], (cord[0] + 3, 0, z + 3.4), (31, 0, z + 1), .7, 6)
    b.log(m["dark"], (31, -8, z), (31, 8, z), 2.6, 10)
    for face in (-1, 1):
        for i in range(2):
            a = math.pi * i / 2 + draw * 5
            c, s = math.cos(a) * 6.5, math.sin(a) * 6.5
            b.log(m["oak"], (31 - c, face * 8.5, z - s), (31 + c, face * 8.5, z + s), .9, 6)
    if draw > .3 and not loosed:
        head = cord[0] - 44
        b.log(m["log"], (cord[0], 0, z + 5), (head, 0, z + 5), 1.5, 8, .7)
        spear(b, m["iron"], head, z + 5, 9, 3.2)
        for turn in range(3):
            a = turn * 2 * math.pi / 3 + .5
            b.beam(m["red"], (cord[0] - 1, math.cos(a) * 1.6, z + 5 + math.sin(a) * 1.6),
                   (cord[0] - 9, math.cos(a) * 1.6, z + 5 + math.sin(a) * 1.6), .8, 3.4)


def spear(b, mat, x, z, length, half, y=0.0):
    b.solid(mat, [(x, y + half, z), (x, y, z + half * .7), (x, y - half, z), (x, y, z - half * .7),
                  (x - length, y, z), (x + length * .25, y, z)],
            [(0, 1, 4), (1, 2, 4), (2, 3, 4), (3, 0, 4), (1, 0, 5), (2, 1, 5), (3, 2, 5),
             (0, 3, 5)], .8)


def bombard(b, m, roll, recoil, fired):
    """A hooped bronze gun in a timber cradle; `recoil` px throws the piece back."""
    hx, hy = 28, 12
    for y in (-hy, hy):
        out = math.copysign(1, y)
        b.beam(m["oak"], (-hx, y, 13), (hx + 12, y, 9), 6.4, 8.0)
        b.beam(m["dark"], (-20, y, 18), (16, y, 17), 5.0, 6.0)
        for x in (-24, -4, 16, 34):
            b.box(m["iron"], (x, y + out * 3.4, 13 - max(0, x) * .1), (3, .9, 9), variation=.6)
        wheel(b, m, -9, y + out * 7.4, 14.0, roll, 4.6)
        wheel(b, m, 25, y + out * 6.6, 8.5, roll * 1.6, 3.8)
    for x in (-hx + 2, 6, hx + 9):
        b.beam(m["dark"], (x, -hy, 12), (x, hy, 12), 5.0, 5.0)
    tilt = .16 - .05 * recoil / 9
    d = (-math.cos(tilt), 0, math.sin(tilt))
    base = (22 + recoil, 0, 21)
    at = lambda r: tuple(j + k * r for j, k in zip(base, d))  # noqa: E731
    b.log(m["bronze"], at(0), at(22), 8.8, 18, .4)
    b.log(m["bronze"], at(21), at(66), 7.2, 18, .55)
    b.log(m["bronze"], at(64), at(72), 9.4, 18, .7)
    b.log(m["void"], at(71.6), at(72.3), 6.2, 16, .5)
    B.ball(b, m["bronze"], at(-2), 6.4)
    B.ball(b, m["bronze"], at(-9), 2.8)
    for r in (2, 20, 34, 48, 62):
        b.log(m["iron"], at(r), at(r + 3), 10.0 if r < 21 else 8.6, 18, .6)
    b.log(m["iron"], (0 + recoil, -hy - 1, 23), (0 + recoil, hy + 1, 23), 3.0, 10, .5)
    for i, x in enumerate((36, 41, 46)):
        B.ball(b, m["iron"], (x - 2, (-5, 5, 0)[i], 16), 3.6)
    if not fired:
        x, _, z = at(4)
        b.log(m["rope"], (x, 0, z + 8), (x + 3, -3, z + 13), .8, 6)


def tower(b, m, roll, bridge, great):
    """A belfry: braced storeys behind boards and wet hides, a drawbridge on its face.
    `bridge` 0 (shut) .. 1 (down on the wall)."""
    half, floor, sill = 21.0, 10.0, 76.0
    top = 104.0
    b.box(m["void"], (0, 0, (floor + top) / 2), (2 * half - 5, 2 * half - 5, top - floor - 4))
    for y in (-half, half):
        out = math.copysign(1, y)
        b.beam(m["oak"], (-half - 6, y, 9), (half + 6, y, 9), 6.0, 6.0)
        for x in (-15, 15):
            wheel(b, m, x, y + out * 6.4, 10.5, roll, 4.4)
    for x in (-half, half):
        b.beam(m["dark"], (x, -half - 2, 9), (x, half + 2, 9), 6.0, 6.0)
        for y in (-half, half):
            b.beam(m["oak"], (x * 1.06, y * 1.06, 10), (x * .92, y * .92, top + 5), 5.0, 5.0)
    levels = (floor + 8, 45, sill, top)
    for side in range(4):
        with b.turned((0, 0, 0), side * math.pi / 2):  # the face at -y, carried round
            shrink = lambda z: half * (1.06 - .14 * (z - 10) / (top - 5))  # noqa: E731
            front = side == 3
            for low, high in zip(levels, levels[1:]):
                if front and low == sill:
                    continue
                count = 9
                for i in range(count):
                    w = 2 * shrink(low) / count
                    x = -shrink(low) + w * (i + .5)
                    lift = b.rng.uniform(-1, 1)
                    b.beam(m["roof"], (x, -shrink(low) - .8, low + lift),
                           (x * .95, -shrink(high) - .8, high - 1 + lift), w * .94, 1.6)
            for z in levels:
                w = shrink(z)
                b.beam(m["oak"], (-w - 2, -w - 1.6, z), (w + 2, -w - 1.6, z), 3.6, 3.6)
                for x in (-w, w):
                    b.box(m["iron"], (x, -w - 3.4, z), (5, .8, 5), variation=.6)
            if not front:
                w = shrink(60)
                b.beam(m["dark"], (-w + 2, -w - 2.4, 47), (w - 2, -w - 1.2, 74), 2.8, 2.2)
                b.beam(m["dark"], (w - 2, -w - 2.4, 47), (-w + 2, -w - 1.2, 74), 2.8, 2.2)
                b.box(m["void"], (0, -shrink(92) - 1.8, 91), (5, .8, 13), variation=.3)
            for x, z, wide, tall in ((-8, 29, 16, 22), (9, 27, 13, 19)):
                w = shrink(z)
                b.box(m["hide"], (x, -w - 2.4, z), (wide, 1.0, tall), (0, b.rng.uniform(-.06, .06), 0))
            for i in range(4):  # battlements
                w = shrink(top)
                b.box(m["oak"], (-w + (i + .5) * w / 2, -w - 1, top + 6), (w * .34, 2.2, 10))
            if great:
                for z in (38, 68):
                    w = shrink(z)
                    b.box(m["iron"], (0, -w - 3.2, z), (2 * w + 2, .9, 5), variation=.7)
    b.box(m["planks"], (0, 0, top + 1), (2 * half - 2, 2 * half - 2, 2))
    # The bridge, hinged at the sill of the front face, two chains to the posts.
    a = math.pi / 2 * (1 - bridge) - .16 * bridge
    w = 14.0
    hinge = (-half - 2.4, 0, sill + 1)
    d = (-math.cos(a), 0, math.sin(a))
    size = 27.0
    for i in range(6):
        y = -w + 2 * w * (i + .5) / 6
        B._oriented(b, m["roof"], (hinge[0] + d[0] * size / 2, y, hinge[2] + d[2] * size / 2),
                    (size, 2 * w / 6 * .96, 2.0), d, (0, 1, 0))
    for r in (5, 21):
        mid = [h + k * r for h, k in zip(hinge, d)]
        b.beam(m["iron"], (mid[0], -w, mid[2]), (mid[0], w, mid[2]), 2.4, 3.0, .6)
    end = [h + k * (size - 2) for h, k in zip(hinge, d)]
    for y in (-w, w):
        b.log(m["iron"], (end[0], y, end[2]), (-half + 1, y * 1.1, top - 1), .8, 6, .7)
    pole = top + (42 if great else 30)
    b.log(m["dark"], (12, 8, top), (12, 8, pole), 1.2, 7)
    b.solid(m["red"], [(12, 8, pole - 1), (12, 8, pole - 13), (34, 5, pole - 9), (31, 7, pole - 5),
                       (12, 9, pole - 1), (12, 9, pole - 13), (34, 6, pole - 9), (31, 8, pole - 5)],
            [(0, 1, 2, 3), (4, 7, 6, 5), (0, 3, 7, 4), (3, 2, 6, 7), (2, 1, 5, 6), (1, 0, 4, 5)], .6)


def ogre_ram(b, m, roll, shift, strike):
    """The ram of the ogres: larger, plated, with a horned iron head and spikes on the ridge."""
    ram(b, m, roll, shift, strike)
    for x in range(-42, 43, 12):
        spike(b, m["iron"], (x, 0, 45), (x, 0, 56), 2.2)
    for face in (-1, 1):
        a = (-50 + shift, face * 4, 20)
        c = (-55 + shift, face * 13, 24)
        b.beam(m["bone"], a, c, 4.2, 4.2, .6)
        spike(b, m["bone"], c, (-66 + shift, face * 14, 32), 2.4)


def spike(b, mat, a, tip, r):
    b.solid(mat, [(a[0] - r, a[1] - r, a[2]), (a[0] + r, a[1] - r, a[2]),
                  (a[0] + r, a[1] + r, a[2]), (a[0] - r, a[1] + r, a[2]), tip],
            [(3, 2, 1, 0), (0, 1, 4), (1, 2, 4), (2, 3, 4), (3, 0, 4)], .7)


STEP = [i / (SWING - 1) for i in range(SWING)]
# Name: builder, strike poses, cell of the side view, cell of the front and back views, scale.
# The last pose is the one after the blow or the shot (empty sling, loosed cord).
ENGINES = {
    "ram": (ram, SHIFTS, (166, 100, 32), (84, 126, 48), 1.0),
    "ogre_ram": (ogre_ram, SHIFTS, (210, 126, 40), (108, 154, 60), 1.22),
    "catapult": (catapult, ARMS, (128, 108, 32), (84, 126, 40), 1.0),
    "trebuchet": (trebuchet, [.95 - 2.75 * s for s in STEP], (164, 146, 34), (92, 158, 44), 1.0),
    "ballista": (ballista, [i / 6 for i in range(7)] + [0.0], (116, 92, 30), (100, 100, 36), 1.0),
    "bombard": (bombard, [0, 9, 8, 6.5, 5, 3.4, 1.8, .6], (128, 86, 32), (84, 104, 42), 1.0),
    "siege_tower": (partial(tower, great=False), STEP, (120, 148, 32), (90, 156, 38), 1.0),
    "great_tower": (partial(tower, great=True), STEP, (160, 196, 42), (120, 206, 50), 1.33),
}
WRECK = {"side": (150, 100, 32), "front": (84, 126, 48), "back": (84, 126, 48)}


def cell_of(name, view):
    if name == "wreck":
        return WRECK[view]
    return ENGINES[name][2 if view == "side" else 3]


def frames(name):
    if name == "wreck":
        return [(0, 0, 0)]
    poses = ENGINES[name][1]
    rest = 0.0 if name.endswith("ram") else poses[0]
    shut = [(math.pi / 4 * i / ROLL, rest, False) for i in range(ROLL)]
    strike = [(0.0, p, i == SWING - 1) for i, p in enumerate(poses)]
    if name not in ("catapult", "trebuchet"):
        return shut + strike
    # The empty arm on its way back down to be loaded.
    return shut + strike + [(0.0, poses[0] + (poses[-1] - poses[0]) * k, True)
                            for k in (.8, .55, .3, .06)]


def bake(name, view, out, samples, draft):
    poses = frames(name)
    if draft:
        poses = [poses[0], poses[len(poses) * 2 // 3], poses[-1]][:len(poses)]
    width, height, foot = cell_of(name, view)
    # Cells are baked apart, so that no engine throws its shadow into the next picture.
    apart = width + 2 * GUTTER
    st = stage.Stage(len(poses), 1, apart, height, foot, density=DENSITY, samples=samples)
    paint._cache.clear()
    m = materials()
    for i, (roll, pose, late) in enumerate(poses):
        b = B.Builder(seed=11, offset=st.cell(i))
        scale = 1.0 if name == "wreck" else ENGINES[name][4]
        with b.scaled((0, 0, 0), scale), b.turned((0, 0, 0), VIEWS[view]):
            if name == "wreck":
                wreck(b, m)
            elif name.endswith("_tower"):
                ENGINES[name][0](b, m, roll, pose)
            else:
                ENGINES[name][0](b, m, roll, pose, late)
        b.finish(st.inked, soft=st.soft)
    raw = out / f"{name}_{view}_raw.png"
    st.bake(raw)
    sheet = out / f"{name}_{view}.png"
    look.finish(raw, sheet, (round(apart * DENSITY), round(height * DENSITY)), 1.25, 1.12)
    raw.unlink()
    crop(sheet, len(poses), round(width * DENSITY), round(GUTTER * DENSITY))


def crop(path, count, width, gutter, fade=24):
    """Cuts the gutters off; a shadow that reaches the new border fades out before it."""
    import numpy as np
    full = look.load(path)
    step = width + 2 * gutter
    cells = [full[:, i * step + gutter:i * step + gutter + width].copy() for i in range(count)]
    rows = 2 if count > 1 else 1  # a texture stays under 4096 px
    x = np.arange(width)
    edge = np.clip(np.minimum(x, width - 1 - x) / fade, 0, 1)
    for cell in cells:
        alpha = cell[..., 3]
        cell[..., 3] = np.where(alpha < .75, alpha * edge, alpha)
    half = count // rows
    look.save(np.concatenate([np.concatenate(cells[i * half:(i + 1) * half], axis=1)
                              for i in range(rows)]), path)


def shots(out, samples):
    """Missiles of the engines, eight steps of a turn each: rows stone, boulder, ball, bolt."""
    size, count = 32, 8
    st = stage.Stage(count, 4, size, size, size / 2, density=4, samples=samples)
    paint._cache.clear()
    m = materials()
    for row in range(4):
        for i in range(count):
            b = B.Builder(seed=5 + row, offset=st.cell(row * count + i), bevel=0 if row == 2 else .5)
            a = 2 * math.pi * i / count
            if row < 2:
                boulder(b, m, a, 9.0 if row == 0 else 12.0, row == 1)
            elif row == 2:
                cannonball(b, m, a, 8.5)
            else:
                b.log(m["log"], (-14, 0, 0), (7, 0, 0), 1.3, 9, .7)
                spear(b, m["iron"], 6, 0, -9, 3.0)
                for turn in range(3):
                    t = turn * 2 * math.pi / 3 + a / 3
                    y, z = math.cos(t) * 2.4, math.sin(t) * 2.4
                    b.beam(m["red"], (-14.5, y, z), (-7, y * .8, z * .8), .8, 3.4)
                for x in (-5, 4):
                    b.log(m["iron"], (x, 0, 0), (x + 1.4, 0, 0), 1.8, 9)
            b.finish(st.inked)
    # Missiles fly: nothing to stand on.
    for ground in st.catchers:
        ground.location.z -= 400
    raw = out / "shots_raw.png"
    st.bake(raw, shadow=0.0)
    look.finish(raw, out / "shots.png", (size * 4, size * 4), 1.3, 1.1)
    raw.unlink()


def boulder(b, m, spin, r, roped):
    """A quarried stone: a ball cut by random planes, turning about the axis of the camera."""
    rng = b.rng
    import bmesh
    from mathutils import Matrix, Vector
    bm, layer, _ = b._bm(m["stone"])
    made = bmesh.ops.create_icosphere(bm, subdivisions=3, radius=r)["verts"]
    for _ in range(14):
        n = Vector([rng.gauss(0, 1) for _ in range(3)]).normalized()
        cut = r * rng.uniform(.74, .9)
        for v in made:
            over = v.co.dot(n) - cut
            if over > 0:
                v.co -= n * over
    turn = Matrix.Rotation(spin, 3, 'Y')
    for v in made:
        v.co = turn @ v.co
    b._tag(made, layer, .7)
    if roped:
        for tilt in (0, math.pi / 2):
            for k in range(14):
                p = [2 * math.pi * (k + d) / 14 for d in (0, 1.05)]
                q = [turn @ Vector((math.cos(t) * r * .92 * math.cos(tilt), -math.sin(t) * r * .92,
                                    math.cos(t) * r * .92 * math.sin(tilt))) for t in p]
                b.beam(m["rope"], q[0], q[1], 1.5, 1.5)


def cannonball(b, m, spin, r):
    """Cast iron: a smooth ball with a few shallow pits that show it turning."""
    import bmesh
    from mathutils import Matrix, Vector
    bm, layer, _ = b._bm(m["iron"])
    made = bmesh.ops.create_icosphere(bm, subdivisions=4, radius=r)["verts"]
    pits = [Vector([b.rng.gauss(0, 1) for _ in range(3)]).normalized() for _ in range(9)]
    turn = Matrix.Rotation(spin, 3, 'Y')
    for v in made:
        n = v.co.normalized()
        deep = max(max(0.0, (n.dot(p) - .93) / .07) for p in pits)
        v.co = turn @ (v.co * (1 - .13 * min(1.0, deep)))
    b._tag(made, layer, .6)


def ladder(out, samples):
    """The scaling ladder, upright: the game leans it (SiegeView._ladder)."""
    st = stage.Stage(1, 1, 26, 100, 4, density=4, samples=samples)
    paint._cache.clear()
    m = materials()
    b = B.Builder(seed=3, offset=st.cell(0))
    tall = 122.0
    for x in (-7, 7):
        b.beam(m["oak"], (x, 0, 0), (x * .9, 0, tall), 2.6, 2.6)
        b.beam(m["iron"], (x * .9, 0, tall - 1), (x * .9, -4, tall + 4), 1.8, 1.8, .7)
    for i in range(12):
        z = 7 + i * 9.6
        b.log(m["dark"], (-9, -.6, z), (9, -.6, z), 1.3, 7)
        for x in (-6.8, 6.8):
            b.box(m["rope"], (x, -1.2, z), (3.4, 1.8, 2.6))
    b.finish(st.inked)
    for ground in st.catchers:
        ground.location.z -= 400
    raw = out / "ladder_raw.png"
    st.bake(raw, shadow=0.0)
    look.finish(raw, out / "ladder.png", None, 1.25, 1.12)
    raw.unlink()
    whole = look.load(out / "ladder.png")
    ys, xs = (whole[..., 3] > .05).nonzero()
    look.save(whole[ys.min():ys.max() + 1, xs.min():xs.max() + 1], out / "ladder.png")


def main():
    args = dict(a[2:].split("=", 1) if "=" in a else (a[2:], "1") for a in sys.argv[1:]
                if a.startswith("--"))
    out = Path(args.get("out", "/tmp/engines"))
    out.mkdir(parents=True, exist_ok=True)
    samples = int(args.get("samples", 40))
    for name in args.get("only", ",".join([*ENGINES, "wreck", "shots", "ladder"])).split(","):
        if name in ("shots", "ladder"):
            {"shots": shots, "ladder": ladder}[name](out, samples)
            continue
        for view in args.get("views", "side,front,back").split(","):
            bake(name, view, out, samples, "draft" in args)


if __name__ == "__main__":
    main()
