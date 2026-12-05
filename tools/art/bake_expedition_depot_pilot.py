"""Authoring pilot: a stock-style field depot. Blender sources only; one baked RGBA sprite."""
import argparse
import math
import random
import sys
from pathlib import Path

import bpy
from mathutils import Vector

sys.path.insert(0, str(Path(__file__).resolve().parent))
import env_kit as env  # noqa: E402
import environment_pbr as pbr  # noqa: E402


def beam(name, a, b, thickness, material, bevel=.52):
    direction = Vector(b) - Vector(a)
    obj = env.box(name, (Vector(a) + Vector(b)) / 2, (thickness, thickness, direction.length),
                  material, 0)
    obj.rotation_euler = direction.to_track_quat("Z", "Y").to_euler()
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    mod = obj.modifiers.new("Worn arris", "BEVEL")
    mod.width, mod.segments = bevel, 2
    obj.modifiers.new("Timber face normals", "WEIGHTED_NORMAL")
    return obj


def drape(x, y):
    # Span between rafters; low eave and backed ridge, not a flat slab.
    return (51 - .43 * abs(y - 4) - 2.7 * math.sin((x + 66) * math.pi / 43) ** 2
            + .65 * math.sin(x * .15 + y * .32) + .7 * math.sin(y * .47))


def roof(cloth, seam):
    vertices = []
    nx, ny = 45, 32
    for i in range(nx):
        x = -66 + 132 * i / (nx - 1)
        for j in range(ny):
            y = -25 + 54 * j / (ny - 1)
            y += 1.7 * math.sin(x * .092) * (abs(y) / 29) ** 4
            vertices.append((x, y, drape(x, y)))
    quads = []
    for i in range(nx - 1):
        for j in range(ny - 1):
            a = i * ny + j
            quads.append((a, a + ny, a + ny + 1, a + 1))
    surface = env.mesh_object("Sagged canvas, longitudinal panels", vertices, quads, cloth)
    thick = surface.modifiers.new("Canvas edge thickness", "SOLIDIFY")
    thick.thickness = .29
    for y in (-23, -6, 11, 27):
        for i in range(32):
            a, b = -66 + 132 * i / 32, -66 + 132 * (i + 1) / 32
            env.cylinder("Raised canvas hem", (a, y, drape(a, y) + .3),
                         (b, y, drape(b, y) + .3), .54, .54, seam, 5)


def crate(x, y, width, height, timber, iron, rim):
    env.box("Crate carcass", (x, y, height / 2 + 1), (width, 21, height), timber, .08)
    for side in (-1, 1):
        for z in (3, height - 2):
            env.box("Crate binding frame", (x, y + 10 * side, z),
                    (width + .8, 2.7, 2.6), rim, .12)
        for xx in (x - width * .42, x + width * .42):
            beam("Corner batten", (xx, y - 11, 1), (xx, y - 11, height), 2.3, rim, .25)
    for xx in (x - width * .37, x + width * .37):
        env.box("Forged strap", (xx, y - 11.55, height * .58), (2.2, .9, height * .6), iron)
    env.box("Chest hasp", (x, y - 11.6, height * .77), (4.6, 1.2, 4.2), iron, .1)


def barrel(x, y, radius, height, timber, iron):
    sides = 18
    profile = [(0, .83), (2, .87), (height * .5, 1.0), (height - 2, .9), (height, .85)]
    verts = [(x + radius * r * math.cos(i * math.tau / sides),
              y + radius * r * math.sin(i * math.tau / sides), z)
             for z, r in profile for i in range(sides)]
    faces = [(j * sides + i, j * sides + (i + 1) % sides, (j + 1) * sides + (i + 1) % sides,
              (j + 1) * sides + i) for j in range(4) for i in range(sides)]
    faces.append(tuple(range(4 * sides, 5 * sides)))
    env.mesh_object("Staved cask", verts, faces, timber)
    for z, r in ((3, .92), (height * .46, 1.018), (height - 3, .925)):
        env.cylinder("Dark forge iron hoops", (x, y, z - .63), (x, y, z + .63),
                     radius * r, radius * r, iron, sides)


