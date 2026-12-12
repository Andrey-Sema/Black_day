"""Model the soldiers' arms and hands in Blender: sleeves, plate, mail, bare arms and fists.

The arms were flat tapered wedges with an ink outline, in a colour of their own, so the
painted bust's sleeve stopped at a visible seam and a pale blue or tan stick went on from it;
the hands were circles. These are modelled: an upper arm and a forearm for each wardrobe -
slashed and puffed Landsknecht sleeves over a cream lining, a plain sleeve with folds and a
cuff, a quilted sleeve, mail, plate with a couter at the elbow, a leather coat sleeve, a wide
robe sleeve, a muscled bare arm, a skeleton's bones - and a fist that closes round the grip
(bare, gloved, gauntleted, bony).

Cloth and skin are rendered white and listed in a second picture, the dye mask, so
build_army gives each soldier the colour of his own bust's sleeve (sampled at the shoulder)
and his own skin: the arm goes on from the painted sleeve without a seam.

A segment lies along +x from the joint nearer the body (u = 0) to the far one (u = LENGTH),
its lit side up; a fist lies along +x from the wrist (u = -6) to the knuckles, the grip at
the origin.

    blender -b -P tools/art/bake_army_arms.py [-- name ...]
    python3 tools/art/build_army.py

Output: assets/art/units/gear/arm_<part>_<style>.png and arm_<part>_<style>_dye.png
"""
import math
import sys
from pathlib import Path

import bmesh
import bpy

sys.path.insert(0, str(Path(__file__).resolve().parent))
import bake_captain_badges as B  # noqa: E402
import bake_army_weapons as W  # noqa: E402

DENSITY = B.DENSITY
# Segment length in sprite px; build_army stretches it along the real bone (MARGIN beyond
# each joint for the round of the shoulder, the elbow and the cuff).
LENGTH = 14.0
MARGIN = 5.0
HALF_HEIGHT = 8.0
FIST = 7.0  # half the square fist picture


def kit():
    return {
        "dye": dye("dye cloth", rough=.88, bump=.35, scale=1.6),
        "dye_quilt": quilt(),
        "dye_leather": dye("dye leather", rough=.6, bump=.25, scale=3.0),
        "dye_skin": skin(),
        "lining": B.flat("lining", "d9ccb0", rough=.85, sheen=.3, bump=.25, scale=1.4),
        "steel": W.steel("arm steel", "8d9295", rough=.24),
        "edge": W.steel("arm edge", "c9cdcd", rough=.16),
        "mail": mail(),
        "leather": B.flat("strap", "4c3424", rough=.7, bump=.3, scale=5.0),
        "brass": B.flat("brass", "a8843f", rough=.36, metal=.9, bump=.05, scale=4.0),
        "bone": B.flat("bone", "cfc3a0", rough=.7, bump=.25, scale=3.0),
        "glove": B.flat("glove", "5a3f2c", rough=.65, bump=.25, scale=5.0),
    }


def dye(name, rough, bump, scale):
    """White, so build_army can dye it; the relief and the folds carry the material."""
    mat = B.flat(name, "ffffff", rough=rough, sheen=.25, bump=bump, scale=scale)
    mat["dye"] = True
    return mat


def quilt():
    mat = dye("dye quilt", rough=.9, bump=0, scale=1.0)
    nodes, link = mat.node_tree.nodes, mat.node_tree.links.new
    bsdf = nodes["Principled BSDF"]
    coords = nodes.new("ShaderNodeTexCoord")
    turn = nodes.new("ShaderNodeMapping")
    turn.inputs["Rotation"].default_value = (math.radians(45), 0, 0)
    turn.inputs["Scale"].default_value = (.7, .7, .7)
    link(coords.outputs["Object"], turn.inputs["Vector"])
    stitches = nodes.new("ShaderNodeTexBrick")
    stitches.inputs["Mortar Size"].default_value = .06
    stitches.inputs["Scale"].default_value = 1.0
    link(turn.outputs["Vector"], stitches.inputs["Vector"])
    relief = nodes.new("ShaderNodeBump")
    relief.inputs["Strength"].default_value = .6
    link(stitches.outputs["Fac"], relief.inputs["Height"])
    link(relief.outputs["Normal"], bsdf.inputs["Normal"])
    return mat


