"""Sculpting kit: lofts, tubes, extrusions and voxel clay, plus painted-looking materials.

Everything is authored in metres, Z up; a soldier faces -Y and has the right hand on -X.
"""

from math import cos, pi, radians, sin, tau

import bpy
import numpy as np
from mathutils import Matrix, Vector as V

MATERIALS = {}


def material(name, colour, rough=0.75, spec=0.25, team="", crease=0.16, grain=0.10, scale=26.0, tint=None, sheen=None, nap=False):
    """Colour x crevice darkening x light from above. nap: velvet, dark face-on and bright at the turn.

    team = r (main cloth), b (second cloth) or g (metal trim); the game dyes these.
    """
    if name in MATERIALS:
        return MATERIALS[name]
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    n, link = m.node_tree.nodes, m.node_tree.links
    p = n["Principled BSDF"]
    p.inputs["Roughness"].default_value = rough
    p.inputs["Specular IOR Level"].default_value = spec
    if sheen:
        p.inputs["Specular Tint"].default_value = (*sheen, 1)
    noise = n.new("ShaderNodeTexNoise")
    noise.inputs["Scale"].default_value = scale
    noise.inputs["Detail"].default_value = 3
    where = n.new("ShaderNodeTexCoord")
    link.new(where.outputs["Object"], noise.inputs["Vector"])
    spread = n.new("ShaderNodeMapRange")
    spread.inputs["From Min"].default_value, spread.inputs["From Max"].default_value = 0.3, 0.7
    spread.inputs["To Min"].default_value, spread.inputs["To Max"].default_value = 1 - grain, 1 + grain
    link.new(noise.outputs["Fac"], spread.inputs["Value"])
    ao = n.new("ShaderNodeAmbientOcclusion")
    ao.samples, ao.inputs["Distance"].default_value = 8, 0.080
    ramp = n.new("ShaderNodeValToRGB")
    ramp.color_ramp.elements[0].position, ramp.color_ramp.elements[1].position = 0.30, 0.86
    dark = tint or (0.75, 0.80, 1.05)
    ramp.color_ramp.elements[0].color = (*(min(1, crease * c) for c in dark), 1)
    link.new(ao.outputs["AO"], ramp.inputs["Fac"])
    # Tops catch the light and undersides sink, the way a painter blocks the form.
    normal = n.new("ShaderNodeNewGeometry")
    split = n.new("ShaderNodeSeparateXYZ")
    link.new(normal.outputs["Normal"], split.inputs[0])
    sky = n.new("ShaderNodeMapRange")
    sky.inputs["From Min"].default_value, sky.inputs["From Max"].default_value = -0.8, 0.9
    sky.inputs["To Min"].default_value, sky.inputs["To Max"].default_value = 0.46, 1.20
    link.new(split.outputs["Z"], sky.inputs["Value"])

    def times(a, b):
        mix = n.new("ShaderNodeMix")
        mix.data_type, mix.blend_type = "RGBA", "MULTIPLY"
        mix.inputs["Factor"].default_value = 1.0
        mix.clamp_result = False
        link.new(a, mix.inputs[6]) if not isinstance(a, tuple) else setattr(mix.inputs[6], "default_value", a)
        link.new(b, mix.inputs[7])
        return mix.outputs[2]

    out = times(times(times((*colour, 1), spread.outputs[0]), sky.outputs[0]), ramp.outputs[0])
    if nap:
        facing = n.new("ShaderNodeLayerWeight")
        facing.inputs["Blend"].default_value = 0.5
        pile = n.new("ShaderNodeMapRange")
        pile.inputs["From Min"].default_value, pile.inputs["From Max"].default_value = 0.25, 0.95
        pile.inputs["To Min"].default_value, pile.inputs["To Max"].default_value = 0.72, 1.75
        link.new(facing.outputs["Facing"], pile.inputs["Value"])
        out = times(out, pile.outputs[0])
    link.new(out, p.inputs["Base Color"])
    m["r"], m["g"], m["b"] = (float(team == c) for c in "rgb")
    MATERIALS[name] = m
    return m


def spline(keys, count):
    """Catmull-Rom through the rows of keys -> count rows."""
    k = np.asarray(keys, float)
    if len(k) == 2:
        t = np.linspace(0, 1, count)[:, None]
        return k[0] * (1 - t) + k[1] * t
    p = np.vstack([2 * k[0] - k[1], k, 2 * k[-1] - k[-2]])
    out = []
    for u in np.linspace(0, len(k) - 1, count):
        i = min(int(u), len(k) - 2)
        t = u - i
        a, b, c, d = p[i : i + 4]
        out.append(0.5 * (2 * b + (c - a) * t + (2 * a - 5 * b + 4 * c - d) * t**2 + (3 * b - a - 3 * c + d) * t**3))
    return np.array(out)


def grid_faces(rows, cols, closed, caps):
    f = []
    span = cols if closed else cols - 1
    for j in range(rows - 1):
        for i in range(span):
            k = (i + 1) % cols
            f.append((j * cols + i, j * cols + k, (j + 1) * cols + k, (j + 1) * cols + i))
    if closed and caps:
        f += [tuple(range(cols - 1, -1, -1)), tuple(range((rows - 1) * cols, rows * cols))]
    return f


