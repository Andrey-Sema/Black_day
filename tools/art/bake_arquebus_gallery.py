"""Blender: -b --factory-startup -P tools/art/bake_arquebus_gallery.py -- /tmp/gallery.png.
The first two cells are separate architectural passes. The third is a registration proof.
Run pack_arquebus_gallery.py on the output, then tools/art/arquebus_card.gd in Godot.
"""

import sys, os, math
from pathlib import Path
from math import sin, cos, tau
from mathutils import Vector

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
from bd import build as B, paint, look, overgrowth
from bd.stage import Stage
import env_kit as K
import bake_fortress_artillery as F


def materials():
    paint.PALETTE.update(dark="4b3628", oak="674b37", planks="74543b")
    m = F.materials()

    def matter(k, col, typ="stone", sz=26, v=0.17, c=0.64, w=0.35):
        m[k] = paint.material(
            "March " + k,
            col,
            vary=v,
            mottle=(0.76, 1.13),
            mottle_scale=0.18,
            cavity=c,
            cavity_reach=1.24,
            wear=w,
            bump=0.43,
            scan=typ,
            scan_size=sz,
            scan_contrast=1.25,
            scan_relief=0.61,
        )
        m[k]["quiet"] = True

    matter("stone", "a49784", "stone", 18, 0.205, 0.52, 0.38)
    matter("cut", "ae9d83", "stone", 27, 0.144, 0.51, 0.36)
    matter("rock", "8c8573", "stone", 15, 0.2, 0.69, 0.38)
    matter("mortar", "63594c", "stone", 24, 0.1, 0.32)
    matter("kiln", "695549", "stone", 21, 0.18, 0.58, 0.63)
    matter("chalk", "b6b1a3", "stone", 21, 0.17, 0.58)
    for k, col in [
        ("pewter", "454858"),
        ("greenstone", "455755"),
        ("azure", "455164"),
        ("violet", "504855"),
        ("rust", "795441"),
        ("slate", "4c4b50"),
        ("tile", "724e43"),
    ]:
        matter(k, col, "slate", 15, 0.236, 0.69, 0.59)
    mat = paint.material
    for k, col in [
        ("gold", "a4804c"),
        ("copper", "92653f"),
        ("silver", "837d6d"),
        ("oldgold", "ad8d5a"),
        ("bronze", "745936"),
        ("amber", "aa8c57"),
        ("cast", "423b33"),
        ("iron", "413d38"),
    ]:
        m[k] = mat(
            "Patina - " + k,
            col,
            vary=0.14,
            rough=0.73,
            metal=0.23,
            cavity=0.6,
            wear=0.46,
            scan="stone",
            scan_size=18,
            scan_contrast=0.48,
        )
    for k, col in [
        ("ivory", "cebc92"),
        ("blue", "3f5066"),
        ("forest", "365044"),
        ("wine", "6b3728"),
        ("red", "7d412e"),
        ("inkblue", "364953"),
        ("amethyst", "544253"),
        ("rope", "957346"),
    ]:
        m[k] = mat(
            "Worn " + k,
            col,
            vary=0.11,
            mottle=(0.78, 1.07),
            rough=0.92,
            cavity=0.52,
            wear=0.14,
            bump=0.38,
            scan="planks",
            scan_size=27,
            scan_contrast=0.42,
        )
    m["ivy"] = overgrowth.materials()["ivy"]
    for leaf in m["ivy"]:
        leaf["quiet"] = True
    return m


def dot(b, m, x, y, z, r=0.5):
    B.ball(b, m, (x, y, z), r)


def stonebase(b, m, shape, h, d, lean=0.062, door=15, bands=(), gate=23, course=3.55):
    top = F.core(b, m, shape, h, lean, course)
    for z in bands:
        B.band(b, m["cut"], B.grown(shape, -z * lean), z, height=2.0, proud=1.48, block=7.2)
    B.gate_door(b, m, 0, -d - 1.22, w=door, h=gate, z0=0.6, stone="cut", recess=0.36)
    F.verge(b, m, shape)
    return top


def struts(b, m, xx, y, z, d, l=13):
    for x in xx:
        b.beam(m["dark"], (x, y + d, z - l), (x, y, z - 0.8), 3.0, 3.2)
        b.box(m["oak"], (x, y, z - 2.2), (2.8, 3, 5.2))
        dot(b, m["bronze"], x, y - 1.63, z - 3.6, 0.65)


def path(b, mat, points, r=0.55, n=6):
    for a, c in zip(points, points[1:]):
        b.log(mat, a, c, r, n)


