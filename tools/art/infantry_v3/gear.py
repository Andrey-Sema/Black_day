"""Pieces that did not read at game scale, modelled anew in the authored rest pose."""

from math import cos, pi, sin, tau

import bpy
from mathutils import Matrix, Vector as V


def mesh(name, verts, faces, mats, smooth=True, pick=None):
    data = bpy.data.meshes.new(name)
    data.from_pydata([tuple(v) for v in verts], [], faces)
    data.update()
    obj = bpy.data.objects.new(name, data)
    bpy.context.collection.objects.link(obj)
    for m in mats:
        data.materials.append(m)
    for i, p in enumerate(data.polygons):
        p.use_smooth = smooth
        if pick:
            p.material_index = pick(i)
    return obj


def loft(name, rings, mat, closed=True, caps=False, smooth=True, thickness=0.0):
    n = len(rings[0])
    verts = [p for r in rings for p in r]
    faces = []
    for i in range(len(rings) - 1):
        for j in range(n if closed else n - 1):
            k = (j + 1) % n
            faces.append((i * n + j, i * n + k, (i + 1) * n + k, (i + 1) * n + j))
    if caps:
        faces += [tuple(reversed(range(n))), tuple((len(rings) - 1) * n + j for j in range(n))]
    obj = mesh(name, verts, faces, [mat], smooth)
    if thickness:
        mod = obj.modifiers.new("Cloth thickness", "SOLIDIFY")
        mod.thickness, mod.offset = thickness, 0
    return obj


def material(rig, *words):
    """A material of this soldier whose name holds one of the words, best match first."""
    names = {m.name: m for o in rig.owns for m in o.data.materials if m}
    for w in words:
        for n, m in names.items():
            if w.lower() in n.lower():
                return m
    raise KeyError(f"none of {words} in {sorted(names)}")


def drop(rig, *starts):
    """Remove pieces by the start of their name; a miss is an error, not silence."""
    for s in starts:
        found = [o for o in rig.owns if o.name.startswith(s)]
        if not found:
            raise KeyError(f"{s!r} not in {sorted(o.name for o in rig.owns)}")
        for o in found:
            rig.owns.remove(o)
            for lists in (*rig.mounts.values(), *rig.base_geom.values()):
                if o in lists:
                    lists.remove(o)
            bpy.data.objects.remove(o, do_unlink=True)


def lift(rig, up, *starts):
    """Raise a helmet that sat over the eyes."""
    for o in rig.owns:
        if o.name.startswith(starts):
            o.matrix_basis = Matrix.Translation((0, 0, up)) @ o.matrix_basis


def broad_blade(rig, steel, edge, start, end, half, depth):
    """Hexagonal section: bright cutting edges beside a dark flat, readable from any side."""
    rows = []
    for t in (0.0, 0.04, 0.30, 0.62, 0.86, 0.95, 1.0):
        z = start + (end - start) * t
        w = half * (1.0 - 0.34 * t) if t < 0.9 else half * (0.42 if t < 1 else 0.02)
        d = depth * (1.0 - 0.45 * t) if t < 1 else 0.001
        rows.append([(-w, 0, z), (-w * 0.45, -d, z), (w * 0.45, -d, z), (w, 0, z), (w * 0.45, d, z), (-w * 0.45, d, z)])
    obj = loft("Broad war sword blade", rows, steel, caps=True, smooth=False)
    obj.data.materials.append(edge)
    for i, p in enumerate(obj.data.polygons):
        p.material_index = int(i % 6 in (0, 2, 3, 5))
    rig.attach_prop(obj, "R")


def sword(rig):
    drop(rig, "Arming sword", "Forged fuller")
    broad_blade(rig, material(rig, "Konrad steel · grey"), material(rig, "Fresh steel"), 0.10, 0.90, 0.043, 0.017)
    lift(rig, 0.024, "Sallet", "Raised sallet", "Cheekpiece", "Visor pivot")


