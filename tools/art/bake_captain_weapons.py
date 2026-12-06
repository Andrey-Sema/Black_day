"""Model the enemy captains' weapons in Blender: sword, sabre, cleaver, estoc, greatblade,
club, war axe and grave mace.

The army's weapons are flat polygons (build_army.weapon). Captains now carry modelled ones -
forged steel with a bright edge and a fuller, a leather-wrapped grip, brass guards, oak hafts
with the CC0 log scan - so an officer reads apart from his men by his kit as well as by his
badge. Rank and file keep the drawn weapons.

Each weapon lies along +x from the grip (the hand) at the centre of a square picture, the
edge up (build_army's v < 0); build_army.painted_weapon turns the picture by the pose's angle
around the grip. Same light as the badges and the painted busts.

    blender -b -P tools/art/bake_captain_weapons.py
    python3 tools/art/build_army.py <the fifteen captains>

Output: assets/art/units/gear/weapon_<kind>.png
"""
import math
import sys
from pathlib import Path

import bpy

sys.path.insert(0, str(Path(__file__).resolve().parent))
import bake_captain_badges as B  # noqa: E402
from bd import paint  # noqa: E402

# Half the square picture around the grip (sprite px); build_army.WEAPON_REACH mirrors it.
REACH = 52.0
STEEL = "a7adb0"
STEEL_DARK = "6f7a7c"
VERDIGRIS = "6f8a86"
LEATHER = "5a3c2a"
BRASS = "b89048"


def kit():
    return {
        "steel": B.flat("steel", STEEL, rough=.28, metal=.95, bump=.06, scale=6.0),
        "steel_dark": B.flat("steel dark", STEEL_DARK, rough=.45, metal=.85, bump=.1, scale=6.0),
        "edge": B.flat("edge", "dfe3e0", rough=.25, metal=.9),
        "verdigris": B.flat("verdigris", VERDIGRIS, rough=.5, metal=.7, bump=.3, scale=5.0),
        "leather": B.flat("leather", LEATHER, rough=.8, bump=.4, scale=8.0),
        "brass": B.flat("brass", BRASS, rough=.35, metal=.85, bump=.05, scale=4.0),
        "wood": paint.material("haft oak", paint.PALETTE["oak"], vary=0, grain=(3.0, .3, .3),
                               cavity=.4, wear=.35, scan="logs", scan_size=6.0),
        "club": paint.material("club oak", paint.PALETTE["log"], vary=0, grain=(3.0, .5, .5),
                               cavity=.6, wear=.3, scan="logs", scan_size=8.0),
    }


def reflections():
    """Sky and ground for the steel to mirror, unseen by the camera: a bright sky over the
    north-west and a dark earth below, so a tilted blade shows a light and a dark facet."""
    for name, z, colour, strength in (("sky", 60.0, (0.85, 0.88, 0.95), 0.75),
                                      ("earth", -60.0, (0.16, 0.12, 0.09), 1.0)):
        bpy.ops.mesh.primitive_plane_add(size=400, location=(-30, -40, z))
        plane = bpy.context.active_object
        plane.name = name
        plane.visible_camera = False
        plane.visible_shadow = False
        mat = bpy.data.materials.new(name)
        mat.use_nodes = True
        nodes = mat.node_tree.nodes
        nodes.remove(nodes["Principled BSDF"])
        glow = nodes.new("ShaderNodeEmission")
        glow.inputs["Color"].default_value = (*colour, 1)
        glow.inputs["Strength"].default_value = strength
        mat.node_tree.links.new(glow.outputs[0], nodes["Material Output"].inputs[0])
        plane.data.materials.append(mat)


def blade(name, outline, thick, mat, tilt=-0.42):
    """A flat blade from its outline (u, v) in sprite px: a prism thick in depth, bevelled,
    turned a little about its length so the flat catches the sky."""
    verts = [(u, -thick / 2, -v) for u, v in outline] + [(u, thick / 2, -v) for u, v in outline]
    n = len(outline)
    faces = [tuple(range(n)), tuple(range(2 * n - 1, n - 1, -1))]
    faces += [(i, (i + 1) % n, n + (i + 1) % n, n + i) for i in range(n)]
    obj = B.mesh(name, verts, faces, mat, smooth=False)
    bevel = obj.modifiers.new("bevel", "BEVEL")
    bevel.width = min(.6, thick * .45)
    bevel.segments = 2
    obj.rotation_euler = (tilt, 0, 0)
    return obj


def grip(back, front, radius, m):
    B.rod("grip", (back, 0), (front, 0), radius, m["leather"])
    for k in range(int((front - back) / 2.2)):
        u = back + 1.1 + k * 2.2
        B.rod(f"wrap{k}", (u - .4, -radius), (u + .4, radius), .35, m["leather"], sides=6)