def ring(b, mat, xyz, r, ax=(1, 0, 0), ay=(0, 0, 1), gauge=1, steps=40, phase=0.0, span=tau):
    c = Vector(xyz)
    u = Vector(ax)
    v = Vector(ay)

    def p(a):
        return c + (u * cos(a) + v * sin(a)) * r

    pts = [p(phase + i * span / steps) for i in range(steps + 1)]
    path(b, mat, pts, gauge, 8)
    return pts


def sprigs(b, m):
    # Irregular growth at shaded corners only. Don't put foliage in front of thresholds.
    import random

    rng = random.Random(234)
    for x, y, d in [(-16, -25, 1), (16, -25, -1)]:
        for group in range(3):
            h = rng.uniform(4, 17) if group == 0 else rng.uniform(3, 8)
            cx = x + rng.uniform(-3.7, 3.7)
            xx = cx
            yy = y
            zz = 0
            for n in range(int(h * 1.7)):
                z = n / 1.7
                ax = cx + sin(0.6 * z) * 1.04 + d * 0.15 * z
                ay = y + 0.04 * z
                b.log(m["leaf_dark"], (xx, yy, zz), (ax, ay, z + 0.65), 0.23, 5)
                xx, yy, zz = ax, ay, z + 0.65
                for j in range(2):
                    p = Vector((ax + rng.uniform(-1.8, 1.8), ay - rng.uniform(0.05, 1.5), z + 0.58))
                    overgrowth.leaf(
                        b,
                        rng.choice(m["ivy"]),
                        rng,
                        p,
                        Vector((0, -1, 0.12)),
                        rng.uniform(1.1, 2.5),
                        0.15,
                    )


def bake(builds, seed, tilesize=150):
    K.DEPTH = 0.28
    K.COS = math.sqrt(1 - K.DEPTH**2)
    B.ROUND = 1 / K.COS
    stage = Stage(3, 1, tilesize, 184, 30, density=3, samples=int(os.getenv("TOWER_SAMPLES", "22")))
    m = materials()
    for i, f in enumerate(builds):
        b = B.Builder(seed=seed + i, offset=stage.cell(i))
        f(b, m)
        b.finish(stage.inked, soft=stage.soft, quiet=stage.quiet)
    stage.sheet.camera_and_light(stage.scene, samples=stage.samples, sky_energy=0.78)
    stage.scene.objects["Sun"].data.energy = 2.56
    stage.scene.objects["Fill"].data.energy = 0.62
    stage.ink(thickness=1.45, alpha=0.68, color=(0.087, 0.064, 0.045))
    for obj in stage.catchers:
        obj.hide_render = True
    stage.scene.cycles.use_denoising = False
    stage.scene.render.threads_mode = "FIXED"
    stage.scene.render.threads = 6
    path = Path(sys.argv[sys.argv.index("--") + 1]).resolve()
    stage.sheet.render(stage.scene, str(path))
    look.finish(path, path, cell=(tilesize * 3, 552), contrast=1.067, saturation=1.146)