def hood(rig):
    """A smooth cowl framing the face and a pelerine lying on the shoulders."""
    drop(rig, "Archer cowl", "Folded hunter's pelerine")
    cloth, hem = material(rig, "neutral woven cloth"), material(rig, "neutral woven facings")
    leather = material(rig, "tawed belt leather")

    def ring(z, rx, ry, cy, gap, fold=0.0, dip=0.0):
        out = []
        for i in range(41):
            a = -pi / 2 + gap + (tau - 2 * gap) * i / 40
            r = 1 + fold * cos(9 * a)
            out.append((rx * r * cos(a), cy + ry * r * sin(a), z - dip * max(0.0, sin(a))))
        return out

    cowl = [
        ring(1.500, 0.112, 0.112, 0.016, 0.30, 0.03),
        ring(1.555, 0.110, 0.112, 0.024, 0.70, 0.01),
        ring(1.630, 0.110, 0.114, 0.030, 1.02),
        ring(1.700, 0.110, 0.118, 0.030, 0.98),
        ring(1.752, 0.100, 0.122, 0.026, 0.62),
        ring(1.784, 0.078, 0.108, 0.030, 0.0),
        ring(1.818, 0.036, 0.066, 0.052, 0.0),
        ring(1.822, 0.001, 0.002, 0.082, 0.0),
    ]
    rig.attach(loft("Smooth wool cowl", cowl, cloth, closed=False, thickness=0.014), "head")
    rim = [r[0] for r in cowl[1:5]] + [r[-1] for r in reversed(cowl[1:5])]
    rig.attach(tube("Turned cowl rim", rim, 0.011, cloth), "head")
    cape = [
        ring(1.548, 0.098, 0.094, 0.010, 0.02, 0.05),
        ring(1.508, 0.138, 0.122, 0.012, 0.02, 0.06),
        ring(1.462, 0.205, 0.158, 0.014, 0.02, 0.05, 0.01),
        ring(1.392, 0.262, 0.186, 0.012, 0.02, 0.10, 0.03),
        ring(1.345, 0.272, 0.198, 0.012, 0.02, 0.15, 0.05),
    ]
    rig.attach(loft("Shoulder pelerine", cape, cloth, closed=False, thickness=0.012), "spine")
    rig.attach(tube("Pelerine hem", cape[-1], 0.008, hem), "spine")
    for obj in rig.owns:
        if obj.name.startswith("Archer quilted shooting jacket"):
            for i, m in enumerate(obj.data.materials):
                if m == cloth:
                    obj.data.materials[i] = leather


    boots = leather.copy()
    boots.name = "Archer boot leather"
    boots["tone"] = 0.8
    for obj in rig.owns:
        if any(w in obj.name for w in ("boot", "sole")):
            for i in range(len(obj.data.materials)):
                obj.data.materials[i] = boots


def tube(name, points, radius, mat, sides=8):
    pts = [V(p) for p in points]
    rows = []
    for i, p in enumerate(pts):
        d = (pts[min(i + 1, len(pts) - 1)] - pts[max(i - 1, 0)]).normalized()
        x = d.cross(V((0, 0, 1)))
        x = (x if x.length > 0.1 else d.cross(V((0, 1, 0)))).normalized()
        y = d.cross(x)
        rows.append([p + radius * (cos(tau * j / sides) * x + sin(tau * j / sides) * y) for j in range(sides)])
    return loft(name, rows, mat, caps=True)


def pick_hammer(rig):
    """Square hammer poll on one side, a tapering curved spike on the other."""
    drop(rig, "Erenwald curved working pick")
    steel, dark = material(rig, "pickedge", "edge"), material(rig, "blacksteel")
    lift(rig, 0.024, "Forged rounded", "Kettle")
    for obj in rig.owns:
        if obj.name.startswith("Sapper padded bib"):
            obj.data.materials[0] = material(rig, "leather")
    turn = Matrix.Rotation(-pi / 4, 4, "Z")
    top = 0.620

    def section(x, z, w, h):
        return [(x, -w, z - h), (x, w, z - h), (x, w, z + h), (x, -w, z + h)]

    poll = [section(x, top, w, h) for x, w, h in
            ((0.030, 0.026, 0.028), (0.085, 0.026, 0.028), (0.092, 0.036, 0.040), (0.150, 0.038, 0.042), (0.158, 0.032, 0.036))]
    spike = [section(-x, top - d, w, h) for x, d, w, h in
             ((0.030, 0.000, 0.026, 0.030), (0.100, 0.004, 0.022, 0.028), (0.170, 0.022, 0.016, 0.022),
              (0.230, 0.056, 0.010, 0.014), (0.272, 0.098, 0.002, 0.003))]
    eye = [section(x, top, 0.036, 0.046) for x in (-0.036, 0.036)]
    for name, rows, mat in (("Hammer poll", poll, dark), ("Pick spike", spike, steel), ("Tool eye", eye, dark)):
        obj = loft(name, rows, mat, caps=True, smooth=False)
        obj.matrix_basis = turn
        rig.attach_prop(obj, "R")
