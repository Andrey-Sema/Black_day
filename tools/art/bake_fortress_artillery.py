"""Black Day: the three approved masonry elevations, Blender 4.3.2 / Cycles.

blender -b -t 7 --factory-startup --python-exit-code 1 -P tools/art/bake_fortress_artillery.py \
    -- /tmp/fortress.png
python3 tools/art/pack_fortress_artillery.py /tmp/fortress.png

The plinths stay in the elevations. Movable silhouettes are in the companion
packer, not here: the sun, threshold, pennant and standards must never flip.
"""
import math
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import env_kit as K
from bd import build as B, paint, look
from bd.stage import Stage


def materials():
    paint.PALETTE.update(stone="ae9b7c", mortar="74644f", plaster="dccaa2", slate="555865",
                         tile="95533c", shutter="4f6f5a", hay="b49a62")
    m = paint.library()
    mat = paint.material
    m["stone"] = mat("pale weathered limestone", "ad9c84", vary=.165, mottle=(.83, 1.12),
                     cavity=.68, wear=.42, scan="stone", scan_size=29)
    m["cut"] = mat("clean sills", "cebba0", vary=.09, mottle=(.89, 1.08),
                   cavity=.55, wear=.33, scan="stone", scan_size=38)
    m["rock"] = mat("rock", "aca38a", vary=.22, mottle=(.8, 1.12), cavity=.8, wear=.45,
                    scan="stone", scan_size=34)
    m["soot"] = mat("soot", "2c2622", vary=.12, cavity=.4, wear=.1)
    m["bronze"] = mat("bronze", "8c6a3a", vary=.1, cavity=.5, wear=.5, rough=.5, metal=.4)
    m["gold"] = mat("gold", "d0a040", vary=.08, cavity=.5, wear=.6, rough=.42, metal=.55)
    cloth = dict(vary=.06, mottle=(.86, 1.08), cavity=.45, wear=.12, bump=.1, rough=.95)
    m["blue"] = mat("blue cloth", "2c4596", **cloth)
    m["red"] = mat("red cloth", "b0372a", **cloth)
    m["leaf"] = mat("leaf", "5c7a36", vary=.25, mottle=(.8, 1.15), cavity=.6, wear=.1,
                    bump=.5)
    m["leaf_dark"] = mat("stem", "3d4a2a", vary=.1, cavity=.3, wear=0)
    m["stone"]["quiet"] = m["cut"]["quiet"] = True
    return m


def cornered(w, d, t, x=0, y=0):
    return [(x + a, y + b) for a, b in (
        (-w + t, -d), (w - t, -d), (w, -d + t), (w, d - t), (w - t, d),
        (-w + t, d), (-w, d - t), (-w, -d + t))]


def core(b, m, poly, z, lean, course):
    B.polygon_tower(b, m["stone"], m["mortar"], poly, 0, z, course=course, lean=lean)
    B.band(b, m["stone"], poly, .3, height=3.4, proud=1.2, block=6.1)
    B.band(b, m["cut"], B.grown(poly, -lean * 9), 9, block=6.2)
    return B.grown(poly, -z * lean)


def parapet(b, m, outline, z, proud, merlon):
    rim = B.machicolations(b, m["stone"], m["void"], outline, z, out=proud, drop=7, spacing=8.5)
    B.band(b, m["cut"], rim, z + .4, height=1.9, proud=.65, block=6.5)
    B.battlements(b, m["stone"], rim, z + 2.1, merlon=merlon, gap=5, height=6.6, thick=4.3)


def threshold(b, m, y, width=15):
    B.gate_door(b, m, 0, y - 1.35, w=width, h=24, z0=.45, stone="cut", recess=.42)


def standard(b, m, y, top, w, h, colour="blue"):
    B.banner(b, m[colour], m["gold"], 0, y - .9, top, w, h, emblem=m["gold"])


def verge(b, m, poly):
    from mathutils import Vector
    for i, a in enumerate(poly):
        p, q = Vector(a), Vector(poly[(i + 1) % len(poly)])
        if (q - p).x < -1:
            continue
        for _ in range(max(3, int(1.1 * (q - p).length))):
            t = b.rng.random()
            x, y = p * (1 - t) + q * t
            x, y = x * 1.04, y * 1.03 - 1.4
            if abs(x) < 10:
                continue
            r = b.rng.uniform(.5, 1.65)
            if b.rng.random() < .33:
                B.ball(b, m["rock"], (x, y - b.rng.uniform(0, 2.8), .5), r * .87)
            else:
                z = b.rng.choice((1, 1, 1, 2.2, 3.5))
                B.ball(b, m[b.rng.choice(("leaf_dark", "leaf"))], (x, y, z), r)


def buttress(b, m, x, y, h):
    for lo, hi, w, d in ((0, h * .32, 10, 9), (h * .32, h * .65, 8, 7), (h * .65, h, 6, 5)):
        poly = cornered(w * .5, d * .5, .7, x, y - (d - 6) * .4)
        B.polygon_tower(b, m["stone"], m["mortar"], poly, lo, hi, course=3.5)
        B.band(b, m["cut"], poly, hi - 1, height=1.8, proud=.6)


