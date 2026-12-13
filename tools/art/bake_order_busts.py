"""Build the three holy orders in Blender, with a registered foreground matte.

    blender -b --factory-startup --python-exit-code 1 -P tools/art/bake_order_busts.py
    python3 tools/art/finish_order_busts.py
    python3 tools/art/build_army.py faith_sword badh_rodakh patriarch

After --, optional unit IDs restrict the models; --out DIR overrides /tmp/order_busts.
The sheet builder reuses the existing weapons, locomotion and two-channel dye rig.
"""

import random
from math import sin, cos, pi, tau, radians
from mathutils import Vector
import math
import sys
from pathlib import Path

import bmesh
import bpy

sys.path.insert(0, str(Path(__file__).resolve().parent))
import bake_captain_badges as B  # noqa: E402
import bake_army_weapons as W  # noqa: E402
from bd import paint  # noqa: E402

RAW = Path("/tmp/order_busts")
HEIGHT = 360  # px of every painted bust
RENDER = 2  # rendered at twice the size, then reduced
TAU = math.tau


def link(obj, smooth=True, subsurf=1):
    bpy.context.scene.collection.objects.link(obj)
    if smooth:
        for poly in obj.data.polygons:
            poly.use_smooth = True
    if subsurf:
        modifier = obj.modifiers.new("smooth", "SUBSURF")
        modifier.levels = modifier.render_levels = subsurf
    return obj


def finish(name, mesh, mat, smooth=True, subsurf=1):
    bmesh.ops.recalc_face_normals(mesh, faces=mesh.faces)
    data = bpy.data.meshes.new(name)
    mesh.to_mesh(data)
    mesh.free()
    data.materials.append(mat)
    return link(bpy.data.objects.new(name, data), smooth, subsurf)


def ring_point(a, rx, ry, cx, cy, p):
    c, s = math.cos(a), math.sin(a)
    x = cx + rx * math.copysign(abs(c) ** (2 / p), c)
    y = cy + ry * math.copysign(abs(s) ** (2 / p), s)
    return x, y


def loft(name, rings, mat, n=40, arc=None, cap=True, subsurf=1):
    """A body lofted up z through superellipse rings (z, rx, ry[, cx, cy, power]); with an
    arc (a0, a1) only that part of each ring (radians, -pi/2 is the front)."""
    mesh = bmesh.new()
    rows = []
    for ring in rings:
        z, rx, ry = ring[:3]
        cx, cy, p = (list(ring[3:]) + [0.0, 0.0, 2.0][len(ring) - 3 :])[:3]
        row = []
        count = n if arc is None else n + 1
        for k in range(count):
            a = k * TAU / n if arc is None else arc[0] + (arc[1] - arc[0]) * k / n
            x, y = ring_point(a, rx, ry, cx, cy, p)
            row.append(mesh.verts.new((x, y, z)))
        rows.append(row)
    for k in range(len(rows) - 1):
        top = len(rows[k]) if arc is None else len(rows[k]) - 1
        for s in range(top):
            t = (s + 1) % len(rows[k])
            mesh.faces.new((rows[k][s], rows[k][t], rows[k + 1][t], rows[k + 1][s]))
    if cap and arc is None:
        for row in (rows[0], rows[-1]):
            if len({tuple(round(c, 4) for c in v.co) for v in row}) > 2:
                mesh.faces.new(row)
    else:
        bmesh.ops.solidify(mesh, geom=mesh.faces[:], thickness=0.35)
        subsurf = 0  # a thin shell keeps its shading without the smoothing pass
    return finish(name, mesh, mat, subsurf=subsurf)


def tube(name, points, radius, mat, closed=True, sides=10):
    """A round tube along a path: gilt edges, chains and the brim's roll."""
    mesh = bmesh.new()
    rows = []
    count = len(points)
    for i, p in enumerate(points):
        a = points[(i + 1) % count] if closed or i + 1 < count else p
        b = points[i - 1] if closed or i > 0 else p
        tx, ty, tz = (a[0] - b[0], a[1] - b[1], a[2] - b[2])
        length = math.sqrt(tx * tx + ty * ty + tz * tz) or 1.0
        tx, ty, tz = tx / length, ty / length, tz / length
        # Any vector not along the tangent makes the frame.
        ux, uy, uz = (0, 0, 1) if abs(tz) < 0.9 else (1, 0, 0)
        nx, ny, nz = (ty * uz - tz * uy, tz * ux - tx * uz, tx * uy - ty * ux)
        n_len = math.sqrt(nx * nx + ny * ny + nz * nz)
        nx, ny, nz = nx / n_len, ny / n_len, nz / n_len
        bx, by, bz = (ty * nz - tz * ny, tz * nx - tx * nz, tx * ny - ty * nx)
        row = []
        for s in range(sides):
            ang = s * TAU / sides
            c, d = math.cos(ang) * radius, math.sin(ang) * radius
            row.append(
                mesh.verts.new(
                    (p[0] + nx * c + bx * d, p[1] + ny * c + by * d, p[2] + nz * c + bz * d)
                )
            )
        rows.append(row)
    for i in range(count if closed else count - 1):
        r0, r1 = rows[i], rows[(i + 1) % count]
        for s in range(sides):
            mesh.faces.new((r0[s], r0[(s + 1) % sides], r1[(s + 1) % sides], r1[s]))
    if not closed:
        mesh.faces.new(rows[0])
        mesh.faces.new(rows[-1])
    return finish(name, mesh, mat, subsurf=0)


