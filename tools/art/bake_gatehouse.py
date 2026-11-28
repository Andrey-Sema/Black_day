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


def gate_jamb(c, side, height):
    length = WALL_DEPTH / 2 - ROAD_HALF_WIDTH
    y = side * (ROAD_HALF_WIDTH + length / 2)
    c.ashlar(0, y, .05, 63.0, length - .12, min(3.8, height), DIRT[0], .72)
    c.box(0, y, 2.5, 54.0, length - .2, height - 2.5, MORTAR)
    for level in range(3, height, 6):
        for row in range(4):
            center = y + (row - 1.5) * length / 4
            color = c.random.choice(LIMESTONE if level > 5 else LIMESTONE + DIRT)
            c.ashlar(0, center, level, 56.7, length / 4 - .16, min(5.9, height - level),
                     color, .49)
        face = side * (WALL_DEPTH / 2 - 1.2)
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


def detailed_threshold(c, damage):
    gate_paving(c, -31.5, 31.5, -.57)
    if damage < 2:
        return
    for _ in range(8 if damage == 2 else 24):
        x = c.random.uniform(-28, 28)
        y = c.random.choice((-1, 1)) * c.random.uniform(27, 58)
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


def rampart_walk(c, damage, gate=False):
    # The same footprint, side rails and deck cap connect both modules without an overlay.
    step = 8
    for y in range(-WALL_DEPTH // 2 + step // 2, WALL_DEPTH // 2, step):
        if gate and abs(y) < 28:
            continue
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
            if gate and x > 0:
                opening = opening or (damage > 0 and y == 36) or (damage == 2 and y == -28)
            if y % 16 == 4 and not opening:
                height = 8.0
                c.ashlar(x, y, WALK_HEIGHT + 2.3, 7.4, 9.9, height,
                         c.random.choice(LIMESTONE), .60)
                c.ashlar(x, y, WALK_HEIGHT + 2.1 + height, 8.03, 10.6, 1.7, QUOINS[1], .52)


def gate_roof(c, damage):
    rampart_walk(c, damage, gate=True)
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


def detailed_gatehouse(index, damage, leaves=False, grate=False):
    c = Cell(index)
    detailed_threshold(c, damage)
    for side in (-1, 1):
        gate_jamb(c, side, 8 if damage == 3 else 76)
    if damage < 3:
        gate_arch(c)
        gate_roof(c, damage)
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
