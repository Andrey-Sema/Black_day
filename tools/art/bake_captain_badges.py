"""Paint the enemy captains' command badges in Blender: the drill captain's swallow-tailed
pennant, the war captain's trophy totem and the shield captain's square standard.

Until 0.22.1 build_army.badge drew them from flat polygons: the flattest thing left on the
captains once their torsos were painted (derive_captains.py). Each badge is now modelled -
cloth with folds that ripple away from the pole, a carved crossbar with the CC0 log scan, a
horned skull with the plaster scan graded to bone - lit from the north-west like the painted
busts, and rendered side-on in three sway states (the cloth swings with the captain's stride).

The cloth is the busts' team blue, so build_army.cloth_layer turns it into the team mask:
the game dyes it red or blue like every other uniform. Gold trim and bone stay as painted.

    blender -b -P tools/art/bake_captain_badges.py
    python3 tools/art/build_army.py drill_captain war_captain shield_captain ...  (fifteen)

Output: assets/art/units/gear/badge_<kind>_<sway>.png (sway 0, 1, 2 = left, still, right).
"""
import math
import sys
from pathlib import Path

import bpy

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(Path(__file__).resolve().parent))
from bd import paint  # noqa: E402  (tools/art, run outside a package by Blender)

OUT = ROOT / "assets/art/units/gear"
# Render px per sprite px: build_army paints at 2x and the atlas is downsampled from there.
DENSITY = 8
SWAYS = (-1.0, 0.0, 1.0)
# Frame of each badge around the pole's tip (sprite px, x right, z up): left, right, bottom,
# top. build_army.BADGE_ART mirrors these numbers.
FRAMES = {
    "pennant": (-29.0, 4.0, -16.0, 5.0),
    "trophy": (-11.0, 9.0, -19.0, 14.0),
    "banner": (-20.0, 4.0, -21.0, 3.0),
}
TEAM = "2b3f9c"       # the busts' team blue: cloth_layer's full team weight
TEAM_DARK = "1f2c74"
GOLD = "c9a24e"
BONE = "d6caa6"


def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    paint._cache.clear()  # its materials went with the old scene
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.samples = 48
    scene.cycles.use_denoising = False
    scene.render.film_transparent = True
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA"
    scene.view_settings.view_transform = "Standard"
    scene.world = bpy.data.worlds.new("world")
    scene.world.use_nodes = True
    background = scene.world.node_tree.nodes["Background"]
    background.inputs["Color"].default_value = (0.42, 0.45, 0.5, 1)
    background.inputs["Strength"].default_value = 0.4
    # The busts' light: high in the north-west, in front of the figure.
    sun = bpy.data.objects.new("sun", bpy.data.lights.new("sun", "SUN"))
    sun.data.energy = 4.2
    sun.data.angle = math.radians(12)
    sun.rotation_euler = (math.radians(55), math.radians(-38), math.radians(-20))
    scene.collection.objects.link(sun)
    return scene


def flat(name, color, rough=0.8, metal=0.0, sheen=0.0, bump=0.0, scale=2.0):
    """A plain material with an optional woven or hammered relief."""
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    nodes, link = mat.node_tree.nodes, mat.node_tree.links.new
    bsdf = nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = (*paint.linear(color), 1)
    bsdf.inputs["Roughness"].default_value = rough
    bsdf.inputs["Metallic"].default_value = metal
    bsdf.inputs["Sheen Weight"].default_value = sheen
    if bump > 0:
        wave = nodes.new("ShaderNodeTexWave")
        wave.inputs["Scale"].default_value = scale
        wave.inputs["Distortion"].default_value = 1.5
        noise = nodes.new("ShaderNodeTexNoise")
        noise.inputs["Scale"].default_value = scale * 3
        mix = nodes.new("ShaderNodeMix")
        mix.data_type = "FLOAT"
        mix.inputs["Factor"].default_value = 0.5
        link(wave.outputs["Fac"], mix.inputs[2])
        link(noise.outputs["Fac"], mix.inputs[3])
        relief = nodes.new("ShaderNodeBump")
        relief.inputs["Strength"].default_value = bump
        relief.inputs["Distance"].default_value = 0.3
        link(mix.outputs["Result"], relief.inputs["Height"])
        link(relief.outputs["Normal"], bsdf.inputs["Normal"])
        # Folds of tone across the weave, as a painter breaks a flat swatch.
        ramp = nodes.new("ShaderNodeMapRange")
        ramp.inputs["To Min"].default_value = 0.82
        ramp.inputs["To Max"].default_value = 1.08
        link(noise.outputs["Fac"], ramp.inputs["Value"])
        tone = nodes.new("ShaderNodeMix")
        tone.data_type = "RGBA"
        tone.blend_type = "MULTIPLY"
        tone.inputs["Factor"].default_value = 1.0
        tone.inputs[6].default_value = (*paint.linear(color), 1)
        link(ramp.outputs["Result"], tone.inputs[7])
        link(tone.outputs[2], bsdf.inputs["Base Color"])
    return mat


