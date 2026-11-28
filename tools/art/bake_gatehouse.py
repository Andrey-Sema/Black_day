"""Bake the siege's modular oblique sprites with Blender 4.3+, without add-ons.

blender -b -t 3 -P tools/art/bake_gatehouse.py
blender -b -t 3 -P tools/art/bake_gatehouse.py -- --gatehouse
The origin of each 192 x 224 world-unit cell is the centre of its footprint.
"""
import math
import random
import sys
from pathlib import Path

import bpy
from mathutils import Vector

ART = Path(__file__).resolve().parents[2] / "assets/art/fortress/march"
GATEHOUSE = "--gatehouse" in sys.argv
OUT = ART / ("gatehouse.png" if GATEHOUSE else "ramparts.png")
CELL_W, CELL_H, FOOT = 192, 224, 173
# The timber surface meets the tactical wall height in data/siege.json.
WALK_HEIGHT, WALL_DEPTH = 80, 128
DEPTH = .66
COS = math.sqrt(1 - DEPTH ** 2)
STONE = ["afa990", "bcb497", "a29881", "cac1a2", "aca48c", "b8ab8c"]
LIGHT, WOOD, OAK, IRON = "d6c7a1", "745037", "50392e", "43494a"
SLATES = ["415868", "516777", "394b59", "5b7080"]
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
    links.new(speck.outputs[0], bsdf.inputs["Base Color"])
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


