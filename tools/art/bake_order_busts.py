"""Model the painted busts of the holy orders (0.26.0) in Blender.

Sword of Faith, Bolts of Badh-Rodakh and the Patriarch first wore recoloured busts of other
troopers (derive_orders.py). These are modelled after the best soldiers of their kind:

- Sword of Faith: a knight of a military order. A great helm with a gilt cross over the
  sights (the Hospitallers' and the Teutonic Knights' helms), Gothic plate with fluted
  pauldrons and a gorget edged in gold, an ivory surcoat over it with the order's cross in
  the team colour.
- Bolts of Badh-Rodakh: the Genoese and Swiss arbalesters. A blackened kettle hat with a gilt
  brim over a mail coif, a steel bevor up to the nose, a brigandine of the team colour studded
  with gilt rivets, blackened spaulders, a bolt case at the back.
- The Patriarch: a Byzantine patriarch at war. The domed crown-mitre with jewels and a cross,
  a white beard to the chest, an ivory sakkos with gold bands, a cope of the team colour
  with a gold border and morse, a gold panagia.

The team colour is the busts' team blue, so build_army.cloth_layer turns it into the team
mask. The light is the busts' own: high in the north-west, in front of the figure; the
figure faces right as the painted busts do.

    blender -b -P tools/art/bake_order_busts.py [-- faith_sword badh_rodakh patriarch]
    python3 tools/art/finish_order_busts.py
    python3 tools/art/build_army.py faith_sword badh_rodakh patriarch

Output: /tmp/order_busts/<order>_raw.png; finish_order_busts.py crops and grades them into
assets/art/units/painted/<order>.png, 360 px tall like every painted bust.
"""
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
BREADTH = 1.3  # the body's width and depth against its height


# --- materials ------------------------------------------------------------------------------

def kit():
    return {
        "steel": hammered("plate", "868a8c", rough=.34),
        "black": B.flat("blackened", "2a2a2c", rough=.42, metal=.85, bump=.03, scale=1.0),
        "gold": B.flat("gold", "c9a24e", rough=.3, metal=1.0, bump=.04, scale=6.0),
        "team": B.flat("team", B.TEAM, rough=.85, sheen=.4, bump=.08, scale=.45),
        "ivory": B.flat("ivory", "d9cdb0", rough=.88, sheen=.3, bump=.06, scale=.5),
        "leather": B.flat("leather", "4c3424", rough=.65, bump=.3, scale=5.0),
        "mail": mail(),
        "skin": skin(),
        "beard": hair("beard", "d8d4cc"),
        "void": B.flat("void", "0b0a0a", rough=1.0),
        "ruby": B.flat("ruby", "8e1a1e", rough=.15, metal=.2),
        "sapphire": B.flat("sapphire", "203a8a", rough=.15, metal=.2),
        "brigandine": studded(),
        "wood": B.flat("wood", "6b4a2e", rough=.6, bump=.2, scale=4.0),
        "feather": B.flat("feather", "e6e0d2", rough=.9, sheen=.4),
    }


def hammered(name, colour, rough, tones=("5d5a55", "a9a7a0")):
    """Plate as it is painted: polished, with warm and cool patches and hammer dents."""
    mat = W.steel(name, colour, rough=rough, scratches=.03)
    nodes, link = mat.node_tree.nodes, mat.node_tree.links.new
    bsdf = nodes["Principled BSDF"]
    patches = nodes.new("ShaderNodeTexNoise")
    patches.inputs["Scale"].default_value = .35
    patches.inputs["Detail"].default_value = 4.0
    ramp = nodes.new("ShaderNodeValToRGB")
    ramp.color_ramp.elements[0].color = (*paint.linear(tones[0]), 1)
    ramp.color_ramp.elements[1].color = (*paint.linear(tones[1]), 1)
    link(patches.outputs["Fac"], ramp.inputs["Fac"])
    link(ramp.outputs["Color"], bsdf.inputs["Base Color"])
    dents = nodes.new("ShaderNodeTexVoronoi")
    dents.inputs["Scale"].default_value = 1.4
    relief = nodes.new("ShaderNodeBump")
    relief.inputs["Strength"].default_value = .18
    link(dents.outputs["Distance"], relief.inputs["Height"])
    link(relief.outputs["Normal"], bsdf.inputs["Normal"])
    return mat