def skin():
    mat = B.flat("dye skin", "ffffff", rough=.55, bump=.15, scale=5.0)
    bsdf = mat.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Subsurface Weight"].default_value = .15
    bsdf.inputs["Subsurface Radius"].default_value = (1.0, .4, .25)
    bsdf.inputs["Subsurface Scale"].default_value = .4
    mat["dye"] = True
    return mat


def mail():
    """Riveted mail: dull iron in rows of rings. The rows are a wave along the arm, about two
    to a sprite px, dark between rings and bright on their crowns; the rings themselves are
    Voronoi cells that break the light into sparkle. At the battle's zoom this reads as a
    grey, matt, finely striped sleeve instead of a polished tube."""
    mat = W.steel("mail", "6e7376", rough=.62, scratches=0)
    nodes, link = mat.node_tree.nodes, mat.node_tree.links.new
    bsdf = nodes["Principled BSDF"]
    coords = nodes.new("ShaderNodeTexCoord")
    rows = nodes.new("ShaderNodeTexWave")
    rows.wave_type = "BANDS"
    rows.bands_direction = "X"
    rows.inputs["Scale"].default_value = 1.3
    rows.inputs["Distortion"].default_value = 1.5
    rows.inputs["Detail"].default_value = 1.0
    link(coords.outputs["Object"], rows.inputs["Vector"])
    rings = nodes.new("ShaderNodeTexVoronoi")
    rings.inputs["Scale"].default_value = 4.0
    rings.feature = "DISTANCE_TO_EDGE"
    link(coords.outputs["Object"], rings.inputs["Vector"])
    shade = nodes.new("ShaderNodeValToRGB")
    shade.color_ramp.elements[0].position = .25
    shade.color_ramp.elements[0].color = (.06, .065, .07, 1)
    shade.color_ramp.elements[1].position = .8
    shade.color_ramp.elements[1].color = (.36, .37, .38, 1)
    link(rows.outputs["Fac"], shade.inputs["Fac"])
    sparkle = nodes.new("ShaderNodeMixRGB")
    sparkle.blend_type = "MULTIPLY"
    sparkle.inputs[0].default_value = .45
    link(shade.outputs["Color"], sparkle.inputs[1])
    link(rings.outputs["Distance"], sparkle.inputs[2])
    link(sparkle.outputs[0], bsdf.inputs["Base Color"])
    relief = nodes.new("ShaderNodeBump")
    relief.inputs["Strength"].default_value = .9
    link(rows.outputs["Fac"], relief.inputs["Height"])
    link(relief.outputs["Normal"], bsdf.inputs["Normal"])
    return mat


# --- a lofted limb --------------------------------------------------------------------------

def tube(name, profile, mat, sides=20, folds=0.0, fold_count=5, squash=.86, along=None):
    """A limb lofted along +x: profile is [(u, radius)]; folds wrinkle the cloth across its
    length; squash flattens it front to back as an arm is."""
    mesh = bmesh.new()
    rows = []
    for k, (u, radius) in enumerate(profile):
        ring = []
        for s in range(sides):
            a = s * math.tau / sides
            wobble = 1.0
            if folds:
                wobble += folds * math.sin(a * 3 + u * 1.7) * math.sin(u * fold_count * .45 + a)
            if along:
                wobble *= along(u, a)
            r = radius * wobble
            ring.append(mesh.verts.new((u, math.sin(a) * r * squash, math.cos(a) * r)))
        rows.append(ring)
    for k in range(len(rows) - 1):
        for s in range(sides):
            mesh.faces.new((rows[k][s], rows[k][(s + 1) % sides], rows[k + 1][(s + 1) % sides],
                            rows[k + 1][s]))
    for ring in (rows[0], rows[-1]):
        mesh.faces.new(ring)
    bmesh.ops.recalc_face_normals(mesh, faces=mesh.faces)
    data = bpy.data.meshes.new(name)
    mesh.to_mesh(data)
    mesh.free()
    for polygon in data.polygons:
        polygon.use_smooth = True
    obj = bpy.data.objects.new(name, data)
    bpy.context.scene.collection.objects.link(obj)
    obj.data.materials.append(mat)
    sub = obj.modifiers.new("sub", "SUBSURF")
    sub.levels = sub.render_levels = 1
    return obj