def ellipse(z, rx, ry, cx=0.0, cy=0.0, p=2.0, n=48, arc=None):
    points = []
    for k in range(n if arc is None else n + 1):
        a = k * TAU / n if arc is None else arc[0] + (arc[1] - arc[0]) * k / n
        x, y = ring_point(a, rx, ry, cx, cy, p)
        points.append((x, y, z))
    return points


def box(name, centre, size, mat, bevel=0.15):
    mesh = bmesh.new()
    bmesh.ops.create_cube(mesh, size=1.0)
    for v in mesh.verts:
        v.co.x = centre[0] + v.co.x * size[0]
        v.co.y = centre[1] + v.co.y * size[1]
        v.co.z = centre[2] + v.co.z * size[2]
    obj = finish(name, mesh, mat, smooth=False, subsurf=0)
    if bevel:
        modifier = obj.modifiers.new("bevel", "BEVEL")
        modifier.width = bevel
        modifier.segments = 2
    return obj


def ball(name, centre, radius, mat, scale=(1, 1, 1)):
    mesh = bmesh.new()
    bmesh.ops.create_uvsphere(mesh, u_segments=24, v_segments=14, radius=radius)
    for v in mesh.verts:
        v.co.x = centre[0] + v.co.x * scale[0]
        v.co.y = centre[1] + v.co.y * scale[1]
        v.co.z = centre[2] + v.co.z * scale[2]
    return finish(name, mesh, mat, subsurf=0)


def turn_all(degrees, breadth, head_extra=22.0, neck=22.0):
    """Turns the figure to face right as the painted busts do, the head further than the body."""
    pivot = bpy.data.objects.new("pivot", None)
    head_pivot = bpy.data.objects.new("head pivot", None)
    for empty in (pivot, head_pivot):
        bpy.context.scene.collection.objects.link(empty)
    head_pivot.parent = pivot
    head_pivot.rotation_euler = (0, 0, math.radians(head_extra))
    for obj in list(bpy.context.scene.collection.objects):
        if obj.type != "MESH" or obj.parent is not None:
            continue
        low = min(v.co.z for v in obj.data.vertices)
        obj.parent = head_pivot if low >= neck else pivot
    pivot.rotation_euler = (0, 0, math.radians(degrees))
    # Broad in the shoulders as the painted busts are; the head keeps its own size.
    pivot.scale = (breadth, breadth, 1.0)
    head_pivot.scale = (1.06 / breadth, 1.06 / breadth, 1.0)
    return pivot


def render(scene, path):
    """Fit the bust in the camera; keep that exact projection for both passes."""
    bpy.context.view_layer.update()
    xs, zs = [], []
    for obj in scene.objects:
        if obj.type != "MESH":
            continue
        for corner in obj.bound_box:
            world = obj.matrix_world @ Vector(corner)
            xs.append(world.x)
            zs.append(world.z)
    left, right = min(xs) - 1, max(xs) + 1
    bottom, top = 0.0, max(zs) + 0.5
    camera = bpy.data.objects.new("camera", bpy.data.cameras.new("camera"))
    camera.data.type = "ORTHO"
    width, height = right - left, top - bottom
    camera.data.ortho_scale = max(width, height)
    camera.data.sensor_fit = "VERTICAL" if height >= width else "HORIZONTAL"
    camera.location = ((left + right) / 2, -80, (bottom + top) / 2)
    camera.rotation_euler = (math.radians(90), 0, 0)
    scene.collection.objects.link(camera)
    scene.camera = camera
    scale = HEIGHT * RENDER / height
    scene.render.resolution_x = round(width * scale)
    scene.render.resolution_y = HEIGHT * RENDER
    scene.render.filepath = str(path)
    bpy.ops.render.render(write_still=True)


