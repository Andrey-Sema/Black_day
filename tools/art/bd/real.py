"""Pieces and materials that look used: hewn timber with its grain along the piece, forged iron
that rusts, twisted rope, raw hides, mud up from the ground. For machines (siege engines), which
carry no ink line; the buildings keep bd.build and bd.paint.

Every piece stores a `fibre` coordinate (across, across, along; world px, shifted per piece), so
grain, cracks and the lay of a rope follow the piece however it leans.
"""
import math

import bmesh
import bpy
from mathutils import Euler, Vector, noise

from . import build as B
from .paint import linear

_cache = {}


class Builder(B.Builder):
    """bd.build.Builder with worn pieces: lofted, a little bent, never two alike."""

    def _bm(self, mat):
        fresh = mat.name not in self._meshes
        entry = super()._bm(mat)
        if fresh:
            entry[0].verts.layers.float_vector.new("fibre")
        return entry

    def loft(self, mat, a, b, rings, wander=0.0, variation=None, up=(0, 0, 1)):
        """Skin over cross sections: `rings` is [(share of a..b, [(u, v), ...])], all of the
        same count. `wander` bends the piece, in world px."""
        a, b = Vector(a), Vector(b)
        axis = (b - a).normalized()
        side = axis.cross(Vector(up))
        if side.length < .05:
            side = axis.cross(Vector((0, 1, 0)))
        side.normalize()
        top = side.cross(axis)
        length = (b - a).length
        bm, layer, _ = self._bm(mat)
        fibre = bm.verts.layers.float_vector["fibre"]
        shift = Vector([self.rng.uniform(-400, 400) for _ in range(3)])
        made, loops = [], []
        for share, section in rings:
            mid = a + (b - a) * share
            if wander:
                at = shift + Vector((share * length * .035, 0, 0))
                fade = math.sin(math.pi * min(1, max(0, share))) * .7 + .3
                mid = mid + (side * noise.noise(at) + top * noise.noise(at + Vector((9, 5, 2)))
                             ) * wander * fade
            loop = []
            for u, v in section:
                vert = bm.verts.new(mid + side * u + top * v)
                vert[fibre] = Vector((u, v, share * length)) + shift
                loop.append(vert)
            loops.append(loop)
            made += loop
        n = len(loops[0])
        for low, high in zip(loops, loops[1:]):
            for i in range(n):
                bm.faces.new((low[i], low[(i + 1) % n], high[(i + 1) % n], high[i]))
        bm.faces.new(loops[0][::-1])
        bm.faces.new(loops[-1])
        return self._tag(made, layer, variation)

    def beam(self, mat, a, b, width, depth=None, variation=None):
        return self._hewn(mat, a, b, width, depth, 1.0, variation)

    def _hewn(self, mat, a, b, width, depth, rough, variation, up=(0, 0, 1)):
        """A hewn beam: chamfers of uneven depth, a slight bow, bruised arrises."""
        depth = depth or width
        rng = self.rng
        length = (Vector(b) - Vector(a)).length
        steps = max(2, round(length / 3.5))
        size = min(width, depth)
        rings = []
        for i in range(steps + 1):
            w = width / 2 * (1 + rng.uniform(-.035, .035) * rough)
            d = depth / 2 * (1 + rng.uniform(-.035, .035) * rough)
            ring = []
            for sx, sy in ((1, 1), (-1, 1), (-1, -1), (1, -1)):
                c = size * (rng.uniform(.05, .13) + (.12 if rng.random() < .1 * rough else 0))
                pair = [(sx * w, sy * (d - c)), (sx * (w - c), sy * d)]
                ring += pair if sx * sy > 0 else pair[::-1]
            rings.append((i / steps, ring))
        return self.loft(mat, a, b, rings, min(.8, length * .012) * rough, variation, up)

    def trunk(self, mat, a, b, r0, r1=None, sides=22, lumps=.07, variation=None):
        """A tree trunk: tapered, out of round, knotted."""
        r1 = r0 if r1 is None else r1
        length = (Vector(b) - Vector(a)).length
        steps = max(3, round(length / 2.6))
        seed = Vector([self.rng.uniform(0, 90) for _ in range(3)])
        rings = []
        for i in range(steps + 1):
            t = i / steps
            r = r0 + (r1 - r0) * t
            ring = []
            for k in range(sides):
                g = 2 * math.pi * k / sides
                p = seed + Vector((math.cos(g) * 1.4, math.sin(g) * 1.4, t * length * .09))
                rr = r * (1 + lumps * noise.noise(p) + lumps * .5 * noise.noise(p * 3))
                ring.append((math.cos(g) * rr, math.sin(g) * rr))
            rings.append((t, ring))
        return self.loft(mat, a, b, rings, length * .01, variation)

    def turned_piece(self, mat, a, b, profile, sides=40, variation=None):
        """A lathe-turned or hooped piece: `profile` is [(distance from a, radius), ...]."""
        a, b = Vector(a), Vector(b)
        length = (b - a).length
        rings = [(d / length, [(math.cos(2 * math.pi * k / sides) * r,
                                math.sin(2 * math.pi * k / sides) * r) for k in range(sides)])
                 for d, r in profile]
        return self.loft(mat, a, b, rings, 0, variation)

    def log(self, mat, a, b, radius, sides=16, variation=None):
        length = (Vector(b) - Vector(a)).length
        lip = min(radius * .16, length * .2)
        return self.turned_piece(mat, a, b, [(0, radius - lip), (lip, radius),
                                             (length - lip, radius), (length, radius - lip)],
                                 max(sides, 16), variation)

    def rope(self, mat, a, b, r=.7, sag=0.0, steps=9):
        """A rope that hangs: `sag` px at its middle."""
        a, b = Vector(a), Vector(b)
        points = []
        for i in range(steps + 1):
            t = i / steps
            p = a.lerp(b, t)
            p.z -= sag * 4 * t * (1 - t)
            points.append(p)
        for p, q in zip(points, points[1:]):
            self.turned_piece(mat, p, q + (q - p) * .06, [(0, r), ((q - p).length * 1.06, r)], 8, .5)

    def coil(self, mat, a, b, r, turns=None, thick=.75):
        """Rope wound round a drum or a beam from a to b."""
        a, b = Vector(a), Vector(b)
        axis = b - a
        turns = turns or max(2, round(axis.length / (thick * 1.9)))
        side = axis.cross(Vector((0, 0, 1)))
        side = (side if side.length > .05 else axis.cross(Vector((0, 1, 0)))).normalized()
        top = side.cross(axis).normalized()
        for i in range(turns):
            mid = a + axis * ((i + .5) / turns)
            rr = r + self.rng.uniform(-.12, .16)
            pts = [mid + side * math.cos(2 * math.pi * k / 14) * rr
                   + top * math.sin(2 * math.pi * k / 14) * rr
                   + axis * (k / 14 - .5) / turns for k in range(15)]
            for p, q in zip(pts, pts[1:]):
                self.turned_piece(mat, p, q + (q - p) * .1, [(0, thick), ((q - p).length * 1.1, thick)],
                                  6, .5)

    def chain(self, mat, a, b, size=1.5, sag=0.0):
        a, b = Vector(a), Vector(b)
        n = max(2, round((b - a).length / (size * 1.25)))
        for i in range(n):
            t = (i + .5) / n
            p = a.lerp(b, t)
            p.z -= sag * 4 * t * (1 - t)
            d = (b - a).normalized()
            s = d.cross(Vector((0, 1, 0)) if abs(d.y) < .8 else Vector((1, 0, 0))).normalized()
            if i % 2:
                s = s.cross(d)
            pts = [p + d * math.cos(g) * size * .85 + s * math.sin(g) * size * .5
                   for g in (2 * math.pi * k / 8 for k in range(9))]
            for q, w in zip(pts, pts[1:]):
                self.turned_piece(mat, q, w, [(0, size * .2), ((w - q).length, size * .2)], 5, .5)

    def rivet(self, mat, at, r=.55):
        bm, layer, _ = self._bm(mat)
        made = bmesh.ops.create_icosphere(bm, subdivisions=2, radius=r)["verts"]
        for v in made:
            v.co += Vector(at)
        return self._tag(made, layer, .8)

    def plate(self, mat, center, size, axis_x=(1, 0, 0), axis_y=(0, 0, 1), rivets=2, thick=.55):
        """A forged strap on a face, bent a little out of flat, with nail heads."""
        x, y = Vector(axis_x).normalized(), Vector(axis_y).normalized()
        out = x.cross(y)
        c = Vector(center)
        w, h = size
        rng = self.rng
        cols, rows = max(1, round(w / 2)), max(1, round(h / 2))
        self.sheet(mat, lambda s, t: c + x * (s - .5) * w + y * (t - .5) * h
                   + out * (thick / 2 + rng.uniform(-.05, .05)), cols, rows, thick, out,
                   size=(w, h))
        for i in range(rivets):
            along = ((i + .5) / rivets - .5)
            spot = c + (x * along * w if w > h else y * along * h) + out * thick
            self.rivet(mat, spot, .42)

    def sheet(self, mat, point, cols, rows, thick, out, size=(10, 10), variation=None):
        """A bent slab given by point(s, t) over 0..1: hides, plates, boards."""
        bm, layer, _ = self._bm(mat)
        fibre = bm.verts.layers.float_vector["fibre"]
        shift = Vector([self.rng.uniform(-400, 400) for _ in range(3)])
        out = Vector(out).normalized() * thick
        faces = []
        made = []
        for level in (0, 1):
            grid = []
            for j in range(rows + 1):
                line = []
                for i in range(cols + 1):
                    s, t = i / cols, j / rows
                    if level == 0:
                        p = Vector(point(s, t))
                    else:
                        p = faces[0][j][i].co - out
                    v = bm.verts.new(p)
                    v[fibre] = Vector((s * size[0], 0, t * size[1])) + shift
                    line.append(v)
                    made.append(v)
                grid.append(line)
            faces.append(grid)
        front, back = faces
        for j in range(rows):
            for i in range(cols):
                bm.faces.new((front[j][i], front[j][i + 1], front[j + 1][i + 1], front[j + 1][i]))
                bm.faces.new((back[j][i], back[j + 1][i], back[j + 1][i + 1], back[j][i + 1]))
        rim = ([(0, i) for i in range(cols)] + [(j, cols) for j in range(rows)]
               + [(rows, i) for i in range(cols, 0, -1)] + [(j, 0) for j in range(rows, 0, -1)])
        for (j, i), (l, k) in zip(rim, rim[1:] + rim[:1]):
            bm.faces.new((front[j][i], back[j][i], back[l][k], front[l][k]))
        return self._tag(made, layer, variation)

    def hide(self, mat, corner, along, up, out, wide, tall, lift=.9, variation=None):
        """A raw hide thrown over boards: a ragged edge, folds, a hanging lower rim."""
        c, x, y = Vector(corner), Vector(along).normalized(), Vector(up).normalized()
        n = Vector(out).normalized()
        seed = Vector([self.rng.uniform(0, 90) for _ in range(3)])

        def point(s, t):
            edge = seed + Vector((s * 2.6, t * 2.6, 0))
            ds = noise.noise(edge * 1.7) * .13 * wide
            dt = noise.noise(edge * 1.7 + Vector((7, 3, 1))) * .15 * tall
            legs = .12 * tall * (abs(s - .5) * 2) ** 3 * (1 if t < .5 else -1)
            fold = noise.noise(seed + Vector((s * 6, t * 1.7, 4))) * 1.9
            curl = 1.1 * max(0, .16 - t) / .16
            return (c + x * ((s - .5) * wide + ds) + y * ((t - .5) * tall + dt - legs)
                    + n * (lift + fold + curl))

        return self.sheet(mat, point, 18, 18, .55, n, (wide, tall), variation)

    def block(self, mat, center, size, x_axis=(1, 0, 0), y_axis=(0, 1, 0), variation=None,
              rough=1.0):
        """A hewn block or board, its grain along the longest side."""
        x = Vector(x_axis).normalized()
        y = (Vector(y_axis) - x * Vector(y_axis).dot(x)).normalized()
        axes = sorted(zip(size, (x, y, x.cross(y))), key=lambda pair: -pair[0])
        (length, along), (wide, _), (thick, up) = axes
        c = Vector(center)
        half = along * length / 2
        lofted = self._hewn(mat, c - half, c + half, wide, thick, rough, variation, up)
        return lofted

    def box(self, mat, center, size, rot=(0.0, 0.0, 0.0), variation=None):
        turn = Euler(rot).to_matrix()
        return self.block(mat, center, size, turn @ Vector((1, 0, 0)), turn @ Vector((0, 1, 0)),
                          variation)

    def hoop(self, mat, center, r_in, r_out, width, turn=0.0, sides=48, variation=None):
        """A ring in the plane of travel (axle along y): rims, tyres."""
        bm, layer, _ = self._bm(mat)
        fibre = bm.verts.layers.float_vector["fibre"]
        shift = Vector([self.rng.uniform(-400, 400) for _ in range(3)])
        c = Vector(center)
        loops, made = [], []
        for k in range(sides):
            g = 2 * math.pi * k / sides + turn
            d = Vector((math.cos(g), 0, math.sin(g)))
            loop = []
            for r, y in ((r_in, -width / 2), (r_out, -width / 2), (r_out, width / 2),
                         (r_in, width / 2)):
                v = bm.verts.new(c + d * r + Vector((0, y, 0)))
                v[fibre] = Vector((r, y, 2 * math.pi * k / sides * r_out)) + shift
                loop.append(v)
            loops.append(loop)
            made += loop
        for k in range(sides):
            low, high = loops[k], loops[(k + 1) % sides]
            for i in range(4):
                bm.faces.new((low[i], low[(i + 1) % 4], high[(i + 1) % 4], high[i]))
        return self._tag(made, layer, variation)

    def path(self, mat, points, radii, sides=12, variation=.5):
        """A bent, tapering bar through points: horns, hooks."""
        for (p, r), (q, w) in zip(zip(points, radii), zip(points[1:], radii[1:])):
            p, q = Vector(p), Vector(q)
            long = (q - p).length
            self.turned_piece(mat, p, q + (q - p) * .08, [(0, r), (long * 1.08, w)], sides,
                              variation)

    def finish(self, collection=None, bevel=None, soft=None, quiet=None):
        for bm, _, _ in self._meshes.values():
            place = bm.verts.layers.float_vector.new("place")
            for v in bm.verts:
                v[place] = v.co
        objects = super().finish(collection, 0, soft, quiet)
        for obj in objects:
            obj.data.shade_smooth()
            obj.data.set_sharp_from_angle(angle=math.radians(38))
        return objects


