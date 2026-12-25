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
from bd import look, real, stage  # noqa: E402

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
    """The colours of the painted buildings: honey oak, tanned hides, bright worn iron and brass
    (up to 0.37 the timber was near black and the engines read as one dark lump)."""
    return {
        "oak": real.wood("oak", "553b21", "b18a56", .14, .8, .6),
        "dark": real.wood("dark", "38261a", "775539", .1, .8, .6),
        "roof": real.wood("roof", "4a3522", "9f7d51", .22, 1.0, .6),
        "planks": real.wood("planks", "553c24", "ad8857", .16, .8, .6),
        "log": real.wood("log", "46301c", "936b42", .12, 1.1, .6),
        "cut": real.wood("cut", "93703f", "dcb878", .04, .5, .5),
        "char": real.wood("char", "3a271a", "7d5a38", .1, 1.1, .8, .7),
        "hide": real.hide("hide", "58381f", "b28a5a", .25),
        "ox": real.hide("ox", "62533f", "b8a57f", .2),
        "iron": real.iron("iron", "7d7e80", .1, .8, .3),
        "gun": real.iron("gun", "6a6c71", .05, .6, .2),
        "bronze": real.iron("bronze", "b98a34", .0, .8, .2),
        "rope": real.rope("rope", "6b5531", "d2b57c"),
        "stone": real.stone("stone", "6a6458", "bdb5a2"),
        "bone": real.stone("bone", "9a8967", "ead9b4"),
        "void": real.plain("void", "0f0b08"),
        "red": real.hide("cloth", "7a1a18", "c0352b", 0.0),
        "cream": real.hide("cream", "a58d62", "ecd9ae", 0.0),
        "feather": real.plain("feather", "e4dcc6"),
    }


def ball(b, mat, center, r):
    """A rough stone or shot: never a perfect ball."""
    lump = .05 if mat.name in ("iron", "gun") else .2
    import bmesh
    from mathutils import Vector, noise
    bm, layer, _ = b._bm(mat)
    made = bmesh.ops.create_icosphere(bm, subdivisions=3, radius=r)["verts"]
    seed = Vector([b.rng.uniform(0, 90) for _ in range(3)])
    for v in made:
        n = v.co.normalized()
        v.co = v.co * (1 + lump * noise.noise(seed + n * 1.3)) + Vector(center)
    b._tag(made, layer, None)


def wheel(b, m, x, y, r, roll, width=3.6):
    """A cart wheel in the plane of travel: elm rim, iron tyre with nails, turned hub."""
    face = 1 if y > 0 else -1
    at = (x, y, r)
    deep = max(2.4, r * .2)
    b.hoop(m["oak"], at, r - deep - .5, r - .5, width, roll)
    b.hoop(m["iron"], at, r - .7, r + .1, width * 1.02, roll)
    for i in range(8):
        a = 2 * math.pi * i / 8 + roll
        c, s = math.cos(a), math.sin(a)
        b.beam(m["oak"], (x + c * r * .16, y, r + s * r * .16),
               (x + c * (r - deep), y, r + s * (r - deep)), max(1.3, r * .13), max(1.5, r * .16))
        a += math.pi / 8  # where two felloes meet: a strap and two nails
        c, s = math.cos(a), math.sin(a)
        for side in (-1, 1):
            mid = (x + c * (r - deep / 2 - .5), y + side * (width / 2), r + s * (r - deep / 2 - .5))
            b.plate(m["iron"], mid, (deep * .8, r * .2), (c, 0, s), (-s * -side, 0, c * -side), 2,
                    .35)
    hub = max(2.2, r * .24)
    out = width * .5 + 1.8
    b.turned_piece(m["dark"], (x, y - face * width * .7, r), (x, y + face * out, r),
                   [(0, hub), (width * .9, hub * 1.08), (width * .7 + out - .4, hub * .8),
                    (width * .7 + out, hub * .55)], 20)
    for d in (.35, 1.0):
        near = y + face * (out * d - .9)
        b.log(m["iron"], (x, near, r), (x, near + face * .8, r), hub * (1.12 - .22 * d), 20)
    b.log(m["iron"], (x, y + face * out, r), (x, y + face * (out + 1.1), r), hub * .4, 10)