def mail():
    mat = W.steel("mail", "7f8487", rough=.5, scratches=0)
    nodes, link = mat.node_tree.nodes, mat.node_tree.links.new
    rings = nodes.new("ShaderNodeTexVoronoi")
    rings.inputs["Scale"].default_value = 3.2
    rings.feature = "DISTANCE_TO_EDGE"
    relief = nodes.new("ShaderNodeBump")
    relief.inputs["Strength"].default_value = 1.0
    link(rings.outputs["Distance"], relief.inputs["Height"])
    link(relief.outputs["Normal"], nodes["Principled BSDF"].inputs["Normal"])
    return mat


def skin():
    mat = B.flat("skin", "b98a6a", rough=.55)
    bsdf = mat.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Subsurface Weight"].default_value = .15
    bsdf.inputs["Subsurface Radius"].default_value = (1.0, .4, .25)
    bsdf.inputs["Subsurface Scale"].default_value = .3
    return mat


def hair(name, colour):
    """Strands along z: a long wave texture stretched down the beard."""
    mat = B.flat(name, colour, rough=.7, sheen=.6)
    nodes, link = mat.node_tree.nodes, mat.node_tree.links.new
    coords = nodes.new("ShaderNodeTexCoord")
    stretch = nodes.new("ShaderNodeMapping")
    stretch.inputs["Scale"].default_value = (5.0, 5.0, .4)
    link(coords.outputs["Object"], stretch.inputs["Vector"])
    strands = nodes.new("ShaderNodeTexNoise")
    strands.inputs["Scale"].default_value = 4.0
    strands.inputs["Detail"].default_value = 6.0
    link(stretch.outputs["Vector"], strands.inputs["Vector"])
    relief = nodes.new("ShaderNodeBump")
    relief.inputs["Strength"].default_value = .8
    link(strands.outputs["Fac"], relief.inputs["Height"])
    link(relief.outputs["Normal"], nodes["Principled BSDF"].inputs["Normal"])
    tone = nodes.new("ShaderNodeMapRange")
    tone.inputs["To Min"].default_value = .55
    tone.inputs["To Max"].default_value = 1.05
    link(strands.outputs["Fac"], tone.inputs["Value"])
    shade = nodes.new("ShaderNodeMix")
    shade.data_type = "RGBA"
    shade.blend_type = "MULTIPLY"
    shade.inputs["Factor"].default_value = 1.0
    shade.inputs[6].default_value = (*paint.linear(colour), 1)
    link(tone.outputs["Result"], shade.inputs[7])
    link(shade.outputs[2], nodes["Principled BSDF"].inputs["Base Color"])
    return mat


def studded():
    """Team cloth riveted in rows: gilt heads where a voronoi cell's centre is near."""
    mat = B.flat("brigandine", B.TEAM, rough=.85, sheen=.4, bump=.06, scale=.45)
    nodes, link = mat.node_tree.nodes, mat.node_tree.links.new
    bsdf = nodes["Principled BSDF"]
    coords = nodes.new("ShaderNodeTexCoord")
    grid = nodes.new("ShaderNodeTexBrick")
    grid.inputs["Scale"].default_value = 1.0
    grid.inputs["Mortar Size"].default_value = .0
    grid.offset = .5
    grid.squash = 1.0
    cells = nodes.new("ShaderNodeMapping")
    cells.inputs["Scale"].default_value = (.7, .7, .7)
    link(coords.outputs["Object"], cells.inputs["Vector"])
    dots = nodes.new("ShaderNodeTexVoronoi")
    dots.inputs["Scale"].default_value = 1.0
    dots.inputs["Randomness"].default_value = 0.0
    link(cells.outputs["Vector"], dots.inputs["Vector"])
    head = nodes.new("ShaderNodeMapRange")
    head.inputs["From Min"].default_value = .12
    head.inputs["From Max"].default_value = .17
    head.inputs["To Min"].default_value = 1.0
    head.inputs["To Max"].default_value = 0.0
    link(dots.outputs["Distance"], head.inputs["Value"])
    cloth = bsdf.inputs["Base Color"].links[0].from_socket if bsdf.inputs["Base Color"].links else None
    mix = nodes.new("ShaderNodeMix")
    mix.data_type = "RGBA"
    link(head.outputs["Result"], mix.inputs["Factor"])
    if cloth is not None:
        link(cloth, mix.inputs[6])
    else:
        mix.inputs[6].default_value = (*paint.linear(B.TEAM), 1)
    mix.inputs[7].default_value = (*paint.linear("d2ad5a"), 1)
    link(mix.outputs[2], bsdf.inputs["Base Color"])
    link(head.outputs["Result"], bsdf.inputs["Metallic"])
    gloss = nodes.new("ShaderNodeMapRange")
    gloss.inputs["To Min"].default_value = .85
    gloss.inputs["To Max"].default_value = .3
    link(head.outputs["Result"], gloss.inputs["Value"])
    link(gloss.outputs["Result"], bsdf.inputs["Roughness"])
    return mat


