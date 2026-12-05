"""Bake the original human expedition buildings using Black Day's Blender environment kit.

Blender 4.3+: blender -b -t 2 --python tools/art/bake_expedition_camp.py -- [--samples 48]
The transparent 224x200 sprites draw at 112 game px, pivot (0.5, 0.96).
The scene aligns the front support line to that pivot. Godot draws the existing contact
shadow; there is no baked slab, ground rectangle or second external shadow.
"""
from __future__ import annotations

import argparse
import math
from pathlib import Path
import random
import sys
import tempfile

import bpy
from mathutils import Vector

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(Path(__file__).resolve().parent))
import env_kit as K


KINDS = ("barracks", "infirmary", "workshop", "warehouse")
CELL_W, CELL_H, FOOT = 112, 100, 4
SEED = 4127


class Camp:
    """One camp kit: warm worn oak, matte canvas and a few quiet cloth accents."""

    def __init__(self, sheet, seed):
        self.sheet = sheet
        self.rng = random.Random(seed)
        self.oak_x = K.mottled("6d4b34", .16, (.41, 1.47), .34, .93, (.16, 2.4, 2.5))
        self.oak_z = K.mottled("6d4d36", .16, (.42, 1.45), .34, .94, (2.6, 2.1, .16))
        self.oak_y = K.mottled("614a35", .20, (.55, 1.3), .5, .93, (2.2, .23, 2.4))
        self.end_grain = K.mottled("a37c51", .23, (.58, 1.15), .42, .94, (1.0, 1.8, 1.8))
        self.wear = K.mottled("9c7950", .20, (.56, 1.19), .43, .91, (.22, 2.4, 2.6))
        self.dark = K.mottled("4d392d", .22, (.67, 1.28), .42, .96, (.3, 2.3, 2.5))
        self.iron = K.mottled("65665f", .30, (.50, 1.28), .24, .87)
        self.iron_deep = K.mottled("45433e", .24, (.68, 1.21), .22, .96)
        self.rope = K.mottled("9c8257", .40, (.63, 1.23), .42, .99, (1.0, 1.1, 1.8))
        self.canvas = self.cloth("b4a384")
        self.canvas_light = self.cloth("c1b08e")
        self.canvas_worn = self.cloth("ae9472")
        self.linen = self.cloth("e0d4b5")
        self.madder = self.cloth("9b6253")
        self.madder_worn = self.cloth("a6745d")
        self.madder_shadow = self.cloth("754b40")
        self.blue = self.cloth("5e7480")
        self.blue_dark = self.cloth("4c5f62")
        self.soot = self.cloth("74685a")
        self.shop_cloth = self.cloth("59615e")
        self.shop_patch = self.cloth("8d7f63")
        self.wagon_cloth = self.cloth("b49a68")
        self.wagon_faded = self.cloth("ccaf79")
        self.wagon_fold = self.cloth("8c754c")
        self.stone = K.mottled("a49b79", .23, (.59, 1.15), .62, .95)

    @staticmethod
    def cloth(tone):
        mat = K.mottled(tone, .115, (.61, 1.31), .17, .99, (1.7, .8, 1.08))
        broad = mat.node_tree.nodes.get("Noise Texture")
        broad.inputs["Detail"].default_value = 1.35
        return mat

    @staticmethod
    def v(p):
        # A small silhouette bias keeps canvas and timber distinct at tactics zoom.
        return Vector((p[0], p[1] * 1.05, K.up(p[2] * 1.20)))

    def mesh(self, name, points, faces, material, smooth=False):
        obj = K.mesh_object(name, [self.v(p) for p in points], faces, material)
        self.sheet.place(obj)
        if not smooth:
            for poly in obj.data.polygons:
                poly.use_smooth = False
        return obj

    def box(self, name, p, size, material, bevel=.018):
        return self.sheet.place(K.box(name, self.v(p), self.v(size), material, bevel))

    def beam(self, name, a, b, wide, deep=None, material=None):
        start, end = self.v(a), self.v(b)
        delta = end - start
        if material is None:
            axis = max(range(3), key=lambda i: abs(delta[i]))
            material = (self.oak_x, self.oak_y, self.oak_z)[axis]
        obj = K.box(name, (start + end) * .5, (wide, deep or wide, delta.length), material, .032)
        obj.rotation_euler = delta.to_track_quat("Z", "Y").to_euler()
        return self.sheet.place(obj)

    def rod(self, name, a, b, r, material=None, top=None, sides=8):
        return self.sheet.place(K.cylinder(name, self.v(a), self.v(b), r, top or r,
                                           material or self.rope, sides=sides))

    def rope_line(self, name, points, radius=.43, material=None):
        for a, b in zip(points, points[1:]):
            self.rod(name, a, b, radius, material or self.rope, sides=6)

    def blob(self, name, point, size, material, lump=.14):
        return self.sheet.place(K.blob(name, self.v(point), tuple(self.v(size)), material,
                                       self.rng, lumps=lump, subdiv=3))

    def surface(self, name, fn, u_steps, v_steps, material, patches=()):
        verts = [fn(u / u_steps, v / v_steps) for v in range(v_steps + 1)
                 for u in range(u_steps + 1)]
        stride = u_steps + 1
        faces = [(v * stride + u, v * stride + u + 1, (v + 1) * stride + u + 1,
                  (v + 1) * stride + u) for v in range(v_steps) for u in range(u_steps)]
        obj = self.mesh(name, verts, faces, material, smooth=True)
        for alternative, check in patches:
            slot = len(obj.data.materials)
            obj.data.materials.append(alternative)
            for face in obj.data.polygons:
                if check(face.index % u_steps, face.index // u_steps):
                    face.material_index = slot
        solid = obj.modifiers.new("Canvas selvedge", "SOLIDIFY")
        solid.thickness = .33
        return obj

    def plank_wall(self, name, x0, x1, y, h0, h1):
        count = max(2, round((x1 - x0) / 5.5))
        step = (x1 - x0) / count
        for i in range(count):
            height = h1 - h0 + self.rng.uniform(-1.6, 1.3)
            x = x0 + (i + .5) * step
            shade = (self.oak_z, self.oak_z, self.dark, self.oak_z, self.wear)[i % 5]
            face = y + self.rng.uniform(-.3, .3)
            self.box(name, (x, face, h0 + height / 2), (step - .42, 1.5, height), shade)
            if i % 5 in (1, 3):
                split = x + step * (.13 if i % 2 else -.17)
                self.beam("weather split", (split, face - .79, h0 + height * .21),
                          (split + .35, face - .77, h0 + height * .69), .25,
                          material=self.dark)

    def frame(self, name, x0, x1, y0, y1, front_h, back_h, *, middle=False):
        for i, x in enumerate((x0, x1)):
            lean = -.5 if i == 0 else .4
            self.beam(name + " front standard", (x, y0, 0),
                      (x + lean, y0, front_h + 1.8), 2.9)
            self.beam(name + " back standard", (x, y1, 0), (x, y1, back_h + 1), 2.6)
            self.beam(name + " rafter", (x, y0, front_h), (x, y1, back_h), 2.0)
        self.beam(name + " eave", (x0 - 1.7, y0, front_h - 1),
                  (x1 + 1.7, y0, front_h - .5), 2.2)
        self.beam(name + " rear rail", (x0, y1, back_h - 1), (x1, y1, back_h - .2), 2.0)
        if middle:
            x = (x0 + x1) / 2
            self.beam(name + " middle standard", (x, y0 + .3, 0),
                      (x + .3, y0, front_h), 2.5)
        for sign, x in ((1, x0), (-1, x1)):
            self.beam("oak brace", (x, y0, front_h - 9),
                      (x + 8 * sign, y0, front_h - 1), 1.7)
            for j in range(3):
                z = front_h - 1.7 + j * .58
                self.rod("post lashing", (x, y0, z), (x, y0, z + .4), 1.65, sides=8)

    def canopy(self, name, x0, x1, y0, y1, eave, ridge, rear, *, material=None,
               tint=None, tilt=0, patch=False, bow=False, drop=2.3):
        def fn(u, v):
            f = math.sin(math.pi * v) ** .6 if bow else 1 - abs(2 * v - 1)
            height = eave * (1 - v) + rear * v + f * (ridge - (eave + rear) / 2)
            valley = math.sin(u * math.pi * 4) ** 2
            fold = -2.3 * valley * (.54 + .46 * math.cos(v * math.pi) ** 2)
            billow = .68 * math.sin(u * math.pi * 8 + v * 2) * math.sin(v * math.pi)
            return (x0 + (x1 - x0) * u, y0 + (y1 - y0) * v - .4 * valley * (1 - v),
                    height + tilt * (u - .5) + fold + billow)

        patches = ()
        if patch:
            patches = ((self.madder_shadow if material == self.madder else self.canvas_worn,
                        lambda u, v: u in range(3, 7) and v in range(5, 7)),
                       (self.madder_worn if material == self.madder else self.canvas_light,
                        lambda u, v: u in range(11, 14) and v in range(2, 5)))
        self.surface(name, fn, 24, 14, material or self.canvas, patches=patches)
        self.rope_line("stitched eave", [fn(i / 16, 0) for i in range(17)], .28)
        if tint is not None:
            def hem(u, v):
                x, y, z = fn(u, 0)
                scallop = drop + 2.1 * math.sin(4 * math.pi * u) ** 2
                return x, y - .18 - .3 * math.sin(math.pi * v), z - scallop * v
            self.surface("folded cloth edging", hem, 24, 4, tint)
            self.rope_line("hem cord", [hem(i / 16, 1) for i in range(17)], .19)
        for u in (.04, .5, .96):
            self.rope_line("canvas over structural seam", [fn(u, i / 10) for i in range(11)],
                           .23, self.rope)
        return fn

    def backdrop(self, x0, x1, y, z, material=None):
        def fn(u, v):
            flick = math.sin(u * math.pi * 7) * (.54 + 1.15 * v)
            return (x0 + u * (x1 - x0), y + flick, z - v * (z - 1.0)
                    + 1.1 * math.sin(u * math.pi * 4) * v)
        return self.surface("woven rear wall", fn, 20, 10, material or self.canvas_worn)

    def curtain(self, x, y, z, right=False):
        sign = -1 if right else 1
        def fn(u, v):
            spread = 3.2 + 9.5 * abs(v - .63) ** .7 + 2.5 * (1 - v)
            return (x + sign * u * spread, y + 1.32 * math.sin(u * math.pi * 5) * (1 - .3 * v),
                    z * (1 - v) + 1 + 1.9 * math.sin(u * math.pi) * v)
        self.surface("pulled linen curtain", fn, 16, 14, self.linen)
        x2 = x + sign * 5.2
        self.rod("curtain tie", (min(x, x2), y - .8, z * .36),
                 (max(x, x2), y - .8, z * .36), .5)

    def crate(self, x, y, z=0, w=11, d=9, h=9):
        for i in range(4):
            sy = y - d / 2 + (i + .5) * d / 4
            self.box("crate lid", (x, sy, z + h - .5), (w, d / 4 - .13, 1), self.wear)
        self.box("crate dark core", (x, y, z + h / 2), (w - .4, d - .38, h - .25), self.dark)
        for i in range(3):
            bz = z + (i + .5) * h / 3
            self.box("crate slat", (x, y - d / 2, bz), (w, .8, h / 3 - .34), self.oak_x)
        for xx in (x - w * .42, x + w * .42):
            self.box("crate corner", (xx, y - d / 2 - .15, z + h / 2), (1.1, .9, h + .3),
                     self.oak_z)

    def barrel(self, x, y, z=0.1, r=4.2, h=11):
        rings = ((0, .79), (.16, .9), (.5, 1), (.85, .9), (1, .79))
        sides = 12
        vs = [(x + r * scale * math.cos(i * math.tau / sides),
               y + r * scale * math.sin(i * math.tau / sides), z + h * height)
              for height, scale in rings for i in range(sides)]
        fs = [(j * sides + i, j * sides + (i + 1) % sides,
               (j + 1) * sides + (i + 1) % sides, (j + 1) * sides + i)
              for j in range(4) for i in range(sides)]
        fs.append(tuple(range(4 * sides, 5 * sides)))
        obj = self.mesh("oak cask, stave-built", vs, fs, self.oak_z)
        for alternative, other in enumerate((self.wear, self.dark), 1):
            obj.data.materials.append(other)
            for p in obj.data.polygons[:-1]:
                if p.index % sides % (4 + alternative) == alternative:
                    p.material_index = alternative
        for height, scale in ((.21, .94), (.78, .95)):
            self.rod("dark cask hoop", (x, y, z + h * height),
                     (x, y, z + h * height + .48), r * scale, self.iron_deep, sides=12)
        self.rod("wood bung", (x - r * .28, y, z + h - .04),
                 (x - r * .28, y, z + h + .45), r * .21, self.wear)

    def shield(self, x, y, z, r, accent):
        self.rod("oak round shield", (x, y + .4, z), (x, y - .4, z), r, self.oak_x, sides=16)
        self.rod("painted leather facing", (x, y - .4, z), (x, y - .7, z), r - .65, accent,
                 sides=16)
        self.rod("dull boss", (x, y - .66, z), (x, y - 1.18, z), r * .21, self.iron,
                 top=r * .15, sides=10)
        for angle in (.74, 2.3, 3.9, 5.5):
            dx, dz = math.cos(angle) * r * .78, math.sin(angle) * r * .78 / K.up(1)
            self.rod("shield rivet", (x + dx, y - .7, z + dz),
                     (x + dx, y - .85, z + dz), .29, self.iron_deep, sides=5)

    def bench(self, x, y, w=16, depth=5, height=6):
        self.box("bench seat", (x, y, height), (w, depth, 1.1), self.wear)
        for dx in (-w * .36, w * .36):
            for dy in (-depth * .34, depth * .34):
                self.beam("bench leg", (x + dx * 1.05, y + dy, .05),
                          (x + dx, y + dy, height), 1.15)

    def cot(self, x, y, w=16):
        self.bench(x, y, w, 9, 4.5)
        self.blob("straw mattress in linen", (x, y, 5.5), (w * .51, 4.72, 1.36),
                  self.linen, .05)
        self.blob("linen bolster", (x - w * .30, y, 6.65), (3.25, 3.95, 1.16),
                  self.canvas_light, .11)

        def blanket(u, v):
            fold = .31 * math.cos(u * math.pi * 6 + .5) * math.sin(v * math.pi)
            z = (6.25 if v < .57 else 6.25 - (v - .57) * 13.2) + fold
            return x - .3 * w + u * .81 * w, y + 3.65 - 9.2 * v, z
        self.surface("linen cover hanging over the cot", blanket, 10, 12, self.linen,
                     patches=((self.madder, lambda u, v: u == 7 and v > 4),))

    def pennant(self, x, y, z, sign=1):
        def fn(u, v):
            span = 13.5 * u
            return (x + span * sign, y + .85 * math.sin(2.5 * math.pi * u),
                    z - (8.4 * (1 - .55 * u)) * v + 1.2 * math.sin(u * math.pi * 2))
        self.surface("faded blue pennant", fn, 13, 8, self.blue,
                     patches=((self.canvas_light, lambda u, v: v == 6 and u < 5),))

    def barracks(self):
        self.frame("twin-bay bunk shelter", -41, 40, 0, 38, 33, 31, middle=True)
        self.canopy("broad madder canvas ridge", -49, 48, -3, 44, 34, 57, 32,
                    material=self.madder, tint=self.madder_shadow, patch=True, drop=3.8)
        self.plank_wall("open shelter backboard", -40, 39, 14, .15, 31)
        for x in (-40, 39):
            self.beam("raised canvas pin", (x, 22, 50), (x, 22, 60), 1.7, material=self.wear)
        for x in (-38, 36):
            self.beam("rear frame rail", (x, 29, 3), (x, 30, 29), 2.55)
        for x, paint in ((-28, self.blue), (24, self.madder)):
            self.shield(x, 12.5, 16.4, 7.1, paint)
        self.beam("equipment rack rail", (-15, 12, 23), (14, 12, 22.8), 1.85)
        for i in range(5):
            x = i * 4.3 - 9
            self.beam("wood training stave", (x, 11.8, 1), (x + 1, 12, 29.5), .92)
        self.bench(-21.5, 8, 23, 6, 5.9)
        self.bench(23, 7, 24, 6, 5.9)
        self.blob("rolled grey bedroll", (-17, 8, 7.9), (6, 2.4, 1.8), self.blue_dark)
        self.blob("rolly tan bedding", (29, 7.3, 7.7), (6, 2.5, 1.55), self.canvas)
        self.crate(-40.5, 4, w=8.6, d=7.9, h=7.8)
        self.barrel(43.6, 4.5, r=4.35, h=10.2)
        self.beam("pennant mast", (-42, 1, 0), (-42.5, 1, 54), 2)
        self.pennant(-42.5, 1, 53, 1)

    def infirmary(self):
        self.frame("tented clinic", -42, 41, .8, 36, 35, 28)
        self.beam("tall front extension", (-40.7, 1, 30), (-41.1, 1, 51), 2.8)
        self.canopy("asymmetric clean linen lean-to", -47, 45, -3, 39, 36, 47, 29,
                    material=self.linen, tint=self.canvas_worn, tilt=-23, drop=1.8)
        self.backdrop(-41, 40, 16, 29, self.soot)
        self.curtain(-44, -2.2, 42)
        self.curtain(43, -.9, 25, right=True)
        self.cot(-22, 6.7, 22)
        self.cot(14, 10, 22)
        self.bench(34, 19, 12, 8, 11)
        for i in range(3):
            self.blob("folded treatment linen", (34, 18.5, 12.2 + i * 1.6),
                      (4.15 - i * .28, 2.6, 1.2), self.linen, .09)
        self.barrel(-37, 4.2, r=3.1, h=6.25)
        self.crate(38, 4.5, w=9, h=6.9)
        self.beam("clinic sign bar", (-8, -3, 26), (8, -3, 26), 1.05)
        self.surface("pale hand-woven clinic sign", lambda u, v: (
            -5.1 + u * 10.2, -3.8 + .24 * math.sin(u * math.pi * 4), 25.7 - v * 9.5),
            10, 10, self.blue_dark,
            patches=((self.linen, lambda u, v: (3 <= u <= 5 and 2 <= v <= 7) or
                      (1 <= u <= 7 and 4 <= v <= 5)),))

    def wheel(self, x, y, z, radius, lean=0):
        # Rim is a narrow assembled hoop; spokes and hub remain legible at tactics zoom.
        sides = 16
        pts = []
        for depth in (-.72, .82):
            for r in (radius, radius - 1.25):
                pts.extend((x + r * math.cos(i * math.tau / sides),
                            y + depth + r * math.sin(i * math.tau / sides) * lean,
                            z + r * math.sin(i * math.tau / sides)) for i in range(sides))
        faces = []
        for side in range(sides):
            nxt = (side + 1) % sides
            faces.extend(((side, nxt, sides + nxt, sides + side),
                          (2*sides + side, 3*sides + side, 3*sides + nxt, 2*sides + nxt),
                          (side, 2*sides + side, 2*sides + nxt, nxt)))
        self.mesh("dark outer tire", pts, faces, self.iron_deep)
        for i in range(8):
            a = (i + .25) * math.tau / 8
            dz = (radius - .86) * math.sin(a)
            self.beam("oak cart spoke", (x, y - dz * 0.01, z),
                      (x + (radius - .86) * math.cos(a), y + dz * lean, z + dz), 1.05,
                      material=self.wear)
        self.rod("wheel hub", (x, y + 1.4, z), (x, y - 1.6, z), radius * .23, self.dark,
                 sides=10)
        self.rod("hub pin", (x, y - 1.6, z), (x, y - 2, z), radius * .10, self.iron, sides=6)

    def workshop(self):
        self.frame("low field workshop", -41, 12, 1, 35, 24, 28)
        roof = self.canopy("low blackened lean-to", -48, 16, -1.7, 40, 24.5, 32, 29,
                           material=self.shop_cloth, tint=self.blue_dark, tilt=8, drop=2.0)
        def repair(u, v):
            x, y, z = roof(.13 + u * (.30 + .035 * v), .20 + v * .31)
            return x, y - .10, z + .49 + .10 * math.sin(u * math.tau)
        self.surface("angular hand-sewn workshop repair", repair, 9, 6, self.shop_patch)
        self.rope_line("rough repair seam", [repair(i / 7, 0) for i in range(8)], .22)
        self.plank_wall("tool peg board", -41, 12, 15, .15, 25)
        self.beam("peg-board crossbar", (-40, 13.8, 6), (11, 13.8, 7), 2.1)
        self.beam("visible oak diagonal brace", (-41, 1, 1), (-24, 1, 23), 2.3)
        self.bench(-28, 5.2, 22, 8, 11.3)
        self.beam("spare axle at bench", (-35, 3, 12.1), (-24, 7, 12.5), 1.9)
        self.rod("round repair stump", (4, 7, .1), (4, 7, 11.5), 4.9, self.oak_z, sides=10)
        anv_pts = [(-5, 4, 10.8), (12, 4, 10.8), (12, 9, 10.8), (-5, 9, 10.8),
                   (-6, 4.6, 15.7), (13.7, 4.8, 15.7), (11.3, 9, 15.7), (-4, 9, 15.7)]
        self.mesh("heavy portable work anvil", anv_pts,
                  [(0, 3, 2, 1), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5),
                   (2, 3, 7, 6), (3, 0, 4, 7)], self.iron)
        self.crate(-39, 2.7, w=9, d=7.2, h=7)
        self.wheel(37, 5, 10.7, 10.7, .12)
        # The lifting frame is the landmark; leave air under it instead of roofing the bay.
        self.beam("repair gantry post", (38, 12, .4), (38, 12, 60), 5.4)
        self.beam("repair gantry post foot", (44, 14, .25), (37, 12, 16), 3.0)
        self.beam("repair gantry arm", (11, 12, 56.5), (49, 12, 61), 4.4, material=self.wear)
        self.beam("triangular gantry brace", (38, 12, 34), (20, 12, 57), 3.0)
        self.rod("hawser", (19, 11, 56), (19, 10.5, 31), .72)
        self.rod("hanging pulley", (19, 11, 31), (19, 9.8, 31), 2.4, self.iron_deep)
        self.beam("low carriage trestle", (9, 7, 8), (26, 7, 8), 2.5, material=self.wear)
        self.beam("under the trestle", (11, 7, 0), (15, 7, 8.5), 2.0)
        self.beam("under the trestle", (26, 7, 0), (21, 7, 8.5), 2.0)

    def warehouse(self):
        body_x = -1.6
        for x, radius in ((-28, 11.9), (23, 10.2)):
            self.beam("wagon axle", (x, 4.6, radius - .8), (x, 30, radius - .8),
                      2.35, material=self.dark)
            self.wheel(x, 4.2, radius, radius)
        self.beam("drawbar", (33, 12, 14.0), (50.5, -.7, 3), 2.3)
        self.beam("chassis rail", (-37, 9, 11), (34, 9, 11.2), 3)
        self.box("covered wagon bed", (body_x, 19, 12), (66, 25, 2), self.oak_x)
        self.plank_wall("wagon side boards", -34, 32, 8, 12.6, 25)
        self.plank_wall("wagon side boards", -33, 33, 29, 12.6, 28)
        for x in (-31, -11, 10, 31):
            for y in (9, 28):
                self.beam("wagon hoop support", (x, y, 15), (x, y, 28.2), 1.8)
        for x in (-19, -8, 16, 27):
            self.barrel(x, 17, 12.4, r=4.2, h=11.8)
        def hood(u, v):
            # Dome across the visible span; no rectangular tent edge over the wheels.
            arch = math.sin(math.pi * u) ** .62
            ripple = .72 * math.sin(math.pi * 8 * u) * math.sin(math.pi * v)
            return (-38 + 73 * u, 5.6 + 28 * v - 1.6 * arch * (1-v),
                    22.5 + 33.2 * arch + ripple + 1.5 * v)
        self.surface("warm weathered wagon hood", hood, 28, 12, self.wagon_cloth,
                     patches=((self.wagon_faded, lambda u, v: 12 <= u <= 15 and v < 8),))
        self.rope_line("arched front welt", [hood(i / 24, 0) for i in range(25)], .42,
                       self.wagon_fold)
        def front(u, v):
            x, y, z = hood(u, 0)
            return (x * (1 - .028 * v), y + .27 * math.sin(u * 33) * v,
                    z - (2.1 + 3.7 * math.sin(math.pi * u) ** 2) * v)
        self.surface("folded wagon apron", front, 28, 5, self.wagon_fold)
        for x in (-30, -17, 16, 28):
            u = (x + 38) / 73
            hx, hy, hz = front(u, 1)
            self.rope_line("lash tied to wagon rail",
                           [(hx, hy - .25, hz), (x + .65, 5.9, hz - 8),
                            (x - .5, 7.9, 15.8)], .52)
        self.beam("scuffed wagon sill", (-33, 7.6, 17), (32, 7.6, 17), 2.5,
                  material=self.wear)
        self.crate(-41.5, 3.8, w=12.3, d=8.7, h=9.2)
        self.barrel(41.9, 6.5, r=4.1, h=9.97)
        self.crate(16, 1.5, w=9.8, h=5.2)
        self.blob("tied canvas sacks", (-12, 1.9, 2.6), (6.3, 3.2, 2.8), self.soot)

    def debris(self, kind):
        for i in range(15):
            x = self.rng.uniform(-39, 38)
            y = self.rng.uniform(1.5, 25)
            d = self.rng.uniform(4, min(14, 49 - x))
            self.beam("broken oak offcut", (x, y, self.rng.uniform(.45, 3.0)),
                      (x + d, y + self.rng.uniform(-6, 6), .72),
                      self.rng.uniform(.6, 1.65), material=self.wear if i % 3 else self.dark)
        for i in range(3):
            x = -38 + i * 37.5 + self.rng.uniform(-2.5, 2.5)
            y = 3 + i * 4.1
            self.beam("snapped upright", (x, y, 0), (x + 3.1, y + 1, 4 + i * 3), 2.35)
        color, sprout = {"barracks": (self.madder, .22), "infirmary": (self.linen, .77),
                         "workshop": (self.shop_cloth, .10), "warehouse": (self.wagon_cloth, .56)}[kind]
        peak_x = -32 + sprout * 55.7
        self.beam("leaning damaged frame", (peak_x - 9, 6, 0),
                  (peak_x, 13, 21.5), 2.8, material=self.wear)

        def scrap(u, v):
            ragged = math.sin(u * 31.0 + v) * (.1 + v * 1.4)
            bump = max(0, 1 - abs(u - sprout) * 3.7) ** 1.3
            return -32 + u * 55.7, 8 + v * 15.2 + ragged, .5 + (1 - v) * (
                1 + 18.8 * bump) + .65 * math.cos(u * math.pi * 11) * v
        self.surface("collapsed canvas with original colour", scrap, 22, 10, color)
        if kind == "barracks":
            self.shield(-19, 6.5, 4, 4.3, self.blue)
            self.beam("fallen bench", (4, 1.5, 2.2), (25.5, 8, 2.7), 2.9)
        elif kind == "infirmary":
            self.blob("fallen folded linen", (-28, 5, 2.1), (7, 3.4, 2.8), self.linen)
            self.bench(18.4, 4.9, 13, 7, 2.5)
        elif kind == "workshop":
            self.wheel(25, 9, 6.5, 6.5, .37)
            self.beam("fallen gantry spar", (-37, 13, 2), (7, 8, 5), 3, material=self.dark)
        else:
            self.wheel(-28, 4.6, 8, 8, .39)
            self.crate(30, 8.5, w=12, d=8, h=4.2)
            self.beam("fallen cart shaft", (-22, 4.9, 2), (31, 13, 2.2), 2.0)