def arrow(b, m, at, out, length=11.0):
    """A shaft that stuck in the engine on its way."""
    from mathutils import Vector
    a, d = Vector(at), Vector(out).normalized()
    end = a + d * length
    b.log(m["cut"], a, end, .28, 6)
    for k in (0, 1):
        side = d.cross(Vector((k, 1 - k, .3))).normalized()
        b.block(m["feather"], end - d * 1.6, (2.8, 1.5, .12), d, side)


def push_bar(b, m, x, reach, half, z0=11.0):
    """Two shafts and a crossbar behind an engine: its crew pushes there
    (SiegeEngineArt.REAR holds the same distance)."""
    for y in (-half * .72, half * .72):
        b.beam(m["oak"], (x - 6, y, z0), (reach - .5, y, 26.5), 2.2, 2.4)
        b.coil(m["rope"], (x - 1.5, y, z0 + 2.2), (x + 1.5, y, z0 + 2.9), 1.8, 3, .5)
    b.trunk(m["cut"], (reach, -half - 3, 27), (reach, half + 3, 27), 1.35, 1.2, 12, .06)


def straps(b, m, x, y, z, count=2):
    for i in range(count):
        b.box(m["iron"], (x, y, z + i * 3), (1.1, .8, 1.1), variation=.9)