class Graph:
    """Shader nodes written as calls."""

    def __init__(self, name):
        self.mat = bpy.data.materials.new(name)
        self.mat.use_nodes = True
        self.nodes = self.mat.node_tree.nodes
        self.link = self.mat.node_tree.links.new
        self.bsdf = self.nodes.get("Principled BSDF")

    def put(self, socket, value):
        if hasattr(value, "links"):
            self.link(value, socket)
        else:
            socket.default_value = value

    def math(self, op, a, b=0.0, clamp=False):
        node = self.nodes.new("ShaderNodeMath")
        node.operation = op
        node.use_clamp = clamp
        self.put(node.inputs[0], a)
        self.put(node.inputs[1], b)
        return node.outputs[0]

    def attribute(self, name, output):
        node = self.nodes.new("ShaderNodeAttribute")
        node.attribute_name = name
        return node.outputs[output]

    def stretch(self, vector, scale):
        node = self.nodes.new("ShaderNodeVectorMath")
        node.operation = 'MULTIPLY'
        self.link(vector, node.inputs[0])
        node.inputs[1].default_value = scale
        return node.outputs[0]

    def noise(self, vector, scale=(1, 1, 1), detail=6.0, rough=.6, twist=0.0):
        node = self.nodes.new("ShaderNodeTexNoise")
        self.link(self.stretch(vector, scale), node.inputs["Vector"])
        node.inputs["Scale"].default_value = 1.0
        node.inputs["Detail"].default_value = detail
        node.inputs["Roughness"].default_value = rough
        node.inputs["Distortion"].default_value = twist
        return node.outputs["Fac"]

    def ramp(self, value, low, high, to=(0.0, 1.0)):
        node = self.nodes.new("ShaderNodeMapRange")
        node.interpolation_type = 'SMOOTHSTEP'
        self.put(node.inputs["Value"], value)
        for name, number in (("From Min", low), ("From Max", high), ("To Min", to[0]),
                             ("To Max", to[1])):
            node.inputs[name].default_value = number
        return node.outputs["Result"]

    def mix(self, share, a, b, blend='MIX'):
        node = self.nodes.new("ShaderNodeMix")
        node.data_type = 'RGBA'
        node.blend_type = blend
        self.put(node.inputs[0], share)
        for socket, value in ((node.inputs[6], a), (node.inputs[7], b)):
            if isinstance(value, str):
                value = (*linear(value), 1)
            self.put(socket, value)
        return node.outputs[2]

    def occlusion(self, distance, inside=False):
        node = self.nodes.new("ShaderNodeAmbientOcclusion")
        node.samples = 8
        node.inside = inside
        node.only_local = inside
        node.inputs["Distance"].default_value = distance
        return node.outputs["AO"]

    def position(self):
        return self.attribute("place", "Vector")

    def height(self):
        node = self.nodes.new("ShaderNodeSeparateXYZ")
        self.link(self.position(), node.inputs[0])
        return node.outputs[2]

    def finish(self, color, rough, height=None, relief=.5, metal=0.0, dirt=1.0, grime=.75):
        """Shade in the joints, mud from the ground up, then the surface."""
        ao = self.ramp(self.occlusion(3.2), .25, .95)
        color = self.mix(self.math('MULTIPLY', self.math('SUBTRACT', 1.0, ao), grime), color,
                         "17120d")
        if dirt:
            splash = self.noise(self.position(), (.22, .22, .16), 5, .65)
            line = self.math('ADD', self.height(), self.math('MULTIPLY', splash, -17.0))
            mud = self.math('MULTIPLY', self.ramp(line, -7.0, 4.0, (1.0, 0.0)), .85 * dirt)
            color = self.mix(mud, color, self.mix(splash, "3a2f21", "6d5b42"))
            rough = self.mix(mud, rough if hasattr(rough, "links") else (rough,) * 3 + (1,),
                             (.95, .95, .95, 1))
            if hasattr(metal, "links") or metal:
                metal = self.math('MULTIPLY', metal, self.math('SUBTRACT', 1.0, mud))
        self.put(self.bsdf.inputs["Base Color"], color)
        self.put(self.bsdf.inputs["Roughness"], rough)
        self.put(self.bsdf.inputs["Metallic"], metal)
        if height is not None:
            node = self.nodes.new("ShaderNodeBump")
            node.inputs["Strength"].default_value = relief
            node.inputs["Distance"].default_value = .5
            self.link(height, node.inputs["Height"])
            self.link(node.outputs["Normal"], self.bsdf.inputs["Normal"])
        return self.mat