# Arquebus gallery: architecture and stationary props only. Crew use the native Godot atlas.
# The near rail is a separate matte; no upright crosses the attendants' marks.
def foundation(b, m):
    shell = F.cornered(31.25, 25, 7.2)
    top = stonebase(b, m, shell, 55, 25, 0.059, 15.65, [29.1, 49.7], 22.8, 3.6)
    for x in [-17.4, 17.4]:
        B.loop(b, m, x, -24.66, 18.22, 8.44, "cut")
    for x in [-13.2, 0.0, 13.2]:
        B.lancet_window(b, m, x, -23.75, 34.65, 3.5, 9.45, "cut")
    lip = B.machicolations(b, m["stone"], m["void"], top, 54.9, 6.15, 6.8, 8.7)
    B.band(b, m["cut"], lip, 55.4, 2.05, 1.2, 6.2)
    # Slate skirt around the timber upper storey. Ridges and underlayment, no full canopy.
    canopy = F.cornered(40.55, 29.65, 9.5)
    B.polygon_roof(
        b,
        m["underlay"],
        m["pewter"],
        canopy,
        48.7,
        22.1,
        overhang=2.0,
        ridges=m["iron"],
        tile=(4.12, 2.72, 4.98, 0.61),
    )
    cage = F.cornered(34, 22, 5.5)
    B.hoarding(b, m, cage, 57.2, height=13.45, out=3.4)
    struts(b, m, [-32, -17, 0, 17, 32], -27.95, 59, 8.4, 8.25)
    for x in (-35.5, 35.5):
        b.box(m["oak"], (x, -23.6, 65.2), (3.8, 4.2, 14.4))
    # Terrace with exposed oak boards.
    plat = F.cornered(43.92, 27.0, 6.75)
    B.outline_core(b, m["dark"], plat, 69.35, 72.44, 0.1)
    for row in range(12):
        y = -24.2 + row * 4.34
        w = 43.8 - max(0.0, abs(y) - 17.9)
        b.box(m["planks"], (0, y, 72.84), (2 * w, 4.10, 1.82))
    for x in [-40, -34, -16, 0, 16, 34, 40]:
        b.box(m["dark"], (x, -24.9, 70.2), (3.8, 5.7, 4.2))
    B.barrel(b, m, -23.6, -22.7, 3.45, 8.9)
    B.crate(b, m, 21.15, -24.6, 6.7, turn=0.25)
    B.crate(b, m, 15.1, -24.82, 5.0, turn=-0.1)
    sprigs(b, m)
    # Low rear breastwork. An empty view behind the three figures deliberately shows open air.
    for x in [-38, -23, -9, 9, 23, 38]:
        b.box(m["dark"], (x, 19.7, 78.42), (3.65, 4.2, 12.1))
        b.box(m["iron"], (x, 19.7, 84.54), (4.1, 4.55, 1.45))
    B.boards(b, m["oak"], -36.9, 36.9, 22.45, 73.0, 81.6, width=(3.82, 4.65))
    for z in (73.62, 81.5):
        b.box(m["beam"], (0, 20.1, z), (77.7, 3.1, 2.1))
    for sign in (-1, 1):
        b.box(m["dark"], (41.55 * sign, 0.32, 77.75), (2.95, 39.4, 8.85))
        b.box(m["iron"], (41.55 * sign, 0.32, 82.22), (3.7, 39.4, 1.05))
        b.box(m["beam"], (40.8 * sign, 16, 79.5), (4.35, 5.5, 13.8))
        b.box(m["bronze"], (40.8 * sign, 16, 86.3), (4.55, 5.87, 1.3))
    # Timber box and a coil on the wall-side bracket break up the otherwise regular facade.
    B.crate(b, m, -2.7, 11.2, 9.65, z=73.66, turn=0.075)
    B.crate(b, m, 5.2, 12.8, 7.6, z=73.66, turn=-0.18)
    for i in range(4):
        ring(b, m["rope"], (-2.5, 10.7, 83.58 + i * 0.85), 3.72, (1, 0, 0), (0, 1, 0), 0.6, 18)
    path(
        b,
        m["rope"],
        [(0.66, 10.6, 85.4), (1.0, 7.3, 84.1), (1.0, 5.86, 81.53), (-0.92, 5.83, 80.3)],
        0.54,
    )


def near(b, m):
    # Raised merlons at ends and a much lower uninterrupted rail under each soldier.
    B.boards(b, m["planks"], -37.92, 37.92, -26.5, 71.1, 84.85, width=(3.8, 4.65))
    for z, t in [(71.3, 2.8), (83.8, 2.07)]:
        b.box(m["beam"], (0, -27.33, z), (78.6, 3.3, t))
    for x in [-38.6, -33.5, -9.3, 9.3, 33.5, 38.6]:
        b.box(m["dark"], (x, -27.32, 78.74), (2.65, 3.3, 16.05))
        for z in [72.3, 83.65]:
            dot(b, m["bronze"], x, -29.13, z, 0.55)
    for x, w, h in [(-37.2, 9.8, 9.4), (37.2, 9.8, 9.4), (0, 16.8, 6.65)]:
        b.box(m["oak"], (x, -25.7, 79.95 + 0.5 * h), (w, 5.3, h + 0.6))
        b.box(m["iron"], (x, -25.7, 80.82 + h), (w + 1.09, 5.85, 1.7))
        for sign in (-1, 1):
            xx = x + sign * (w / 2 - 0.95)
            b.box(m["cast"], (xx, -28.65, 78.8 + 0.5 * h), (1.47, 1.21, h + 4.2))
            dot(b, m["bronze"], xx, -29.46, 81.35 + h * 0.52, 0.48)
    for sign in (-1, 1):
        b.box(m["iron"], (sign * 21.48, -27.23, 85.55), (20.7, 3.3, 1.55))
    # One small banner, centered under the open platform and well below the hands.
    B.banner(b, m["blue"], m["bronze"], 0, -30.38, 75.6, 11.36, 19.62)
    for h in (64.0, 69.1):
        for sign in (-1, 1):
            b.beam(m["ivory"], (0, -32.4, h + 1.82), (sign * 3.82, -32.4, h - 0.85), 1.55, 0.66)


def complete(b, m):
    foundation(b, m)
    near(b, m)


if __name__ == "__main__":
    bake((foundation, near, complete), seed=5573)