def tex(name, c1, c2, metal=0.0, rough=0.76, scale=1.88, bump=0.24):
    mat = B.flat(name, c1, metal=metal, rough=rough)
    tree = mat.node_tree
    n = tree.nodes
    link = tree.links.new
    bsdf = n["Principled BSDF"]
    coord = n.new("ShaderNodeTexCoord")
    patch = n.new("ShaderNodeTexNoise")
    patch.inputs["Scale"].default_value = scale
    patch.inputs["Detail"].default_value = 5
    patch.inputs["Roughness"].default_value = 0.695
    link(coord.outputs["Object"], patch.inputs["Vector"])
    ramp = n.new("ShaderNodeValToRGB").color_ramp
    ramp.elements[0].color = (*paint.linear(c1), 1)
    ramp.elements[0].position = 0.289
    ramp.elements[1].color = (*paint.linear(c2), 1)
    ramp.elements[1].position = 0.68
    grad = n[-1]
    link(patch.outputs["Fac"], grad.inputs["Fac"])
    ao = n.new("ShaderNodeAmbientOcclusion")
    ao.samples = 3
    ao.inputs["Distance"].default_value = 1.28
    link(grad.outputs["Color"], ao.inputs["Color"])
    link(ao.outputs["Color"], bsdf.inputs["Base Color"])
    fine = n.new("ShaderNodeTexNoise")
    fine.inputs["Scale"].default_value = 4.86
    fine.inputs["Detail"].default_value = 3.7
    link(coord.outputs["Object"], fine.inputs["Vector"])
    b = n.new("ShaderNodeBump")
    b.inputs["Strength"].default_value = bump
    b.inputs["Distance"].default_value = 0.12
    link(fine.outputs["Fac"], b.inputs["Height"])
    link(b.outputs["Normal"], bsdf.inputs["Normal"])
    return mat


def kit():
    global m
    m = {
        "dark": tex("Gunmetal", "161512", "57595a", 0.70, 0.48, 0.81),
        "iron": tex("Pewter", "353736", "8c8a83", 0.64, 0.49, 1.23),
        "brass": tex("Aged brass", "6f4223", "c29b62", 0.62, 0.56, 1.85),
        "edge": tex("Beaten lips", "a68760", "d1bf92", 0.64, 0.51),
        "thread": tex("Ochre trim", "704c2b", "af8348", 0.23, 0.63),
        "linen": tex("Bone linen", "a0957f", "eee2c7", 0, 0.90, 1.44),
        "brown": tex("Brown-black lining", "181414", "513323", 0, 0.84),
        "hide": tex("Worn hide", "442316", "9f6036", 0.05, 0.80),
        "team": tex("Team wool", "121951", "344cc1", 0, 0.94, 1.54),
        "team2": tex("Deep shadows", "0d1133", "202e83", 0, 0.89, 1.54),
        "mail": tex("Oxidised mail", "282624", "706a60", 0.55, 0.57, 4.3, 0.58),
        "skin": tex("Skin", "945a3e", "d2a078", 0, 0.71, 0.87, 0.066),
        "shadow": tex("Skin shade", "76412b", "ad704c", 0, 0.75),
        "ivory": tex("White locks", "949087", "ededda", 0, 0.9, 0.92),
        "silver": tex("Grey locks", "5a564f", "aeab9f", 0, 0.9, 0.98),
        "hair": tex("Hair", "251510", "684533", 0, 0.9),
        "pupil": tex("Shade", "0f0b09", "221415", 0, 0.79),
        "stone": tex("Garnet", "430b0e", "853128", 0.17, 0.28),
    }


def line(name, ps, r, ma):
    return tube(name, ps, r, m[ma], closed=False, sides=7)


def pin(x, y, z, r=0.16, color="brass"):
    return ball("pin", (x, y, z), r, m[color])


def rim(z, w, d, color="brass", thick=0.18, x=0, y=0, arc=None):
    return tube(
        "binding",
        ellipse(z, w, d, x, y, n=40, arc=arc),
        thick,
        m[color],
        closed=arc is None,
        sides=8,
    )


def cross(center, h, width, ma, angle=0, depth=0.22):
    # Rectangular cross already in use on the Sword of Faith and the Patriarch's mitre.
    start = Vector(center)
    for w, z, offset in [(width, h, 0), (h * 0.705, width, h * 0.112)]:
        obj = box("cross", (0, 0, 0), (w, depth, z), m[ma], bevel=0.055)
        obj.location = start + Vector((0, 0, offset))
        obj.rotation_euler.z = angle
        for v in obj.data.vertices:
            v.co.z += start.z
        obj.location.z = offset


def cloth(name, levels, tone, folds=15, depth=0.4, arc=None, swing=0.10, hem=None, trim=0.18):
    # A textile shell with fluted vertical folds. Last and first ring are the hems.
    mesh = bmesh.new()
    rows = []
    loops = []
    n = 88
    for i, item in enumerate(levels):
        z, xr, yr, *rest = item
        cx, cy = (rest + [0, 0])[:2]
        points = []
        for k in range(n + int(arc is not None)):
            a = k * tau / n if arc is None else arc[0] + (arc[1] - arc[0]) * k / n
            s = i / (len(levels) - 1)
            u = (a + swing * (s - 0.5)) * folds + sin(3 * a + 0.7 * s) * 0.61
            r = depth * (sin(u) * 0.82 + sin(u * 2 + 0.7) * 0.22 + cos(a * 6 + s) * 0.34)
            points.append(
                (
                    cx + (xr + r) * cos(a),
                    cy + (yr + r) * sin(a),
                    z + (0.21 + 0.4 * (1 - s)) * sin(5 * a + s) + 0.1 * sin(u),
                )
            )
        loops.append(points)
        rows.append([mesh.verts.new(p) for p in points])
    for i in range(len(rows) - 1):
        for j in range(n):
            b = (j + 1) % len(rows[0])
            mesh.faces.new((rows[i][j], rows[i][b], rows[i + 1][b], rows[i + 1][j]))
    finish(name, mesh, m[tone], smooth=True, subsurf=1)
    if hem:
        for row in (loops[0], loops[-1]):
            tube(name + ".welt", row, trim, m[hem], closed=arc is None, sides=7)
        if arc:
            for v in (0, -1):
                line(name + ".selvedge", [row[v] for row in loops], trim, hem)
    return loops