def materials():
    wood = paint.material("pole oak", paint.PALETTE["oak"], vary=0, grain=(3.0, .3, .3),
                          cavity=.4, wear=.35, scan="logs", scan_size=6.0)
    bone = paint.material("bone", BONE, vary=0, cavity=.7, wear=.2, scan="plaster",
                          scan_size=5.0, rough=.7)
    return {
        "cloth": flat("cloth", TEAM, rough=.9, sheen=.15, bump=.35, scale=1.4),
        "cloth_dark": flat("cloth dark", TEAM_DARK, rough=.9, sheen=.3, bump=.35, scale=1.4),
        "gold": flat("gold", GOLD, rough=.38, metal=.85, bump=.1, scale=3.0),
        "wood": wood,
        "bone": bone,
        "socket": flat("socket", "1d1711", rough=1.0),
        "horn": flat("horn", "8a7457", rough=.55, bump=.2, scale=4.0),
    }


def mesh(name, verts, faces, mat, smooth=True, thick=0.0, subdivide=0):
    data = bpy.data.meshes.new(name)
    data.from_pydata(verts, [], faces)
    data.update()
    obj = bpy.data.objects.new(name, data)
    bpy.context.scene.collection.objects.link(obj)
    obj.data.materials.append(mat)
    if smooth:
        for polygon in data.polygons:
            polygon.use_smooth = True
    if thick > 0:
        solid = obj.modifiers.new("solid", "SOLIDIFY")
        solid.thickness = thick
        solid.offset = 0
    if subdivide:
        sub = obj.modifiers.new("sub", "SUBSURF")
        sub.levels = subdivide
        sub.render_levels = subdivide
    return obj


def cloth(name, shape, mat, columns=28, rows=10, thick=0.35):
    """A cloth sheet: shape(u, v) gives (x, y, z) for u along the cloth, v across it."""
    verts = [shape(c / columns, r / rows) for r in range(rows + 1) for c in range(columns + 1)]
    faces = []
    for r in range(rows):
        for c in range(columns):
            a = r * (columns + 1) + c
            faces.append((a, a + 1, a + columns + 2, a + columns + 1))
    return mesh(name, verts, faces, mat, thick=thick, subdivide=1)


def rod(name, a, b, radius, mat, sides=10):
    """A cylinder from a to b (x, z in the picture plane)."""
    ax, az = a
    bx, bz = b
    length = math.hypot(bx - ax, bz - az)
    bpy.ops.mesh.primitive_cylinder_add(vertices=sides, radius=radius, depth=length)
    obj = bpy.context.active_object
    obj.name = name
    obj.location = ((ax + bx) / 2, 0, (az + bz) / 2)
    obj.rotation_euler = (0, math.atan2(bx - ax, bz - az), 0)
    obj.data.materials.append(mat)
    bpy.ops.object.shade_smooth()
    return obj


def ball(name, at, radius, mat, scale=(1, 1, 1)):
    bpy.ops.mesh.primitive_uv_sphere_add(segments=16, ring_count=10, radius=radius)
    obj = bpy.context.active_object
    obj.name = name
    obj.location = at
    obj.scale = scale
    obj.data.materials.append(mat)
    bpy.ops.object.shade_smooth()
    return obj


def horn(name, root, toward, mat, length=7.0, base=1.3, side=1.0):
    """A curved horn from the skull: a chain of tapering balls along an arc."""
    for k in range(9):
        t = k / 8
        bend = math.sin(t * math.pi * .7) * 2.2
        x = root[0] + toward[0] * length * t + side * bend * .4
        z = root[2] + toward[1] * length * t + bend
        ball(f"{name}{k}", (x, root[1] + .2 * t, z), base * (1 - t * .8), mat)


def pennant(m, sway):
    """A long swallow-tailed pennant with a gold trim stripe and a gilt finial."""
    length, height = 25.0, 12.0

    def shape(u, v):
        notch = .3 * (1 - abs(2 * v - 1))
        x = -length * u * (1 - notch * u ** 2) + sway * 1.6 * u ** 2
        top = -.8 - 1.5 * u
        bottom = -height + 4.0 * u
        z = top + (bottom - top) * v + .9 * math.sin(u * 5.2 + sway) * u
        y = 3.2 * math.sin(u * 8.5 + sway * .8 + v * .9) * (u ** .7)
        return (x, y, z)

    cloth("pennant", shape, m["cloth"])

    def stripe(u, v):
        x, y, z = shape(u * .78, .44 + v * .12)
        return (x, y - .25, z)

    cloth("trim", stripe, m["gold"], columns=24, rows=1, thick=.2)
    rod("finial stem", (0, -1.5), (0, 1.6), .55, m["gold"])
    ball("finial", (0, 0, 2.3), 1.3, m["gold"])


