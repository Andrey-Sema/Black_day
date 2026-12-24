"""Original mesh primitives for the Black Day ranged costume bake (Blender only)."""
from __future__ import annotations
from math import cos, sin, tau, pi, exp
from mathutils import Vector
import bpy


def _srgb(c):
    return c / 12.92 if c <= .04045 else ((c + .055) / 1.055) ** 2.4


def rgb(hexcode):
    return tuple(_srgb(int(hexcode[i:i+2], 16)/255) for i in (0, 2, 4))


def material(name, lo, hi, grain=105, relief=.055, rough=.72, metal=0., team=0,
             anisotropic=(1., 1., 1.)):
    existing = bpy.data.materials.get(name)
    if existing:
        return existing
    mat = bpy.data.materials.new(name)
    mat.diffuse_color = (*rgb(hi), 1)
    mat.use_nodes = True
    if team:
        mat["team_r" if team == 1 else "team_g"] = 1.
    n, l = mat.node_tree.nodes, mat.node_tree.links
    p = n.get("Principled BSDF")
    p.inputs["Roughness"].default_value = rough
    p.inputs["Metallic"].default_value = metal
    p.inputs["Specular IOR Level"].default_value = .32
    p.inputs["Sheen Weight"].default_value = .22 if team else .04
    tc = n.new("ShaderNodeTexCoord")
    stretch = n.new("ShaderNodeVectorMath")
    stretch.operation = 'MULTIPLY'
    stretch.inputs[1].default_value = anisotropic
    l.new(tc.outputs["Object"], stretch.inputs[0])
    mottle = n.new("ShaderNodeTexNoise")
    mottle.inputs["Scale"].default_value = 19
    mottle.inputs["Detail"].default_value = 2.1
    l.new(stretch.outputs[0], mottle.inputs["Vector"])
    ramp = n.new("ShaderNodeValToRGB")
    ramp.color_ramp.elements[0].position = .18
    ramp.color_ramp.elements[0].color = (*rgb(lo), 1)
    ramp.color_ramp.elements[1].position = .81
    ramp.color_ramp.elements[1].color = (*rgb(hi), 1)
    l.new(mottle.outputs["Fac"], ramp.inputs["Fac"])
    l.new(ramp.outputs["Color"], p.inputs["Base Color"])
    micro = n.new("ShaderNodeTexNoise")
    micro.inputs["Scale"].default_value = grain
    micro.inputs["Detail"].default_value = 2.4
    l.new(stretch.outputs[0], micro.inputs["Vector"])
    bump = n.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value = relief
    bump.inputs["Distance"].default_value = .014
    l.new(micro.outputs["Fac"], bump.inputs["Height"])
    l.new(bump.outputs["Normal"], p.inputs["Normal"])
    return mat


def palette(faction):
    m = {}
    m["cloth"] = material("Ranged neutral woven cloth", "2b2926", "686258", 122, .145, .92, team=1)
    m["hem"] = material("Ranged neutral woven facings", "494335", "948c75", 140, .13, .9, team=2)
    m["mail"] = material("Ranged riveted mail", "292b2b", "768080", 155, .12, .52, .6)
    m["seam"] = material("Ranged sewn linen cord", "5d4d37", "ad9b72", 95, .07, .91)
    m["dark"] = material("Ranged smoked steel", "171d1e", "59615e", 105, .11, .52, .57)
    m["steel"] = material("Ranged brushed steel", "40433f", "a7aca6", 128, .065, .485, .54)
    m["bone"] = material("Ranged antler and hide", "766646", "cdbb8d", 145, .14, .61)
    m["bow_edge"] = material("Polished lamination on archery limb", "8a6b43", "d9b575", 118, .075, .61)
    m["feather"] = material("Ranged dry grey feathers", "61594e", "b9a996", 130, .09, .93)
    m["cord"] = material("Ranged hemp cord", "565044", "ad9e7e", 138, .10, .95)
    if faction == "erenwald":
        m["wood"] = material("Erenwald oiled local ash", "4d3826", "ad8a56", 85, .14, .66,
                             anisotropic=(4., 5., .28))
        m["leather"] = material("Erenwald tawed belt leather", "312016", "845636", 116, .15, .72)
        m["shield"] = material("Erenwald painted wood rounds", "394743", "778173", 77, .12, .73)
        m["accent"] = material("Erenwald tinned trim", "5d5846", "c9bd96", 90, .1, .51, .43)
    else:
        m["wood"] = material("Sarven Union figured golden elm", "4a281a", "955c3c", 100, .11, .6,
                             anisotropic=(4., 5., .31))
        m["leather"] = material("Sarven Union oxblood leather", "3d1d21", "815343", 131, .16, .66)
        m["shield"] = material("Sarven Union ochred panel finish", "5c3924", "ad7844", 105, .1, .68)
        m["accent"] = material("Sarven Union rubbed dark brass", "6b4c2a", "ca9d64", 100, .1, .51, .51)
    return m