def base(color):
    # A tailored, gathered waist instead of a one-piece rounded block.
    cloth(
        "surcoat",
        [
            (0, 7.65, 5.85),
            (2, 7.6, 5.54),
            (3, 7.35, 5.34),
            (6, 8.0, 5.85),
            (11, 8.87, 6.05),
            (15, 9.43, 6.65),
            (17.3, 9.8, 5.85),
            (19.1, 8.9, 5.10),
            (21.1, 4.75, 4.07),
        ],
        color,
        17,
        0.38,
        hem="brown",
        trim=0.16,
    )
    loft(
        "belt",
        [(1.25, 8.1, 6.04), (1.43, 8.15, 6.12), (3.13, 8.14, 6.05), (3.36, 7.82, 5.9)],
        m["brown"],
    )
    for z in [1.46, 3.1]:
        rim(z, 8.11, 6.10, "hide", 0.13)
    for a in [-2.85, -2.57, -2.31, -2.04, -1.77, -1.23, -0.95]:
        pin(8.15 * cos(a), 6.14 * sin(a), 2.25, 0.21)
    box("clasp", (0, -6.16, 2.25), (2.5, 0.38, 1.84), m["brass"])
    box("clasp.inset", (0, -6.4, 2.25), (1.7, 0.14, 1.16), m["hide"])
    for s in [-1, 1]:
        cloth(
            "sleeve",
            [
                (2, 2.3, 2.61, s * 9.13, 0),
                (5, 2.55, 2.7, s * 9.4, 0),
                (12, 2.8, 3.02, s * 9.8, 0),
                (16, 2.5, 3.43, s * 9.17, 0),
            ],
            "team2",
            9,
            0.39,
        )
    loft(
        "collar",
        [(17.6, 6.6, 5.35), (19.7, 5.84, 5.13), (22.1, 4.52, 4.28), (24.1, 4.08, 3.96)],
        m["mail"],
    )
    for z in (18.87, 19.54, 20.11, 20.72, 21.37):
        rim(z, 6.32 - 0.52 * (z - 18.87), 5.42 - 0.22 * (z - 18.87), "iron", 0.177)


def pauldron(side, iron="dark", seal=None, high=0, sm=1.0):
    for i in [3, 2, 1, 0]:
        z = 17.6 - i * 2.12 + high
        x = side * (9.68 + 0.41 * i)
        w = (5.22 - i * 0.49) * sm
        d = (5.85 - i * 0.38) * sm
        top = z + (3.22 if i == 0 else 2.91)
        loft(
            "shoulder",
            [
                (z - 1.1, w * 0.99, d, x),
                (z - 0.85, w * 1.02, d, x),
                (z + 0.2, w, d * 0.93, x),
                (top - 1.25, w * 0.74, d * 0.77, x - side * 0.47),
                (top, w * 0.31, d * 0.27, x - side * 1.18),
                (top + 0.05, w * 0.18, d * 0.18, x - side * 1.18),
            ],
            m[iron if i % 2 == 0 else "iron"],
            n=32,
            subsurf=1,
        )
        rim(z - 1.02, w * 1.012, d, "brass" if i in (0, 3) else "dark", 0.204, x)
        for a in [-2.88, -2.30, -1.78, -1.21]:
            pin(x + cos(a) * w, -0.08 + sin(a) * d, z - 0.36, 0.2 if i else 0.26, "edge")
    if side < 0 and seal:
        # The cloth badge is on the top/outside of the near arm, not the hidden belly.
        p = Vector((-12.36, -4.92, 16.79 + high))
        yaw = -0.60
        for d, size, c in [
            (0.22, (6.83, 0.64, 6.95), "brown"),
            (0.46, (6.25, 0.56, 6.57), "brass"),
            (0.61, (5.81, 0.55, 6.18), "team" if seal == "light" else "linen"),
        ]:
            loc = p + Vector((sin(yaw), -cos(yaw), 0)) * d
            obj = box("escutcheon", loc, size, m[c], 0.52)
            for v in obj.data.vertices:
                t = v.co - loc
                taper = min(1.0, 1.21 + 0.21 * t.z)
                v.co = loc + Vector(
                    (
                        t.x * cos(yaw) * taper - t.y * sin(yaw),
                        t.y * cos(yaw) + t.x * sin(yaw) * taper,
                        t.z,
                    )
                )
        cross(
            p + Vector((sin(yaw), -cos(yaw), 0)) * 0.99,
            5.38,
            1.14,
            "linen" if seal == "light" else "team",
            yaw,
            0.35,
        )