def ram(b, m, roll, shift, strike):
    """A covered ram: a wheeled frame, a roof of split boards under wet hides, a tree trunk
    with a forged head that swings on ropes."""
    hx, hy = 38, 13
    for y in (-hy, hy):
        out = math.copysign(1, y)
        b.beam(m["oak"], (-hx - 4, y, 10.5), (hx + 5, y, 10.5), 5.2, 5.6)
        for x in (-hx + 4, 0, hx - 4):
            b.beam(m["oak"], (x, y, 12), (x, y * .96, 28), 4.2, 4.2)
            b.plate(m["iron"], (x, y + out * 2.8, 11), (5.6, 5.2), (-out, 0, 0), (0, 0, 1), 3)
        for x, lean in ((-hx + 7, 12), (4, 12)):
            b.beam(m["dark"], (x, y, 13), (x + lean, y, 27), 2.6, 2.6)
        for x in (-25, 25):
            wheel(b, m, x, y + out * 6.6, 10.4, roll, 4.0)
    for x in (-hx, 0, hx):
        b.beam(m["dark"], (x, -hy - 1, 9.5), (x, hy + 1, 9.5), 4.2, 4.2)
        b.beam(m["oak"], (x, -hy - 4, 28), (x, hy + 4, 28), 3.8, 3.8)
    push_bar(b, m, hx, 52, hy)
    west, east = -37.0, 45.0
    eave, top, out = 25.0, 45.0, hy + 5.0
    slope = math.hypot(out, top - eave)
    for face in (-1, 1):
        up = (0, -face * out / slope, (top - eave) / slope)
        normal = (0, face * (top - eave) / slope, out / slope)
        on = lambda x, s, lift=0.0: (x, face * out * (1 - s) + normal[1] * lift,  # noqa: E731,B023
                                     eave + (top - eave) * s + normal[2] * lift)  # noqa: B023
        x = west
        while x < east - 1:  # split boards, two courses, some sprung or short
            wide = b.rng.uniform(4.0, 6.4)
            wide = min(wide, east - x)
            for low, high, lift in ((-.06, .56, 1.6), (.46, 1.02, .5)):
                low += b.rng.uniform(-.07, .03)
                mid = (low + high) / 2
                turn = b.rng.uniform(-.035, .035)
                b.block(m["roof"], on(x + wide / 2, mid, lift + b.rng.uniform(-.25, .5)),
                        (wide * .95, slope * (high - low), 1.2),
                        (1, up[1] * turn, up[2] * turn), up)
            x += wide
        for x, s, wide, tall in ((-26, .46, 24, .98), (18, .52, 27, 1.02), (-3, .36, 20, .74),
                                 (37, .32, 15, .6)):
            b.hide(m["ox" if x in (18, -26) and face * x > 0 else "hide"], on(x, s, 2.2), (face * -1, 0, 0), up, normal, wide, slope * tall)
        for x, s in ((-20, .3), (12, .62), (24, .4), (-31, .7)):
            tilt = b.rng.uniform(-.5, .1)
            arrow(b, m, on(x, s, 1.5), (tilt - .5, normal[1] * .8, normal[2] * 1.1),
                  b.rng.uniform(8, 11))
        valance(b, m, lambda x: on(x, .03, 4.4), west + 2, east - 2, 8.2, 7.6,  # noqa: B023
                (0, face, 0))
        for x in (west + 1, 4, east - 12):  # battens and the ropes that hold the hides
            b.rope(m["rope"], on(x + 6, -.02, 3.2), on(x + 7, 1.0, 3.0), .5)
    b.trunk(m["dark"], (west - 3, 0, top + 1.6), (east + 3, 0, top + 1.6), 2.5, 2.2, 12, .1)
    for x in (west + 4, -8, 18, east - 4):
        b.coil(m["rope"], (x - 1.5, 0, top + 1.6), (x + 1.5, 0, top + 1.6), 2.9, 4, .55)
    for x in (west, east):
        for face in (-1, 1):
            b.beam(m["oak"], (x, face * (out + 1), eave - 1), (x, 0, top + 1), 3.4, 3.4)
    # The log under it, hung on ropes from the ridge.
    z = 18.5
    b.trunk(m["log"], (-50 + shift, 0, z), (40 + shift, 0, z), 6.0, 5.0, 24, .09)
    b.log(m["cut"], (39.6 + shift, 0, z), (40.6 + shift, 0, z), 4.6, 20)
    for x in (-46, -40, -33, 32):
        b.log(m["iron"], (x + shift, 0, z), (x + 2.4 + shift, 0, z), 6.7 if x < 0 else 5.8, 26)
    ram_head(b, m, -49 + shift, z)
    for x in (-24, 0, 24):
        for face in (-1, 1):
            b.rope(m["rope"], (x, face * 2, top - 3), (x + shift, face * 5.6, z), .85, .3)
        b.coil(m["rope"], (x - 2.4 + shift, 0, z), (x + 2.4 + shift, 0, z), 6.2, 4, .85)


def valance(b, m, point, start, end, wide, tall, out, along=(1, 0, 0)):
    """A cut cloth trim in the army's two colours along an edge: `point` gives its place.
    One band of clear colour, so an engine is no longer a single brown shape from afar."""
    count = max(2, round((end - start) / wide))
    step = (end - start) / count
    for i in range(count):
        x, y, z = point(start + step * (i + .5))
        w = step * .5
        long = tall * (1.0 if i % 2 else .86)
        side = [k * w for k in along]
        front = [k * .7 for k in out]
        outline = [(-1, 0), (1, 0), (1, -.62), (0, -1), (-1, -.62)]
        near = [(x + side[0] * u + front[0], y + side[1] * u + front[1], z + long * v)
                for u, v in outline]
        far = [(px - 2 * front[0], py - 2 * front[1], pz) for px, py, pz in near]
        faces = [(0, 1, 2, 3, 4), (9, 8, 7, 6, 5)]
        faces += [(k, k + 5, (k + 1) % 5 + 5, (k + 1) % 5) for k in range(5)]
        b.solid(m["red" if i % 2 else "cream"], near + far, faces, .5 + .3 * (i % 3) / 2)


