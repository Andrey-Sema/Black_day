"""Model every weapon of the army in Blender: blades, polearms, hafted arms, mages' staffs,
muskets, pistols and crossbows.

The drawn weapons were flat polygons with an ink outline and read as painted plastic. These
are forged and carved: a blade has a real cross-section (diamond, fuller or spine) so its
upper facet mirrors the sky and its lower facet the ground, the bright line of a ground edge,
hafts and stocks carry the CC0 log scan, grips are wrapped leather, fittings are blackened
iron and brass. The world is a sky-to-earth gradient for the steel to reflect, and the light
is the busts' and badges' light.

Each weapon lies along +x from the grip (the hand) at the centre of a square picture, its
edge up (build_army's v < 0), in sprite px at DENSITY pixels each; the picture is as large as
the weapon needs, so build_army reads the reach from its width and turns it about the grip.

    blender -b -P tools/art/bake_army_weapons.py [-- kind ...]
    python3 tools/art/build_army.py

Output: assets/art/units/gear/weapon_<kind>.png
"""
import math
import sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Vector

sys.path.insert(0, str(Path(__file__).resolve().parent))
import bake_captain_badges as B  # noqa: E402
from bd import paint  # noqa: E402

DENSITY = B.DENSITY
MARGIN = 2.0

# Blade cross-sections: (across 0..1 from the upper edge, depth 0..1) on the front face; the
# back mirrors it. A point at depth 0 is an edge: the faces beside it are ground bright.
DIAMOND = [(0, 0), (.12, .55), (.5, 1), (.88, .55), (1, 0)]
FULLER = [(0, 0), (.12, .55), (.34, 1), (.5, .55), (.66, 1), (.88, .55), (1, 0)]
SPINE = [(0, 0), (.14, .45), (.7, 1), (1, 1)]  # one edge, a thick back below
AXE = [(0, 0), (.12, .4), (.75, 1), (1, 1)]


def to3(u, v, y=0.0):
    return (u, y, -v)


def kit():
    def wood(name, colour, size=6.0, contrast=.6, rough=.8):
        return along_x(paint.material(name, colour, vary=0, grain=(.3, 3.0, 3.0), cavity=.45,
                                      wear=.3, scan="logs", scan_size=size,
                                      scan_contrast=contrast, rough=rough))

    return {
        "steel": steel("steel", "a2a8ab", rough=.2),
        "edge": steel("edge", "d2d6d6", rough=.16),
        "iron": steel("iron", "4b4d4f", rough=.55, scratches=.12),
        "forged": steel("forged", "70757a", rough=.24, scratches=.1),
        "blued": steel("blued", "3d434b", rough=.34),
        "brass": B.flat("brass", "a8843f", rough=.36, metal=.9, bump=.05, scale=4.0),
        "bronze": steel("bronze", "5a6152", rough=.5, scratches=.18),
        "leather": B.flat("leather", "4a3224", rough=.78, bump=.4, scale=8.0),
        "velvet": B.flat("velvet", "5e2422", rough=.9, sheen=.5, bump=.2, scale=6.0),
        "ash": wood("ash", "8a6b4a", 8.0),
        "oak": wood("oak", paint.PALETTE["oak"]),
        "knotty": wood("knotty", paint.PALETTE["log"], 8.0),
        "walnut": paint.material("walnut", "4a2e1e", vary=0, grain=(.25, 5.0, 5.0),
                                 cavity=.4, wear=.35, rough=.42),
        "dark_timber": paint.material("dark timber", "33241c", vary=0, grain=(.25, 5.0, 5.0),
                                      cavity=.4, wear=.35, rough=.42),
        "horn": B.flat("horn", "6e5236", rough=.4, bump=.15, scale=3.0),
        "ice": glow("ice", "b8dce4", "8fd0e6", .6, rough=.08),
        "ember": glow("ember", "f1a64a", "ff7a1c", 7.0),
        "seed": glow("seed", "d9e08a", "c8e05a", 3.0),
        "orb": glow("orb", "7a4a86", "b25ad0", 2.5, rough=.15),
        "leaf": B.flat("leaf", "5d7a3c", rough=.7, bump=.2, scale=6.0),
    }


def along_x(mat):
    """The log scan's grain runs up its picture (z); a haft or a stock lies along x. Turn the
    scan's coordinates a quarter about y before its box projection."""
    tree = mat.node_tree
    for node in list(tree.nodes):
        if node.bl_idname == "ShaderNodeVectorMath" and node.operation == "SCALE" and \
                node.inputs[0].is_linked:
            source = node.inputs[0].links[0].from_socket
            turn = tree.nodes.new("ShaderNodeMapping")
            turn.inputs["Rotation"].default_value = (0, math.pi / 2, 0)
            tree.links.new(source, turn.inputs["Vector"])
            tree.links.new(turn.outputs["Vector"], node.inputs[0])
    return mat


def steel(name, colour, rough, scratches=.06):
    """Forged steel: metallic, its roughness broken by long scratches along the blade (x)."""
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    nodes, link = mat.node_tree.nodes, mat.node_tree.links.new
    bsdf = nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = (*paint.linear(colour), 1)
    bsdf.inputs["Metallic"].default_value = 1.0
    coords = nodes.new("ShaderNodeTexCoord")
    stretch = nodes.new("ShaderNodeMapping")
    stretch.inputs["Scale"].default_value = (.15, 6.0, 6.0)
    link(coords.outputs["Object"], stretch.inputs["Vector"])
    noise = nodes.new("ShaderNodeTexNoise")
    noise.inputs["Scale"].default_value = 3.0
    noise.inputs["Detail"].default_value = 8.0
    link(stretch.outputs["Vector"], noise.inputs["Vector"])
    spread = nodes.new("ShaderNodeMapRange")
    spread.inputs["To Min"].default_value = rough * .7
    spread.inputs["To Max"].default_value = rough * 1.4
    link(noise.outputs["Fac"], spread.inputs["Value"])
    link(spread.outputs["Result"], bsdf.inputs["Roughness"])
    relief = nodes.new("ShaderNodeBump")
    relief.inputs["Strength"].default_value = scratches
    relief.inputs["Distance"].default_value = .1
    link(noise.outputs["Fac"], relief.inputs["Height"])
    link(relief.outputs["Normal"], bsdf.inputs["Normal"])
    return mat