def wood(name, dark, light, grey=.35, cracks=1.0, dirt=1.0, burnt=0.0):
    """Weathered timber: grain and drying cracks along the piece, silvered where the sun is."""
    g = Graph(name)
    fibre = g.attribute("fibre", "Vector")
    piece = g.attribute("variation", "Fac")
    broad = g.noise(fibre, (.16, .16, .03), 4)
    grain = g.noise(fibre, (1.5, 1.5, .07), 8, .72, .5)
    fine = g.noise(fibre, (4.5, 4.5, .22), 4, .7)
    tone = g.math('ADD', g.math('MULTIPLY', grain, .75), g.math('MULTIPLY', broad, .45))
    tone = g.math('ADD', tone, g.math('MULTIPLY', piece, .34))
    color = g.mix(g.ramp(tone, .45, 1.08), dark, light)
    silver = g.math('MULTIPLY', g.ramp(g.noise(fibre, (.3, .3, .06), 5), .4, .75), grey)
    color = g.mix(silver, color, "8b8375")
    split = g.noise(fibre, (.95, .95, .032), 3, .5, .3)
    crack = g.math('MULTIPLY', g.ramp(g.math('ABSOLUTE', g.math('SUBTRACT', split, .5)), .004, .022,
                                      (1.0, 0.0)), cracks)
    color = g.mix(g.math('MULTIPLY', crack, .85), color, "120d09")
    worn = g.ramp(g.occlusion(.7, True), .3, .8, (.38, 0.0))
    color = g.mix(worn, color, "a08a69")
    if burnt:
        char = g.ramp(g.noise(g.position(), (.09, .09, .09), 5), .62 - burnt * .4, .78 - burnt * .4)
        color = g.mix(char, color, "0d0b0a")
    height = g.math('ADD', g.math('MULTIPLY', grain, .6), g.math('MULTIPLY', fine, .3))
    height = g.math('SUBTRACT', height, crack)
    return g.finish(color, g.ramp(grain, .3, .7, (.95, .72)), height, .75, 0.0, dirt)