def face(aged=False, beard=True):
    loft("neck", [(19, 3.52, 3.2), (23, 3.0, 3.1), (25.6, 2.96, 2.88)], m["shadow"])
    loft(
        "skull",
        [
            (22.1, 1.4, 2.14, 0, -1.62),
            (23.3, 2.6, 3.56, 0, -0.88),
            (25.9, 3.62, 4.14, 0, -0.47),
            (27.2, 3.59, 4.05, 0, -0.15),
            (28.72, 3.69, 4.42, 0, -0.02),
            (30.6, 3.82, 4.36),
            (32, 3.12, 3.6),
            (33.1, 1.7, 1.67),
        ],
        m["skin"],
    )
    for s in (-1, 1):
        ball("ear", (s * 3.60, -0.21, 25.77), 1, m["skin"], (0.55, 0.89, 1.34))
        ball("ear fold", (s * 3.91, -0.36, 25.89), 1, m["shadow"], (0.37, 0.49, 0.7))
        ball("cheek", (s * 1.99, -3.74, 25.9), 1, m["skin"], (1.12, 0.64, 0.99))
        ball("socket", (s * 1.82, -3.84, 27.18), 1, m["shadow"], (1.24, 0.55, 0.59))
        ball("eye", (s * 1.61, -4.23, 27.26), 1, m["pupil"], (0.81, 0.36, 0.28))
        pin(s * 1.53, -4.56, 27.36, 0.12, "linen")
        line(
            "brow",
            [
                (s * 0.57, -4.5, 27.7),
                (s * 1.40, -4.48, 28.04),
                (s * 2.12, -4.12, 28.19),
                (s * 2.75, -3.18, 27.86),
            ],
            0.276,
            "silver" if aged else "hair",
        )
        line(
            "under eye",
            [(s * 1.09, -4.27, 26.84), (s * 1.87, -4.36, 26.8), (s * 2.63, -3.78, 26.98)],
            0.083,
            "shadow",
        )
        if aged:
            line(
                "wrinkle",
                [(s * 0.93, -4.57, 25.9), (s * 1.57, -4.44, 25.37), (s * 1.83, -4.12, 24.4)],
                0.124,
                "shadow",
            )
    loft(
        "nose",
        [
            (25.2, 0.47, 0.43, 0, -4.63),
            (25.6, 0.68, 0.87, 0, -4.99),
            (26.1, 0.56, 0.93, 0, -4.84),
            (28.48, 0.47, 0.51, 0, -4.00),
        ],
        m["skin"],
        n=20,
    )
    for s in (-1, 1):
        pin(0.58 * s, -5.12, 25.55, 0.24, "shadow")
    line("mouth", [(-1.29, -4.43, 24.23), (0, -4.81, 24.17), (1.29, -4.43, 24.23)], 0.23, "brown")
    if not beard:
        return
    # Wispy offset locks make a pointed, forked beard with a clear light side.
    rng = random.Random(571)
    for k in range(21):
        a = (k - 10) * 0.146
        x = sin(a) * 3.44
        y = -1.29 - 3.0 * cos(a)
        h = (3.8 + 7.2 * cos(a)) if aged else (1.83 + 2.12 * cos(a))
        z = 24.48 + 0.33 * abs(a) + rng.uniform(-0.32, 0.34)
        w = rng.uniform(0.7, 1.03)
        tone = ["silver", "ivory", "ivory"][k % 3] if aged else "hair"
        row = []
        for u, v in [(0, 0.8), (0.26, 1), (0.49, 0.96), (0.69, 0.72), (0.92, 0.45), (1, 0.06)]:
            xx = (
                x * (1 - 0.58 * u)
                + 0.26 * sin(8 * u + k * 1.27)
                + (0.58 * math.copysign(u, x) if aged else 0)
            )
            yy = y - (5.42 if aged else 0.79) * u - (1.56 if aged else 0.41) * sin(pi * u)
            row.append((z - h * u, w * v, w * v * 1.23, xx, yy))
        loft("lock", row, m[tone], n=9, subsurf=1)
        if k % 2 == 1:
            line(
                "strand",
                [(xx, yy - r * 0.98, zz + 0.035) for zz, r, _, xx, yy in row],
                0.089,
                "ivory" if aged else "brown",
            )
    for s in (-1, 1):
        line(
            "moustache",
            [
                (0, -5.02, 24.76),
                (s * 0.79, -4.89, 24.94),
                (s * 1.64, -4.61, 24.52),
                (s * 2.22, -4.43, 23.77),
            ],
            0.43,
            "ivory" if aged else "hair",
        )
        for k in range(6):
            x = s * (3.33 + 0.2 * cos(k))
            y = 0.46 * k - 1.12
            z = 30.61
            loft(
                "side lock",
                [
                    (z, 0.62, 0.56, x * 0.88, y),
                    (z - 2, 0.76, 0.74, x, y),
                    (z - 4, 0.52, 0.7, x * 1.12, y),
                    (z - 7.6, 0.57, 0.61, x * 1.15, y + 0.63),
                    (z - 9, 0.19, 0.22, x * 1.09, y + 0.16),
                ],
                m["silver" if aged else "hair"],
                n=10,
            )