class Cell:
    def __init__(self, index, turn=0):
        self.index = index
        self.turn = math.radians(turn)
        self.vertices, self.faces, self.colors = [], [], []
        self.local = []
        self.random = random.Random(412)

    def solid(self, verts, faces, color):
        # Orthographic axes stay plumb; local ground and height match BattleSpace.
        ox = (self.index % 4 - 1.5) * CELL_W
        up = (1.5 - self.index // 4) * CELL_H + CELL_H / 2 - FOOT
        offset = len(self.vertices)
        for x, y, z in verts:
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


def wall(stage):
    c = Cell(stage)
    if stage == 3:
        rubble(c, 57)
        wall_footing(c, -47, 30)
        wall_footing(c, 47, 29)
        c.finish()
        return

    for y in range(-56, 57, 16):
        wall_footing(c, y, 16)
        opening = stage == 2 and -9 <= y <= 23
        top = 47 + abs(y) * .8 if opening else 76.5
        c.box(0, y, 3.5, 54, 15.9, top - 3.5, MORTAR)
    for row in range(13):
        z = 3 + row * 5.8
        y = -64.0
        while y < 63.7:
            length = min(c.random.uniform(9, 17), 64 - y)
            mid = y + length / 2
            beyond_break = stage == 2 and -14 < mid < 31 and z >= 47 + abs(mid) * .8
            if length > .6 and not beyond_break:
                shade = c.random.choice(LIMESTONE if row > 1 else LIMESTONE + DIRT)
                c.ashlar(0, mid, z, 57 - min(row, 8) * .46, length - .26, 5.72, shade, .56)
            y += length
    for row in range(12):
        z = 5 + row * 5.8
        stone_course(c, -26.5, 26.5, -63.3, z, 1.45, 5.62, 5 if row % 2 == 0 else 11)
    rampart_walk(c, stage)
    if stage:
        rubble(c, 37, stage * 13)
    c.finish()


def wall_footing(c, y, depth):
    c.ashlar(0, y, .05, 63.0, depth - .14, 3.8, DIRT[0], .84)
    c.ashlar(0, y, 3.5, 60.1, depth - .12, 2.2, LIMESTONE[3], .55)


def turret(c, x, y, radius, base, height, roof=True):
    rot = math.pi/8
    c.cone(x,y,base,radius*1.12,radius,height*.37,8,STONE[1],rot)
    c.cone(x,y,base+height*.36,radius,radius,height*.64,8,STONE[0],rot)
    for ratio in (.29,.67,.93):
        c.cone(x,y,base+height*ratio,radius+1.9,radius+1.4,2.8,8,LIGHT,rot)
    for dx in (-.44,.44):
        c.box(x+radius*dx,y-radius*.89,base+height*.68,2.4,1.4,8,IRON)
    if roof:
        for i in range(4):
            c.cone(x,y,base+height+i*radius*.37,radius*(1.21-i*.27),
                   radius*(.88-i*.27),radius*.42,8,SLATES[(i+1)%4],rot)
        c.cone(x,y,base+height+radius*1.56,1.9,.1,8,8,"bd9257")
    else:
        for i in range(8):
            ang=i*math.tau/8
            c.box(x+math.cos(ang)*radius*.84,y+math.sin(ang)*radius*.84,
                  base+height,radius*.37,radius*.37,5,STONE[3])


GATE_STONE = ["9a937d", "a39a82", "8b846f", "b2a68d", "9e957e"]


def gate_pier(c, y, levels, stage):
    for row in range(levels):
        width = 62 - min(row, 4) * .85
        # Stone courses step into the curtain rather than protruding as a separate tower base.
        for i, x in enumerate((-20, 0, 20)):
            length = width / 3 - .55
            if stage and row == levels - 1 and i == 2:
                continue
            c.box(x + (row % 2 - .5) * 2, y, row * 8, length, 29.5, 7.82,
                  c.random.choice(GATE_STONE))
        for x in (-31, 31):
            c.box(x, y, row * 8, 3.7, 25.8, 7.65, GATE_STONE[(row + 1) % 5])
    cap = levels * 8
    c.box(0, y, cap - .4, 66, 32, 3.8, GATE_STONE[2])
    c.box(0, y, cap + 3.15, 63, 28.5, 2.1, GATE_STONE[3])
    for x in (-25, -9, 9, 25):
        c.box(x, y - 11, cap + 4.8, 8.4, 6.3, 7.6, c.random.choice(GATE_STONE))
    for x in (-27, 27):
        c.box(x, y + 10, cap + 4.8, 6.2, 9.5, 6.5, GATE_STONE[2])
    # Recessed slit on the facade nearest the camera.
    c.box(-9, y - 15.2, max(12, cap - 24), 2.6, 0.9, 10, "454235")


def gate(stage):
    c = Cell(4 + stage)
    if stage == 3:
        rubble(c, 48, 35)
    else:
        # The gate is centred on x=0. Piers fit into the same 128-unit band as a wall section.
        # A low near-side parapet keeps the passage and both barriers legible in projection.
        c.box(0, 0, -1.8, 88, 48, 1.4, "8e8064")
        for column in range(8):
            for row in range(3):
                x = -48 + column * 14 + (row % 2) * 5
                y = (row - 1) * 16
                width = 13.8 if column not in (0, 7) else c.random.uniform(9, 13)
                paving = ["aa9a78", "b1a082", "a8946f", "a59676"]
                c.box(x, y, -1.2, width, 15.6, 1.8, c.random.choice(paving))
        gate_pier(c, 47, 10 - stage * 2, stage)
        gate_pier(c, -47, 4 - stage, stage)
        # The edge of the rear gallery meets the wall walk on the same north-south axis.
        if stage < 2:
            c.box(-2, 46, 76 - stage * 16, 55, 25, 4, GATE_STONE[1])
            for x in (-20, -10, 0, 10, 20):
                c.box(x, 46, 80 - stage * 16, 9.8, 20.5, .7, WOOD)
        if stage == 0:
            # The narrow internal brattice follows the wall axis, leaving the road visible.
            for y in (-26, 28):
                c.box(-23, y, 0, 8, 7, 70, OAK)
                c.box(-23, y, 0, 10, 9, 11, GATE_STONE[2])
            for y in range(-30, 37, 7):
                c.box(-21, y, 68, 16, 6.8, 2.4, c.random.choice([WOOD, OAK]))
            for x in (-28, -14):
                c.box(x, 3, 71, 2.3, 68, 2.6, OAK)
                for y in (-26, -6, 16, 29):
                    c.box(x, y, 70, 2.7, 2.7, 13, WOOD)
                c.box(x, 3, 80, 2.5, 67, 2.9, OAK)
        if stage:
            for sign in (-1, 1):
                for _ in range(stage * 7):
                    x = c.random.uniform(-35, 36)
                    y = sign * c.random.uniform(34, 58)
                    r = c.random.uniform(2, 6)
                    c.cone(x, y, 0, r, r * .65, r * .8, 5, c.random.choice(GATE_STONE))
    c.finish()


def barrier(c, grate, x=None):
    if x is None:
        x = -15 if grate else 20
    for y in range(-30, 31, 5):
        z = 35 + 7 * (1 - (y / 31)**2)
        if grate:
            c.box(x, y, 0, 6.6, 2.7, z + 9, "3d4544")
            c.cone(x, y, z + 8, 1.8, 0, 4, 4, "7f8987", math.pi / 4)
        else:
            step = (1 - abs(y) / 31) * 5
            c.box(x + step, y, 0, 12.2, 4.82, z, c.random.choice([WOOD, OAK, "8d6747"]))
    for z in (11, 28, 40):
        c.box(x + (0 if grate else 2.5), 0, z, 7.5 if grate else 12.5, 59, 2.4, IRON)
        if grate:
            c.box(x, 0, z + 2.25, 7.6, 59, .8, "7b837a")
    if not grate:
        c.box(x + 5.8, 0, 5, 4, 3.5, 34, "6d6350")
        for y in (-26, 26):
            c.box(x + .5, y, 0, 13, 3.5, 44, "554331")


def door(index, grate):
    c = Cell(index)
    barrier(c, grate)
    c.finish()


LIMESTONE = [(color, "stone") for color in ("a19174", "b2a084", "aca084", "928667", "a38f72")]
QUOINS = [(color, "stone") for color in ("c6b392", "c3a988", "b5a58c")]
MORTAR = ("615949", "stone")
DIRT = [("746a4e", "stone"), ("767747", "stone"), ("5c613b", "stone")]
TIMBERS = [(color, "wood") for color in ("9e6a3f", "8a5634", "805438", "a47648", "886440")]
PLANKS = [(color, "oak") for color in ("805437", "885b3c", "94613d", "745137", "9c6c45")]
BAND, EDGE = ("3f4645", "iron"), ("88928b", "iron")
BRASS = ("b19761", "iron")
SOOT = ("40372f", "stone")


def stone_course(c, left, right, y, z, depth, height, phase):
    length = right - left
    cuts = [left] + [left + phase + i * 11.5 for i in range(9)
                    if 3 < phase + i * 11.5 < length - 3] + [right]
    for a, b in zip(cuts, cuts[1:]):
        shade = c.random.choice(LIMESTONE if z > 3 else LIMESTONE + DIRT)
        c.ashlar((a + b) / 2, y + c.random.uniform(-.38, .22),
                 z + c.random.uniform(-.19, .19), b - a - .26, depth,
                 height + c.random.uniform(-.2, .2), shade, .55)


def gate_jamb(c, x, y, width, depth, height):
    c.box(x, y, .2, width - 1.4, depth - .8, height - .7, MORTAR)
    for z in range(0, height, 6):
        stone_course(c, x - width / 2, x + width / 2, y, z, depth,
                     min(5.95, height - z), 11 if (z // 6) % 2 else 5)
    for z in (1, 5, 14):
        for end in (x - width / 2, x + width / 2):
            c.ashlar(end, y, z, 5.8, depth + 1.2, 4.0,
                     QUOINS[z % 3] if z > 1 else DIRT[1], .6)


def detailed_threshold(c, damage):
    if damage < 3:
        # The masonry floor fills the arcade's visible recess. The rampart
        # behind the opening would otherwise show through the sprite.
        c.ashlar(0, -4.7, -1.9, 68, 82, 1.7, ("877c64", "stone"), .79)
    # Width matches the paved approach at the wall. The tread runs east-west under the vault.
    for row in range(6):
        y = (row - 2.5) * 9.8
        for i in range(8):
            x = -54.5 + i * 14.9 + (row % 2) * 4.8
            edge = row in (0, 5) or i in (0, 7)
            if row in (0, 5) and i in (0, 7):
                continue
            shade = c.random.choice(LIMESTONE[:3] if not edge else LIMESTONE + DIRT[:1])
            width = c.random.uniform(12.9, 14.5) if not edge else c.random.uniform(10.2, 13.9)
            c.ashlar(x + c.random.uniform(-.45, .45), y + c.random.uniform(-.55, .55), -.82,
                     width, c.random.uniform(8.7, 9.75), c.random.uniform(1.5, 2.2), shade, 1.0)
    for sign in (-1, 1):
        for x in range(-44, 54, 13):
            if damage >= 2 and x in (8, 21):
                continue
            c.ashlar(x, sign * 25.6, -.55, 12.75, 3.7, 1.95, QUOINS[1], .55)
    for sign in (-1, 1):
        for _ in range(10 + 6 * damage):
            x, y = c.random.uniform(-45, 51), sign * c.random.uniform(25.8, 59)
            radius = c.random.uniform(.7, 4.4 if damage else 2.6)
            c.cone(x, y, 0, radius, radius * .47, radius * .74, 5,
                   c.random.choice(DIRT + LIMESTONE), c.random.random() * math.tau)


def gate_arch(c, damage):
    # The barrel and its free-facing ring share the same opening; the arch is centred on the road.
    for i in range(15):
        a, b = math.pi * i / 15 + .010, math.pi * (i + 1) / 15 - .010
        rim = 43.5 + (2 if i == 7 else 0)
        section = [(math.cos(t) * r, 35.0 + math.sin(t) * (r - 2))
                   for r, t in [(32, a), (32, b), (rim, b), (rim, a)]]
        if damage == 2 and i in (1, 2, 3):
            east = 22 + i
        else:
            east = 31 + (2.2 if i == 7 else 0)
        # Cut the outer half of the springing away at the arcade. The shoulder
        # beams remain continuous where the barrel can be seen up to the roof.
        inset = 10 if i > 8 else 0
        section = [(y + inset, z) for y, z in section]
        c.solid([(x, y, z) for x in (-32, east) for y, z in section],
                CUBE_FACES, LIMESTONE[i % len(LIMESTONE)])
        for x in (-34, east):
            c.solid([(x + dx, y, z) for dx in (-1.2, 2.4) for y, z in section],
                    CUBE_FACES, QUOINS[i % 3])
    for y in (-44, 44):
        c.ashlar(0, y, 33, 69, 8.5, 4.4, QUOINS[0])


def gate_gallery_face(c, damage):
    # A shallow side arcade makes the near wall's shadow line and the crossing legible.
    for z in range(40, 75, 6):
        rim = math.sqrt(max(0, 28.5**2 - max(0, z - 41)**2))
        width = max(0, rim - 1.8)
        for left, right in [(-32.1, -width), (width + .28, 32.1)]:
            if z >= 70:
                left, right = (-32.1, 32.1) if left < 0 else (0, 0)
            if right - left > 1:
                stone_course(c, left, right, -49.2, z, 6.5, 5.85,
                             7 if (z // 6) % 2 else 12)
    for i in range(11):
        a, b = math.pi * i / 11 + .014, math.pi * (i + 1) / 11 - .014
        if damage == 2 and i in (1, 2):
            continue
        outer = 29.6 + (2 if i == 5 else 0)
        section = [(math.cos(t) * r, 41 + math.sin(t) * r)
                   for r, t in [(21, a), (21, b), (outer, b), (outer, a)]]
        c.solid([(x, y, z) for y in (-47.7, -54.4) for x, z in section],
                CUBE_FACES, QUOINS[i % 3] if i != 5 else QUOINS[0])
    for x in (-26.5, 26.5):
        height = 43
        c.box(x, -50.5, 0, 11, 8, height, MORTAR)
        for z in range(0, height, 6):
            c.ashlar(x, -50.6, z, 11.8, 10.7, min(5.8, height - z),
                     QUOINS[(z // 6) % 3] if z >= 6 else DIRT[1])
        c.ashlar(x, -51.25, height - 4, 15.1, 11.8, 4.0, QUOINS[1])


def rampart_walk(c, damage, gate=False):
    # The same footprint, side rails and deck cap connect both modules without an overlay.
    step = 8
    for y in range(-WALL_DEPTH // 2 + step // 2, WALL_DEPTH // 2, step):
        fallen = not gate and damage == 2 and -13 < y < 26
        if fallen:
            continue
        c.ashlar(0, y, WALK_HEIGHT - 4.9, 62.2, step + .02, 3.4, QUOINS[1], .48)
        for x in (-22.5, 22.5):
            c.ashlar(x, y, WALK_HEIGHT - 2, 17.7, step - .13, 1.95,
                     c.random.choice(LIMESTONE), .41)
        for x in (-6.6, 6.6):
            tone = c.random.choice(TIMBERS)
            c.ashlar(x, y, WALK_HEIGHT - 1.95, 12.95, step - .12, 1.95, tone, .31)
            c.cone(x + math.copysign(4.4, x), y - 2.4, WALK_HEIGHT, .48, .34, .18, 5, BAND)
        for x in (-28.9, 28.9):
            c.ashlar(x, y, WALK_HEIGHT - 1.8, 6.2, step, 4.4, LIMESTONE[0], .46)
            opening = damage and x > 0 and -3 < y <= 14 + 8 * (damage - 1)
            if y % 16 == 4 and not opening:
                height = 5.15 if gate and x > 0 and y < -29 else 8.0
                c.ashlar(x, y, WALK_HEIGHT + 2.3, 7.4, 9.9, height,
                         c.random.choice(LIMESTONE), .60)
                c.ashlar(x, y, WALK_HEIGHT + 2.1 + height, 8.03, 10.6, 1.7, QUOINS[1], .52)


def gate_roof(c, damage):
    # Keep the backing high on the arcade side so the lower aperture remains visible.
    for y in range(-56, 57, 16):
        arch_height = 35 + math.sqrt(max(0.0, 44**2 - (abs(y) - 8)**2))
        z = min(73.6, max(69.0, arch_height) if y < -26 else arch_height)
        c.box(0, y, z, 58, 16.08, WALK_HEIGHT - 2.2 - z, MORTAR)
    for x in (-29.0, 29.0):
        for y in range(-50, 54, 10):
            if damage == 2 and x > 0 and -13 < y < 20:
                continue
            c.ashlar(x, y, 71.1, 5.7, 3.7, 4.2, LIMESTONE[0], .45)
            c.ashlar(x, y, 74.0, 7.0, 5.1, 2.65, QUOINS[2], .47)
    rampart_walk(c, damage, gate=True)
    c.ashlar(0, -53.8, 74.5, 62.6, 6.0, 3.1, QUOINS[2], .58)
    for x in (-26.4, -14.5, 14.5, 26.4):
        c.ashlar(x, -52.5, 70.6, 3.0, 9.2, 4.35, LIMESTONE[0], .52)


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
    x = 17.0
    if closed:
        for i in range(12):
            y = (i - 5.5) * 4.7
            high = 45 + math.sqrt(max(0.0, 29**2 - y * y)) * .29
            c.ashlar(x, y, .5, 4.6, 4.49, high, PLANKS[i % len(PLANKS)], .42)
        for z in (12, 31, 42):
            for side in (-1, 1):
                c.ashlar(x + 2.2, side * 14.35, z, 2.3, 27.8, 2.6, BAND, .37)
                c.box(x + 3.3, side * 14.35, z + 2.28, .6, 27.6, .6, EDGE)
                for y in (5, 15, 24.7):
                    c.ashlar(x + 3.65, side * y, z + .83, 1.28, 1.7, 1.65, BRASS, .28)
        c.box(x + 2.5, 0, 2, 1.8, 1.3, 50, BAND)
        c.ashlar(x + 5, 1.75, 19, 4, 3.2, 5.9, BRASS, .7)
    else:
        # Fold the leaves into the two rebate pockets alongside the passage.
        for side in (-1, 1):
            for i in range(6):
                y = side * 34.6
                c.ashlar(24 + i * 2.4, y, 1, 2.3, 3.5, 47, PLANKS[i % len(PLANKS)], .42)
            for z in (12, 31, 42):
                c.ashlar(29.7, side * 33.2, z, 14.7, 2.4, 2.6, BAND, .4)
    # The visible backing boards of the timber leaves sit in the arcade's
    # shadow, with the iron running across the grain to the pivot.
    if closed:
        for i in range(8):
            leaf = (i - 3.5) * 4.55
            c.ashlar(leaf, -25.0, 2.0, 4.28, 2.8, 48,
                     PLANKS[(i // 2) % len(PLANKS)], .45)
        for z in (14.5, 32.5, 46):
            c.ashlar(0, -26.3, z, 36.0, 1.6, 2.6, BAND, .38)
            c.box(0, -26.95, z + 2.1, 35, .64, .52, EDGE)
            for stud in (-14.5, -5.2, 5.2, 14.5):
                c.ashlar(stud, -27.45, z + .45, 1.9, 1.45, 1.85, BRASS, .27)
        c.ashlar(0, -27.0, 20.0, 3.8, 1.8, 5.6, BRASS, .62)
        c.box(0, -28.05, 21.23, 1.0, .61, 1.8, SOOT)


def gate_grille(c, lowered):
    x = 9.0
    for y in (-30, 30):
        c.ashlar(x - 1, y, 0, 4.3, 3.5, 56, BAND, .44)
        c.box(x + .9, y, 0, .72, 1.6, 55, EDGE)
    if lowered:
        for y in range(-26, 27, 5):
            c.ashlar(x, y, 4.8, 5.0, 3.0, 46, BAND, .35)
            c.box(x + 2.1, y - .6, 5.5, 1.2, 1.0, 44.6, EDGE)
            c.cone(x, y, .7, .35, 1.51, 4.4, 4, EDGE, math.pi / 4)
        for z in (10.0, 25.0, 41.0):
            c.ashlar(x, -.67, z, 5.4, 57, 2.0, EDGE, .4)
    else:
        c.ashlar(x, 0, 48.5, 3.5, 58, 3.5, BAND, .48)
        for y in range(-26, 27, 5):
            c.cone(x, y, 45.0, .35, 1.4, 3.9, 4, EDGE, math.pi / 4)
    # Return of the forged lattice in the arcade, in front of the leaf.
    base = 3.0 if lowered else 45.0
    height = 46.5 if lowered else 8.0
    return_y = -34.3
    worn_edge = ("a0a59b", "iron")
    for bar in range(-15, 16, 5):
        c.ashlar(bar, return_y, base + 2.0, 2.8, 2.8, height, BAND, .39)
        c.box(bar - .65, return_y - 1.47, base + 2.8, 1.12, .63, height - 1.4, worn_edge)
        if lowered:
            c.cone(bar, return_y, base - .96, .22, 1.2, 3.4, 4, worn_edge, .78)
    for z in ((14.0, 38.0) if lowered else (50.3,)):
        c.ashlar(0, return_y - .9, z, 34, 2.3, 1.95, worn_edge, .32)


def gate_fittings(c, damage):
    # Riveted impost plates and small warm lanterns frame the road at both ends of the gallery.
    for x, y in [(-33, -53), (33, -53)]:
        bracket = x + math.copysign(2.4, x)
        c.ashlar(x, y, 21, 5.8, 4.4, 9.6, BAND, .5)
        c.ashlar(bracket, y, 24, 4.3, 3.8, 4.8, BAND, .45)
        if damage == 2 and x > 0:
            continue
        c.cone(bracket, y, 18.8, 2.7, 3.2, 1.8, 6, BRASS)
        c.cone(bracket, y, 20.5, 2.65, 2.77, 5.2, 6, ("e4b264", "iron"))
        c.cone(bracket, y, 25.65, 3.5, .96, 2.9, 6, BAND)
        for dy in (-2.2, 2.2):
            c.box(bracket + .9, y + dy, 20.2, .55, .71, 5.7, BAND)
    # A single forged badge gives the gate a landmark on the near arcade.
    vertices = [(x, y, z) for y in (-52.1, -55.3)
                for x, z in [(-4.5, 76), (-4.2, 69.2), (0, 65.7),
                             (4.2, 69.2), (4.5, 76)]]
    faces = [(0, 1, 2, 3, 4), (9, 8, 7, 6, 5)]
    faces.extend((i, i + 5, (i + 1) % 5 + 5, (i + 1) % 5) for i in range(5))
    c.solid(vertices, faces, BAND)
    c.ashlar(0, -55.4, 69.4, 1.5, 1.0, 4.9, BRASS, .3)
    c.ashlar(0, -55.8, 71.6, 4.4, .8, 1.3, BRASS, .24)


def detailed_gatehouse(index, damage, leaves=False, grate=False):
    c = Cell(index)
    detailed_threshold(c, damage)
    if damage == 3:
        for y in (-49, 49):
            gate_jamb(c, 0, y, 62, 20, 8)
            for _ in range(20):
                x = c.random.uniform(-39, 40)
                r = c.random.uniform(1.1, 5.9)
                c.cone(x, y + c.random.uniform(-11, 11), 3, r, r * .66, r, 6,
                       c.random.choice(LIMESTONE + DIRT), c.random.random() * math.tau)
        c.finish()
        return
    gate_jamb(c, 0, 46.5, 62, 28, 72)
    gate_jamb(c, -29.5, -47.2, 10, 25, 46 - 3 * damage)
    gate_jamb(c, 7.8, -49.5, 42, 17, 7)
    gate_arch(c, damage)
    gate_gallery_face(c, damage)
    gate_roof(c, damage)
    gate_fittings(c, damage)
    gate_doors(c, leaves)
    gate_grille(c, grate)
    c.finish()


def watchtower(stage):
    c = Cell(8+stage, 0 if stage == 0 else -17)
    if stage == 0:
        empty_foundation(c)
    elif stage == 2:
        rubble(c,23)
        turret(c,0,0,20,0,17,False)
    else:
        c.box(0,0,0,50,47,4,"8b8670")
        c.box(0,0,4,53,48,3,LIGHT)
        for y in (-16,14):
            c.cone(-25,y,4,4,4.5,10,8,WOOD)
        if stage == 1:
            rubble(c,18,16)
        if stage == 3:
            turret(c,-24,14,10,5,25,False)
    c.finish()


if GATEHOUSE:
    for damage in range(3):
        for closure in range(4):
            detailed_gatehouse(damage * 4 + closure, damage, bool(closure & 1), bool(closure & 2))
    detailed_gatehouse(12, 3)
else:
    for n in range(4):
        wall(n)
        gate(n)
        watchtower(n)
    door(12,False)
    door(13,True)
    burnt = Cell(14,-15)
    rubble(burnt,14,25)
    for x,y,h in [(-15,-10,19),(17,-9,10),(-14,10,12),(15,11,6)]:
        burnt.box(x,y,0,3,3,h,"43352c")
    burnt.finish()

    gallery = Cell(15)
    for bay in (-36,0,36):
        for row in range(4):
            for dx in (-9,9):
                gallery.box(bay+dx,0,row*6,17.6,14,5.7,gallery.random.choice(STONE))
        for dx in (-16,16):
            gallery.box(bay+dx,0,24,3.5,12,13,OAK)
        gallery.box(bay,0,35,36,16,4,WOOD)
        gallery.box(bay,0,39,36,18,2,LIGHT)
    gallery.finish()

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
fill.color = (.90, .93, 1)
reflected = bpy.data.objects.new("Courtyard light", fill)
scene.collection.objects.link(reflected)
reflected.rotation_euler = Vector((-.72, .75, -.44)).to_track_quat('-Z', 'Y').to_euler()
scene.world = bpy.data.worlds.new("Sky")
scene.world.use_nodes = True
scene.world.node_tree.nodes["Background"].inputs[0].default_value = (.48,.58,.74,1)
scene.world.node_tree.nodes["Background"].inputs[1].default_value = .84
scene.render.engine = 'CYCLES'
scene.cycles.samples = 28 if GATEHOUSE else 12
scene.cycles.use_denoising = False
scene.render.film_transparent = True
scene.view_settings.view_transform = 'Standard'
scene.render.resolution_x,scene.render.resolution_y = CELL_W*8,CELL_H*8
scene.render.resolution_percentage = 100
scene.render.image_settings.color_mode = 'RGBA'
scene.render.filepath = str(OUT)
bpy.ops.render.render(write_still=True)