# --- geometry -------------------------------------------------------------------------------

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
        cx, cy, p = (list(ring[3:]) + [0.0, 0.0, 2.0][len(ring) - 3:])[:3]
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
        bmesh.ops.solidify(mesh, geom=mesh.faces[:], thickness=.35)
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
        ux, uy, uz = (0, 0, 1) if abs(tz) < .9 else (1, 0, 0)
        nx, ny, nz = (ty * uz - tz * uy, tz * ux - tx * uz, tx * uy - ty * ux)
        n_len = math.sqrt(nx * nx + ny * ny + nz * nz)
        nx, ny, nz = nx / n_len, ny / n_len, nz / n_len
        bx, by, bz = (ty * nz - tz * ny, tz * nx - tx * nz, tx * ny - ty * nx)
        row = []
        for s in range(sides):
            ang = s * TAU / sides
            c, d = math.cos(ang) * radius, math.sin(ang) * radius
            row.append(mesh.verts.new((p[0] + nx * c + bx * d, p[1] + ny * c + by * d,
                                       p[2] + nz * c + bz * d)))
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


def box(name, centre, size, mat, bevel=.15):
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


def cone(name, base, tip, radius, mat, sides=12):
    mesh = bmesh.new()
    bmesh.ops.create_cone(mesh, cap_ends=True, segments=sides, radius1=radius, radius2=0.0,
                          depth=1.0)
    obj = finish(name, mesh, mat, subsurf=0)
    dx, dy, dz = (tip[i] - base[i] for i in range(3))
    length = math.sqrt(dx * dx + dy * dy + dz * dz)
    obj.scale = (1, 1, length)
    obj.location = tuple((base[i] + tip[i]) / 2 for i in range(3))
    obj.rotation_mode = "QUATERNION"
    from mathutils import Vector
    obj.rotation_quaternion = Vector((0, 0, 1)).rotation_difference(Vector((dx, dy, dz)))
    return obj


# --- shared anatomy -------------------------------------------------------------------------

def torso(name, mat, wide=1.0, deep=1.0, chest=0.0):
    """Waist (z 0) to the base of the neck (z 21), front towards -y."""
    rings = [(-1, 8.2, 5.4), (3, 8.0, 5.3), (7, 8.6, 5.6), (11, 9.6, 6.0 + chest, 0, -.3),
             (15, 10.4, 6.0 + chest * .6, 0, -.2), (18, 10.2, 5.4), (20, 7.5, 4.6),
             (21.2, 4.0, 3.6)]
    return loft(name, [(z, rx * wide, ry * deep, *rest) for z, rx, ry, *rest in rings], mat)


def head(name, mat, at=(0, 0, 27.5), size=(3.9, 4.3, 5.0)):
    return ball(name, at, 1.0, mat, scale=size)


def turn_all(degrees, head_extra=22.0, neck=22.0):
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
    pivot.scale = (BREADTH, BREADTH, 1.0)
    head_pivot.scale = (1.06 / BREADTH, 1.06 / BREADTH, 1.0)
    return pivot


def pauldron(m, side, mat, trim, z=17.0, r=4.8, lames=2):
    """A domed shoulder plate over smaller lames that step down the arm, each edged in gold."""
    x = 9.6 * side
    for k in range(lames, -1, -1):
        rr = r * (1 - .1 * k)
        zz = z - 2.3 * k
        xx = x + .5 * side * k
        ball(f"pauldron{side}{k}", (xx, 0, zz), 1.0, mat, scale=(rr, rr * 1.08, rr * .62))
        tube(f"pauldron_trim{side}{k}", ellipse(zz - rr * .18, rr * .985, rr * 1.06, xx), .26,
             trim)