class MeshBatch:
    """Bake many detail meshes as one editable multi-material attachment."""
    def __init__(self, name, materials):
        self.name, self.materials = name, materials
        self.verts, self.faces, self.mat, self.smooth = [], [], [], []

    def add(self, verts, faces, key, smooth=False):
        start = len(self.verts)
        self.verts.extend(verts)
        self.faces.extend(tuple(start + i for i in f) for f in faces)
        self.mat.extend([key] * len(faces))
        self.smooth.extend([smooth] * len(faces))

    def obj(self):
        mesh = bpy.data.meshes.new(self.name)
        mesh.from_pydata(self.verts, [], self.faces)
        mesh.update()
        obj = bpy.data.objects.new(self.name, mesh)
        bpy.context.collection.objects.link(obj)
        names = tuple(dict.fromkeys(self.mat))
        for key in names:
            mesh.materials.append(self.materials[key])
        idx = {k: i for i, k in enumerate(names)}
        for p, k, sm in zip(mesh.polygons, self.mat, self.smooth):
            p.material_index = idx[k]
            p.use_smooth = sm
        return obj

    def ellipsoid(self, center, axes, key, n=14, levels=9, quat=None):
        v, f = [], []
        c = Vector(center)
        for j in range(levels+1):
            phi = pi * j/levels
            for i in range(n):
                theta = tau * i/n
                p = Vector((axes[0]*cos(theta)*sin(phi),
                            axes[1]*sin(theta)*sin(phi), axes[2]*cos(phi)))
                v.append(c + (quat @ p if quat else p))
        for j in range(levels):
            for i in range(n):
                ni = (i+1) % n
                f.append((j*n+i, (j+1)*n+i, (j+1)*n+ni, j*n+ni))
        self.add(v, f, key, True)

    def path(self, points, radii, key, aspect=1., n=10, ref=(1., 0., 0.)):
        pts = [Vector(p) for p in points]
        v, f = [], []
        if isinstance(radii, (int, float)):
            radii = [radii] * len(pts)
        for i, p in enumerate(pts):
            dz = (pts[min(len(pts)-1, i+1)] - pts[max(0, i-1)]).normalized()
            sx = Vector(ref) - dz * Vector(ref).dot(dz)
            if sx.length < .01:
                sx = Vector((0, 1, 0)) - dz * dz.y
            sx.normalize()
            sy = dz.cross(sx)
            for j in range(n):
                a = j*tau/n
                v.append(p + radii[i] * (cos(a)*sx + aspect*sin(a)*sy))
        for i in range(len(pts)-1):
            for j in range(n):
                j1 = (j+1)%n
                f.append((i*n+j, i*n+j1, (i+1)*n+j1, (i+1)*n+j))
        f.extend((tuple(reversed(range(n))), tuple((len(pts)-1)*n+j for j in range(n))))
        self.add(v, f, key, True)

    def shell(self, rings, key, smooth=True):
        """Cross sections each with equal vertex count."""
        n = len(rings[0])
        v = [p for ring in rings for p in ring]
        f = []
        for i in range(len(rings)-1):
            for j in range(n-1):
                f.append((i*n+j, i*n+j+1, (i+1)*n+j+1, (i+1)*n+j))
        self.add(v, f, key, smooth)

    def plate(self, front, key, depth=.014, back_axis=(0., 1., 0.)):
        n = len(front)
        off = Vector(back_axis) * depth
        f = [tuple(range(n)), tuple(reversed(range(n, 2*n)))]
        for i in range(n):
            j = (i+1)%n
            f.append((i, i+n, j+n, j))
        self.add(list(front)+[Vector(p)+off for p in front], f, key)

    def donut(self, center, nx, ny, radius, thickness, key, steps=11, profile=5):
        c, x, y = Vector(center), Vector(nx), Vector(ny)
        z = x.cross(y).normalized()
        v = []
        for i in range(steps):
            r = cos(tau*i/steps)*x + sin(tau*i/steps)*y
            for j in range(profile):
                t = tau*j/profile
                v.append(c + r*(radius+thickness*cos(t)) + z*thickness*sin(t))
        f = [((i%steps)*profile+j, ((i+1)%steps)*profile+j,
              ((i+1)%steps)*profile+(j+1)%profile, (i%steps)*profile+(j+1)%profile)
             for i in range(steps) for j in range(profile)]
        self.add(v, f, key, True)


def elliptical(z, rx, ry, cy=0., cx=0., n=38, waviness=.0, start=0., end=tau):
    return [(cx + rx*(1 + waviness*cos(9*a))*cos(a),
             cy + ry*(1 + waviness*sin(7*a))*sin(a), z)
            for a in (start + (end-start)*i/n for i in range(n+1))]