def glow(name, colour, light, strength, rough=.4):
    mat = B.flat(name, colour, rough=rough)
    bsdf = mat.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Emission Color"].default_value = (*paint.linear(light), 1)
    bsdf.inputs["Emission Strength"].default_value = strength
    return mat


def sky():
    """A world for the steel to mirror: dark earth below, a pale horizon, a grey-blue sky."""
    world = bpy.context.scene.world
    nodes, link = world.node_tree.nodes, world.node_tree.links.new
    background = nodes["Background"]
    coords = nodes.new("ShaderNodeTexCoord")
    split = nodes.new("ShaderNodeSeparateXYZ")
    link(coords.outputs["Generated"], split.inputs["Vector"])
    ramp = nodes.new("ShaderNodeValToRGB")
    # Height -1..1 maps to 0..1: the earth below 0.5, a dim horizon, a bright band of sky just
    # above it (what an upturned facet catches), then a greyer zenith.
    stops = ((0.0, (.04, .03, .025)), (.47, (.09, .075, .06)), (.5, (.28, .27, .25)),
             (.56, (.95, .93, .88)), (.75, (.62, .66, .72)), (1.0, (.4, .45, .55)))
    ramp.color_ramp.elements[0].position, ramp.color_ramp.elements[0].color = (
        stops[0][0], (*stops[0][1], 1))
    ramp.color_ramp.elements[1].position, ramp.color_ramp.elements[1].color = (
        stops[-1][0], (*stops[-1][1], 1))
    for at, colour in stops[1:-1]:
        element = ramp.color_ramp.elements.new(at)
        element.color = (*colour, 1)
    height = nodes.new("ShaderNodeMapRange")
    height.inputs["From Min"].default_value = -1.0
    height.inputs["From Max"].default_value = 1.0
    link(split.outputs["Z"], height.inputs["Value"])
    link(height.outputs["Result"], ramp.inputs["Fac"])
    link(ramp.outputs["Color"], background.inputs["Color"])
    background.inputs["Strength"].default_value = 1.0


# --- primitives in the picture plane (u along the weapon, v down) -------------------------

def blade(name, stations, mats, profile=DIAMOND, face="steel", edge="edge", groove=None,
          tilt=-.3):
    """A blade lofted through [stations] (u, top v, bottom v, thickness) with [profile] as
    its cross-section. Faces beside an edge take [edge], the fuller's floor [groove]."""
    stations = smooth(stations)
    ring = [(a, d) for a, d in profile] + [(a, -d) for a, d in reversed(profile) if d != 0]
    n = len(ring)
    mesh = bmesh.new()
    rows = []
    for u, top, bottom, thick in stations:
        rows.append([mesh.verts.new(to3(u, top + a * (bottom - top), -d * thick / 2))
                     for a, d in ring])
    slots = [face, edge, groove or face]
    for r in range(len(rows) - 1):
        for k in range(n):
            a, b = ring[k], ring[(k + 1) % n]
            kind = 1 if a[1] == 0 or b[1] == 0 else 0
            if groove and .3 < a[0] < .7 and .3 < b[0] < .7:
                kind = 2
            quad = mesh.faces.new((rows[r][k], rows[r][(k + 1) % n],
                                   rows[r + 1][(k + 1) % n], rows[r + 1][k]))
            quad.material_index = kind
    for row in (rows[0], rows[-1]):
        try:
            mesh.faces.new(row)
        except ValueError:
            pass
    bmesh.ops.remove_doubles(mesh, verts=mesh.verts, dist=.01)
    bmesh.ops.recalc_face_normals(mesh, faces=mesh.faces)
    data = bpy.data.meshes.new(name)
    mesh.to_mesh(data)
    mesh.free()
    obj = bpy.data.objects.new(name, data)
    bpy.context.scene.collection.objects.link(obj)
    for slot in slots:
        obj.data.materials.append(mats[slot])
    # Turned a little about its length, the flat looks up at the sky as a held blade does.
    obj.rotation_euler = (tilt, 0, 0)
    # Smooth along the blade, sharp across the ridge and the bevels.
    for polygon in data.polygons:
        polygon.use_smooth = True
    smooth_angle = obj.modifiers.new("angle", "NODES")
    smooth_angle.node_group = _smooth_by_angle()
    return obj


def _smooth_by_angle():
    group = bpy.data.node_groups.get("smooth by angle")
    if group is not None:
        return group
    group = bpy.data.node_groups.new("smooth by angle", "GeometryNodeTree")
    group.interface.new_socket("Geometry", in_out="INPUT", socket_type="NodeSocketGeometry")
    group.interface.new_socket("Geometry", in_out="OUTPUT", socket_type="NodeSocketGeometry")
    nodes, link = group.nodes, group.links.new
    given = nodes.new("NodeGroupInput")
    result = nodes.new("NodeGroupOutput")
    angle = nodes.new("GeometryNodeInputMeshEdgeAngle")
    sharp = nodes.new("FunctionNodeCompare")
    sharp.data_type = "FLOAT"
    sharp.operation = "GREATER_THAN"
    sharp.inputs[1].default_value = math.radians(28)
    link(angle.outputs["Unsigned Angle"], sharp.inputs[0])
    shade = nodes.new("GeometryNodeSetShadeSmooth")
    shade.domain = "EDGE"
    invert = nodes.new("FunctionNodeBooleanMath")
    invert.operation = "NOT"
    link(sharp.outputs[0], invert.inputs[0])
    link(given.outputs[0], shade.inputs["Geometry"])
    link(invert.outputs[0], shade.inputs["Shade Smooth"])
    link(shade.outputs[0], result.inputs[0])
    return group