def cradle(b, m, kind, side):
    # Render the two upper fittings independently under the same afternoon sun.
    z = 0
    if kind == "mortar":
        b.box(m["dark"], (side, 0, z + 7), (16, 10, 5.9))
        b.box(m["bronze"], (0, 0, z + 5.2), (17, 11, 1))
    elif kind == "cannon":
        b.box(m["dark"], (side, 0, z + 5.3), (20, 9, 3.4))
        b.box(m["iron"], (0, 0, z + 4), (21, 10, 1))
    else:
        b.box(m["dark"], (0, 0, z + 4.6), (36, 11, 2.3))
        b.box(m["oak"], (-23 * side, 0, z + 4.6), (21, 11, 4.5))
        for x in (19, 24, 29):
            B.ball(b, m["rock"], (side * x, 1, z + 2.4), 2.45)
        for x in (21, 26):
            B.ball(b, m["rock"], (side * x, 1, z + 6.6), 2.45)


def plinth(b, m, z, kind):
    b.log(m["dark"], (0, 0, z + .2), (0, 0, z + 3.55), 16, 24)
    b.log(m["bronze"], (0, 0, z + 3.2), (0, 0, z + 4.5), 15, 24)
    if kind == "cannon":
        for i in (-1, 1):
            B.barrel(b, m, -22, i * 6, r=3, h=8, z=z + .1)
    elif kind == "mortar":
        for x in (-19, 19):
            for j in (-1, 0, 1):
                B.ball(b, m["soot"], (x, j * 4.6, z + 2.25), 2.35)
            B.ball(b, m["soot"], (x, -1.9, z + 6.1), 2.45)


def drum(b, m):
    shape = B.circle(34.8, 20, math.pi / 20)
    top = core(b, m, shape, 88, .064, 3.33)
    B.band(b, m["cut"], B.grown(shape, -.064 * 34), 34, height=2.3)
    B.band(b, m["cut"], B.grown(shape, -.064 * 66), 66, height=2)
    parapet(b, m, top, 88, 4.6, 7)
    threshold(b, m, -34.5)
    for x in (-13, 13):
        B.loop(b, m, x, -30, 43, h=11, stone="cut")
    B.loop(b, m, 0, -31.5, 70, h=9, stone="cut")
    standard(b, m, -32.5, 63, 9, 22)
    B.pennant(b, m["blue"], m["dark"], -24, 3, 90, 31, 15, 3.2)
    verge(b, m, shape)
    plinth(b, m, 90, "cannon")


def octagon(b, m):
    shape = B.circle(44, 8, math.pi / 8)
    top = core(b, m, shape, 61, .14, 3.65)
    B.band(b, m["cut"], B.grown(shape, -.14 * 33), 33, height=2.3, proud=2)
    parapet(b, m, top, 61, 3.7, 8)
    threshold(b, m, -40.5, 18)
    for x in (-25, 25):
        buttress(b, m, x, -32, 39)
    for x in (-9.5, 9.5):
        B.loop(b, m, x, -36, 39, h=9, stone="cut")
    standard(b, m, -34, 51, 8, 13, "red")
    verge(b, m, shape)
    plinth(b, m, 63, "mortar")


def gallery(b, m):
    shape = cornered(33, 25, 6.2)
    top = core(b, m, shape, 66, .052, 3.3)
    threshold(b, m, -25)
    for x in (-15, 15):
        B.loop(b, m, x, -24.8, 35, h=10, stone="cut")
        b.beam(m["dark"], (x * 1.5, -23.5, 43), (x * 1.65, -31, 66), 3.2, 3.4)
    B.band(b, m["cut"], B.grown(shape, -.052 * 30), 30)
    standard(b, m, -23, 58, 10, 20)
    rim = B.hoarding(b, m, B.grown(top, 6), 65, height=15, out=2)
    B.outline_core(b, m["dark"], rim, 79.4, 81.2, inset=.12)
    for x in (-26, -9, 9, 26):
        b.box(m["oak"], (x, -31, 62), (2.8, 3, 10))
        b.beam(m["dark"], (x, -23, 51), (x, -31.6, 65), 2.3, 2.3)
    verge(b, m, shape)
    plinth(b, m, 81, "catapult")


def bake(path):
    # This elevation camera matches the earlier painted sheet, not the terrain plane.
    K.DEPTH = .28
    K.COS = math.sqrt(1 - K.DEPTH ** 2)
    B.ROUND = 1 / K.COS
    stage = Stage(3, 3, 154, 184, 30, density=3, samples=26)
    m = materials()
    for i, make in enumerate((drum, octagon, gallery)):
        b = B.Builder(seed=736 + i, offset=stage.cell(i))
        make(b, m)
        b.finish(stage.inked, soft=stage.soft, quiet=stage.quiet)
    for j, side in enumerate((1, -1)):
        for i, kind in enumerate(("cannon", "mortar", "catapult")):
            b = B.Builder(seed=850 + i, offset=stage.cell(3 + j * 3 + i))
            cradle(b, m, kind, side)
            b.finish(stage.inked, soft=stage.soft, quiet=stage.quiet)
    stage.sheet.camera_and_light(stage.scene, samples=stage.samples, sky_energy=.74)
    stage.scene.objects["Sun"].data.energy = 2.8
    stage.scene.objects["Fill"].data.energy = .58
    stage.ink(thickness=1.65, alpha=.86, color=(.09, .055, .03))
    for obj in stage.catchers:
        obj.hide_render = True
    stage.scene.cycles.use_denoising = False
    stage.sheet.render(stage.scene, str(path))
    look.finish(path, path, cell=(462, 552), contrast=1.17, saturation=1.08)


if __name__ == "__main__":
    bake(Path(sys.argv[sys.argv.index("--") + 1]))
