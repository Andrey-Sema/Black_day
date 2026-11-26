"""Bake the siege's modular oblique sprites with Blender 4.3+, without add-ons.

blender -b -t 3 -P tools/art/bake_gatehouse.py
The origin of each 192 x 224 world-unit cell is the centre of its footprint.
"""
import math
import random
from pathlib import Path

import bpy
from mathutils import Vector

OUT = Path(__file__).resolve().parents[2] / "assets/art/fortress/march/ramparts.png"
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
        coord = nodes.new("ShaderNodeNewGeometry")
        stone = nodes.new("ShaderNodeTexNoise")
        stone.inputs["Scale"].default_value = .19
        stone.inputs["Detail"].default_value = 2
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


def arch(c, x, thickness, radius, height):
    for i in range(11):
        a,b = math.pi*i/11, math.pi*(i+1)/11
        curve=[(math.cos(t)*r,height+math.sin(t)*r) for r,t in
               [(radius,a),(radius,b),(radius+7,b),(radius+7,a)]]
        verts=[(xx,y,z) for xx in (x-thickness/2,x+thickness/2) for y,z in curve]
        c.solid(verts, CUBE_FACES, LIGHT if i%3 else STONE[1])


def gate(stage):
    c = Cell(4+stage, -25)
    if stage == 3:
        rubble(c)
    else:
        for sign in (-1,1):
            for level in range(8 - (stage*2 if sign < 0 else 0)):
                c.box(-1,sign*47,level*9,57,29,8.8,c.random.choice(STONE))
        turret(c,13,48,19,0,105-stage*5,stage<2)
        turret(c,11,-47,14,0,62-stage*10,stage==0)
        if stage < 2:
            arch(c,19,13,32,34)
            arch(c,-21,12,32,34)
            c.box(-2,0,72,55,83,7,STONE[1])
            for y in range(-34,35,9):
                c.box(-1,y,79,56,8.7,2.5,WOOD)
            for y in range(-30,40,18):
                c.box(22,y,81,8,9,10,LIGHT)
        else:
            arch(c,18,12,32,34)
        if stage:
            rubble(c,52,stage*9)
    c.finish()


def door(index, grate):
    c = Cell(index,-25)
    for y in range(-28,29,5):
        h = 34 + math.sqrt(32**2-y**2) - 2
        c.box(24,y,0,2.6,2.1 if grate else 4.8,h,IRON if grate else WOOD)
    for height in (12,31,48):
        span = 56 if height<36 else 49
        c.box(25.8,0,height,2,span,2.8,IRON)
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