def smooth(stations, steps=3):
    """Catmull-Rom through the stations, so an outline of a few points curves like forging."""
    if len(stations) < 3:
        return stations
    out = []
    count = len(stations)
    for i in range(count - 1):
        p0 = stations[max(0, i - 1)]
        p1, p2 = stations[i], stations[i + 1]
        p3 = stations[min(count - 1, i + 2)]
        for k in range(steps):
            t = k / steps
            out.append(tuple(
                .5 * (2 * b + (-a + c) * t + (2 * a - 5 * b + 4 * c - d) * t * t
                      + (-a + 3 * b - 3 * c + d) * t ** 3)
                for a, b, c, d in zip(p0, p1, p2, p3)))
    out.append(stations[-1])
    return [(u, top, max(bottom, top + .05), max(thick, .05)) for u, top, bottom, thick in out]


def cone(name, u0, u1, r0, r1, mat, v=0.0, sides=12, y=0.0):
    """A tapering round piece along u: a haft, a socket, a barrel."""
    bpy.ops.mesh.primitive_cone_add(vertices=sides, radius1=r0, radius2=r1, depth=u1 - u0)
    obj = bpy.context.active_object
    obj.name = name
    obj.location = to3((u0 + u1) / 2, v, y)
    obj.rotation_euler = (0, math.pi / 2, 0)
    obj.data.materials.append(mat)
    if sides > 6:
        bpy.ops.object.shade_smooth()
    return obj


def rod(name, a, b, radius, mat, sides=10):
    """A straight round piece between two points (u, v) or (u, v, y)."""
    a = a if len(a) == 3 else (*a, 0.0)
    b = b if len(b) == 3 else (*b, 0.0)
    pa, pb = to3(a[0], a[1], a[2]), to3(b[0], b[1], b[2])
    delta = [pb[i] - pa[i] for i in range(3)]
    length = math.sqrt(sum(d * d for d in delta))
    bpy.ops.mesh.primitive_cylinder_add(vertices=sides, radius=radius, depth=length)
    obj = bpy.context.active_object
    obj.name = name
    obj.location = [(pa[i] + pb[i]) / 2 for i in range(3)]
    obj.rotation_mode = "QUATERNION"
    obj.rotation_quaternion = Vector((0, 0, 1)).rotation_difference(Vector(delta).normalized())
    obj.data.materials.append(mat)
    bpy.ops.object.shade_smooth()
    return obj


