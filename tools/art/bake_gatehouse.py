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


def material(hex_color):
    if hex_color not in materials:
        rgb = [int(hex_color[i:i + 2], 16) / 255 for i in (0, 2, 4)]
        linear = [((x + 0.055) / 1.055) ** 2.4 if x > .04045 else x / 12.92 for x in rgb]
        m = bpy.data.materials.new(hex_color)
        m.diffuse_color = (*linear, 1)
        m.use_nodes = True
        nodes = m.node_tree.nodes
        links = m.node_tree.links
        stone = nodes.new("ShaderNodeTexNoise")
        stone.inputs["Scale"].default_value = .19
        stone.inputs["Detail"].default_value = 2
        if GATEHOUSE:
            coord = nodes.new("ShaderNodeTexCoord")
            stone.inputs["Scale"].default_value = 27.0
            links.new(coord.outputs["Generated"], stone.inputs["Vector"])
        else:
            coord = nodes.new("ShaderNodeNewGeometry")
            links.new(coord.outputs["Position"], stone.inputs["Vector"])
        tone = nodes.new("ShaderNodeValToRGB")
        tone.color_ramp.elements[0].position = .22
        tone.color_ramp.elements[0].color = (*[v*.72 for v in linear], 1)
        tone.color_ramp.elements[1].position = .77
        tone.color_ramp.elements[1].color = (*[min(1,v*1.18) for v in linear], 1)
        links.new(stone.outputs["Fac"], tone.inputs["Fac"])
        links.new(tone.outputs["Color"], nodes.get("Principled BSDF").inputs["Base Color"])
        materials[hex_color] = m
    return materials[hex_color]


class Cell:
    def __init__(self, index, turn=0):
        self.index = index
        self.turn = math.radians(turn)
        self.vertices, self.faces, self.colors = [], [], []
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
        self.faces.extend([tuple(offset + v for v in face) for face in faces])
        self.colors.extend([color] * len(faces))

    def box(self, x, y, z, w, d, h, color):
        verts = [(x + sx*w/2, y + sy*d/2, z + sz*h)
                 for sz in (0, 1) for sx, sy in [(-1,-1),(1,-1),(1,1),(-1,1)]]
        self.solid(verts, CUBE_FACES, color)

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
        rubble(c, 58)
    else:
        # Each block has its own front bevel, cap and mortar joint.
        for row in range(8):
            y = -64
            while y < 64:
                length = min(c.random.uniform(15, 25), 64-y)
                mid = y+length/2
                damaged = stage and abs(mid-13) < stage * 13 and row >= 8-stage*2
                if not damaged:
                    c.box(0, mid, row*9, 60-row*.55, max(.2,length-.65), 8.75,
                          c.random.choice(STONE))
                y += length
        for y in range(-56,64,16):
            if stage and abs(y-13) < stage*13:
                continue
            c.box(0,y,71,61,15.8,4,LIGHT)
            for x in (-25,25):
                c.box(x,y,75,9,15.9,4,"aba58b")
                if (y+56)%32 == 0:
                    c.box(x,y,79,10,12,10,"bcb596")
                    c.box(x,y,89,11,13,2,LIGHT)
        for j in range(8):
            y = -56 + j*16
            if not (stage and abs(y-13) < stage*13):
                for x in (-10,10):
                    c.box(x,y,75,19.3,15.6,.85,c.random.choice(STONE))
        for row in range(7):
            for x in (-20,0,20):
                c.box(x + (row%2)*2,-63.9,row*9+.3,17.4,1.8,8.3,c.random.choice(STONE))
        for y in (-44,44):
            c.box(29,y,0,7,11,45,"a29983")
            c.box(28,y,43,7,12,4,LIGHT)
        if stage:
            rubble(c, 44, stage*12)
    c.finish()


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


def gate_masonry(c, x, y, width, depth, levels):
    c.box(x, y, 0, width - 1.2, depth - 1.2, levels * 7.8, "746a58")
    for row in range(levels):
        left = -width * .5
        while left < width * .5 - .5:
            length = min(c.random.uniform(8, 17), width * .5 - left)
            if length > .65:
                c.box(x + left + length * .5, y, row * 7.8, length - .55,
                      depth + c.random.uniform(-.4, .5), 7.48, c.random.choice(GATE_STONE))
            left += length


def vault(c, damage):
    # The tunnel crosses the wall east-west. Its voussoirs stand in the shared y/z plane.
    count = 15
    for i in range(count):
        a = math.pi * i / count + .006
        b = math.pi * (i + 1) / count - .006
        section = [(math.cos(t) * r, 45.0 + math.sin(t) * (r + 1.5))
                   for r, t in [(34, a), (34, b), (44, b), (44, a)]]
        east = 27 if damage == 2 and i in (2, 3) else 34
        vertices = [(x, y, z) for x in (-34, east) for y, z in section]
        c.solid(vertices, CUBE_FACES, GATE_STONE[i % len(GATE_STONE)])
    for y in (-51, 51):
        c.box(0, y, 45, 68, 14, 6.4, GATE_STONE[2])