def taper(r0, r1, start=-2.0, end=LENGTH + 2.0, steps=12, bulge=0.0, at=.35):
    """Radii from r0 at the near joint to r1 at the far one, rounded closed at both ends, with
    an optional muscle or puff bulge centred at [at] along the bone."""
    out = []
    for k in range(steps + 1):
        t = k / steps
        u = start + (end - start) * t
        f = min(1.0, max(0.0, (u - 0.0) / LENGTH))
        r = r0 + (r1 - r0) * f
        r *= 1 + bulge * math.exp(-((f - at) / .25) ** 2)
        cap = min(1.0, (u - start) / 2.2, (end - u) / 2.2)
        out.append((u, max(.05, r * math.sqrt(max(0.0, cap * (2 - cap))))))
    return out


def band(name, u, radius, width, mat, squash=.86):
    return tube(name, [(u - width / 2, radius * .9), (u - width / 2 + .2, radius),
                       (u + width / 2 - .2, radius), (u + width / 2, radius * .9)], mat,
                squash=squash)


# --- upper arms -----------------------------------------------------------------------------

def upper(m, style):
    if style == "sleeve":
        tube("sleeve", taper(5.0, 3.4, bulge=.08), m["dye"], folds=.05)
    elif style == "puff":
        # Panels of the slashed sleeve puff out over the lining, three swellings down the arm.
        tube("lining", taper(4.7, 3.2), m["lining"])

        def slashed(u, a):
            puffs = 1 + .16 * abs(math.sin(u * math.pi / 5.2 + .6))
            # Seven slashes: the panels part and the lining shows between them.
            open_ = min(1.0, max(0.0, (math.cos(a * 6) + .25) / .3))
            return puffs * (.78 + .22 * open_)

        panels = tube("panels", taper(5.2, 3.6), m["dye"], sides=96, along=slashed)
        panels.modifiers.clear()  # keep the slashes crisp
        band("cuff", LENGTH - .5, 3.7, 1.6, m["dye"])
    elif style == "quilt":
        tube("quilt", taper(5.3, 3.6, bulge=.06), m["dye_quilt"], folds=.03)
    elif style == "leather":
        tube("coat", taper(5.1, 3.5, bulge=.05), m["dye_leather"], folds=.04)
        band("seam", 6.0, 4.5, .5, m["dye_leather"])
    elif style == "robe":
        tube("robe", taper(5.4, 4.6), m["dye"], folds=.09, fold_count=7)
    elif style == "mail":
        tube("mail", taper(5.0, 3.6, bulge=.06), m["mail"], folds=.05, fold_count=7)
        band("hem", LENGTH - .6, 3.9, 1.0, m["mail"])
    elif style == "plate":
        tube("arming", taper(4.6, 3.2), m["dye"], folds=.04)
        tube("rerebrace", taper(4.9, 3.6, start=3.0, end=LENGTH - 2.0, bulge=.05), m["steel"],
             squash=.9)
        for k, u in enumerate((5.0, 8.0)):
            band(f"lame{k}", u, 4.85 - k * .4, .5, m["edge"], squash=.9)
        # The pauldron's lowest lame over the shoulder, where the bust's plate ends.
        B.ball("pauldron", (.2, 0, .8), 5.4, m["steel"], scale=(1.0, .92, .8))
        band("pauldron_rim", 3.0, 5.0, .45, m["edge"], squash=.92)
    elif style == "skin":
        tube("arm", taper(5.2, 3.5, bulge=.16, at=.45), m["dye_skin"], sides=24)
    elif style == "bone":
        tube("humerus", taper(1.4, 1.1, start=-.5, end=LENGTH + .5, bulge=-.15, at=.5),
             m["bone"], sides=12)
        for u, r in ((-.4, 2.4), (LENGTH + .2, 2.0)):
            B.ball(f"head{u}", (u, 0, 0), r, m["bone"], scale=(.9, .8, 1))
    else:
        raise ValueError(style)