def iron(name, base="4a4744", rust=.45, polish=.5, dirt=.6):
    """Forged iron: hammer marks, scale, rust in the low places, bright worn arrises."""
    g = Graph(name)
    fibre = g.attribute("fibre", "Vector")
    place = g.position()
    hammer = g.noise(place, (.55, .55, .55), 2, .4)
    pits = g.noise(place, (2.2, 2.2, 2.2), 6, .7)
    patch = g.noise(place, (.13, .13, .13), 7, .68, .6)
    color = g.mix(g.ramp(pits, .3, .7), "2b2a2a", base)
    red = g.ramp(g.math('ADD', patch, g.math('MULTIPLY', pits, .25)), .78 - rust * .35,
                 .9 - rust * .35)
    color = g.mix(red, color, g.mix(pits, "2f1a10", "7a4423"))
    worn = g.ramp(g.occlusion(.8, True), .3, .8, (polish, 0.0))
    color = g.mix(worn, color, "a5a19a")
    streak = g.ramp(g.noise(fibre, (.8, .8, .05), 4), .4, .7, (.0, .12))
    rough = g.math('ADD', g.ramp(red, 0.0, 1.0, (.42, .9)), streak)
    metal = g.ramp(red, 0.0, 1.0, (.8, .05))
    height = g.math('ADD', g.math('MULTIPLY', hammer, .8), g.math('MULTIPLY', pits, .35))
    return g.finish(color, rough, height, .55, metal, dirt)