def gate_crown(c, damage):
    # The continuous cornice ties the shoulders of the vault into the adjoining wall walk.
    for y in range(-53, 59, 12):
        arch_height = 45.0 + math.sqrt(max(0.0, 44**2 - max(0, abs(y) - 6)**2))
        z = min(84.0, arch_height)
        c.box(0, y, z, 65.5, 12.1, 91.0 - z, GATE_STONE[1])
    for row in range(7):
        for column in range(4):
            x = (column - 1.5) * 16 + ((row % 2) - .5) * 3
            if damage == 2 and row == 5 and column == 3:
                continue
            c.box(x, -58.9, 45.0 + row * 6.3, 15.5, 1.65, 6.02,
                  c.random.choice(GATE_STONE))
    for x in (-15, 15):
        c.box(x, -59.8, 65, 2.6, 0.8, 13, "4e483b")
        c.box(x, -60.6, 64, 6.8, 2.8, 1.5, GATE_STONE[3])
    c.box(0, 0, 89, 71, 118, 3.1, GATE_STONE[2])
    c.box(0, 0, 92, 74, 122, 3.6, GATE_STONE[3])
    for y in range(-56, 59, 8):
        c.box(0, y, 96.35, 20, 7.8, 1.5, c.random.choice([WOOD, OAK, "896b4b"]))
    for y in range(-51, 56, 13):
        for x in (-12, 12):
            c.box(x, y, 95.45, 23.5, 12.45, 0.8, c.random.choice(GATE_STONE))
        for x in (-32, 32):
            if damage and x == 32 and y in (1, 14, 27)[:damage + 1]:
                continue
            c.box(x, y, 95.55, 9.2, 10.2, 6.5, c.random.choice(GATE_STONE))
            c.box(x, y, 101.85, 10.4, 11.35, 1.9, GATE_STONE[3])


def monolithic_gate(index, damage, leaves=False, grate=False):
    c = Cell(index)
    if damage == 3:
        rubble(c, 50, 32)
        for y in (-50, 50):
            gate_masonry(c, 0, y, 61, 19, 1)
        c.finish()
        return
    # A shared course of paving, low outer parapet and tall inner jamb expose the road to
    # the viewing camera while keeping the actual raised structure connected.
    c.box(0, 0, -2.25, 90, 58, 2.0, "786d56")
    for y in (-21, -7, 7, 21):
        for i in range(8):
            x = -51 + i * 14 + (y % 5)
            c.box(x, y, -1.45, 13.7, 13.5, 1.9,
                  c.random.choice(["9e8b6c", "ab9877", "a39170", "b5a585"]))
    gate_masonry(c, 0, 49, 66, 26, 11)
    gate_masonry(c, -25, -49, 20, 26, 11)
    gate_masonry(c, 7, -49, 47, 26, 2)
    for x, y in [(-35, -51), (33, 51)]:
        c.box(x, y, 0, 8, 20, 17, "8b7b5d")
        c.box(x, y, 15, 6.5, 17.5, 7.5, GATE_STONE[2])
    vault(c, damage)
    gate_crown(c, damage)
    if damage:
        for _ in range(damage * 10):
            y = c.random.choice((-1, 1)) * c.random.uniform(39, 57)
            x = c.random.uniform(-41, 42)
            r = c.random.uniform(2, 5.6)
            c.cone(x, y, 0, r, r * .55, r * .7, 5, c.random.choice(GATE_STONE))
    if leaves:
        barrier(c, False, 38)
    if grate:
        barrier(c, True, 30)
    c.finish()


def watchtower(stage):
    c = Cell(8+stage,-17)
    if stage == 2:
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
            monolithic_gate(damage * 4 + closure, damage, bool(closure & 1), bool(closure & 2))
    monolithic_gate(12, 3)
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
scene.world = bpy.data.worlds.new("Sky")
scene.world.use_nodes = True
scene.world.node_tree.nodes["Background"].inputs[0].default_value = (.48,.58,.74,1)
scene.world.node_tree.nodes["Background"].inputs[1].default_value = .84
scene.render.engine = 'CYCLES'
scene.cycles.samples = 12
scene.cycles.use_denoising = False
scene.render.film_transparent = True
scene.view_settings.view_transform = 'Standard'
scene.render.resolution_x,scene.render.resolution_y = CELL_W*8,CELL_H*8
scene.render.resolution_percentage = 100
scene.render.image_settings.color_mode = 'RGBA'
scene.render.filepath = str(OUT)
bpy.ops.render.render(write_still=True)