def sword_like(m, kind):
    length = {"sword": 31, "sabre": 31, "cleaver": 27, "estoc": 38, "greatblade": 49}[kind]
    width = {"sword": 3.6, "sabre": 3.6, "cleaver": 7.0, "estoc": 2.6, "greatblade": 4.8}[kind]
    back = -12.0 if kind == "greatblade" else -7.0
    grip(back, 3.5, 1.7, m)
    B.ball("pommel", (back - 1.2, 0, 0), 2.1, m["brass"])
    guard = 9.0 if kind == "greatblade" else 6.5
    B.rod("guard", (4.0, -guard), (4.0, guard), 1.2, m["brass"])
    for end in (-guard, guard):
        B.ball(f"quillon{end}", (4.0, 0, -end), 1.5, m["brass"])
    if kind == "estoc":
        B.ball("knuckle", (2.0, 0, -3.0), 2.6, m["brass"], scale=(1, .4, 1))
    if kind == "sabre":
        outline = [(5, -width)] + [
            (5 + (length - 5) * t, -width + 1.0 - 6.0 * t * t) for t in (.3, .6, .85, 1.0)
        ] + [(length - 6, width - 2.5 - 3.0), (19, width - 1.2), (5, width)]
    elif kind == "cleaver":
        outline = [(5, -width * .55), (length - 3, -width), (length, -width + 1),
                   (length, width - 1.5), (5, width * .55)]
    else:
        outline = [(5, -width), (length - 9, -width), (length, 0), (length - 9, width),
                   (5, width)]
    blade("blade", outline, 1.6, m["steel"])
    if kind in ("sword", "greatblade", "estoc"):
        B.rod("fuller", (7, 0), (length - 11, 0), .55, m["steel_dark"], sides=6)
    edge = [(5.5, -width + .2), (length - 9.5, -width + .2)]
    if kind == "sabre":
        edge = [(6, -width + .4), (length * .85, -width - 3.0)]
    B.rod("edge", (edge[0][0], -edge[0][1]), (edge[1][0], -edge[1][1]), .45, m["edge"], sides=6)


def hafted(m, kind):
    length = {"club": 23, "waraxe": 35, "grave_mace": 39}[kind]
    back = -13.0 if kind == "club" else -10.0
    B.rod("haft", (back, 0), (length, 0), 1.5 if kind != "club" else 1.9,
          m["wood"] if kind != "club" else m["club"])
    B.ball("butt", (back, 0, 0), 1.8, m["brass"] if kind != "club" else m["club"])
    grip(back + 1.0, back + 9.0, 1.8, m)
    if kind == "club":
        # A knotted oak head bound with an iron band.
        for k, (u, r) in enumerate(((length - 5, 4.0), (length + 1, 5.6), (length + 6, 5.0))):
            B.ball(f"knot{k}", (u, 0, .6 * (k - 1)), r, m["club"], scale=(1.2, .8, 1))
        B.rod("band", (length - 8, -4.4), (length - 8, 4.4), 1.0, m["steel_dark"], sides=8)
        for k in range(5):
            a = k * 1.2
            B.ball(f"stud{k}", (length + math.cos(a) * 4.0, -3.0, math.sin(a) * 4.5), .9,
                   m["steel"])
        return
    if kind == "waraxe":
        depth = 11.0
        outline = [(length - 7, 0), (length - 12, -depth), (length - 3, -depth - 2.5),
                   (length + 7, -depth), (length + 5, -2), (length, 2.5)]
        blade("axe", outline, 2.0, m["steel"])
        B.rod("edge", (length - 11.5, depth - .3), (length + 6.5, depth - .2), .55,
              m["edge"], sides=6)
        blade("spike", [(length - 2, 1.5), (length + 3, 6.5), (length + 2, 1.0)], 1.6,
              m["steel_dark"])
        B.rod("collar", (length - 8, -2.2), (length - 8, 2.2), 1.2, m["brass"], sides=8)
        return
    # The grave mace: a flanged head of green-black bronze on an iron-shod haft.
    radius = 8.0
    head = length + .5
    B.ball("head", (head, 0, 0), 4.2, m["verdigris"], scale=(1.6, 1, 1))
    for k in range(6):
        a = k * math.tau / 6
        outline = [(head - 6, 0), (head - 3, radius * .9), (head + 5, radius),
                   (head + 7, 0)]
        flange = blade(f"flange{k}", outline, 1.4, m["verdigris"], tilt=0.0)
        flange.rotation_euler = (a, 0, 0)
    B.ball("crown", (head + 7.5, 0, 0), 1.8, m["steel_dark"])


def render(scene, path):
    camera = bpy.data.objects.new("camera", bpy.data.cameras.new("camera"))
    camera.data.type = "ORTHO"
    camera.data.ortho_scale = REACH * 2
    camera.location = (0, -80, 0)
    camera.rotation_euler = (math.radians(90), 0, 0)
    scene.collection.objects.link(camera)
    scene.camera = camera
    scene.render.resolution_x = scene.render.resolution_y = round(REACH * 2 * B.DENSITY)
    scene.render.filepath = str(path)
    bpy.ops.render.render(write_still=True)


KINDS = ("sword", "sabre", "cleaver", "estoc", "greatblade", "club", "waraxe", "grave_mace")


def main():
    B.OUT.mkdir(parents=True, exist_ok=True)
    for kind in KINDS:
        scene = B.reset()
        reflections()
        if kind in ("club", "waraxe", "grave_mace"):
            hafted(kit(), kind)
        else:
            sword_like(kit(), kind)
        render(scene, B.OUT / f"weapon_{kind}.png")
        print(kind, flush=True)


if __name__ == "__main__":
    main()