def arm(name, side, mat, top=14.5, r=3.0):
    """The upper arm hanging close to the body, cut by the bust's lower edge."""
    x = 10.0 * side
    return loft(name, [(-3, r * .95, r, x - .4 * side), (top, r * 1.08, r * 1.1, x)], mat)


# --- Sword of Faith -------------------------------------------------------------------------

def faith_sword(m):
    torso("cuirass", m["steel"], wide=1.08, deep=1.08, chest=.6)
    # The surcoat over the plate up to the chest, the order's cross on it.
    loft("surcoat", [(-1.2, 9.2, 6.3), (6, 9.5, 6.5), (10.5, 10.4, 6.9, 0, -.3),
                     (12.6, 10.9, 6.9, 0, -.3)], m["ivory"])
    tube("surcoat_hem", ellipse(12.6, 10.95, 6.95, 0, -.3), .3, m["gold"])
    box("cross_v", (0, -7.05, 6.2), (1.6, .5, 8.6), m["team"], bevel=.12)
    box("cross_h", (0, -7.1, 7.6), (6.8, .5, 1.6), m["team"], bevel=.12)
    tube("belt", ellipse(1.6, 9.4, 6.5, n=48), .7, m["leather"])
    box("buckle", (0, -6.95, 1.6), (1.4, .4, 1.4), m["gold"])
    # Gorget and its gold edge, then the great helm.
    loft("gorget", [(17.5, 7.2, 5.6), (19.5, 6.2, 5.0), (21.5, 4.6, 4.2), (23.0, 4.0, 3.9)],
         m["steel"])
    tube("gorget_trim", ellipse(17.6, 7.25, 5.65), .35, m["gold"])
    for side in (-1, 1):
        pauldron(m, side, m["steel"], m["gold"], z=17.8, r=5.2)
        arm(f"rerebrace{side}", side, m["steel"])
    helm = [(22.5, 4.5, 4.9, 0, 0, 2.3), (26, 4.6, 5.0, 0, 0, 2.3), (30, 4.5, 4.9, 0, 0, 2.3),
            (32.6, 4.2, 4.6, 0, 0, 2.2), (34.0, 3.0, 3.2), (34.5, 1.0, 1.0)]
    loft("helm", helm, m["steel"], n=48)
    box("sight", (0, -4.85, 29.2), (5.0, .8, .6), m["void"], bevel=0)
    for k in range(4):
        box(f"breath{k}", (1.4 + .55 * k, -4.75, 25.6 - .25 * k), (.25, .7, .9), m["void"],
            bevel=0)
    box("helm_cross_v", (0, -5.12, 27.2), (.9, .4, 7.0), m["gold"], bevel=.1)
    box("helm_cross_h", (0, -5.15, 30.3), (5.6, .4, .8), m["gold"], bevel=.1)
    tube("helm_band", ellipse(32.6, 4.25, 4.65, p=2.2), .3, m["gold"])
    tube("helm_rim", ellipse(22.6, 4.55, 4.95, p=2.3), .32, m["gold"])
    # A gilt cross on the crown: the order's knight is seen above the melee.
    box("crest_v", (0, .4, 36.3), (.55, .55, 3.8), m["gold"], bevel=.1)
    box("crest_h", (0, .4, 36.9), (2.4, .55, .55), m["gold"], bevel=.1)
    return 52  # degrees to the right


# --- Bolts of Badh-Rodakh -------------------------------------------------------------------