def depot(folder):
    rng = random.Random(71)
    wood = pbr.timber(folder)
    horizontal = pbr.timber(folder, "X", tint=(1.28, 1.04, .78))
    rim = env.mottled("9c7648", scale=.16, rough=.83, name="BD • worn chest edges")
    cloth = pbr.canvas()
    seam = env.mottled("ab946d", scale=.24, rough=.93, name="BD • coarse seam flax")
    iron = env.mottled("403b34", scale=.48, rough=.86, name="BD • worked black iron")
    for x in (-58, -17, 26, 59):
        for y in (-21, 23):
            beam("Adzed upright", (x, y, 0), (x + rng.uniform(-1, 1), y, drape(x, y) - 3.1),
                 4.0, wood)
            direction = -1 if x > 0 else 1
            beam("Diagonal knee", (x, y, 19), (x + direction * 12, y, 32), 2.2, wood, .3)
            if y < 0:
                for z in (24.6, 26.0, 27.4):
                    env.cylinder("Flax rope lashing", (x, y, z), (x, y, z + 1.0),
                                 2.75, 2.78, seam, 10)
        beam("Bent roof spar", (x, -22, 34), (x, 4, 43), 2.85, wood)
        beam("Bent roof spar", (x, 4, 43), (x, 24, 35), 2.85, wood)
    beam("Front ledger", (-61, -21, 31), (61, -21, 31), 3.8, wood)
    beam("Ridge ledger", (-64, 4, 43), (64, 4, 43), 4.1, wood)
    for i in range(18):
        x = -56 + 6.5 * i
        h = 27 + rng.uniform(-2.0, 2.5)
        env.box("Rear windbreak boards", (x, 28, h / 2), (6.25, 2.4, h), wood, .095)
    beam("Rear board brace", (-58, 26, 21), (59, 26, 21), 2.8, wood)
    roof(cloth, seam)
    crate(-13, -25, 37, 24, horizontal, iron, rim)
    crate(21, -17, 24, 16, horizontal, iron, rim)
    crate(8, 14, 23, 11, horizontal, iron, rim)
    barrel(-62, -24, 11.7, 26.5, horizontal, iron)
    barrel(43, -20, 12.8, 27.5, horizontal, iron)
    barrel(61, -10, 10, 20, wood, iron)
    # The front sill is low and interrupted at the loading bay.
    beam("Left sill", (-64, -30, 1.4), (-20, -30, 1.4), 2.7, wood, .24)
    beam("Right sill", (13, -29, 1.2), (63, -29, 1.2), 2.3, wood, .25)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--maps", required=True, type=Path)
    parser.add_argument("--out", required=True, type=Path)
    parser.add_argument("--blend", type=Path)
    parser.add_argument("--samples", default=64, type=int)
    parser.add_argument("--denoise", action="store_true", help="Requires OpenImageDenoise")
    args = parser.parse_args(sys.argv[sys.argv.index("--") + 1:])
    scene = env.reset()
    depot(args.maps.resolve())
    # Same orthographic lens/lighting as stock environment; sprite is 320 × 184, RGBA.
    sheet = env.Sheet(1, 1, 160, 92, 29)
    sheet.cell(0)
    # The reusable building functions write physical coordinates about the foot.
    for obj in list(scene.objects):
        sheet.place(obj)
    sheet.camera_and_light(scene, samples=args.samples)
    # Local soft earth bounce: recover the loading bay without changing the global preset.
    light_data = bpy.data.lights.new("Bounced light under canvas", "SUN")
    light_data.energy, light_data.angle = .52, .52
    light_data.color = (1, .80, .57)
    bounce = bpy.data.objects.new("Bounced light under canvas", light_data)
    scene.collection.objects.link(bounce)
    bounce.rotation_euler = Vector((.3, .91, .18)).to_track_quat("-Z", "Y").to_euler()
    scene.cycles.use_denoising = args.denoise
    # Pack CC0 maps if a portable, editable source scene is requested.
    if args.blend:
        bpy.ops.file.pack_all()
        bpy.ops.wm.save_as_mainfile(filepath=str(args.blend.resolve()))
    sheet.render(scene, args.out.resolve())


if __name__ == "__main__":
    main()