def main():
    arg_tail = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--samples", type=int, default=48)
    parser.add_argument("--out", type=Path, default=ROOT / "assets/art/fortress/camp")
    parser.add_argument("--atlas", type=Path, help="also keep the full atlas PNG for review")
    parser.add_argument("--blend", type=Path, help="optionally retain the Blender scene")
    args = parser.parse_args(arg_tail)
    if not 8 <= args.samples <= 128:
        parser.error("samples must be between 8 and 128")

    scene = K.reset()
    sheet = K.Sheet(4, 2, CELL_W, CELL_H, FOOT, seed=SEED)
    for i, kind in enumerate(KINDS):
        standing = Camp(sheet.cell(i), SEED + i * 29)
        getattr(standing, kind)()
        Camp(sheet.cell(i + len(KINDS)), SEED + i * 29).debris(kind)
    sheet.camera_and_light(scene, samples=args.samples)
    # Keep the bake runnable in Blender builds without OpenImageDenoise.
    scene.cycles.use_denoising = False
    scene.cycles.max_bounces = 5
    scene.cycles.diffuse_bounces = 3
    scene.render.threads_mode = "FIXED"
    scene.render.threads = 2
    scene.render.image_settings.file_format = "PNG"
    if args.blend:
        bpy.ops.wm.save_as_mainfile(filepath=str(args.blend.resolve()))

    args.out.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="black-day-expedition-") as tmp:
        atlas = args.atlas or Path(tmp) / "camp.png"
        sheet.render(scene, atlas.resolve())
        data = K._pixels(str(atlas.resolve()))
        cw, ch = CELL_W * K.SCALE, CELL_H * K.SCALE
        for i in range(len(KINDS) * 2):
            kind = KINDS[i % len(KINDS)]
            suffix = "_ruined" if i >= len(KINDS) else ""
            col, row = i % sheet.columns, sheet.rows - 1 - i // sheet.columns
            crop = data[row*ch:(row+1)*ch, col*cw:(col+1)*cw]
            name = args.out / f"expedition_{kind}{suffix}.png"
            K._save(crop, str(name.resolve()))
            print(f"Expedition: {name}  {cw}x{ch}, pivot=({cw / 2:.1f},{.96 * ch:.1f})")


if __name__ == "__main__":
    main()