def shooter():
    base("linen")
    face(aged=False, beard=False)
    for side in [-1, 1]:
        pauldron(side, "dark", seal="light", high=1.1, sm=1)
    box("tabard emblem", (0, -6.82, 10.3), (2.75, 0.45, 13.6), m["team"])
    box("tabard emblem", (0, -6.86, 13.12), (10.83, 0.51, 2.65), m["team"])
    line(
        "strap",
        [(-6.51, -4.4, 18.19), (-4.4, -6.62, 15.12), (0, -7.37, 10.53), (6.11, -4.76, 3.64)],
        0.47,
        "brown",
    )
    part = (-pi / 2 - 1.68, -pi / 2 + 1.68)
    loft(
        "chin",
        [
            (20.65, 4.85, 4.83),
            (22.37, 4.9, 4.87, 0, -0.41),
            (23.71, 4.57, 5.23, 0, -0.61),
            (25.53, 4.47, 5.54, 0, -0.45),
        ],
        m["dark"],
        arc=part,
    )
    rim(25.54, 4.47, 5.56, "iron", 0.235, 0, -0.45, part)
    for k in range(6):
        a = -2.74 + k * 0.19
        for z in [23.21, 24.18]:
            pin(4.74 * cos(a), 5.57 * sin(a) - 0.68, z, 0.23, "pupil")
    for a in [-3.08, -2.85, -2.68, -2.4]:
        pin(4.9 * cos(a), 5.6 * sin(a) - 0.72, 22.06, 0.21, "brass")
    loft(
        "hat",
        [
            (28.46, 7.31, 7.46, 0, 0.38),
            (28.7, 7.49, 7.54, 0, 0.4),
            (30.41, 5.61, 5.88, 0, 0.61),
            (30.53, 5.08, 5.43, 0, 0.42),
            (32.26, 4.99, 5.1),
            (34.26, 3.77, 4.25),
            (35.45, 2.07, 2.7),
            (35.74, 0.55, 0.6),
        ],
        m["dark"],
        n=44,
    )
    rim(28.56, 7.37, 7.46, "brass", 0.22, 0, 0.4)
    rim(30.82, 5.12, 5.4, "iron", 0.22, 0, 0.32)
    for a in [-3.23, -2.78, -2.37, -1.91, -1.47, -1.03]:
        pin(5.07 * cos(a), 5.37 * sin(a) + 0.35, 31.26, 0.21, "brass")
    line(
        "roll",
        [
            (0, -5.3, 30.55),
            (0, -4.79, 32.6),
            (0, -3.55, 34.59),
            (0, -1.6, 35.78),
            (0, 1.33, 35.79),
            (0, 4.59, 33.94),
            (0, 5.6, 31.05),
        ],
        0.41,
        "iron",
    )
    line(
        "roll.edge",
        [
            (-0.18, -5.1, 30.69),
            (-0.18, -4.83, 32.8),
            (-0.18, -3.65, 34.79),
            (-0.18, -1.66, 35.97),
            (-0.18, 1.35, 35.95),
            (-0.18, 4.64, 34.21),
        ],
        0.11,
        "edge",
    )
    cloth(
        "aventail",
        [(18.9, 5.73, 5.64), (22.4, 4.87, 5.27), (26, 4.38, 4.67), (30, 4.25, 4.38)],
        "mail",
        18,
        0.17,
        arc=(-0.71, pi + 0.71),
        hem="iron",
    )
    return 44


def mitre():
    c = "team2"
    h = 44.8
    shape = [
        (29.72, 4.23, 4.76),
        (30.65, 4.64, 4.99),
        (33.03, 4.76, 5.12),
        (34.8, 5.11, 5.21),
        (h - 6.22, 4.81, 4.92),
        (h - 4.55, 2.36, 2.59),
        (h - 4.24, 0.54, 0.56),
    ]
    loft("mitre", shape, m[c], n=48)
    rim(30.03, 4.45, 4.78, "brass", 0.29)
    rim(32.74, 4.89, 5.12, "brass", 0.26)
    loft(
        "sweatband",
        [(30.21, 4.61, 4.95), (30.48, 4.78, 5.06), (32.26, 4.92, 5.18), (32.65, 4.89, 5.21)],
        m["brass"],
    )
    for k in range(15):
        a = k * tau / 15
        pin(cos(a) * 4.96, sin(a) * 5.3, 31.49, 0.39, "linen" if k % 3 else "stone")
    for k in range(8):
        a = k * tau / 8 + 0.23
        line(
            "cord",
            [(cos(a) * (x + 0.13), sin(a) * (y + 0.13), zz) for zz, x, y in shape[2:]],
            0.23,
            "brass",
        )
    cross((-2.47, -4.55, 35.51), 4.65, 1.03, "linen", -0.5, 1.14)
    pin(0, 0, h - 4.17, 0.59, "brass")
    cross((0, 0, h - 2.12), 4.64, 0.69, "brass", -1.1, 0.54)


