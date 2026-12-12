"""Bake the siege's modular oblique sprites with Blender 4.3+, without add-ons.

blender -b -t 3 -P tools/art/bake_gatehouse.py
blender -b -t 3 -P tools/art/bake_gatehouse.py -- --gatehouse
blender -b -t 3 -P tools/art/bake_gatehouse.py -- --field
blender -b -t 3 -P tools/art/bake_gatehouse.py -- --ring-curtain [--ring-front] [--half-module]
blender -b -t 3 -P tools/art/bake_gatehouse.py -- --gatehouse [--ring-rear] [--half-module]
blender -b -t 3 -P tools/art/bake_gatehouse.py -- --ring-corners
blender -b -t 3 -P tools/art/bake_gatehouse.py -- --north-postern
python tools/art/bake_gatehouse.py [--gatehouse|--field] [--out=PATH]   (with the bpy module)
--field bakes field_walls.png: the rampart turned to run across the field and thinned to a
field wall (FIELD_SQUEEZE), one row per masonry rank (decor), columns are the damage stages.
The origin of each 192 x 224 world-unit cell is the centre of its footprint.
--half-module bakes the 64-unit modules: a curtain is laid out at that length (HALF), with
full-size stones and the 16-unit merlon rhythm. For gates, it keeps the 50-unit arch and doors
unchanged and shortens only walls joining the arch.
"""
import math
import random
import sys
from pathlib import Path

import bpy
from mathutils import Vector

sys.path.insert(0, str(Path(__file__).resolve().parent))
import gate_towers  # noqa: E402  (beside this script, run outside a package by Blender)

ART = Path(__file__).resolve().parents[2] / "assets/art/fortress/march"
GATEHOUSE = "--gatehouse" in sys.argv
FIELD = "--field" in sys.argv
RING_CURTAIN = "--ring-curtain" in sys.argv
RING_REAR = "--ring-rear" in sys.argv
RING_FRONT = "--ring-front" in sys.argv
RING_CORNERS = "--ring-corners" in sys.argv
NORTH_POSTERN = "--north-postern" in sys.argv
HALF_MODULE = "--half-module" in sys.argv
# --overgrowth=1|2 bakes the look's ivy, vines and moss for the same cells instead of the
# masonry (an overlay drawn over the stone sprite, assets/art/fortress/march/overgrowth).
# The curtain atlases are modules of long runs: --module=0|1|2 bakes module 0, 1 or 2 (suffix
# "", "b", "c") of the look's strip, which continues from one module into the next
# (bd/overgrowth.py Layout, WallGrowth.dress).
GROWTH = 0
VARIANT = 0
for arg in sys.argv:
    if arg.startswith("--overgrowth="):
        GROWTH = int(arg[len("--overgrowth="):])
    if arg.startswith("--module="):
        VARIANT = int(arg[len("--module="):])
if NORTH_POSTERN:
    name = "ring_north_postern.png"
elif RING_CORNERS:
    name = "ring_corners.png"
elif RING_CURTAIN:
    name = "ring_front_64.png" if RING_FRONT else "ring_curtain_64.png" if HALF_MODULE else "ring_curtain.png"
elif GATEHOUSE:
    name = "ring_rear_gatehouse" if RING_REAR else "ring_front_gatehouse" if HALF_MODULE else "gatehouse"
    name += "_64.png" if HALF_MODULE else ".png"
else:
    name = "field_walls.png" if FIELD else "ramparts.png"
OUT = ART / name
if GROWTH:
    OUT = ART / "overgrowth" / f"{Path(name).stem}_{GROWTH}{['', 'b', 'c'][VARIANT]}.png"
for arg in sys.argv:
    if arg.startswith("--out="):
        OUT = Path(arg[len("--out="):])
CELL_W, CELL_H, FOOT = 192, 224, 173
# Half the length of the curtain module being baked. The ring's 64-unit modules used to be the
# 128-unit module squeezed to half its length, which halved every stone and merlon: the wall
# read as brick and its battlements as a picket fence. They are now laid out at their own
# length (0.27.0): the same stones and the same 16-unit merlon rhythm as the gatehouses.
NATIVE_HALF = RING_CURTAIN and HALF_MODULE
HALF = 32.0 if NATIVE_HALF else 64.0
# How the damage zones and decorated stretches scale with the module.
K = HALF / 64.0
# The timber surface meets the tactical wall height in data/siege.json.
WALK_HEIGHT, WALL_DEPTH = 80, 128
DEPTH = .66
# A field wall is 40 world px thick (data/siege.json) where the keep's rampart is 64; the game
# draws the field atlas at 120/128 scale, so the bake thins the wall by 40 / 64 / (120 / 128).
FIELD_SQUEEZE = 2.0 / 3.0
COS = math.sqrt(1 - DEPTH ** 2)
STONE = ["afa990", "bcb497", "a29881", "cac1a2", "aca48c", "b8ab8c"]
CUBE_FACES = [(3, 2, 1, 0), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5),
              (2, 3, 7, 6), (3, 0, 4, 7)]

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
materials = {}


def pigment(hex_color):
    rgb = [int(hex_color[i:i + 2], 16) / 255 for i in (0, 2, 4)]
    return [((x + .055) / 1.055) ** 2.4 if x > .04045 else x / 12.92 for x in rgb]


def material(key):
    if key not in materials:
        hex_color, finish = key if isinstance(key, tuple) else (key, None)
        if finish:
            materials[key] = stonework_material(hex_color, finish)
            return materials[key]
        linear = pigment(hex_color)
        m = bpy.data.materials.new(hex_color)
        m.diffuse_color = (*linear, 1)
        m.use_nodes = True
        nodes = m.node_tree.nodes
        links = m.node_tree.links
        stone = nodes.new("ShaderNodeTexNoise")
        stone.inputs["Scale"].default_value = .19
        stone.inputs["Detail"].default_value = 2
        coord = nodes.new("ShaderNodeNewGeometry")
        links.new(coord.outputs["Position"], stone.inputs["Vector"])
        tone = nodes.new("ShaderNodeValToRGB")
        tone.color_ramp.elements[0].position = .22
        tone.color_ramp.elements[0].color = (*[v*.72 for v in linear], 1)
        tone.color_ramp.elements[1].position = .77
        tone.color_ramp.elements[1].color = (*[min(1,v*1.18) for v in linear], 1)
        links.new(stone.outputs["Fac"], tone.inputs["Fac"])
        links.new(tone.outputs["Color"], nodes.get("Principled BSDF").inputs["Base Color"])
        materials[key] = m
    return materials[key]