# --- forearms -------------------------------------------------------------------------------

def fore(m, style):
    if style == "sleeve":
        tube("sleeve", taper(3.6, 2.5, bulge=.05, at=.25), m["dye"], folds=.05)
        band("cuff", LENGTH - .3, 2.85, 1.8, m["dye"])
    elif style == "bracer":
        tube("sleeve", taper(3.6, 2.5, bulge=.05, at=.25), m["dye"], folds=.05)
        tube("bracer", taper(3.0, 2.7, start=6.0, end=LENGTH + .5), m["leather"], squash=.9)
        for k, u in enumerate((8.0, 10.5, 13.0)):
            band(f"lace{k}", u, 2.95 - k * .08, .35, m["brass"], squash=.9)
    elif style == "robe":
        # A wide hanging sleeve: it opens toward the wrist.
        tube("robe", taper(3.9, 4.8, end=LENGTH + 2.5), m["dye"], folds=.1, fold_count=6)
    elif style == "mail":
        tube("mail", taper(3.6, 2.6), m["mail"], folds=.05, fold_count=7)
    elif style == "vambrace":
        tube("arming", taper(3.4, 2.4), m["dye"])
        tube("vambrace", taper(3.5, 2.7, start=1.5, end=LENGTH + 1.0, bulge=.04, at=.3),
             m["steel"], squash=.9)
        band("rim", LENGTH + .5, 2.85, .5, m["edge"], squash=.9)
        # The couter: a cup over the elbow with a fan-shaped wing on the outside.
        B.ball("couter", (-.4, 0, 0), 3.9, m["steel"], scale=(1, .9, 1))
        W.blade("wing", [(-3.0, -1.0, 1.0, .5), (-.5, -4.6, 4.6, .7), (1.6, -3.0, 3.0, .5)],
                {"steel": m["steel"], "edge": m["edge"]}, tilt=0).location = (0, -3.0, 0)
    elif style == "skin":
        tube("arm", taper(3.8, 2.4, bulge=.12, at=.22), m["dye_skin"], sides=24)
    elif style == "skin_bracer":
        tube("arm", taper(3.8, 2.4, bulge=.12, at=.22), m["dye_skin"], sides=24)
        tube("bracer", taper(3.1, 2.7, start=6.0, end=LENGTH + .3), m["leather"], squash=.9)
        for k, u in enumerate((8.5, 12.0)):
            B.ball(f"stud{k}", (u, -2.6, .6), .55, m["steel"])
    elif style == "bone":
        for k, (dz, r) in enumerate(((.7, .8), (-.7, .95))):
            tube(f"bone{k}", [(u, r) for u in (-.5, LENGTH * .5, LENGTH + .5)], m["bone"],
                 sides=10).location = (0, 0, dz)
        B.ball("elbow", (-.3, 0, 0), 1.9, m["bone"])
    else:
        raise ValueError(style)


# --- fists ----------------------------------------------------------------------------------

def fist(m, style):
    """A fist round the grip at the origin, the wrist toward -x, the thumb on top."""
    flesh = {"bare": m["dye_skin"], "glove": m["glove"], "gauntlet": m["steel"],
             "bone": m["bone"]}[style]
    if style == "bone":
        B.ball("carpals", (-3.4, 0, 0), 1.6, flesh, scale=(1.2, .9, 1))
        for k in range(4):
            v = -1.6 + k * 1.1
            W.chain(f"finger{k}", [(-2.4, v, .45), (.6, v * .8, .5), (2.2, v * .6 + .6, .45),
                                   (1.2, v * .5 + 1.8, .35)], flesh, sides=6)
        W.chain("thumb", [(-2.4, -1.4, .5), (-.4, -2.6, .45), (1.2, -2.4, .35)], flesh, sides=6)
        return
    if style != "gauntlet":
        tube("wrist", [(-6.5, 1.9), (-4.0, 2.1), (-2.6, 2.4)], flesh, sides=16)
    # The back of the hand, then four curled fingers stepping down from the index.
    palm = B.ball("palm", (-1.2, 0, 0), 2.9, flesh, scale=(1.05, .85, 1.0))
    palm.rotation_euler = (0, .2, 0)
    for k in range(4):
        z = 1.5 - k * 1.05
        B.ball(f"knuckle{k}", (1.6, -.2, z), 1.05, flesh, scale=(1.2, 1.1, .9))
        B.ball(f"finger{k}", (1.0, -1.2, z - .3), .95, flesh, scale=(1.1, 1.0, .9))
    W.chain("thumb", [(-1.8, -1.8, .95), (.0, -2.7, .85), (1.4, -2.2, .7)], flesh, sides=12)
    if style == "gauntlet":
        tube("cuff", [(-6.8, 2.6), (-4.5, 2.9), (-2.4, 3.1), (-2.0, 2.9)], m["steel"], sides=16)
        band("cuff_rim", -6.6, 2.7, .4, m["edge"])
        for k in range(3):
            band(f"plate{k}", -1.6 + k * 1.1, 2.9 - k * .25, .5, m["edge"])
    elif style == "glove":
        tube("gauntlet_cuff", [(-6.8, 2.5), (-5.0, 2.6), (-3.0, 2.35)], m["glove"], sides=16)