def rope(name, dark="4d3f2a", light="a8926a"):
    g = Graph(name)
    fibre = g.attribute("fibre", "Vector")
    split = g.nodes.new("ShaderNodeSeparateXYZ")
    g.link(fibre, split.inputs[0])
    lay = g.math('SINE', g.math('ADD', g.math('MULTIPLY', split.outputs[2], 5.5),
                                g.math('MULTIPLY', split.outputs[0], 3.4)))
    hair = g.noise(g.position(), (2.5, 2.5, 2.5), 4, .7)
    tone = g.math('ADD', g.math('MULTIPLY', lay, .16), hair)
    return g.finish(g.mix(g.ramp(tone, .2, .9), dark, light), .95, tone, .8, 0.0, .7)


def hide(name, dark, light, wet=.4):
    """Raw ox hide: patches of hair, a pale flesh rim, wet against fire."""
    g = Graph(name)
    fibre = g.attribute("fibre", "Vector")
    piece = g.attribute("variation", "Fac")
    patch = g.noise(fibre, (.13, .13, .13), 5, .6, .9)
    hair = g.noise(fibre, (2.6, 2.6, .5), 5, .7)
    tone = g.math('ADD', g.math('MULTIPLY', piece, .5), g.math('MULTIPLY', patch, .9))
    color = g.mix(g.ramp(tone, .5, .95), dark, light)
    color = g.mix(g.ramp(hair, .3, .75, (.45, 0.0)), color, "1c140d")
    damp = g.ramp(g.noise(g.position(), (.1, .1, .1), 4), .42, .6)
    rough = g.math('SUBTRACT', .92, g.math('MULTIPLY', damp, wet))
    height = g.math('ADD', hair, g.noise(fibre, (.5, .5, .5), 4))
    return g.finish(color, rough, height, .6, 0.0, .5)