def stonework_material(hex_color, finish):
    color = pigment(hex_color)
    mat = bpy.data.materials.new(f"{finish} {hex_color}")
    mat.diffuse_color = (*color, 1)
    mat.use_nodes = True
    nodes, links = mat.node_tree.nodes, mat.node_tree.links
    bsdf = nodes.get("Principled BSDF")
    position = nodes.new("ShaderNodeAttribute")
    position.attribute_name = "stonework_position"
    grain_space = nodes.new("ShaderNodeVectorMath")
    grain_space.operation = 'MULTIPLY'
    grain_space.inputs[1].default_value = {
        "wood": (1.9, .23, .23), "oak": (.20, 1.45, .16), "iron": (.38, .82, .62),
    }.get(finish, (1.0, 1.0, 1.48))
    links.new(position.outputs["Vector"], grain_space.inputs[0])

    broad = nodes.new("ShaderNodeTexNoise")
    broad.inputs["Scale"].default_value = .24 if finish in ("wood", "oak") else .16
    broad.inputs["Detail"].default_value = 3.0
    links.new(grain_space.outputs["Vector"], broad.inputs["Vector"])
    tint = nodes.new("ShaderNodeValToRGB")
    tint.color_ramp.elements[0].position = .22
    tint.color_ramp.elements[0].color = (*[v * .44 for v in color], 1)
    tint.color_ramp.elements[1].position = .78
    tint.color_ramp.elements[1].color = (*[min(1, v * 1.42 + .018) for v in color], 1)
    links.new(broad.outputs["Fac"], tint.inputs["Fac"])
    fine = nodes.new("ShaderNodeTexNoise")
    fine.inputs["Scale"].default_value = 1.16
    fine.inputs["Detail"].default_value = 2.0
    links.new(grain_space.outputs["Vector"], fine.inputs["Vector"])
    speck = nodes.new("ShaderNodeMixRGB")
    speck.blend_type = 'MULTIPLY'
    speck.inputs[0].default_value = .54
    links.new(tint.outputs["Color"], speck.inputs[1])
    links.new(fine.outputs["Fac"], speck.inputs[2])
    colour = speck.outputs[0]
    if finish == "stone":
        colour = weathering(nodes, links, position.outputs["Vector"], colour)
    links.new(colour, bsdf.inputs["Base Color"])
    relief = nodes.new("ShaderNodeBump")
    relief.inputs["Strength"].default_value = .45
    relief.inputs["Distance"].default_value = .43 if finish == "stone" else .17
    links.new(fine.outputs["Fac"], relief.inputs["Height"])
    links.new(relief.outputs["Normal"], bsdf.inputs["Normal"])
    bsdf.inputs["Roughness"].default_value = .77 if finish == "stone" else .63
    if finish == "iron":
        bsdf.inputs["Metallic"].default_value = .57
        bsdf.inputs["Roughness"].default_value = .39
    return mat


def weathering(nodes, links, position, colour):
    """Weather on old masonry (0.27.0), over the stone's own tone: broad patches a few stones
    across, some cleaner and some greyer; rain streaks running down from the copings; and the
    damp, greener foot of the wall where splash and moss darken the lowest courses. Without
    them every course had the same tone from the grass to the battlements, and long runs read
    as wallpaper. Heights are the masonry's own (z up from the ground, WALK_HEIGHT at the walk).
    """
    def node(kind, **inputs):
        n = nodes.new(kind)
        for key, value in inputs.items():
            n.inputs[key].default_value = value
        return n

    split = nodes.new("ShaderNodeSeparateXYZ")
    links.new(position, split.inputs["Vector"])
    # Broad patches: about 30 units across, a tenth brighter or darker.
    patches = node("ShaderNodeTexNoise", Scale=.035, Detail=2.0)
    links.new(position, patches.inputs["Vector"])
    patch_tone = node("ShaderNodeMapRange", **{"From Min": .3, "From Max": .7,
                                               "To Min": .85, "To Max": 1.11})
    links.new(patches.outputs["Fac"], patch_tone.inputs["Value"])
    # Streaks: noise stretched down the wall, strongest under the coping and fading to the foot.
    stretch = node("ShaderNodeVectorMath")
    stretch.operation = "MULTIPLY"
    stretch.inputs[1].default_value = (.55, .55, .035)
    links.new(position, stretch.inputs[0])
    streaks = node("ShaderNodeTexNoise", Scale=1.0, Detail=1.0)
    links.new(stretch.outputs["Vector"], streaks.inputs["Vector"])
    streak = node("ShaderNodeMapRange", **{"From Min": .5, "From Max": .64,
                                           "To Min": 0.0, "To Max": 1.0})
    links.new(streaks.outputs["Fac"], streak.inputs["Value"])
    below_top = node("ShaderNodeMapRange", **{"From Min": 20.0, "From Max": 70.0,
                                              "To Min": 0.0, "To Max": 1.0})
    links.new(split.outputs["Z"], below_top.inputs["Value"])
    # Rain runs down faces, not across the walk and the copings: only where the face is upright.
    facing = nodes.new("ShaderNodeNewGeometry")
    normal = nodes.new("ShaderNodeSeparateXYZ")
    links.new(facing.outputs["Normal"], normal.inputs["Vector"])
    level = node("ShaderNodeMath")
    level.operation = "ABSOLUTE"
    links.new(normal.outputs["Z"], level.inputs[0])
    upright = node("ShaderNodeMapRange", **{"From Min": .2, "From Max": .6,
                                            "To Min": 1.0, "To Max": 0.0})
    links.new(level.outputs["Value"], upright.inputs["Value"])
    on_face = node("ShaderNodeMath")
    on_face.operation = "MULTIPLY"
    links.new(below_top.outputs["Result"], on_face.inputs[0])
    links.new(upright.outputs["Result"], on_face.inputs[1])
    rain = node("ShaderNodeMath")
    rain.operation = "MULTIPLY"
    links.new(streak.outputs["Result"], rain.inputs[0])
    links.new(on_face.outputs["Value"], rain.inputs[1])
    rain_tone = node("ShaderNodeMapRange", **{"From Min": 0.0, "From Max": 1.0,
                                              "To Min": 1.0, "To Max": .7})
    links.new(rain.outputs["Value"], rain_tone.inputs["Value"])
    tone = node("ShaderNodeMath")
    tone.operation = "MULTIPLY"
    links.new(patch_tone.outputs["Result"], tone.inputs[0])
    links.new(rain_tone.outputs["Result"], tone.inputs[1])
    toned = nodes.new("ShaderNodeMixRGB")
    toned.blend_type = "MULTIPLY"
    toned.inputs[0].default_value = 1.0
    links.new(colour, toned.inputs[1])
    grey = nodes.new("ShaderNodeCombineXYZ")
    for axis in ("X", "Y", "Z"):
        links.new(tone.outputs["Value"], grey.inputs[axis])
    links.new(grey.outputs["Vector"], toned.inputs[2])
    # The damp foot: the lowest 18 units darker and a little greener.
    damp = node("ShaderNodeMapRange", **{"From Min": 18.0, "From Max": 1.0,
                                         "To Min": 0.0, "To Max": .75})
    links.new(split.outputs["Z"], damp.inputs["Value"])
    foot = nodes.new("ShaderNodeMixRGB")
    foot.blend_type = "MULTIPLY"
    links.new(damp.outputs["Result"], foot.inputs[0])
    links.new(toned.outputs[0], foot.inputs[1])
    foot.inputs[2].default_value = (.62, .66, .52, 1)
    return foot.outputs[0]