def chain(name, points, mat, sides=10):
    """A bent bar through (u, v, radius) or (u, v, radius, y) points: one smooth swept tube
    (a curve with a round bevel, Catmull-Rom between the points), its radius following theirs,
    so a prod, a cudgel or a serpentine has no beads at its joints."""
    points = [p if len(p) == 4 else (*p, 0.0) for p in points]
    dense = []
    for i in range(len(points) - 1):
        p0, p1 = points[max(0, i - 1)], points[i]
        p2, p3 = points[i + 1], points[min(len(points) - 1, i + 2)]
        for k in range(6):
            t = k / 6
            dense.append(tuple(
                .5 * (2 * b + (-a + c) * t + (2 * a - 5 * b + 4 * c - d) * t * t
                      + (-a + 3 * b - 3 * c + d) * t ** 3)
                for a, b, c, d in zip(p0, p1, p2, p3)))
    dense.append(points[-1])
    curve = bpy.data.curves.new(name, "CURVE")
    curve.dimensions = "3D"
    curve.bevel_depth = 1.0
    curve.bevel_resolution = max(2, sides // 4)
    curve.use_fill_caps = True
    spline = curve.splines.new("POLY")
    spline.points.add(len(dense) - 1)
    for point, (u, v, r, y) in zip(spline.points, dense):
        point.co = (*to3(u, v, y), 1.0)
        point.radius = max(r, .05)
    obj = bpy.data.objects.new(name, curve)
    bpy.context.scene.collection.objects.link(obj)
    obj.data.materials.append(mat)
    curve.splines[0].use_smooth = True
    return obj


def ball(name, u, v, radius, mat, scale=(1, 1, 1), y=0.0):
    return B.ball(name, to3(u, v, y), radius, mat, scale)


def box(name, u0, u1, v0, v1, depth, mat, bevel=.4, y=0.0):
    bpy.ops.mesh.primitive_cube_add(size=1)
    obj = bpy.context.active_object
    obj.name = name
    obj.scale = (u1 - u0, depth, v1 - v0)
    obj.location = to3((u0 + u1) / 2, (v0 + v1) / 2, y)
    bpy.ops.object.transform_apply(scale=True)
    obj.data.materials.append(mat)
    if bevel:
        mod = obj.modifiers.new("bevel", "BEVEL")
        mod.width = bevel
        mod.segments = 2
    return obj


def slab(name, outline, thick, mat, bevel=.8):
    """A flat carved piece (a stock, a tiller) from its outline (u, v), rounded at the edges."""
    verts = [to3(u, v, -thick / 2) for u, v in outline] + \
            [to3(u, v, thick / 2) for u, v in outline]
    n = len(outline)
    faces = [tuple(range(n)), tuple(range(2 * n - 1, n - 1, -1))]
    faces += [(i, (i + 1) % n, n + (i + 1) % n, n + i) for i in range(n)]
    obj = B.mesh(name, verts, faces, mat, smooth=True)
    mod = obj.modifiers.new("bevel", "BEVEL")
    mod.width = bevel
    mod.segments = 3
    return obj


# --- weapons -----------------------------------------------------------------------------

def grip(m, back, front, radius=1.6):
    """A leather grip swelling in the middle, wound with a cord in a spiral."""
    mid = (back + front) / 2
    cone("grip_back", back, mid, radius * .88, radius, m["leather"])
    cone("grip_front", mid, front, radius, radius * .9, m["leather"])
    for k in range(int((front - back) / 1.4)):
        u = back + .7 + k * 1.4
        rod(f"wrap{k}", (u - .35, -radius * .98), (u + .35, radius * .98), .22, m["leather"],
            sides=6)


def guard(m, at, half, metal="iron", radius=.62):
    """A straight cross: a thin bar with the quillons swelling to small knobs."""
    rod("guard", (at, -half * .72), (at, half * .72), radius, m[metal])
    for side in (-1, 1):
        rod(f"quillon{side}", (at, side * half * .7), (at + .45, side * half), radius * .85,
            m[metal])
        ball(f"quillon_end{side}", at + .5, side * half, radius * 1.3, m[metal])
    # The block where the cross meets the blade (an écusson), a shade wider than the bar.
    box("ecusson", at - .7, at + .9, -1.9, 1.9, 1.6, m[metal], bevel=.35)


def pommel(m, at, metal, size=1.0):
    """A wheel pommel: a disc facing the camera like the flat of the blade, a peen behind."""
    ball("pommel", at, 0, 1.75 * size, m[metal], scale=(.72, .45, 1))
    ball("pommel_boss", at, 0, .8 * size, m[metal], scale=(.9, .9, .9), y=-.7)
    ball("peen", at - 1.35 * size, 0, .5 * size, m[metal])


# Real swords are long and narrow: an arming sword is about 75 cm of blade and 5 cm wide at the
# cross, a soldier 80 sprite px tall is about 175 cm, so 1 px is about 2.2 cm. The blades below
# keep that length and are drawn about 1.4 times wider than life, enough for the edge, the
# fuller and the flat to read at the battle's zoom without the old dagger's leaf shape.
SWORDS = {
    # kind: length, half width at the cross, grip back, guard half, thickness, profile
    "sword": (34, 1.65, -6.0, 4.8, 1.05, FULLER),
    "arming": (38, 1.6, -6.5, 5.2, 1.0, FULLER),
    "sabre": (33, 1.75, -6.0, 3.8, 1.0, SPINE),
    "cleaver": (28, 3.4, -6.0, 3.6, 1.2, SPINE),
    "estoc": (41, 1.15, -7.5, 5.0, 1.3, DIAMOND),
    "greatblade": (54, 2.05, -12.0, 8.2, 1.2, FULLER),
    "wardenblade": (37, 1.9, -7.0, 5.4, 1.1, FULLER),
}


def sword(m, kind):
    length, w, back, half, thick, profile = SWORDS[kind]
    grip(m, back, 3.0, 1.35 if kind != "greatblade" else 1.55)
    metal = "brass" if kind in ("estoc", "greatblade", "wardenblade") else "iron"
    pommel(m, back - .9, metal, 1.15 if kind == "greatblade" else 1.0)
    guard(m, 4.0, half, metal)
    if kind == "estoc":
        chain("knuckle", [(3.6, 1.6, .45), (1.5, 3.6, .45), (-3.5, 3.4, .45),
                          (back + .5, 1.6, .45)], m["brass"], sides=6)
    if kind == "sabre":
        def at(s):
            u = 5 + (length - 5) * s
            centre = -3.8 * s * s
            half_w = w * (1 - .2 * s)
            return u, centre, half_w
        stations = []
        for s in (0, .25, .5, .72, .86, .94):
            u, centre, half_w = at(s)
            stations.append((u, centre - half_w, centre + half_w, thick * (1 - .45 * s)))
        u, centre, _ = at(1)
        stations.append((u, centre - w * .9, centre - w * .75, .1))
    elif kind == "cleaver":
        # A falchion: straight back, the edge swelling towards a clipped point.
        stations = [(5, -w * .45, w * .5, thick), (12, -w * .5, w * .62, thick),
                    (length - 6, -w * .55, w * .95, thick * .85),
                    (length - 2, -w * .6, w * .55, thick * .6),
                    (length, -w * .62, -w * .2, .15)]
    else:
        start = 5.0
        stations = [(start, -w, w, thick)]
        if kind == "greatblade":
            # The ricasso (blunt, held in the half-sword) with its parrying lugs, then the edge.
            stations = [(start, -w * .7, w * .7, thick * 1.25), (12.0, -w * .7, w * .7, thick * 1.2),
                        (13.0, -w, w, thick)]
            for side in (-1, 1):
                rod(f"lug{side}", (11.6, side * w * .6), (12.6, side * (w + 2.6)), .55, m["iron"],
                    sides=8)
                ball(f"lug_end{side}", 12.6, side * (w + 2.6), .7, m["iron"])
        # Distal taper: nearly parallel edges, then a long acute point in the last fifth.
        stations += [(length * .5, -w * .9, w * .9, thick * .85),
                     (length * .8, -w * .74, w * .74, thick * .7),
                     (length - 3.0, -w * .46, w * .46, thick * .5),
                     (length, -.04, .04, .08)]
    groove = "iron" if kind != "wardenblade" else "bronze"
    blade("blade", stations, m, profile, groove=groove if profile is FULLER else None)


def langets(m, u0, u1, radius):
    for side in (-1, 1):
        rod(f"langet{side}", (u0, side * radius * .55, -radius * .65),
            (u1, side * radius * .55, -radius * .65), .32, m["iron"], sides=6)
    for k, u in enumerate((u0 + 1.5, (u0 + u1) / 2, u1 - 1.0)):
        ball(f"rivet{k}", u, 0, .45, m["iron"], y=-radius * .95)


def haft(m, back, front, r0, r1, wood="ash"):
    cone("haft", back, front, r0, r1, m[wood])
    cone("butt", back - 1.6, back + .4, r0 * .9, r0 * 1.05, m["iron"])


def spear(m, length, pike=False):
    back = -21.0 if pike else -26.0
    radius = 1.35 if pike else 1.45
    haft(m, back, length - 3, radius, radius * .82)
    langets(m, length - (15 if pike else 11), length - 4, radius)
    cone("socket", length - 6.5, length - 2.5, radius * 1.1, radius * .8, m["iron"])
    if pike:
        stations = [(length - 3.5, -1.2, 1.2, 1.4), (length - .5, -1.7, 1.7, 1.5),
                    (length + 5.5, -.04, .04, .08)]
    else:
        # A leaf head about 25 cm long and 5 cm wide, its ridge catching the light.
        stations = [(length - 3.5, -1.0, 1.0, 1.1), (length - .5, -1.5, 1.5, 1.15),
                    (length + 2.5, -2.0, 2.0, 1.0), (length + 6, -1.25, 1.25, .7),
                    (length + 10, -.04, .04, .08)]
    blade("head", stations, m)


def lance(m):
    length = 67.0
    cone("butt", -21, -9, 1.7, 2.1, m["oak"])
    grip(m, -9, 2, 1.55)
    cone("shaft", 2, length - 2, 2.5, .95, m["oak"])
    cone("vamplate", 1.5, 6.5, 4.6, 2.2, m["steel"], sides=20)
    cone("socket", length - 3, length + .5, 1.05, .8, m["iron"])
    blade("head", [(length - .5, -1.3, 1.3, 1.4), (length + 1.5, -1.7, 1.7, 1.5),
                   (length + 4, -.05, .05, .1)], m)


def halberd(m):
    """A Swiss halberd of about 1500: a long top spike, an axe blade a hand and a half deep
    with a slightly concave edge, a short hooked fluke behind, long langets down the haft."""
    length = 44.0
    haft(m, -21, length - 2, 1.4, 1.2)
    langets(m, length - 17, length - 3, 1.4)
    box("eye", length - 9.5, length - 1.5, -1.6, 1.6, 2.6, m["iron"], bevel=.6)
    blade("spike", [(length - 1.5, -1.1, 1.1, 1.3), (length + 1.0, -1.35, 1.35, 1.3),
                    (length + 11.5, -.04, .04, .08)], m)
    blade("axe", [(length - 11.8, -5.6, -4.6, .35), (length - 10.6, -7.3, -1.6, .8),
                  (length - 6.5, -6.9, -1.5, 1.2), (length - 2.5, -6.8, -1.5, 1.1),
                  (length + .3, -7.4, -3.4, .7), (length + 1.6, -8.4, -7.0, .25),
                  (length + 2.0, -8.7, -8.4, .08)], m, AXE, face="forged")
    blade("fluke", [(length - 7.8, 1.4, 2.5, 1.0), (length - 6.2, 1.5, 4.4, .75),
                    (length - 5.0, 3.6, 5.6, .35), (length - 4.6, 5.4, 5.9, .08)], m, SPINE,
          face="forged")


def bill(m):
    """An English bill: a broad billhook blade whose edge ends in a forward hook, a top spike
    and a back spur, on a long ash haft."""
    length = 43.0
    haft(m, -26, length - 2, 1.45, 1.25)
    langets(m, length - 14, length - 4, 1.45)
    cone("socket", length - 8, length - 2.5, 1.65, 1.4, m["iron"])
    blade("hook", [(length - 9.5, -1.8, 1.3, 1.3), (length - 6, -4.4, 1.3, 1.3),
                   (length - 1, -5.4, .6, 1.15), (length + 3, -5.5, -1.2, .9),
                   (length + 5.6, -4.8, -2.6, .55), (length + 6.8, -3.4, -2.6, .1)], m, SPINE,
          face="forged")
    blade("spike", [(length + 1.5, -1.0, 1.0, 1.2), (length + 9.5, -.04, .04, .08)], m)
    blade("spur", [(length - 5.5, 1.2, 2.3, .9), (length - 4.3, 1.3, 4.2, .6),
                   (length - 3.6, 3.8, 4.6, .08)], m, SPINE, face="forged")


def banner_pole(m):
    length = 48.0
    haft(m, -21, length, 1.3, 1.15, wood="oak")
    cone("collar", length - 1.5, length + .5, 1.6, 1.4, m["brass"])
    blade("finial", [(length + .5, -1.4, 1.4, 1.2), (length + 2.5, -2.6, 2.6, 1.2),
                     (length + 6, -.05, .05, .1)], m, face="brass", edge="brass")


def axe(m, kind):
    length = {"hatchet": 22.0, "waraxe": 35.0}[kind]
    depth = {"hatchet": 6.5, "waraxe": 9.0}[kind]
    haft(m, -10, length + 2, 1.45, 1.25, wood="oak")
    grip(m, -9, -1, 1.6)
    box("eye", length - 2.4, length + 1.6, -1.8, 2.0, 3.0, m["iron"], bevel=.8)
    # A bearded bit: a narrow neck from the eye, a crescent edge, horns curling back.
    centre = length - .5
    s = depth / 11.0
    shape = ((-8, 1.0, 3.0, .5), (-6.5, -.6, 4.4, .9), (-4.5, -1.6, 6.5, 1.4),
             (-2, -2.1, depth - 2.0, 2.0), (1.5, -2.1, depth - 2.0, 2.0),
             (4, -1.6, 6.5, 1.4), (6, -.6, 4.4, .9), (7.5, 1.0, 3.0, .5))
    blade("bit", [(centre + du * s, -depth + top * s, -depth + bottom * s, th)
                  for du, top, bottom, th in shape], m, AXE, face="forged")
    if kind == "waraxe":
        cone("collar", length - 9, length - 7.5, 1.6, 1.6, m["brass"])
        blade("back_spike", [(length - 1.5, 1.6, 2.6, 1.2), (length - .3, 1.8, 5.8, .6),
                             (length - .1, 5.6, 6.2, .08)], m, DIAMOND, face="forged")


def mace(m, kind):
    """A flanged mace: a head about a hand across, six flanges round a cast core."""
    length = {"mace": 27.0, "grave_mace": 37.0}[kind]
    radius = 3.6 if kind == "mace" else 5.8
    metal = "iron" if kind == "mace" else "bronze"
    haft(m, -10, length, 1.35, 1.25, wood="oak" if kind == "mace" else "dark_timber")
    grip(m, -9, -1, 1.6)
    cone("neck", length - 4, length, 1.4, 1.7, m[metal])
    head = length + .5
    ball("core", head, 0, radius * .5, m[metal], scale=(1.6, 1, 1))
    for k in range(6):
        flange = blade(f"flange{k}", [(head - radius * .8, 0, .3, .8),
                                      (head - radius * .3, -radius * .95, .3, .9),
                                      (head + radius * .55, -radius, .3, .9),
                                      (head + radius * .85, -.2, .3, .7)], m, SPINE,
                       face=metal, edge="steel" if kind == "mace" else metal, tilt=0)
        flange.rotation_euler = (k * math.tau / 6, 0, 0)
    ball("crown", head + radius * .95, 0, 1.0, m["iron"])


def club(m):
    """A knotted cudgel cut from a root: thicker towards the end, bound with an iron ring and
    driven through with a few nails."""
    length = 24.0
    points = [(-13, 0, 1.6), (-4, .2, 1.7), (5, -.2, 2.1), (13, .3, 2.7), (length - 2, 0, 3.2)]
    chain("club", points, m["knotty"], sides=12)
    grip(m, -12, -3, 1.85)
    for k, (u, v, r) in enumerate(((length - 3, .3, 3.5), (length + 1.2, -.4, 3.2),
                                   (9.5, -1.6, 2.0), (16, 1.7, 2.3))):
        ball(f"knot{k}", u, v, r, m["knotty"], scale=(1.25, .85, 1))
    cone("band", length - 8, length - 6.8, 3.05, 3.1, m["iron"], sides=16)
    for k, (u, a) in enumerate(((length - 2, -1.2), (length + 1, -.2), (length - 4, .9),
                                (length + 2.5, 1.0))):
        rod(f"nail{k}", (u, math.sin(a) * 3.0, -2.2), (u, math.sin(a) * 4.6, -2.8), .3,
            m["iron"], sides=6)


def hammer(m):
    """A war hammer: a small square face, a curved beak behind it and a top spike."""
    length = 26.0
    haft(m, -13, length - .5, 1.4, 1.3, wood="oak")
    grip(m, -12, -3, 1.55)
    box("head", length - 2.2, length + 2.2, -3.4, 3.2, 3.2, m["forged"], bevel=.6)
    box("face", length - 2.6, length + 2.6, -5.2, -3.2, 3.6, m["steel"], bevel=.5)
    chain("beak", [(length, 3.0, 1.3), (length - .4, 5.6, .95), (length - 1.6, 8.2, .5),
                   (length - 2.8, 9.4, .15)], m["forged"], sides=8)
    blade("top", [(length + 2.0, -.9, .9, 1.0), (length + 6.5, -.04, .04, .08)], m)
    langets(m, length - 10, length - 2.5, 1.4)


def pick(m):
    length = 27.0
    haft(m, -13, length, 1.5, 1.4, wood="oak")
    grip(m, -12, -3, 1.6)
    box("eye", length - 2.5, length + 2.5, -2.4, 2.4, 3.6, m["iron"], bevel=.6)
    # One forged spike through the eye: built along u, then stood up the picture (tip up,
    # bending forward) about the head of the haft.
    stations = []
    for u, half in ((-7.5, .5), (-4, 1.3), (0, 1.9), (4, 1.6), (9, 1.1), (13, .5), (14.4, .05)):
        bend = 4.6 * max(0.0, u / 14.4) ** 2
        stations.append((u, bend - half, bend + half, half * 1.3))
    spike = blade("pick", stations, m, DIAMOND, face="forged", tilt=0)
    spike.rotation_euler = (0, -math.pi / 2, 0)
    spike.location = (length, 0, 0)


def staff_haft(m, length):
    points = [(-13, 0, 1.5), (-2, .4, 1.45), (10, -.3, 1.4), (22, .4, 1.35), (length, 0, 1.3)]
    chain("staff", points, m["oak"], sides=10)
    for k, u in enumerate((3.0, 16.0)):
        ball(f"knot{k}", u, -.2, 1.75, m["oak"], scale=(1.4, 1, 1))
    grip(m, -6, 4, 1.65)


def staff(m, kind):
    length = 34.0
    staff_haft(m, length)
    if kind == "flame_staff":
        ball("ember", length + 4, 0, 2.6, m["ember"])
        for k in range(5):
            a = k * math.tau / 5
            y, v = math.cos(a) * 4.0, math.sin(a) * 4.0
            chain(f"cage{k}", [(length - .5, 0, .5), (length + 3, v, .55),
                               (length + 7.5, v * .4, .45)], m["iron"], sides=6)
            ball(f"cage_tip{k}", length + 7.5, v * .4, .6, m["iron"], y=y * .4)
        cone("cup", length - 2, length + .5, 1.4, 2.4, m["iron"])
    elif kind == "frost_staff":
        cone("band", length - 3, length, 1.6, 1.8, m["steel"])
        for k, a in enumerate((-math.pi / 3.4, 0.0, math.pi / 3.4)):
            reach = 9.0 if a == 0 else 7.0
            tip = (length + math.cos(a) * reach, math.sin(a) * reach)
            rod(f"crystal{k}", (length, 0), tip, 1.4 if a == 0 else 1.1, m["ice"], sides=6)
            ball(f"crystal_tip{k}", *tip, .6, m["ice"])
    elif kind == "life_staff":
        for side in (-1, 1):
            chain(f"prong{side}", [(length, 0, 1.2), (length + 4, side * 3.5, .9),
                                   (length + 8, side * 3.0, .6), (length + 9.5, side * 1.2, .35)],
                  m["oak"], sides=8)
        ball("seed", length + 5, 0, 2.0, m["seed"])
        for k, (u, v) in enumerate(((length + 2, -4.5), (length + 6.5, -5.5), (length + 6, 5.0),
                                    (length + 1, 4.0))):
            leaf = ball(f"leaf{k}", u, v, 1.9, m["leaf"], scale=(1.6, .35, .8))
            leaf.rotation_euler = (0, .6 * (1 if v < 0 else -1), 0)
    else:
        ball("orb", length + 4.5, 0, 3.0, m["orb"])
        for k in range(4):
            a = k * math.tau / 4 + .4
            y, v = math.cos(a) * 3.4, math.sin(a) * 3.4
            chain(f"claw{k}", [(length - .5, v * .3, .55), (length + 2.5, v, .6),
                               (length + 6.5, v * .8, .4), (length + 8, v * .3, .2)],
                  m["iron"], sides=6)
        cone("socket", length - 2.5, length + .5, 1.4, 2.0, m["iron"])


def baton(m):
    length = 27.0
    cone("baton", -8, length, 1.9, 1.9, m["velvet"], sides=16)
    for u in (-8.5, length - .5):
        cone(f"cap{u}", u, u + 1.6, 2.3, 2.3, m["brass"], sides=16)
    for k in range(5):
        u = -2 + k * 6.0
        ball(f"stud{k}", u, -.4, .8, m["brass"], y=-1.6)


# Launchers: u along the barrel from the hand, v down; the barrel lies at v = -4.2.
LAUNCHERS = {
    # kind: barrel length, stock back, timber
    "musket": (35, -18, "walnut"),
    "musket_long": (43, -18, "walnut"),
    "carbine": (27, -18, "walnut"),
    "pistol": (15, -3, "dark_timber"),
    "crossbow": (25, -18, "walnut"),
    "crossbow_dark": (28, -18, "dark_timber"),
}


def launcher(m, kind):
    width, back, timber = LAUNCHERS[kind]
    crossbow = kind.startswith("crossbow")
    if kind == "pistol":
        slab("stock", [(back, -1.5), (-1, -3), (width - 3, -3), (width - 3, -.6), (2, .6),
                       (-1.5, 2.2), (-4.6, 9.8), (-7.0, 9.0), (-4.5, 1.2), (back - .5, .4)],
             2.6, m[timber])
        ball("pommel", -6.0, 10.0, 2.0, m["brass"], scale=(1, .9, 1))
        cone("wheel", 0, .6, 2.1, 2.1, m["iron"], v=-1.0, y=-1.5, sides=16)
        cone("barrel", -1, width, 1.3, 1.15, m["blued"], v=-3.9, sides=8)
        cone("muzzle", width - .8, width + .2, 1.5, 1.5, m["iron"], v=-3.9, sides=12)
        chain("trigger", [(-2.0, 1.6, .35), (-2.8, 3.8, .35), (-3.6, 4.6, .28)], m["iron"],
              sides=6)
        return
    if crossbow:
        crossbow_parts(m, kind, width, back, timber)
        return
    # A matchlock of about 1600: a straight club butt, a slim wrist, a fore-stock carrying the
    # octagonal barrel to a hand short of the muzzle. No pistol grip and no trigger guard: a
    # long sear lever under the wrist, the lock plate flush on the side, the serpentine holding
    # the glowing match over the pan.
    outline = [(back, -2.0), (-9, -2.3), (-4.5, -2.9), (width - 5, -2.9), (width - 5, -1.5),
               (4, -1.2), (-1.0, -.4), (-4.5, .9), (-9, 2.6), (back + 2.5, 4.4), (back, 4.8)]
    slab("stock", outline, 2.6, m[timber], bevel=.6)
    rod("butt_plate", (back - .3, -1.9), (back - .3, 4.7), .55, m["brass"], sides=8)
    cone("barrel", -2, width, 1.4, 1.2, m["blued"], v=-3.9, sides=8)
    cone("breech", -2, 1.5, 1.55, 1.5, m["iron"], v=-3.9, sides=8)
    cone("muzzle", width - 1.6, width + .2, 1.35, 1.45, m["iron"], v=-3.9, sides=12)
    ball("sight", width - 1.2, -5.25, .35, m["brass"])
    for k, u in enumerate((6.0, width - 7.0)):
        cone(f"band{k}", u - .35, u + .35, 1.75, 1.75, m["iron"], v=-3.2, sides=12)
    cone("ramrod", 1, width - .5, .38, .38, m["ash"], v=-1.75, sides=6)
    cone("ramrod_tip", width - .5, width + .3, .5, .5, m["horn"], v=-1.75, sides=8)
    box("lock", -7.5, .5, -2.5, -1.1, .35, m["iron"], bevel=.3, y=-1.45)
    chain("serpentine", [(-5.0, -.6, .42), (-5.6, -2.6, .45), (-4.2, -4.6, .42),
                         (-2.2, -5.4, .38)], m["iron"], sides=6)
    chain("match", [(-2.2, -5.4, .32), (-.4, -4.4, .3)], m["horn"], sides=6)
    ball("match_glow", -.3, -4.35, .45, m["ember"])
    ball("pan", .9, -2.7, .75, m["brass"], scale=(1.5, 1, .55), y=-1.15)
    chain("trigger", [(-3.0, .2, .38), (-5.0, 2.2, .36), (-8.5, 3.2, .3)], m["iron"], sides=6)


def crossbow_parts(m, kind, width, back, timber):
    """A crossbow of about 1500: a slim tiller, a steel or horn prod lashed to it, a rolling nut
    and a long trigger lever beneath, and a stirrup to span it with the foot."""
    outline = [(back, -1.6), (-8, -2.4), (width + 1, -2.8), (width + 1, -1.3), (6, -1.0),
               (-3, -.2), (-8, .9), (back + 3, 3.2), (back, 3.6)]
    slab("stock", outline, 2.6, m[timber], bevel=.55)
    bow = width - 9
    tips = (-14.0, 11.0)
    points = []
    for k in range(13):
        t = k / 12
        v = tips[0] + (tips[1] - tips[0]) * t
        bulge = 1 - ((v - (-1.5)) / 12.5) ** 2
        u = bow - 4 + 7.6 * max(0.0, bulge)
        r = .5 + .55 * max(0.0, bulge)
        points.append((u, v, r))
    chain("prod", points, m["steel"] if kind == "crossbow_dark" else m["horn"], sides=10)
    for k, v in enumerate((-2.6, .4)):
        rod(f"binding{k}", (bow + 1.8, v - .5), (bow + 4.6, v + .5), .5, m["leather"], sides=6)
    loop = [(width + 1, -2.6), (width + 3.2, -4.3), (width + 5.4, -3.6), (width + 6.0, -1.2),
            (width + 4.6, 1.0), (width + 2.4, 1.2), (width + 1, -.6)]
    chain("stirrup", [(u, v, .35) for u, v in loop], m["iron"], sides=6)
    cone("nut", 8.4, 10.4, 1.1, 1.1, m["horn"], v=-3.1, sides=12)
    rod("lever", (-1, 1.0), (-14, 3.0), .45, m["iron"], sides=6)
    box("bolt_rail", 1, width, -3.5, -2.8, 1.0, m["horn"], bevel=.2)


BUILDERS = {}
for _kind in SWORDS:
    BUILDERS[_kind] = lambda m, k=_kind: sword(m, k)
BUILDERS.update({
    "spear": lambda m: spear(m, 52.0),
    "pike": lambda m: spear(m, 65.0, pike=True),
    "lance": lance,
    "halberd": halberd,
    "bill": bill,
    "banner": banner_pole,
    "hatchet": lambda m: axe(m, "hatchet"),
    "waraxe": lambda m: axe(m, "waraxe"),
    "mace": lambda m: mace(m, "mace"),
    "grave_mace": lambda m: mace(m, "grave_mace"),
    "club": club,
    "hammer": hammer,
    "pick": pick,
    "baton": baton,
})
for _kind in ("flame_staff", "frost_staff", "life_staff", "curse_staff"):
    BUILDERS[_kind] = lambda m, k=_kind: staff(m, k)
for _kind in LAUNCHERS:
    BUILDERS[_kind] = lambda m, k=_kind: launcher(m, k)


def reach(scene):
    """Half the square picture: the farthest point of the weapon from the grip, so the
    weapon stays inside the picture however build_army turns it."""
    far = 0.0
    depsgraph = bpy.context.evaluated_depsgraph_get()
    for obj in scene.objects:
        if obj.type not in ("MESH", "CURVE"):
            continue
        evaluated = obj.evaluated_get(depsgraph)
        for corner in evaluated.bound_box:
            x, _, z = evaluated.matrix_world @ Vector(corner)
            far = max(far, math.hypot(x, z))
    return math.ceil(far + MARGIN)


def render(scene, path):
    half = reach(scene)
    camera = bpy.data.objects.new("camera", bpy.data.cameras.new("camera"))
    camera.data.type = "ORTHO"
    camera.data.ortho_scale = half * 2
    camera.location = (0, -80, 0)
    camera.rotation_euler = (math.radians(90), 0, 0)
    scene.collection.objects.link(camera)
    scene.camera = camera
    scene.render.resolution_x = scene.render.resolution_y = half * 2 * DENSITY
    scene.render.filepath = str(path)
    bpy.ops.render.render(write_still=True)


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    B.OUT.mkdir(parents=True, exist_ok=True)
    for kind in argv or BUILDERS:
        scene = B.reset()
        scene.cycles.samples = 64
        sky()
        BUILDERS[kind](kit())
        render(scene, B.OUT / f"weapon_{kind}.png")
        print("weapon", kind, flush=True)


if __name__ == "__main__":
    main()