# --- render ---------------------------------------------------------------------------------

def light(scene):
    W.sky()
    bpy.context.scene.world.node_tree.nodes["Background"].inputs["Strength"].default_value = .7


def render_pair(scene, path, left, right, half):
    camera = bpy.data.objects.new("camera", bpy.data.cameras.new("camera"))
    camera.data.type = "ORTHO"
    width = right - left
    camera.data.ortho_scale = max(width, half * 2)
    if width < half * 2:
        camera.data.sensor_fit = "VERTICAL"
    camera.location = ((left + right) / 2, -80, 0)
    camera.rotation_euler = (math.radians(90), 0, 0)
    scene.collection.objects.link(camera)
    scene.camera = camera
    scene.render.resolution_x = round(width * DENSITY)
    scene.render.resolution_y = round(half * 2 * DENSITY)
    scene.render.filepath = str(path)
    bpy.ops.render.render(write_still=True)
    # The dye mask: what build_army colours (cloth and skin) white, the rest black.
    white = bpy.data.materials.new("mask white")
    black = bpy.data.materials.new("mask black")
    for mat, value in ((white, 1.0), (black, 0.0)):
        mat.use_nodes = True
        nodes = mat.node_tree.nodes
        nodes.remove(nodes["Principled BSDF"])
        glow = nodes.new("ShaderNodeEmission")
        glow.inputs["Color"].default_value = (value, value, value, 1)
        mat.node_tree.links.new(glow.outputs[0], nodes["Material Output"].inputs[0])
    for obj in scene.objects:
        if obj.type == "MESH":
            for slot in obj.material_slots:
                slot.material = white if slot.material and slot.material.get("dye") else black
    scene.cycles.samples = 8
    scene.render.filepath = str(path).replace(".png", "_dye.png")
    bpy.ops.render.render(write_still=True)


UPPERS = ("sleeve", "puff", "quilt", "leather", "robe", "mail", "plate", "skin", "bone")
FORES = ("sleeve", "bracer", "robe", "mail", "vambrace", "skin", "skin_bracer", "bone")
FISTS = ("bare", "glove", "gauntlet", "bone")


def jobs():
    for style in UPPERS:
        yield f"upper_{style}", lambda m, s=style: upper(m, s), "segment"
    for style in FORES:
        yield f"fore_{style}", lambda m, s=style: fore(m, s), "segment"
    for style in FISTS:
        yield f"fist_{style}", lambda m, s=style: fist(m, s), "fist"


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    B.OUT.mkdir(parents=True, exist_ok=True)
    for name, build, kind in jobs():
        if argv and name not in argv:
            continue
        scene = B.reset()
        scene.cycles.samples = 64
        light(scene)
        build(kit())
        path = B.OUT / f"arm_{name}.png"
        if kind == "segment":
            render_pair(scene, path, -MARGIN, LENGTH + MARGIN, HALF_HEIGHT)
        else:
            render_pair(scene, path, -FIST, FIST, FIST)
        print("arm", name, flush=True)


if __name__ == "__main__":
    main()