def priest():
    base("brown")
    face(aged=True)
    for side in [-1, 1]:
        pauldron(side, "dark", False, high=-0.61, sm=0.86)
    cloth(
        "cope",
        [
            (0.3, 11.71, 6.71),
            (8, 12.06, 7.4),
            (15.65, 13.37, 6.75),
            (20.67, 10.04, 5.48),
            (22, 5.9, 4.95),
        ],
        "team",
        14,
        0.78,
        arc=(-0.67, pi + 0.38),
        hem="brass",
        trim=0.24,
    )
    cloth(
        "omophorion",
        [
            (13.53, 15.04, 7.63),
            (16.85, 15.61, 7.35),
            (18.86, 15.03, 6.94),
            (20.43, 12.31, 6.37),
            (21.43, 6.2, 5.18),
        ],
        "linen",
        19,
        0.28,
        hem="thread",
        trim=0.29,
    )
    for i in [1, 2]:
        a = -1.28 - i * 0.734
        cross((15.44 * cos(a), 7.67 * sin(a), 16.98), 4.9, 1.19, "dark", a + pi / 2, 0.74)
    box("stole", (-4.4, -6.79, 7.36), (4.84, 0.86, 14.64), m["linen"])
    cross((-4.27, -7.34, 9), 4.33, 0.94, "dark")
    cross((-4.27, -7.34, 3.9), 4.33, 0.94, "dark")
    for x in [-6.57, -2.22]:
        box("stole piping", (x, -7.24, 7.45), (0.25, 0.26, 14.82), m["brass"])
    for s in (-1, 1):
        line(
            "necklace",
            [
                (s * 5.84, -5.1, 20.13),
                (s * 5.27, -7.15, 16.83),
                (s * 3.04, -8.03, 13.01),
                (0, -8.36, 10.95),
            ],
            0.25,
            "brass",
        )
    ball("panagia", (0, -8.34, 10.03), 1, m["brass"], (1.72, 0.63, 2.09))
    ball("inset", (0, -8.86, 10.03), 1, m["stone"], (1.16, 0.49, 1.41))
    mitre()
    return 38