def badh_rodakh(m):
    torso("brigandine", m["brigandine"], wide=1.0, deep=1.05, chest=.3)
    tube("belt", ellipse(1.2, 8.3, 5.7, n=48), .65, m["leather"])
    box("buckle", (0, -5.75, 1.2), (1.3, .4, 1.3), m["gold"])
    tube("baldric", [(-8.2, -4.0, 17.0), (-4, -6.1, 11.5), (2, -6.2, 5.5), (7.5, -4.5, 1.6)],
         .45, m["leather"], closed=False)
    for side in (-1, 1):
        pauldron(m, side, m["black"], m["gold"], z=17.0, r=4.4, lames=1)
        arm(f"sleeve{side}", side, m["brigandine"], r=2.8)
    # Mail coif from the shoulders round the head, the bevor up to the nose, the face between.
    loft("coif", [(17.5, 7.8, 6.0), (19.5, 6.0, 5.0), (21.5, 4.4, 4.4), (24, 4.3, 4.6),
                  (28, 4.3, 4.6), (31, 3.6, 3.9), (32, 1.5, 1.5)], m["mail"], n=64, subsurf=2)
    ball("face", (0, -2.5, 27.0), 1.0, m["skin"], scale=(2.9, 2.3, 3.0))
    cone("nose", (0, -4.5, 27.6), (0, -5.6, 26.6), .55, m["skin"])
    for side in (-1, 1):
        ball(f"eye{side}", (1.25 * side, -4.55, 28.2), .45, m["void"], scale=(1.2, .6, .7))
    loft("bevor", [(21.0, 5.0, 5.1), (23.0, 4.8, 5.0), (25.4, 4.5, 5.1, 0, -.15)],
         m["steel"], arc=(-math.pi / 2 - 1.5, -math.pi / 2 + 1.5))
    tube("bevor_trim", ellipse(25.4, 4.5, 5.1, 0, -.15,
                               arc=(-math.pi / 2 - 1.5, -math.pi / 2 + 1.5)), .25, m["gold"],
         closed=False)
    # The kettle hat: a dome and a wide brim rolled in gold.
    loft("hat", [(29.6, 7.6, 7.6), (30.0, 7.4, 7.4), (30.4, 5.0, 5.0), (32.5, 4.9, 4.9),
                 (34.4, 4.0, 4.0), (35.4, 2.2, 2.2), (35.7, .4, .4)], m["black"], n=48)
    tube("hat_brim", ellipse(29.8, 7.6, 7.6, n=56), .35, m["gold"])
    tube("hat_band", ellipse(30.6, 5.02, 5.02, n=48), .3, m["gold"])
    tube("hat_ridge", [(0, -4.9, 30.6), (0, -4.6, 32.8), (0, -3.6, 34.6), (0, -1.6, 35.6),
                       (0, 1.6, 35.6), (0, 3.6, 34.6), (0, 4.6, 32.8), (0, 4.9, 30.6)], .3,
         m["gold"], closed=False)
    # The bolt case at the back hip, fletchings showing.
    loft("case", [(-2, 2.0, 1.8, 7.6, 4.6), (9, 2.3, 2.0, 7.9, 4.8)], m["leather"])
    tube("case_rim", ellipse(9.0, 2.3, 2.0, 7.9, 4.8), .25, m["gold"])
    for k, (dx, dy) in enumerate(((-.8, -.5), (.6, -.3), (0, .7), (-.7, .9), (.9, .6))):
        x, y = 7.9 + dx, 4.8 + dy
        tube(f"bolt{k}", [(x, y, 8.5), (x + .2, y, 12.0)], .16, m["wood"], closed=False)
        box(f"vane{k}", (x + .2, y, 11.6), (.08, .9, 1.4), m["feather"], bevel=0)
    return 50


# --- the Patriarch --------------------------------------------------------------------------