class Cell:
    def __init__(self, index, turn=0, squeeze=1.0, span=1.0):
        self.index = index
        self.turn = math.radians(turn)
        self.squeeze = squeeze
        self.span = span
        self.vertices, self.faces, self.colors = [], [], []
        self.local = []
        self.random = random.Random(412)

    def solid(self, verts, faces, color):
        # Orthographic axes stay plumb; local ground and height match BattleSpace.
        ox = (self.index % 4 - 1.5) * CELL_W
        up = (1.5 - self.index // 4) * CELL_H + CELL_H / 2 - FOOT
        offset = len(self.vertices)
        for x, y, z in verts:
            x *= self.squeeze
            y *= self.span
            a = x * math.cos(self.turn) - y * math.sin(self.turn)
            b = x * math.sin(self.turn) + y * math.cos(self.turn)
            self.vertices.append((ox + a, b + up * DEPTH, z * (.75 / COS) + up * COS))
        self.local.extend(verts)
        self.faces.extend([tuple(offset + v for v in face) for face in faces])
        self.colors.extend([color] * len(faces))

    def box(self, x, y, z, w, d, h, color):
        verts = [(x + sx*w/2, y + sy*d/2, z + sz*h)
                 for sz in (0, 1) for sx, sy in [(-1,-1),(1,-1),(1,1),(-1,1)]]
        self.solid(verts, CUBE_FACES, color)

    def ashlar(self, x, y, z, w, d, h, color, bevel=.7):
        cut = min(w * .22, d * .22, h * .29, bevel)
        west, east = x - w / 2, x + w / 2
        north, south = y - d / 2, y + d / 2
        corners = [(west + cut, north), (east - cut, north), (east, north + cut),
                   (east, south - cut), (east - cut, south), (west + cut, south),
                   (west, south - cut), (west, north + cut)]
        profile = ((z, .94), (z + cut, 1.0), (z + h - cut, 1.0), (z + h, .94))
        vertices = [(x + (a - x) * inset, y + (b - y) * inset, level)
                    for level, inset in profile for a, b in corners]
        faces = [tuple(reversed(range(8))), tuple(range(24, 32))]
        for ring in range(3):
            for i in range(8):
                a, b = ring * 8 + i, ring * 8 + (i + 1) % 8
                faces.append((a, b, b + 8, a + 8))
        self.solid(vertices, faces, color)

    def cone(self, x, y, z, r0, r1, h, sides, color, rotation=0):
        rings = [(x + radius * math.cos(i * math.tau/sides + rotation),
                  y + radius * math.sin(i * math.tau/sides + rotation), zz)
                 for zz, radius in [(z,r0),(z+h,r1)] for i in range(sides)]
        faces = [tuple(reversed(range(sides))), tuple(range(sides, 2*sides))]
        faces += [(i,(i+1)%sides,(i+1)%sides+sides,i+sides) for i in range(sides)]
        self.solid(rings, faces, color)

    def finish(self):
        mesh = bpy.data.meshes.new("Masonry")
        mesh.from_pydata(self.vertices, [], self.faces)
        if any(isinstance(color, tuple) for color in self.colors):
            position = mesh.attributes.new("stonework_position", 'FLOAT_VECTOR', 'POINT')
            position.data.foreach_set("vector", [v for point in self.local for v in point])
        names = list(dict.fromkeys(self.colors))
        for name in names:
            mesh.materials.append(material(name))
        for poly, color in zip(mesh.polygons, self.colors):
            poly.material_index = names.index(color)
        obj = bpy.data.objects.new("Module %02d" % self.index, mesh)
        scene.collection.objects.link(obj)


def rubble(c, spread=49, count=42):
    for _ in range(count):
        x, y = c.random.uniform(-31, 43), c.random.uniform(-spread, spread)
        r = c.random.uniform(2, 8)
        c.cone(x, y, 0, r, r*.65, r*.8, 5, c.random.choice(STONE), c.random.random()*3)


def rampart_breach(field=False, turn=0, span=1.0):
    c = Cell(3, -90 if field else turn, FIELD_SQUEEZE if field else 1.0, span)
    for y, depth in ((-53, 21), (53, 21)):
        wall_footing(c, y, depth)
        for x in (-24, 24):
            for offset in (-5, 6):
                h = c.random.uniform(4, 12)
                c.ashlar(x, y + offset, 3.6, 11, 10, h, c.random.choice(LIMESTONE), 1.0)
    wall_debris(c, 28, 36, 4.8)
    c.finish()


def wall_debris(c, count, span, size):
    for _ in range(count):
        x, y = c.random.uniform(-28, 30), c.random.uniform(-span, span)
        r = c.random.uniform(1.3, size)
        c.cone(x, y, 0, r, r * .55, r * .91, 5,
               c.random.choice(LIMESTONE + DIRT), c.random.uniform(0, math.tau))


def curtain_body(c, stage, rank):
    for k in range(int(HALF // 8)):
        y = -HALF + 8 + 16 * k
        wall_footing(c, y, 16)
        worn = stage == 2 and -20 * K < y < 20 * K
        top = 55 + abs(y) / K * .42 if worn else 75
        end = math.copysign(.7, y) if abs(y) == HALF - 8 else 0.0
        c.box(0, y - end, 4, 54.5, 16 - abs(end) * 2, top - 4, MORTAR)
    for row in range(12):
        z = 3.7 + row * 6.0
        y = -HALF + 1.3
        while y < HALF - 1.7:
            length = min(c.random.uniform(8.7, 18.6), HALF - 1.3 - y)
            mid = y + length / 2
            broken = stage == 2 and -20 * K < mid < 20 * K and z > 55 + abs(mid) / K * .42
            if length > .7 and not broken:
                shades = LIMESTONE + DIRT if row < 2 else LIMESTONE + QUOINS[2:]
                c.ashlar(0, mid, z, 58.1 - min(row, 8) * .43, length - .21, 5.96,
                         c.random.choice(shades), c.random.uniform(.44, .80))
            y += length
        for end in (-1, 1):
            stone_course(c, -27.8, 27.8, end * (HALF - .8), z, 2.14, 5.94,
                         6.0 if row % 2 == 0 else 11.0)
    # Low belt courses cast a small undercut shadow at the visible curtain ends.
    for y in (-HALF + .75, HALF - .75):
        c.ashlar(0, y, 16, 55.9, 1.27, 1.85, LIMESTONE[3], .36)
        c.ashlar(0, y, 65, 56.6, 1.27, 1.98, QUOINS[min(rank, 2)], .38)


def curtain_deck(c, stage):
    # Flagstones pave the wall walk (0.20.0: one stone style for every wall, no timber deck).
    # Three staggered columns of short slabs, so neighbouring rows never share a seam.
    c.ashlar(0, 0, WALK_HEIGHT - 2.3, 26.4, HALF * 2 - .4, .6, MORTAR, .18)
    for column in range(FLAG_COLUMNS):
        y = -HALF + FLAG_STAGGER[column]
        if y > -HALF:
            flagstone(c, column, -HALF, y, stage)
        while y < HALF - .3:
            end = min(y + c.random.uniform(5.5, 9.5), HALF)
            flagstone(c, column, y, end, stage)
            y = end


def flagstone(c, column, a, b, stage):
    spans = [(a, b)] if stage < 2 else [(a, min(b, -18 * K)), (max(a, 19 * K), b)]
    x = (column - (FLAG_COLUMNS - 1) / 2) * FLAG_PITCH
    for start, end in spans:
        if end - start > .5:
            c.ashlar(x + c.random.uniform(-.1, .1), (start + end) / 2,
                     WALK_HEIGHT - 1.9 + c.random.uniform(-.12, .14), FLAG_PITCH - .38,
                     end - start - .42,
                     1.9, c.random.choice(PAVING), .34)


def curtain_coping(c, stage, rank):
    for y in range(int(-HALF) + 4, int(HALF), 8):
        if stage == 2 and -18 * K < y < 19 * K:
            continue
        c.ashlar(0, y, WALK_HEIGHT - 5.4, 62.2, 8.02, 3.85, LIMESTONE[3], .40)
        for x in (-22.5, 22.5):
            outer = x > 0 and abs(y) < 46 * K
            stone = LIMESTONE
            if rank == 1 and outer:
                stone = QUOINS
            if rank >= 2 and outer:
                patched = (y in (-44, -36, -20, -12, 20, 28, 36, 44) if K == 1
                           else y in (-20, -12, 12, 20))
                stone = REPAIR_STONE if patched else QUOINS
            c.ashlar(x, y, WALK_HEIGHT - 2, 17.65, 7.92, 1.95,
                     c.random.choice(stone), .38)
        for x in (-28.9, 28.9):
            outer = x > 0 and -49 * K < y < 45 * K
            broken = outer and stage > 0 and (y in (4, 12, 20) if K == 1 else y in (4, 12))
            rail = 2.1 if broken else 4.4
            c.ashlar(x, y, WALK_HEIGHT - 1.8, 6.2, 7.99, rail,
                     MORTAR if broken else LIMESTONE[0], .42)
            if y % 16 != 4 or broken:
                continue
            guard = rank if outer else 0
            h = GUARD_MERLON_H if guard == 3 else MERLON_H
            c.ashlar(x, y, WALK_HEIGHT + 2.3, 7.4, 10.0, h,
                     QUOINS[guard % len(QUOINS)] if guard else c.random.choice(LIMESTONE), .67)
            c.ashlar(x, y, WALK_HEIGHT + 2.1 + h, 8.03, 10.85, 1.75,
                     QUOINS[0 if guard else 1], .40)
            if guard >= 2:
                # An iron tie returns from the stone cap into the inner shoulder.
                c.ashlar(24.0, y, WALK_HEIGHT - .18, 5.35, 2.6 if guard == 2 else 4.9,
                         .70, BAND, .23)
                for dy in (-.75, .75):
                    c.cone(23.6, y + dy, WALK_HEIGHT + .45, .35, .26, .25, 6, EDGE)


def wall(stage, rank, field=False, turn=0, span=1.0):
    # A field wall turns to run across the field, its outer (decorated) face to the camera.
    c = Cell(rank * 4 + stage, -90 if field else turn, FIELD_SQUEEZE if field else 1.0, span)
    curtain_body(c, stage, rank)
    curtain_coping(c, stage, rank)
    curtain_deck(c, stage)
    if stage == 2:
        # The paving ends over a lowered patch of exposed stone in the damaged core.
        for y in (-14, -4, 6, 16):
            c.ashlar(0, y * K, 56, 51, 9.8 * K, c.random.uniform(2.5, 5.5),
                     c.random.choice(LIMESTONE), .85)
        for x, y in ((-10.0, -18), (4.8, 18), (8.5, -17)):
            c.ashlar(x, y * K, WALK_HEIGHT - 2.1, 5.2, 6.4, 1.9, PAVING[1], .56)
    if stage:
        wall_debris(c, stage * 11, 35 * K, 3.7)
    c.finish()


# The four corners of the ring, one cell each (columns: SiegeRing.corners order NE, NW, SW,
# SE), one row per masonry rank. A corner continues the 64-unit modules it joins: the same
# coping rows, flagstones, rails and merlon rhythm (ring_curtain_64 / ring_front_64), with the
# walk turning inside an L of parapet on the two outer sides. Only a south corner shows its
# face: north of the courtyard the rear and front walls run on south over the corner's face.
# Coordinates below are field offsets from the corner (x east, y south); the curtains carry
# their rank decoration on their east and south parapets, so the corners do too.
CORNER_OUTWARD = ((1, -1), (-1, -1), (-1, 1), (1, 1))
MODULE_HALF = 32.0
RAIL_IN = 25.8


def corner_box(c, x0, x1, y0, y1, z, h, color, bevel=.4):
    c.ashlar((x0 + x1) / 2, -(y0 + y1) / 2, z, abs(x1 - x0), abs(y1 - y0), h, color, bevel)


def grid_pieces(lo, hi, step=8.0, phase=-28.0):
    """Cuts [lo, hi] at the module's joints (every step, centred on phase)."""
    cuts = [lo]
    edge = phase - step / 2
    while edge < hi:
        if edge > lo + .3:
            cuts.append(edge)
        edge += step
    cuts.append(hi)
    return [(a, b) for a, b in zip(cuts, cuts[1:]) if b - a > .3]


def corner_band(sign, near, far):
    """The span from `near` to `far` units out on the side `sign` points to."""
    a, b = sign * near, sign * far
    return min(a, b), max(a, b)


def ring_corner(corner, rank):
    c = Cell(rank * 4 + corner)
    ex, ey = CORNER_OUTWARD[corner]
    south = ey > 0
    if south:
        corner_face(c, ex)
    # Coping: rows across the corner as on the side runs, flush with the joints inside.
    x0, x1 = corner_band(ex, -MODULE_HALF, 31.1)
    for a, b in grid_pieces(*corner_band(ey, -MODULE_HALF, 31.1)):
        corner_box(c, x0, x1, a, b, WALK_HEIGHT - 5.4, 3.85, LIMESTONE[3], .40)
    corner_walk(c, ex, ey, rank)
    corner_parapets(c, ex, ey, rank)
    c.finish()


def corner_face(c, ex):
    # The south face continues the bottom run's coursed face; its west or east end is the
    # outer corner, battered like the curtain.
    x0, x1 = corner_band(ex, -MODULE_HALF, 31.5)
    corner_box(c, x0, x1, -31.5, 31.5, .05, 3.8, DIRT[0], .84)
    corner_box(c, x0, x1, -30.05, 30.05, 3.5, 2.2, LIMESTONE[3], .55)
    x0, x1 = corner_band(ex, -MODULE_HALF, 27.25)
    c.box((x0 + x1) / 2, 0, 4, x1 - x0, 54.5, WALK_HEIGHT - 8, MORTAR)
    for row in range(12):
        z = 3.7 + row * 6.0
        face = 29.05 - min(row, 8) * .215
        lo, hi = corner_band(ex, -MODULE_HALF, face)
        x = lo
        while x < hi - .3:
            length = min(c.random.uniform(8.7, 18.6), hi - x)
            shades = LIMESTONE + DIRT if row < 2 else LIMESTONE + QUOINS[2:]
            c.ashlar(x + length / 2, 0, z, length - .21, face * 2, 5.96,
                     c.random.choice(shades), c.random.uniform(.44, .80))
            x += length
    for _ in range(12):
        if c.random.random() < .45:
            continue
        r = c.random.uniform(1.2, 3.1)
        x = c.random.uniform(*corner_band(ex, -MODULE_HALF + 1, 30.5))
        c.cone(x, -31.9 + c.random.uniform(-.5, .5), 0, r, r * .55,
               c.random.uniform(.9, 2.6), 6, c.random.choice(MOSS), c.random.uniform(0, math.tau))


def corner_walk(c, ex, ey, rank):
    # Flagstones: the side run's two columns come through the corner to the outer shoulder;
    # the rear or front wall's columns stop at them.
    x0, x1 = corner_band(ex, -MODULE_HALF, 13.2)
    corner_box(c, x0, x1, -13.2, 13.2, WALK_HEIGHT - 2.3, .6, MORTAR, .18)
    y0, y1 = corner_band(ey, -MODULE_HALF, -13.2)
    corner_box(c, -13.2, 13.2, y0, y1, WALK_HEIGHT - 2.3, .6, MORTAR, .18)
    half = (FLAG_PITCH - .38) / 2
    for column in range(FLAG_COLUMNS):
        across = (column - (FLAG_COLUMNS - 1) / 2) * FLAG_PITCH
        for a, b in flag_runs(c, MODULE_HALF + 13.2, column):
            x0, x1 = sorted((ex * (a - MODULE_HALF), ex * (b - MODULE_HALF)))
            corner_flag(c, x0, x1, across - half, across + half)
        for a, b in flag_runs(c, MODULE_HALF - 13.2, column):
            y0, y1 = sorted((ey * (a - MODULE_HALF), ey * (b - MODULE_HALF)))
            corner_flag(c, across - half, across + half, y0, y1)
    # Shoulders: an L along the outer parapets, a square at the inner corner. The curtains
    # dress the shoulder of their east and south parapets by rank.
    outer = corner_band(ey, 13.675, 31.325)
    for a, b in grid_pieces(*corner_band(ex, -MODULE_HALF, 31.325)):
        corner_box(c, a, b, *outer, WALK_HEIGHT - 2, 1.95, shoulder(c, rank, ey > 0), .38)
    side = corner_band(ex, 13.675, 31.325)
    for a, b in grid_pieces(*corner_band(ey, -MODULE_HALF, 13.675)):
        corner_box(c, *side, a, b, WALK_HEIGHT - 2, 1.95, shoulder(c, rank, ex > 0), .38)
    inner = corner_band(ey, -MODULE_HALF, -13.675)
    for a, b in grid_pieces(*corner_band(ex, -MODULE_HALF, -13.675)):
        corner_box(c, a, b, *inner, WALK_HEIGHT - 2, 1.95, shoulder(c, rank, ey < 0), .38)


def shoulder(c, rank, dressed):
    if not dressed or rank == 0:
        return c.random.choice(LIMESTONE)
    if rank >= 2 and c.random.random() < .45:
        return c.random.choice(REPAIR_STONE)
    return c.random.choice(QUOINS)


def flag_runs(c, length, column):
    """Slabs from the joint inward: the second column starts half a slab late, as on the
    curtains, so neighbouring rows never share a seam."""
    stagger = FLAG_STAGGER[column]
    runs = [(0.0, stagger)] if stagger else []
    t = runs[-1][1] if runs else 0.0
    while t < length - .3:
        end = min(t + c.random.uniform(5.5, 9.5), length)
        runs.append((t, end))
        t = end
    return [(a, b) for a, b in runs if b - a > .5]


def corner_flag(c, x0, x1, y0, y1):
    corner_box(c, x0 + .15, x1 - .15, y0 + .1, y1 - .1,
               WALK_HEIGHT - 1.9 + c.random.uniform(-.08, .1), 1.9,
               c.random.choice(PAVING), .34)


def corner_parapets(c, ex, ey, rank):
    # Rails: the side run's outer rail spans the corner, the end wall's stops at it; the two
    # inner rails meet in one post. Merlons keep each run's rhythm (every 16 units, 10 long, as
    # the 64-unit modules laid out at their own length), a square merlon caps the outer corner
    # and the nearest merlons give way to it.
    rail_y = corner_band(ey, RAIL_IN, MODULE_HALF)
    for a, b in grid_pieces(*corner_band(ex, -MODULE_HALF, MODULE_HALF)):
        corner_box(c, a, b, *rail_y, WALK_HEIGHT - 1.8, 4.4, LIMESTONE[0], .42)
    rail_x = corner_band(ex, RAIL_IN, MODULE_HALF)
    for a, b in grid_pieces(*corner_band(ey, -MODULE_HALF, RAIL_IN)):
        corner_box(c, *rail_x, a, b, WALK_HEIGHT - 1.8, 4.4, LIMESTONE[0], .42)
    post_x = corner_band(ex, -MODULE_HALF, -RAIL_IN)
    post_y = corner_band(ey, -MODULE_HALF, -RAIL_IN)
    corner_box(c, *post_x, *post_y, WALK_HEIGHT - 1.8, 4.4, LIMESTONE[0], .42)
    cap = (*corner_band(ex, RAIL_IN, 32.6), *corner_band(ey, RAIL_IN, 32.6))
    merlons = [(cap, 0)]
    for along in (-28, -12, 4, 20):
        dressed = ey > 0 and -22 <= along <= 18
        box = (along - 4.95, along + 4.95, *corner_band(ey, 25.2, 32.6))
        merlons.append((box, rank if dressed else 0))
    for along in (-20, -4, 12, 28):
        dressed = ex > 0 and -18 <= along <= 22
        merlons.append(((*corner_band(ex, 25.2, 32.6), along - 4.95, along + 4.95),
                        rank if dressed else 0))
    for box, guard in merlons[1:]:
        if apart(box, cap):
            merlon(c, box, guard)
    merlon(c, cap, 0)


def apart(a, b, gap=1.2):
    return a[1] + gap <= b[0] or b[1] + gap <= a[0] or a[3] + gap <= b[2] or b[3] + gap <= a[2]


def merlon(c, box, guard):
    x0, x1, y0, y1 = box
    h = GUARD_MERLON_H if guard == 3 else MERLON_H
    color = QUOINS[guard % len(QUOINS)] if guard else c.random.choice(LIMESTONE)
    corner_box(c, x0, x1, y0, y1, WALK_HEIGHT + 2.3, h, color, .67)
    corner_box(c, x0 - .3, x1 + .3, y0 - .4, y1 + .4, WALK_HEIGHT + 2.1 + h, 1.75,
               QUOINS[0 if guard else 1], .40)


def gallery():
    c = Cell(15)
    # The low perimeter return runs along X. Its 108-unit module repeats end to end.
    c.box(0, 0, 0, 108, 28, 44, MORTAR)
    for row in range(8):
        z = 1 + row * 5.6
        for y in (-14.15, 14.15):
            stone_course(c, -54, 54, y, z, 2.55, 5.55, 6 if row % 2 else 10)
    for x in range(-45, 54, 18):
        c.ashlar(x, 0, 0, 18, 33, 3.1, DIRT[0], .68)
        c.ashlar(x, 0, 38.5, 18, 32, 3.05, LIMESTONE[2], .51)
        c.ashlar(x, 0, 43.8, 17.95, 30, 3.2, c.random.choice(LIMESTONE), .40)
        for y in (-13, 13):
            c.ashlar(x, y, 46.5, 17.95, 5.2, 2.8, LIMESTONE[0], .35)
            c.ashlar(x, y, 49, 9.7, 6.3, 6.4, c.random.choice(LIMESTONE), .65)
            c.ashlar(x, y, 55.15, 10.1, 6.8, 1.55, QUOINS[1], .42)
    c.finish()


def wall_footing(c, y, depth):
    c.ashlar(0, y, .05, 63.0, depth - .14, 3.8, DIRT[0], .84)
    c.ashlar(0, y, 3.5, 60.1, depth - .12, 2.2, LIMESTONE[3], .55)
    for x in (-31.9, 31.9):
        moss(c, x, y - depth / 2, y + depth / 2)


def moss(c, x, a, b):
    # Damp and moss creep up the foot of the masonry in clumps, never as an even band.
    for _ in range(int((b - a) / 5)):
        if c.random.random() < .45:
            continue
        y = c.random.uniform(a + 1, b - 1)
        r = c.random.uniform(1.2, 3.1)
        c.cone(x + c.random.uniform(-.5, .5), y, 0, r, r * .55, c.random.uniform(.9, 2.6), 6,
               c.random.choice(MOSS), c.random.uniform(0, math.tau))


# The keep's warm limestone (docs/art/ENVIRONMENT_PRODUCTION.md, material 01): blocks of
# different tone; the last two widen the spread so no course reads as an even grid.
LIMESTONE = [(color, "stone") for color in ("a19174", "b2a084", "aca084", "928667", "a38f72",
                                            "bba585", "8c7b5f")]
MOSS = [("5d6635", "stone"), ("6b7340", "stone"), ("4d5531", "stone"), ("75704a", "stone")]
QUOINS = [(color, "stone") for color in ("c6b392", "c3a988", "b5a58c")]
REPAIR_STONE = [(color, "stone") for color in ("bfc2b1", "a8aea0", "b3b8a4")]
# Lime mortar is pale: dark joints round every block made the coursed wall read as brick.
MORTAR = ("7d7462", "stone")
DIRT = [("746a4e", "stone"), ("767747", "stone"), ("5c613b", "stone")]
# The wall walk's paving: the coping's limestone, a shade cooler and more worn. The spread
# runs from trodden dark slabs to a few fresh pale ones, so the walk reads as single stones
# on the side runs instead of one pale strip (0.24.0).
# Keep seven entries: the bakes draw from it with random.choice, and its length steers the
# random stream that also places rubble and the overgrowth on it.
PAVING = [(color, "stone") for color in ("9d9078", "a89a80", "857a63", "bcaf91", "a09379",
                                          "7a705b", "ab9e83")]
# Merlons stand tall enough to throw their shadow across the walk (0.24.0; 8 read as a
# saw-tooth edge on the side runs); the guard's dressed merlons stand taller still.
MERLON_H, GUARD_MERLON_H = 13.0, 17.0
# The walk is paved in three columns of short slabs (two long ones read as boards).
FLAG_COLUMNS, FLAG_PITCH = 3, 8.73
FLAG_STAGGER = (0.0, 3.6, 1.7)
PLANKS = [(color, "oak") for color in ("805437", "885b3c", "94613d", "745137", "9c6c45")]
BAND, EDGE = ("3f4645", "iron"), ("88928b", "iron")


def stone_course(c, left, right, y, z, depth, height, phase):
    length = right - left
    cuts = [left] + [left + phase + i * 11.5 for i in range(9)
                    if 3 < phase + i * 11.5 < length - 3] + [right]
    for a, b in zip(cuts, cuts[1:]):
        shade = c.random.choice(LIMESTONE if z > 3 else LIMESTONE + DIRT)
        c.ashlar((a + b) / 2, y + c.random.uniform(-.38, .22),
                 z + c.random.uniform(-.19, .19), b - a - .26, depth,
                 height + c.random.uniform(-.2, .2), shade, .55)


# These dimensions are local to the gate atlas. The surrounding curtain uses the same pivot.
ROAD_HALF_WIDTH = 25.0
WELL_LEFT, WELL_RIGHT = -3.0, 11.0
GRILLE_LEFT, GRILLE_RIGHT = 16.8, 23.5


def gate_jamb(c, side, height, depth):
    length = depth / 2 - ROAD_HALF_WIDTH
    y = side * (ROAD_HALF_WIDTH + length / 2)
    c.ashlar(0, y, .05, 63.0, length - .12, min(3.8, height), DIRT[0], .72)
    c.box(0, y, 2.5, 54.0, length - .2, height - 2.5, MORTAR)
    for level in range(3, height, 6):
        for row in range(4):
            center = y + (row - 1.5) * length / 4
            color = c.random.choice(LIMESTONE if level > 5 else LIMESTONE + DIRT)
            c.ashlar(0, center, level, 56.7, length / 4 - .16, min(5.9, height - level),
                     color, .49)
        face = side * (depth / 2 - 1.2)
        stone_course(c, -27.0, 27.0, face, level, 1.25, min(5.8, height - level),
                     11 if level % 12 > 3 else 5)


def gate_paving(c, left, right, z):
    # Keep the tiles inside both the road band and their X bounds.
    c.ashlar((left + right) / 2, 0, z - .8, right - left, 50, .8, MORTAR, .22)
    for row in range(7):
        depth = 50.0 / 7
        y = -25 + (row + .5) * depth
        cuts = [left]
        cuts.extend(left + phase for phase in range(4 if row % 2 else 8, 64, 9)
                    if phase < right - left - 2)
        cuts.append(right)
        for a, b in zip(cuts, cuts[1:]):
            color = c.random.choice(LIMESTONE[1:4])
            c.ashlar((a + b) / 2, y, z, b - a - .24, depth - .23, .69, color, .34)


def detailed_threshold(c, damage, depth):
    gate_paving(c, -31.5, 31.5, -.57)
    if damage < 2:
        return
    for _ in range(8 if damage == 2 else 24):
        x = c.random.uniform(-28, 28)
        y = c.random.choice((-1, 1)) * c.random.uniform(27, min(depth / 2 - 2, 58))
        size = c.random.uniform(1.2, 3.35)
        c.cone(x, y, 0, size, size * .46, size * .71, 6,
               c.random.choice(LIMESTONE + DIRT), c.random.random() * math.tau)


def gate_arch(c):
    # The barrel vault runs along X. Its two faces are edge-on to the battle camera.
    radius, rise, spring = 25.0, 21.0, 44.0
    for i in range(12):
        a, b = math.pi * i / 12 + .006, math.pi * (i + 1) / 12 - .006
        section = [
            (math.cos(angle) * (radius + rim), spring + math.sin(angle) * (rise + rim))
            for angle, rim in ((a, 0), (a, 6), (b, 6), (b, 0))
        ]
        # Leave both the shaft and the outer slot uninterrupted.
        for x0, x1 in ((-31.5, WELL_LEFT), (WELL_RIGHT, GRILLE_LEFT),
                       (GRILLE_RIGHT, 31.5)):
            c.solid([(x, y, z) for x in (x0, x1) for y, z in section],
                    CUBE_FACES, LIMESTONE[i % len(LIMESTONE)])


def rampart_walk(c, damage, gate=False, depth=WALL_DEPTH):
    # The same footprint, side rails and deck cap connect both modules without an overlay.
    step = 8
    for y in range(-depth // 2 + step // 2, depth // 2, step):
        if gate and abs(y) < 28:
            continue
        fallen = not gate and damage == 2 and -13 < y < 26
        if fallen:
            continue
        c.ashlar(0, y, WALK_HEIGHT - 4.9, 62.2, step + .02, 3.4, QUOINS[1], .48)
        for x in (-22.5, 22.5):
            c.ashlar(x, y, WALK_HEIGHT - 2, 17.7, step - .13, 1.95,
                     c.random.choice(LIMESTONE), .41)
        for column in range(FLAG_COLUMNS):
            x = (column - (FLAG_COLUMNS - 1) / 2) * FLAG_PITCH
            c.ashlar(x, y + (column % 2) * 2.0 - 1.0, WALK_HEIGHT - 1.95, FLAG_PITCH - .38,
                     step - .4, 1.95, c.random.choice(PAVING), .31)
        for x in (-28.9, 28.9):
            c.ashlar(x, y, WALK_HEIGHT - 1.8, 6.2, step, 4.4, LIMESTONE[0], .46)
            opening = damage and x > 0 and -3 < y <= 14 + 8 * (damage - 1)
            if gate and x > 0:
                opening = opening or (damage > 0 and y == 36) or (damage == 2 and y == -28)
            if y % 16 == 4 and not opening:
                height = MERLON_H
                c.ashlar(x, y, WALK_HEIGHT + 2.3, 7.4, 9.9, height,
                         c.random.choice(LIMESTONE), .60)
                c.ashlar(x, y, WALK_HEIGHT + 2.1 + height, 8.03, 10.6, 1.7, QUOINS[1], .52)


def gate_roof(c, damage, depth):
    rampart_walk(c, damage, gate=True, depth=depth)
    # Small coping stones form the west/east walks along the rectangular well.
    for left, right in ((-31.5, WELL_LEFT), (WELL_RIGHT, GRILLE_LEFT),
                        (GRILLE_RIGHT, 31.5)):
        width = right - left
        x = (left + right) / 2
        c.ashlar(x, 0, WALK_HEIGHT - 4.4, width, 50, 3.75, LIMESTONE[3], .47)
        for row in range(5):
            y = (row - 2) * 10
            tone = LIMESTONE[(row + (1 if x < 0 else 2)) % len(LIMESTONE)]
            c.ashlar(x, y, WALK_HEIGHT - .85, width - .38, 9.8, .95, tone, .29)
    for x in (WELL_LEFT - .85, WELL_RIGHT + .79):
        for y in (-20, -10, 0, 10, 20):
            c.ashlar(x, y, WALK_HEIGHT - .92, 1.58, 9.8, 1.18, QUOINS[2], .29)

    # The shallow cutaway projects the true floor motif into the top opening.
    # At this camera pitch the ground on the same Y band is 60 px below the opening.
    gate_paving(c, WELL_LEFT + .2, WELL_RIGHT - .2, WALK_HEIGHT - 7.4)


def empty_foundation(c):
    # A low worn footprint identifies vacant slots beside the walk.
    for row in range(4):
        for column in range(5):
            x = -23 + column * 10 + (row % 2) * 4
            y = (row - 1.5) * 9
            if (row, column) in ((0, 0), (0, 4), (3, 0), (3, 4)):
                continue
            c.ashlar(x + c.random.uniform(-.7, .7), y, -.3, c.random.uniform(8.3, 9.9),
                     c.random.uniform(7.6, 8.8), c.random.uniform(1.4, 2.4),
                     c.random.choice(DIRT + LIMESTONE[:1]), 1.08)
    for x, y in ((-22, -13), (22, -13), (-22, 14), (22, 14)):
        c.ashlar(x, y, 0, 5.8, 6.2, c.random.uniform(2.3, 3.7), LIMESTONE[3], .76)
    for _ in range(25):
        x, y = c.random.uniform(-29, 29), c.random.uniform(-20, 20)
        r = c.random.uniform(.45, 1.55)
        c.cone(x, y, 0, r, r * .61, r * .8, 5, c.random.choice(DIRT))


def gate_doors(c, closed):
    x = (WELL_LEFT + WELL_RIGHT) / 2
    if closed:
        c.ashlar(x, 0, WALK_HEIGHT - 8.0, 7.8, 49, 9.3, PLANKS[3], .48)
        for i in range(6):
            y = (i - 2.5) * 8.05
            c.ashlar(x, y, WALK_HEIGHT + .65, 7.6, 7.9, 1.3, PLANKS[i % len(PLANKS)], .32)
        for y in (-16, 0, 16):
            c.ashlar(x, y, WALK_HEIGHT + 1.8, 8.25, 2.55, .74, BAND, .23)
        return
    # The hinges fold the leaves onto the north end of the opening.
    c.ashlar(x, 22.4, WALK_HEIGHT - 8.0, 12.1, 3.45, 8.55, PLANKS[3], .45)
    for i in range(4):
        plank_x = x + (i - 1.5) * 2.81
        c.ashlar(plank_x, 20.8, WALK_HEIGHT - 7.45, 2.75, .85, 7.5, PLANKS[i], .24)
    c.ashlar(x, 20.15, WALK_HEIGHT - 2.9, 11.9, .66, 1.3, BAND, .16)


def gate_grille(c, lowered):
    x = (GRILLE_LEFT + GRILLE_RIGHT) / 2
    c.ashlar(x, 0, WALK_HEIGHT - 4, GRILLE_RIGHT - GRILLE_LEFT, 49.9, .9,
             ("242723", "stone"), .28)
    for y in (-23, 23):
        c.ashlar(x, y, WALK_HEIGHT - 1.7, 7.45, 3.6, 3.5, BAND, .34)
    if lowered:
        return
    for y in range(-20, 21, 5):
        c.ashlar(x, y, WALK_HEIGHT + .35, 2.2, 2.24, 9.3, BAND, .23)
        c.ashlar(x + .83, y - .54, WALK_HEIGHT + 1.4, .55, .61, 7.2, EDGE, .13)
        c.cone(x, y, WALK_HEIGHT - 1.5, .31, 1.2, 2.9, 4, EDGE, math.pi / 4)
    c.ashlar(x, 0, WALK_HEIGHT + 9.0, 3.6, 47, 2.7, BAND, .41)
    c.ashlar(x, 0, WALK_HEIGHT + 11.4, 3.46, 47, .91, EDGE, .22)


TOWER_PALETTE = {
    "lime": LIMESTONE, "quoins": QUOINS, "dirt": DIRT, "mortar": MORTAR,
    "lead": ("5a6068", "iron"), "iron": BAND, "edge": EDGE, "moss": MOSS,
}


def detailed_gatehouse(index, damage, leaves=False, grate=False, turn=0):
    c = Cell(index, turn)
    depth = WALL_DEPTH // 2 if HALF_MODULE else WALL_DEPTH
    detailed_threshold(c, damage, depth)
    for side in (-1, 1):
        gate_jamb(c, side, 8 if damage == 3 else 76, depth)
    if damage < 3:
        gate_arch(c)
        gate_roof(c, damage, depth)
        gate_doors(c, leaves)
        gate_grille(c, grate)
        gate_towers.towers(c, TOWER_PALETTE, damage)
    else:
        gate_towers.stumps(c, TOWER_PALETTE)
    c.finish()


def north_postern(index, opened):
    """Under the same north curtain's wall walk; no new silhouette of a front gatehouse."""
    c = Cell(index, -90)
    half, spring, rise, rim = 23.0, 45.0, 19.0, 4.2
    c.box(0, 0, -.85, 63.9, 64.0, .85, MORTAR)
    for x in range(-28, 29, 8):
        for y in (-18.5, -9.0, .5, 10.0, 19.0):
            c.ashlar(x, y, -.45, 7.8, 8.8, .60, c.random.choice(PAVING), .12)
    for z in range(2, 75, 6):
        aperture = half
        if z > spring:
            aperture *= math.sqrt(max(0.0, 1.0 - ((z - spring) / rise) ** 2))
        if aperture < 1.0:
            c.ashlar(0, 0, z, 58.0, 63.8, 5.95, c.random.choice(LIMESTONE), .53)
            continue
        for side in (-1, 1):
            c.ashlar(0, side * (32 + aperture) * .5, z, 58.6, 32 - aperture,
                     5.94, c.random.choice(LIMESTONE), .53)
    c.box(0, 0, spring + rise + .2, 58.0, 63.8, rim + 3.4, MORTAR)
    for forward in (-30.8, 30.8):
        for side in (-1, 1):
            for z in range(0, 45, 6):
                c.ashlar(forward, side * (half + rim * .5), z, 3, rim, 5.95,
                         LIMESTONE[(z // 6) % len(LIMESTONE)], .45)
        for i in range(11):
            a, b = math.pi * i / 11 + .01, math.pi * (i + 1) / 11 - .01
            ring = [(r * math.cos(t), spring + v * math.sin(t))
                    for t, r, v in [(a, half, rise), (a, half + rim, rise + rim),
                                    (b, half + rim, rise + rim), (b, half, rise)]]
            c.solid([(forward + x, y, z) for x in (-1.4, 1.4) for y, z in ring],
                    CUBE_FACES, QUOINS[i % len(QUOINS)])
    for side in (-1, 1):
        for plank in range(5):
            y = side * (2.4 + plank * 4.35)
            height = spring + rise * math.sqrt(max(0.0, 1.0 - (y / half) ** 2)) - 1.1
            if opened:
                c.ashlar(27.5 - plank * 4.35, side * 22.1, .25, 4.22, 2.5, height * .76,
                         PLANKS[plank], .26)
            else:
                c.ashlar(24.2, y, .25, 2.5, 4.22, height, PLANKS[plank], .26)
        if not opened:
            for z in (13.0, 36.0):
                c.ashlar(25.55, side * 11.4, z, .8, 21.6, 2.1, BAND, .12)
                for y in (3, 10, 19):
                    c.box(26.0, side * y, z + .6, .35, .65, .65, EDGE)
    # The coping, flagstones and merlons of the 64-unit modules beside it, laid out at their
    # own length as the ring curtains are (HALF), above the arch.
    global HALF, K
    c.box(0.0, 0.0, 73.0, 56.8, 63.8, 6.0, MORTAR)
    saved = HALF, K
    HALF, K = 32.0, .5
    curtain_coping(c, 0, 0)
    curtain_deck(c, 0)
    HALF, K = saved
    c.finish()


if NORTH_POSTERN:
    north_postern(0, False)
    north_postern(1, True)
elif GATEHOUSE:
    turn = 180 if RING_REAR else 0
    for damage in range(3):
        for closure in range(4):
            detailed_gatehouse(damage * 4 + closure, damage, bool(closure & 1), bool(closure & 2),
                               turn)
    detailed_gatehouse(12, 3, turn=turn)
elif RING_CURTAIN:
    turn = 0 if RING_FRONT else -90
    for rank in range(4):
        for damage in range(3):
            wall(damage, rank, turn=turn)
    rampart_breach(turn=turn, span=.5 if HALF_MODULE else 1.0)
elif RING_CORNERS:
    for rank in range(4):
        for corner in range(4):
            ring_corner(corner, rank)
elif FIELD:
    for rank in range(4):
        for damage in range(3):
            wall(damage, rank, True)
    rampart_breach(True)
else:
    for rank in range(4):
        for damage in range(3):
            wall(damage, rank)
    rampart_breach()

    foundation = Cell(7)
    empty_foundation(foundation)
    foundation.finish()

    burnt = Cell(11, -15)
    rubble(burnt, 14, 25)
    for x, y, h in [(-15, -10, 19), (17, -9, 10), (-14, 10, 12), (15, 11, 6)]:
        burnt.box(x, y, 0, 3, 3, h, "43352c")
    burnt.finish()

    gallery()

if GROWTH:
    from bd import overgrowth

    def cell_origin(index):
        up = (1.5 - index // 4) * CELL_H + CELL_H / 2 - FOOT
        return Vector(((index % 4 - 1.5) * CELL_W, up * DEPTH, up * COS))

    def cell_frame(index):
        top = (2 - index // 4) * CELL_H
        ox = (index % 4 - 1.5) * CELL_W
        return ox - CELL_W / 2, ox + CELL_W / 2, top - CELL_H, top

    masonry = [o for o in scene.collection.objects if o.name.startswith("Module")]
    # Burnt rubble and the bare foundation stay bare.
    bare = {7, 11} if not (GATEHOUSE or RING_CURTAIN or RING_CORNERS or FIELD) else set()
    cells = [int(o.name.split()[-1]) for o in masonry]
    overgrowth.grow(masonry, GROWTH, [i for i in cells if i not in bare], cell_origin,
                    cell_frame, .75 / COS, index=VARIANT,
                    run_span=None if GATEHOUSE or RING_CORNERS or FIELD else
                    (64.0 if HALF_MODULE else 128.0))
    OUT.parent.mkdir(parents=True, exist_ok=True)
    scene.render.filepath = str(OUT)

camera_data = bpy.data.cameras.new("Oblique")
cam = bpy.data.objects.new("Camera", camera_data)
scene.collection.objects.link(cam)
cam.location = (0,-1300*COS,1300*DEPTH)
cam.rotation_euler = (-cam.location).to_track_quat('-Z','Y').to_euler()
camera_data.type = 'ORTHO'
camera_data.ortho_scale = CELL_H*4
camera_data.clip_end = 4000
scene.camera = cam

sun = bpy.data.lights.new("Afternoon sun",'SUN')
sun.energy, sun.angle = 2.4,.12
sun.color = (1,.91,.77)
light = bpy.data.objects.new("Sun",sun)
scene.collection.objects.link(light)
light.rotation_euler = Vector((.6,.48,-1)).to_track_quat('-Z','Y').to_euler()
fill = bpy.data.lights.new("Reflected courtyard light", 'SUN')
fill.energy, fill.angle = .69, .4
fill.color = (.95, .94, .97)
reflected = bpy.data.objects.new("Courtyard light", fill)
scene.collection.objects.link(reflected)
reflected.rotation_euler = Vector((-.72, .75, -.44)).to_track_quat('-Z', 'Y').to_euler()
scene.world = bpy.data.worlds.new("Sky")
scene.world.use_nodes = True
# A warm grey sky: a blue one cooled the limestone below the keep's (material 01).
scene.world.node_tree.nodes["Background"].inputs[0].default_value = (.58,.58,.6,1)
scene.world.node_tree.nodes["Background"].inputs[1].default_value = .84
scene.render.engine = 'CYCLES'
scene.cycles.samples = 24 if NORTH_POSTERN else 28 if GATEHOUSE else 44
scene.cycles.use_denoising = False
scene.render.film_transparent = True
scene.view_settings.view_transform = 'Standard'
scene.render.resolution_x,scene.render.resolution_y = CELL_W*8,CELL_H*8
scene.render.resolution_percentage = 100
if NORTH_POSTERN:
    # Two 384 x 448 cells, compressed to a single row of the familiar gate atlas.
    scene.render.use_border = True
    scene.render.use_crop_to_border = True
    scene.render.border_min_x, scene.render.border_max_x = 0.0, .5
    scene.render.border_min_y, scene.render.border_max_y = .75, 1.0
scene.render.image_settings.color_mode = 'RGBA'
scene.render.filepath = str(OUT)
if GROWTH:
    scene.cycles.samples = 24
bpy.ops.render.render(write_still=True)

if NORTH_POSTERN:
    # The masonry above the new arch is not a different wall. Reuse the original
    # half-module bake for the upper walk and the outer edges, feathering only the
    # stone apron around the opening. Both inputs use the same Blender camera/pivot.
    from array import array

    opening = bpy.data.images.load(str(OUT), check_existing=False)
    curtain = bpy.data.images.load(str(ART / "ring_curtain_64.png"), check_existing=False)
    wide, high = opening.size
    single, base_width, base_height = wide // 2, *curtain.size
    image = array("f", [0.0]) * (wide * high * 4)
    baseline = array("f", [0.0]) * (base_width * base_height * 4)
    opening.pixels.foreach_get(image)
    curtain.pixels.foreach_get(baseline)
    for y in range(high):
        above_arch = max(0.0, min(1.0, (high - 1 - y - 270) / 10.0))
        source = (y + base_height - high) * base_width
        for x in range(wide):
            local = x % single
            edge = max(0.0, min(1.0, (69.0 - abs(local - single * .5)) / 10.0))
            blend = above_arch * edge
            source_pixel, dest = (source + local) * 4, (y * wide + x) * 4
            for channel in range(4):
                image[dest + channel] = (
                    baseline[source_pixel + channel] * (1.0 - blend)
                    + image[dest + channel] * blend
                )
    opening.pixels.foreach_set(image)
    opening.filepath_raw = str(OUT)
    opening.save()