def stone(name, dark="4b463d", light="98907f"):
    g = Graph(name)
    place = g.attribute("fibre", "Vector")
    broad = g.noise(g.position(), (.25, .25, .25), 7, .7)
    fine = g.noise(place, (1.8, 1.8, 1.8), 6, .7)
    tone = g.math('ADD', g.math('MULTIPLY', broad, .8), g.math('MULTIPLY', fine, .3))
    return g.finish(g.mix(g.ramp(tone, .35, .75), dark, light), .93, tone, .9, 0.0, .3)


def plain(name, color, rough=.9):
    g = Graph(name)
    return g.finish(g.mix(0.0, color, color), rough, None, 0, 0.0, 0.0, .3)


def sky(scene, strength=.75):
    """An overcast-bright sky over dark ground: iron needs something to mirror."""
    world = scene.world
    tree = world.node_tree
    coord = tree.nodes.new("ShaderNodeTexCoord")
    split = tree.nodes.new("ShaderNodeSeparateXYZ")
    ramp = tree.nodes.new("ShaderNodeValToRGB")
    scale = tree.nodes.new("ShaderNodeMapRange")
    scale.inputs["From Min"].default_value = -1.0
    tree.links.new(coord.outputs["Generated"], split.inputs[0])
    tree.links.new(split.outputs[2], scale.inputs["Value"])
    tree.links.new(scale.outputs["Result"], ramp.inputs["Fac"])
    stops = ((0.0, (.05, .05, .03)), (.48, (.10, .09, .06)), (.54, (.75, .74, .70)),
             (.72, (.52, .60, .72)), (1.0, (.30, .40, .58)))
    while len(ramp.color_ramp.elements) < len(stops):
        ramp.color_ramp.elements.new(.5)
    for element, (at, colour) in zip(ramp.color_ramp.elements, stops):
        element.position = at
        element.color = (*colour, 1)
    back = tree.nodes["Background"]
    tree.links.new(ramp.outputs["Color"], back.inputs[0])
    back.inputs[1].default_value = strength
    for obj in scene.objects:
        if obj.type != 'LIGHT':
            continue
        if obj.name.startswith("Sun"):
            obj.data.energy, obj.data.angle = 4.3, .035
            obj.data.color = (1, .93, .82)
        else:
            obj.data.energy = .3