def patriarch(m):
    torso("sakkos", m["ivory"], wide=1.05, deep=1.12, chest=.4)
    box("band_front", (0, -6.95, 7), (2.4, .3, 15), m["gold"], bevel=.1)
    for z in (4.0, 9.0):
        tube(f"band{z}", ellipse(z, 8.95, 6.2, n=48), .3, m["gold"])
    # The cope: team colour from the shoulders down the back and sides, open at the front.
    cope = [(-1.5, 10.6, 7.4), (6, 10.9, 7.4), (12, 11.6, 7.6), (16.5, 11.9, 7.1),
            (19.0, 10.6, 6.3), (21.0, 7.0, 5.4)]
    loft("cope", cope, m["team"], n=72, arc=(-math.pi / 2 + .55, -math.pi / 2 + TAU - .55))
    for sign in (-1, 1):
        a = -math.pi / 2 + sign * .55
        edge = [(*ring_point(a, rx * 1.02, ry * 1.02, 0, 0, 2.0), z) for z, rx, ry in cope]
        tube(f"cope_edge{sign}", edge, .45, m["gold"], closed=False)
    tube("cope_collar", ellipse(21.0, 7.1, 5.5, n=48), .5, m["gold"])
    ball("morse", (0, -6.6, 17.2), 1.0, m["gold"], scale=(1.6, .5, 1.6))
    ball("morse_stone", (0, -7.05, 17.2), .7, m["sapphire"], scale=(1, .6, 1))
    # The panagia on its chain.
    tube("chain", [(-3.0, -4.6, 21.0), (-2.4, -6.6, 15.5), (0, -7.3, 12.6),
                   (2.4, -6.6, 15.5), (3.0, -4.6, 21.0)], .16, m["gold"], closed=False)
    ball("panagia", (0, -7.45, 11.4), 1.0, m["gold"], scale=(1.5, .45, 1.9))
    ball("panagia_stone", (0, -7.85, 11.4), .8, m["ruby"], scale=(1, .5, 1.2))
    for side in (-1, 1):
        arm(f"sleeve{side}", side, m["team"], top=16.5, r=3.5)
    # The head: an old face, a white beard over the chest, the crown-mitre.
    loft("neck", [(20.5, 2.8, 2.8), (24, 2.6, 2.6)], m["skin"])
    head("head", m["skin"], at=(0, -.2, 27.4), size=(3.7, 4.1, 4.6))
    cone("nose", (0, -4.0, 27.4), (0, -5.0, 25.9), .7, m["skin"])
    loft("brow", [(28.2, 3.4, 3.9, 0, -.25), (29.0, 3.5, 4.0, 0, -.3)], m["skin"],
         arc=(-math.pi / 2 - .9, -math.pi / 2 + .9))
    for side in (-1, 1):
        ball(f"eye{side}", (1.3 * side, -3.75, 27.6), .45, m["void"], scale=(1.2, .6, .7))
        ball(f"brow{side}", (1.35 * side, -4.0, 28.6), .5, m["beard"], scale=(1.6, .6, .5))
        ball(f"hair{side}", (3.4 * side, .6, 26.0), 1.0, m["beard"], scale=(1.4, 2.4, 3.2))
    loft("moustache", [(25.0, 2.4, 1.0, 0, -4.1), (25.9, 2.0, .9, 0, -4.3)], m["beard"])
    beard = [(26.0, 3.6, 2.4, 0, -2.6), (24.4, 3.8, 2.8, 0, -3.1), (22, 3.9, 2.6, 0, -4.0),
             (19, 3.4, 2.2, 0, -5.2), (16, 2.5, 1.7, 0, -6.0), (13.6, 1.0, .9, 0, -6.4),
             (13.0, .1, .1, 0, -6.4)]
    loft("beard", beard, m["beard"], n=36)
    # The crown-mitre: a gilt dome, a jewelled band, a cross on top.
    mitre = [(29.6, 4.1, 4.4), (30.6, 4.6, 4.9), (33.0, 5.2, 5.4), (35.6, 4.8, 5.0),
             (37.4, 3.4, 3.5), (38.4, 1.4, 1.4), (38.7, .3, .3)]
    loft("mitre", mitre, m["gold"], n=48)
    tube("mitre_band", ellipse(30.8, 4.7, 5.0, n=48), .45, m["gold"])
    for k in range(9):
        a = -math.pi / 2 + (k - 4) * .36
        x, y = ring_point(a, 4.95, 5.25, 0, 0, 2.0)
        ball(f"jewel{k}", (x, y, 30.8), .42, m["ruby"] if k % 2 else m["sapphire"])
    for k in range(5):
        a = -math.pi / 2 + (k - 2) * .55
        x, y = ring_point(a, 5.25, 5.45, 0, 0, 2.0)
        ball(f"pearl{k}", (x, y, 33.2), .38, m["ivory"])
    box("mitre_cross_v", (0, 0, 39.9), (.45, .45, 2.6), m["gold"], bevel=.08)
    box("mitre_cross_h", (0, 0, 40.4), (1.7, .45, .45), m["gold"], bevel=.08)
    return 48


BUILDERS = {"faith_sword": faith_sword, "badh_rodakh": badh_rodakh, "patriarch": patriarch}


def render(scene, path):
    """Frames the whole figure, renders it and crops the picture to HEIGHT px tall."""
    from mathutils import Vector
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
    bottom, top = 0.0, max(zs) + .5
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


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    out = Path(argv[argv.index("--out") + 1]) if "--out" in argv else RAW
    kinds = [a for a in argv if a in BUILDERS] or list(BUILDERS)
    out.mkdir(parents=True, exist_ok=True)
    for kind in kinds:
        scene = B.reset()
        scene.cycles.samples = 96
        W.sky()
        turn_all(BUILDERS[kind](kit()))
        raw = out / f"{kind}_raw.png"
        render(scene, raw)
        print("bust", kind, flush=True)
    print("then: python3 tools/art/finish_order_busts.py", flush=True)


if __name__ == "__main__":
    main()