def trophy(m, sway):
    """A war-trophy totem: a carved crossbar, three hanging tails and a horned skull."""
    rod("bar", (-7.5, -1.2), (6.5, -.4), 1.0, m["wood"])
    for k, (drop, mat) in enumerate(((12.0, "cloth"), (15.5, "cloth_dark"), (10.5, "cloth"))):
        root = -5.0 + k * 5.0

        def tail(u, v, root=root, drop=drop):
            width = 2.8 * (1 - .35 * u)
            x = root + (v - .5) * width + sway * 1.1 * u ** 1.5
            z = -1.6 - drop * u
            y = .7 * math.sin(u * 6 + k + sway) * u
            return (x, y - .9, z)

        cloth(f"tail{k}", tail, m[mat], columns=4, rows=12, thick=.4)
        ball(f"knot{k}", (root, -.9, -1.6), .9, m["gold"])
    # The skull faces the way the captain marches (right): cranium, brow, snout and jaw.
    ball("cranium", (0, 0, 2.8), 3.4, m["bone"], scale=(1.1, .95, .95))
    ball("snout", (2.6, .4, 1.0), 1.9, m["bone"], scale=(1.3, .9, .85))
    ball("jaw", (1.6, .2, -.2), 1.6, m["bone"], scale=(1.4, .8, .6))
    ball("eye", (2.0, -2.1, 2.6), .85, m["socket"])
    ball("nostril", (3.9, -1.0, 1.1), .45, m["socket"])
    horn("horn back", (-1.6, .6, 5.0), (-.55, .75), m["horn"], side=-1.0)
    horn("horn front", (1.2, -.8, 5.2), (.45, .85), m["horn"], length=6.0)


def banner(m, sway):
    """A square standard: gilt crossbar and knobs, blue field, gold border, a sun and fringe."""
    rod("bar", (-17.0, -1.0), (1.0, -1.0), .7, m["wood"])
    for x in (-17.6, 1.6):
        ball(f"knob{x}", (x, 0, -1.0), 1.0, m["gold"])
    width, height = 15.0, 16.0

    def field(u, v):
        x = -1.5 - width * v + sway * 1.4 * u ** 1.4
        z = -1.6 - height * u
        y = .9 * math.sin(v * 5.0 + sway) * (.3 + u)
        return (x, y, z)

    cloth("field", field, m["cloth"], columns=10, rows=12, thick=.35)

    def border(u0, u1, v0, v1):
        return lambda u, v: (lambda p: (p[0], p[1] - .3, p[2]))(
            field(u0 + (u1 - u0) * u, v0 + (v1 - v0) * v)
        )

    for name, frame in (
        ("top", (0, .07, 0, 1)),
        ("bottom", (.93, 1, 0, 1)),
        ("left", (0, 1, .93, 1)),
        ("right", (0, 1, 0, .07)),
    ):
        cloth(f"border {name}", border(*frame), m["gold"], columns=6, rows=6, thick=.2)
    cx, cy, cz = field(.47, .5)
    ball("sun", (cx, cy - .7, cz), 2.6, m["gold"], scale=(1, .3, 1))
    for k in range(8):
        a = k * math.tau / 8
        rod(f"ray{k}", (cx + math.cos(a) * 2.6, cz + math.sin(a) * 2.6),
            (cx + math.cos(a) * 4.4, cz + math.sin(a) * 4.4), .45, m["gold"], sides=6)
        bpy.context.active_object.location.y = cy - .7
    for k in range(7):
        x, y, z = field(1.0, (k + .5) / 7)
        rod(f"tassel{k}", (x, z), (x + sway * .3, z - 2.0), .45, m["gold"], sides=6)
        bpy.context.active_object.location.y = y


def render(scene, kind, path):
    left, right, bottom, top = FRAMES[kind]
    camera = bpy.data.objects.new("camera", bpy.data.cameras.new("camera"))
    camera.data.type = "ORTHO"
    width, height = right - left, top - bottom
    camera.data.ortho_scale = max(width, height)
    camera.location = ((left + right) / 2, -50, (bottom + top) / 2)
    camera.rotation_euler = (math.radians(90), 0, 0)
    scene.collection.objects.link(camera)
    scene.camera = camera
    scene.render.resolution_x = round(width * DENSITY)
    scene.render.resolution_y = round(height * DENSITY)
    if width < height:
        camera.data.sensor_fit = "VERTICAL"
    scene.render.filepath = str(path)
    bpy.ops.render.render(write_still=True)


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    for kind, build in (("pennant", pennant), ("trophy", trophy), ("banner", banner)):
        for index, sway in enumerate(SWAYS):
            scene = reset()
            build(materials(), sway)
            render(scene, kind, OUT / f"badge_{kind}_{index}.png")
            print(kind, index, flush=True)


if __name__ == "__main__":
    main()