def knight():
    pose = 44
    base("team")
    loft(
        "armour",
        [
            (3.1, 7.7, 5.87),
            (5.14, 8.61, 6.1),
            (9.1, 9.04, 6.97),
            (13.37, 9.82, 7.49),
            (16.83, 10.18, 6.88),
            (18.41, 9.79, 6.03),
            (20.37, 6.16, 4.54),
        ],
        m["iron"],
        n=52,
    )
    for i in range(3):
        rim(3.64 + i * 1.32, 8.18 + 0.26 * i, 6.01 + 0.24 * i, "dark", 0.32)
    cloth(
        "surcoat",
        [
            (0.1, 8.78, 7.21),
            (4.31, 9.24, 7.21),
            (8.99, 10.01, 7.98),
            (13.37, 10.63, 8.23),
            (17.89, 10.83, 7.89),
            (20.19, 6.82, 5.78),
        ],
        "linen",
        12,
        0.14,
        arc=(-2.21, -0.89),
        hem="brass",
        trim=0.2,
    )
    cross((0, -8.37, 12.2), 11.87, 2.3, "team", 0, 0.62)
    for sign in (-1, 1):
        pauldron(sign, "dark", seal="dark", high=1.51, sm=1.1)
        for i in range(3):
            line(
                "flute",
                [
                    (sign * (5.4 + i * 1.2), -5.95, 15.41),
                    (sign * (4.63 + i * 0.97), -6.87, 10.52),
                    (sign * (2.94 + i * 0.86), -6.11, 5.44),
                ],
                0.107,
                "edge",
            )
    loft(
        "gorget",
        [(17.87, 7.87, 5.74), (18.49, 7.11, 5.61), (21.12, 5.21, 4.72), (22.88, 3.74, 4.08)],
        m["dark"],
        n=36,
    )
    rim(18.41, 7.38, 5.68, "brass", 0.27)
    rim(21.52, 4.67, 4.42, "iron", 0.32)
    rim(22.33, 4.42, 4.38, "edge", 0.24)
    pin(-4.95, -5.24, 18.55, 0.47, "brass")
    cloth(
        "mail drape",
        [(22.55, 4.97, 4.17), (24.1, 4.69, 4.24), (26.7, 4.39, 4.37), (28.91, 4.47, 4.45)],
        "mail",
        15,
        0.18,
        hem="iron",
        trim=0.15,
        arc=(-0.68, pi + 0.68),
    )
    loft(
        "sallet",
        [
            (23.94, 4.76, 5.59, 0, 3.47),
            (25.58, 4.62, 5.31, 0, 2.41),
            (27.71, 4.85, 5.21, 0, 1.16),
            (29.7, 4.87, 5.47, 0, 0.37),
            (31.43, 4.92, 5.48, 0, 0.45),
            (33.04, 4.32, 4.92, 0, 0.82),
            (34.34, 3.51, 3.98, 0, 1.35),
            (35.3, 1.51, 2.56, 0, 1.44),
            (35.47, 0.33, 0.49, 0, 1.82),
        ],
        m["dark"],
        n=44,
    )
    for z, x, y, dy in [
        (24.12, 4.82, 5.54, 3.62),
        (25.69, 4.72, 5.43, 2.62),
        (27.24, 4.9, 5.34, 1.65),
    ]:
        rim(z, x, y, "iron" if z > 24.5 else "brass", 0.21, 0, dy, (-0.18, pi + 0.18))
    part = (-pi / 2 - 1.45, -pi / 2 + 1.45)
    loft(
        "mask",
        [
            (22.49, 3.72, 4.32, 0, -0.84),
            (24.78, 4.02, 5.07, 0, -0.96),
            (27.17, 4.59, 5.65, 0, -1.21),
            (28.72, 4.88, 5.47, 0, -1.11),
        ],
        m["iron"],
        arc=part,
    )
    rim(28.78, 4.89, 5.42, "brass", 0.18, 0, -1.15, part)
    rim(29.52, 4.84, 5.65, "pupil", 0.76, 0, -0.67, part)
    loft(
        "visor",
        [
            (30.21, 5.49, 6.69, 0, -0.61),
            (30.66, 5.49, 6.78, 0, -0.33),
            (32.48, 4.83, 5.51, 0, 0.61),
            (33.68, 3.91, 4.35, 0, 1.06),
        ],
        m["iron"],
        arc=part,
    )
    rim(30.33, 5.48, 6.61, "brass", 0.19, 0, -0.61, part)
    for k in range(5):
        a = -2.86 + k * 0.19
        for z in [26.2, 27.19]:
            pin(4.66 * cos(a), 5.82 * sin(a) - 1.3, z, 0.267, "pupil")
    loft(
        "scalloped crest",
        [
            (30.78, 0.59, 6.33, 0, 0.82),
            (31.04, 0.56, 6.43, 0, 0.79),
            (34.17, 0.71, 5.54, 0, 1.33),
            (36.25, 0.62, 4.79, 0, 1.92),
            (37.69, 0.49, 3.72, 0, 2.57),
            (38.18, 0.22, 1.91, 0, 3.95),
        ],
        m["dark"],
        n=32,
    )
    line(
        "crest edge",
        [
            (-0.48, -5.48, 31.18),
            (-0.55, -4.11, 34.21),
            (-0.51, -2.79, 36.23),
            (-0.41, -1.04, 37.42),
            (-0.28, 2.56, 38.03),
            (-0.14, 5.07, 38.04),
        ],
        0.177,
        "brass",
    )
    ball("rondel", (-5.02, -0.38, 29), 1, m["dark"], (0.48, 2.36, 2.36))
    cross((-5.59, -0.51, 29.26), 3.46, 0.71, "brass", -1.47, 0.35)
    return pose


BUILDERS = {
    "badh_rodakh": (shooter, 1.085, 20.0, 22.37),
    "patriarch": (priest, 1.127, 20.0, 22.37),
    "faith_sword": (knight, 1.145, 22.0, 22.0),
}


def foreground(scene, unit, path):
    # Pick only surfaces that overlap the upper arm. Hold out all others, rather
    # than exposing the hidden backs of badges when the rest of the bust is gone.
    for obj in scene.objects:
        if obj.type != "MESH":
            continue
        name = obj.name.split(".")[0]
        if unit in ("badh_rodakh", "faith_sword"):
            centre = sum((v.co for v in obj.data.vertices), Vector()) / len(obj.data.vertices)
            p = obj.matrix_world @ centre
            visible = p.x < -3 and (
                name in ("escutcheon", "cross") or (name == "shoulder" and p.z > 15)
            )
        else:
            visible = name in (
                "stole",
                "omophorion",
                "collar",
                "welt",
                "cross",
                "lock",
                "strand",
                "necklace",
                "panagia",
                "inset",
                "moustache",
            )
        obj.is_holdout = not visible
    scene.cycles.samples = 2
    scene.render.filepath = str(path)
    bpy.ops.render.render(write_still=True)


def main():
    args = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
    out = Path(args[args.index("--out") + 1]) if "--out" in args else RAW
    units = [a for a in args if a in BUILDERS] or list(BUILDERS)
    out.mkdir(parents=True, exist_ok=True)
    for unit in units:
        scene = B.reset()
        W.sky()
        scene.cycles.samples = 29
        scene.cycles.max_bounces = 3
        scene.objects["sun"].data.energy = 3.69
        scene.objects["sun"].data.angle = radians(16)
        kit()
        build, breadth, head, neck = BUILDERS[unit]
        turn_all(build(), breadth, head_extra=head, neck=neck)
        render(scene, out / f"{unit}_raw.png")
        foreground(scene, unit, out / f"{unit}_front.png")
        print("bust", unit, flush=True)


if __name__ == "__main__":
    main()