def loft(rings, mod=None, n=56, rows=26, arc=None, caps=True):
    """Rings (x, y, z, rx, ry) bottom to top. Angle -90 deg is the front. mod(s, angle) scales."""
    r = spline(rings, rows)
    closed = arc is None
    a = np.linspace(0, tau, n, endpoint=False) if closed else np.linspace(radians(arc[0]), radians(arc[1]), n)
    pts = []
    for j, (x, y, z, rx, ry) in enumerate(r):
        s = j / (rows - 1)
        for t in a:
            k = mod(s, t) if mod else 1.0
            pts.append((x + rx * cos(t) * k, y + ry * sin(t) * k, z))
    return pts, grid_faces(rows, n, closed, caps)


def tube(path, radii, mod=None, n=20, rows=22, flat=1.0, caps=True):
    """Swept tube through path; flat squashes it across the carried side vector."""
    p = spline([tuple(q) for q in path], rows)
    rr = np.interp(np.linspace(0, 1, rows), np.linspace(0, 1, len(radii)), radii)
    side, pts = None, []
    for j in range(rows):
        d = V(p[min(j + 1, rows - 1)] - p[max(j - 1, 0)]).normalized()
        if side is None:
            side = d.orthogonal().normalized() if abs(d.x) > 0.9 else (V((1, 0, 0)) - d * d.x).normalized()
        side = (side - d * side.dot(d)).normalized()
        up = d.cross(side)
        for i in range(n):
            t = tau * i / n
            r = rr[j] * (mod(j / (rows - 1), t) if mod else 1.0)
            pts.append(tuple(V(p[j]) + side * (cos(t) * r) + up * (sin(t) * r * flat)))
    return pts, grid_faces(rows, n, True, caps)


def ball(at, size, n=20):
    x, y, z = at
    a, b, c = size if isinstance(size, tuple) else (size,) * 3
    pts, rows = [], n // 2 + 1
    for j in range(rows):
        h = pi * (j + 0.02) / (rows - 1 + 0.04)
        for i in range(n):
            t = tau * i / n
            pts.append((x + a * sin(h) * cos(t), y + b * sin(h) * sin(t), z - c * cos(h)))
    return pts, grid_faces(rows, n, True, True)


def slab(outline, thick, ridge=None):
    """Polygon in XZ with a thickness in Y; ridge pinches the rim so that a blade has bevels."""
    c = np.mean(outline, 0)
    rim = 0.18 if ridge else 1.0
    inner = [(c[0] + (x - c[0]) * (ridge or 1.0), z) for x, z in outline]
    k = len(outline)
    pts = [(x, -thick / 2, z) for x, z in inner] + [(x, -thick / 2 * rim, z) for x, z in outline]
    pts += [(x, thick / 2 * rim, z) for x, z in outline] + [(x, thick / 2, z) for x, z in inner]
    f = [tuple(range(k)), tuple(range(4 * k - 1, 3 * k - 1, -1))]
    for b in range(3):
        f += [(b * k + i, (b + 1) * k + i, (b + 1) * k + (i + 1) % k, b * k + (i + 1) % k) for i in range(k)]
    return pts, f


def box(at, size, turn=(0, 0, 0)):
    m = Matrix.Translation(at)
    for angle, axis in zip(turn, "XYZ"):
        m = m @ Matrix.Rotation(radians(angle), 4, axis)
    s = [(x, y, z) for x in (-1, 1) for y in (-1, 1) for z in (-1, 1)]
    pts = [tuple(m @ V([a * b / 2 for a, b in zip(q, size)])) for q in s]
    return pts, [(0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)]


def join(*parts):
    pts, faces = [], []
    for p, f in parts:
        base = len(pts)
        pts += list(p)
        faces += [tuple(i + base for i in q) for q in f]
    return pts, faces


def moved(part, matrix):
    return [tuple(matrix @ V(p)) for p in part[0]], part[1]


def mirrored(part):
    """The part together with its reflection across the body."""
    pts, faces = part
    return join(part, ([(-x, y, z) for x, y, z in pts], [tuple(reversed(f)) for f in faces]))


def thing(name, part, mat, sharp=50, solid=0.0, bevel=0.0, voxel=0.0, soft=0):
    """A Blender object; voxel fuses the pieces into one lump of clay."""
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata([tuple(p) for p in part[0]], [], part[1])
    mesh.materials.append(mat)
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    if voxel:
        r = obj.modifiers.new("Clay", "REMESH")
        r.mode, r.voxel_size, r.use_smooth_shade = "VOXEL", voxel, True
        if soft:
            s = obj.modifiers.new("Soft", "SMOOTH")
            s.factor, s.iterations = 0.5, soft
    if solid:
        s = obj.modifiers.new("Thick", "SOLIDIFY")
        s.thickness, s.offset = solid, 1.0
    if bevel:
        b = obj.modifiers.new("Bevel", "BEVEL")
        b.width, b.segments, b.limit_method = bevel, 2, "ANGLE"
    finish(mesh, sharp)
    return obj


def finish(mesh, sharp):
    mesh.validate()
    mesh.shade_smooth()
    if sharp:
        mesh.set_sharp_from_angle(angle=radians(sharp))
    mesh.update()


def reshape(obj, part):
    mesh = obj.data
    if len(mesh.vertices) == len(part[0]):
        mesh.vertices.foreach_set("co", np.asarray(part[0], np.float32).ravel())
        mesh.update()
        return
    raise ValueError(f"{obj.name}: topology changed")