def shield(b, m, x, y, z, r, out=(0, -1, 0)):
    """A round painted shield hung on an engine's side: field, rim and boss."""
    at = lambda d: (x + out[0] * d, y + out[1] * d, z + out[2] * d)  # noqa: E731
    b.log(m["iron"], at(0), at(1.0), r, 28)
    b.log(m["red"], at(.4), at(1.5), r * .87, 28)
    # A cross, not rings: two ringed shields side by side look like a pair of eyes.
    aside = (-out[1], out[0], 0)
    x0, y0, z0 = at(1.4)
    b.box(m["cream"], (x0, y0, z0), (r * .38, .9, r * 1.6) if out[0] == 0 else
          (.9, r * .38, r * 1.6))
    a, c = [tuple(o + k * d for o, k in zip((x0, y0, z0), aside)) for d in (-r * .8, r * .8)]
    b.beam(m["cream"], a, c, r * .38, .9)
    b.log(m["bronze"], at(1.2), at(2.7), r * .26, 16)


def ram_head(b, m, x, z):
    """Forged in one piece on the end of the trunk: a blunt brow and two curled horns."""
    b.turned_piece(m["iron"], (x + 2, 0, z), (x - 12, 0, z),
                   [(0, 6.9), (4, 7.1), (6, 6.4), (9.5, 5.6), (12.5, 4.4), (14, 2.6)], 30)
    for face in (-1, 1):
        points, radii = [], []
        for i in range(12):
            a = 2.0 - i * .47
            r = 5.2 - i * .3
            points.append((x + 1 - math.cos(a) * r, face * (5.4 + i * .24), z + 1 + math.sin(a) * r))
            radii.append(2.0 - i * .14)
        b.path(m["iron"], points, radii)
        b.rivet(m["iron"], (x - 8.5, face * 4.6, z + 2.6), .8)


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
        b.block(m["roof"] if i % 3 else m["dark"], (x, y, rng.uniform(4, 13)),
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
        b.box(m["iron"], (-6, y + out * 2.6, 37), (7, .9, 4), variation=.6)
        shield(b, m, -6, y + out * 2.8, 27, 5.6, (0, out, 0))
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
    push_bar(b, m, hx, 48, hy, 13.0)
    b.log(m["red"], (-7.5, -hy + 3, 42), (-7.5, hy - 3, 42), 4.4, 14)
    b.log(m["dark"], (15, -hy + 1, 21), (15, hy - 1, 21), 3.6, 16)
    b.coil(m["rope"], (15, -hy + 4, 21), (15, hy - 4, 21), 4.3, 9, .95)
    b.coil(m["rope"], (-6, -hy + 2, 18), (-6, hy - 2, 18), 4.8, 11, 1.1)
    # The arm turns about the rope bundle; angles run like the game's: -.22 low behind, up over.
    direction = (math.cos(arm), 0, -math.sin(arm))
    joint = (-6, 0, 18)
    at = lambda r: tuple(j + d * r for j, d in zip(joint, direction))  # noqa: E731
    b.beam(m["dark"], at(-6), at(41), 4.6, 4.6, .6)
    for r in (9, 24, 34):
        b.beam(m["rope"], at(r), at(r + 2.4), 5.4, 5.4)
    b.log(m["iron"], at(39), at(45), 6.4, 12, .5)
    if not thrown:
        ball(b, m["stone"], at(47), 5.0)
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
    push_bar(b, m, hx, 53, hy, 10.0)
    b.log(m["dark"], (30, -hy + 1, 17), (30, hy - 1, 17), 3.4, 16)
    b.coil(m["rope"], (30, -hy + 4, 17), (30, hy - 4, 17), 4.0, 11, .9)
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
    b.box(m["planks"], (x, 0, z - 17), (19, 18, 15), variation=.5)
    for y in (-9.3, 9.3):
        shield(b, m, x, y, z - 17, 5.4, (0, math.copysign(1, y), 0))
    for y in (-9.4, 9.4):
        for dx in (-7, 7):
            b.box(m["iron"], (x + dx * 1.15, y, z - 17), (2.2, .8, 15.6), variation=.6)
    for i in range(7):
        ball(b, m["stone"], (x + b.rng.uniform(-6, 6), b.rng.uniform(-6, 6), z - 9), 3.4)
    tip = at(60)
    if thrown:
        b.log(m["rope"], tip, (tip[0] - 9, 0, tip[2] + 9), .8, 6)
    else:
        pouch = (tip[0] - 22, 0, max(6.0, tip[2] - 2)) if arm > .3 else (
            tip[0] + 15 * math.cos(arm + .9), 0, tip[2] - 15 * math.sin(arm + .9))
        b.log(m["rope"], tip, (pouch[0], -2, pouch[2]), .7, 6)
        b.log(m["rope"], tip, (pouch[0], 2, pouch[2]), .7, 6)
        ball(b, m["stone"], pouch, 5.6)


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
    push_bar(b, m, hx + 4, 44, hy, 12.0)
    z = 31.0
    b.beam(m["oak"], (-35, 0, z), (35, 0, z), 7.0, 5.5, .45)
    b.beam(m["bronze"], (-33, 0, z + 3), (30, 0, z + 3), 2.4, 1.2, .7)
    for x in (-30, -8, 16):
        b.box(m["iron"], (x, 0, z), (2.6, 8.0, 6.6), variation=.6)
    # Springs in an iron frame, then two arms swept back as the cord is drawn.
    for face in (-1, 1):
        b.coil(m["rope"], (-24, face * 9, z - 7), (-24, face * 9, z + 7), 2.9, 9, .95)
        for up in (-8, 8):
            b.box(m["iron"], (-24, face * 9, z + up), (9, 8.6, 1.8), variation=.6)
    for up in (-8, 8):
        b.beam(m["red"], (-24, -14, z + up), (-24, 14, z + up), 3.8, 3.2)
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
    """A wrought-iron bombard: staves under shrunk hoops, a narrow powder chamber, lashed
    into a two-wheeled oak carriage; `recoil` px throws the piece back."""
    hy = 11.5
    for y in (-hy, hy):
        out = math.copysign(1, y)
        # A cheek of two planks on edge, stepped down to the trail.
        b.block(m["oak"], (-4, y, 17), (50, 4.6, 8.4), (1, 0, .02))
        b.block(m["oak"], (15, y, 11), (58, 4.8, 7.0), (1, 0, -.17))
        for x, z, tall in ((-26, 17, 10), (-10, 17, 10), (8, 15, 15), (24, 10, 9), (38, 7.5, 8)):
            b.plate(m["iron"], (x, y + out * 2.5, z), (3.4, tall), (-out, 0, 0), (0, 0, 1), 3)
        wheel(b, m, -9, y + out * 8.2, 15.0, roll, 5.0)
    b.beam(m["dark"], (-9, -hy - 6, 15), (-9, hy + 6, 15), 6.0, 6.0)
    for x, z in ((-25, 14), (10, 11), (28, 8.5), (42, 6)):
        b.beam(m["dark"], (x, -hy, z), (x, hy, z), 5.0, 4.4)
    push_bar(b, m, 40, 53, hy, 8.0)
    tilt = .17 - .05 * recoil / 9
    d = (-math.cos(tilt), 0, math.sin(tilt))
    base = (25 + recoil, 0, 22)
    at = lambda r, y=0.0, up=0.0: (base[0] + d[0] * r + d[2] * up, y,  # noqa: E731
                                   base[2] + d[2] * r - d[0] * up)
    chamber = [(0, 4.6), (.8, 6.4), (3.6, 6.8), (4.4, 5.9), (20, 5.9)]
    for r in (7.5, 11.5, 15.5):
        b.log(m["iron"], at(r), at(r + 2.0), 6.7, 36)
    tube = [(20, 7.0), (21, 8.4), (67, 8.6), (69, 9.4), (73, 9.9), (74, 9.4), (74.1, 6.0),
            (58, 5.8)]
    b.turned_piece(m["gun"], at(0), at(1), chamber + tube, 48, .5)
    b.log(m["void"], at(58), at(59.5), 5.9, 30)
    for i in range(20):  # the staves show between the hoops
        g = 2 * math.pi * i / 20
        y, up = math.cos(g) * 8.3, math.sin(g) * 8.3
        b.beam(m["gun"], at(21.5, y, up), at(67.5, y, up), 2.3, .9, .5)
    for i, r in enumerate((21, 26, 31.5, 37, 42.5, 48, 53.5, 59, 64)):
        thick = 9.9 if i in (0, 4, 8) else 9.4
        b.turned_piece(m["bronze" if i in (0, 4, 8) else "iron"], at(r), at(r + 2.6), [(0, thick - .5), (.4, thick),
                                                       (2.2, thick), (2.6, thick - .5)], 44)
    b.turned_piece(m["bronze"], at(70), at(74), [(0, 9.4), (1, 10.2), (3, 10.3), (4.2, 9.6),
                                                 (4.3, 6.2)], 44)
    b.log(m["void"], at(74.32), at(74.5), 6.1, 40)
    for r in (31, 53):  # lifting rings
        x, _, z = at(r + 1.3, 0, 10.6)
        b.hoop(m["iron"], (x, 0, z), 1.0, 1.7, .7, 0, 16)
    for r in (13, 39):
        x, _, z = at(r)
        for k in range(3):
            for y in (-1, 1):
                b.rope(m["rope"], (x + k * 1.7, 0, z + 10.4 if r > 20 else z + 7.6),
                       (x + k * 1.7 + 1, y * (hy + 1), 20 if x < 8 else 14), .75, -1.6)
    b.block(m["cut"], (at(4)[0], 0, 13.5), (11, 9, 5), (1, 0, .2))
    x, _, z = at(3, 0, 7)
    b.log(m["void"], (x, 0, z - .4), (x, 0, z + .5), .9, 10)
    # The crew's things: a rammer and a sponge on the cheek, a bucket under the trail, shot.
    b.log(m["cut"], (-24, -hy - 3.4, 22), (34, -hy - 3.4, 16), .8, 8)
    b.log(m["dark"], (34, -hy - 3.4, 16), (39, -hy - 3.4, 15.5), 2.2, 12)
    b.turned_piece(m["dark"], (37, -hy - 4, 0), (37, -hy - 4, 7), [(0, 2.8), (7, 3.5)], 16)
    b.log(m["iron"], (37, -hy - 4, 4.5), (37, -hy - 4, 5.3), 3.5, 16)
    for x, y, z in ((44, -8, 3.4), (50, -5, 3.4), (47, -1, 3.4), (47, -5, 8)):
        ball(b, m["stone"], (x, y + 14 if y > 0 else y, z), 3.7)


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
    push_bar(b, m, half, 35, 16.0, 11.0)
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
                b.hide(m["hide"], (x, -w - 1.6, z), (1, 0, 0), (0, 0, 1), (0, -1, 0), wide * 1.15,
                       tall * 1.1, 1.0)
            for _ in range(3):
                z = b.rng.uniform(28, 88)
                x = b.rng.uniform(-.8, .8) * shrink(z)
                arrow(b, m, (x, -shrink(z) - 1.4, z), (b.rng.uniform(-.3, .3), -1, .45), 8)
            w = shrink(top)
            valance(b, m, lambda x: (x, -w - 3.4, top + .6), -w, w, w / 2.5, 10,  # noqa: B023
                    (0, -1, 0))
            if not front:
                shield(b, m, 0, -shrink(60) - 3.6, 60, 7.4)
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
        b.block(m["roof"], (hinge[0] + d[0] * size / 2, y, hinge[2] + d[2] * size / 2),
                    (size, 2 * w / 6 * .96, 2.0), d, (0, 1, 0))
    for r in (5, 21):
        mid = [h + k * r for h, k in zip(hinge, d)]
        b.beam(m["iron"], (mid[0], -w, mid[2]), (mid[0], w, mid[2]), 2.4, 3.0, .6)
    end = [h + k * (size - 2) for h, k in zip(hinge, d)]
    for y in (-w, w):
        b.log(m["iron"], (end[0], y, end[2]), (-half + 1, y * 1.1, top - 1), .8, 6, .7)
    pole = top + (42 if great else 30)
    b.log(m["dark"], (12, 8, top), (12, 8, pole), 1.2, 7)
    length = 24.0

    def cloth(u, v):
        wave = math.sin(u * 7.5 + 1.2) * 2.2 * u
        fall = u * u * 4.0
        tail = (1 - abs(v - .5) * 2) * 5.0 * u  # swallow-tailed
        return (13 + u * length - tail * u, 8 + wave, pole - 13 + v * 12 - fall)

    b.sheet(m["red"], cloth, 16, 8, .3, (0, -1, 0), (length, 12))


def ogre_ram(b, m, roll, shift, strike):
    """The ram of the ogres: larger, plated, with a horned iron head and spikes on the ridge."""
    ram(b, m, roll, shift, strike)
    for x in range(-42, 43, 12):
        spike(b, m["iron"], (x, 0, 45), (x, 0, 56), 2.2)
    for face in (-1, 1):  # the horns of some great beast, bound on with iron
        points, radii = [], []
        for i in range(12):
            t = i / 11
            points.append((-51 + shift - 15 * t * t - 3 * t, face * (5 + 13 * math.sin(t * 1.9)),
                           21 + 17 * t ** 1.6))
            radii.append(2.9 * (1 - t) ** .75 + .25)
        b.path(m["bone"], points, radii, 14)
        b.path(m["iron"], points[1:3], (3.2, 3.1), 16)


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
    "bombard": (bombard, [0, 9, 8, 6.5, 5, 3.4, 1.8, .6], (128, 86, 32), (84, 118, 42), 1.0),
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
    m = materials()
    for i, (roll, pose, late) in enumerate(poses):
        b = real.Builder(seed=11, offset=st.cell(i))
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
    light(st)
    st.bake(raw, ink=True, shadow=.72)
    sheet = out / f"{name}_{view}.png"
    look.finish(raw, sheet, (round(apart * DENSITY), round(height * DENSITY)), 1.12, 1.0)
    raw.unlink()
    crop(sheet, len(poses), round(width * DENSITY), round(GUTTER * DENSITY))


def light(st):
    """The sun of the battle camera, and a sky for the iron to mirror."""
    plain = st.sheet.camera_and_light

    def lit(scene, **kw):
        plain(scene, **kw)
        real.sky(scene)

    st.sheet.camera_and_light = lit
    render = st.sheet.render

    def quick(scene, path):
        if str(path).endswith(".shadow.png"):  # only its alpha is used
            scene.cycles.samples = 6
        render(scene, path)

    st.sheet.render = quick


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
    m = materials()
    for row in range(4):
        for i in range(count):
            b = real.Builder(seed=5 + row, offset=st.cell(row * count + i), bevel=0 if row == 2 else .5)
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
    light(st)
    st.bake(raw, ink=False, shadow=0.0)
    look.finish(raw, out / "shots.png", (size * 4, size * 4), 1.12, 1.0)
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
    m = materials()
    b = real.Builder(seed=3, offset=st.cell(0))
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
    light(st)
    st.bake(raw, ink=False, shadow=0.0)
    look.finish(raw, out / "ladder.png", None, 1.12, 1.0)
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
