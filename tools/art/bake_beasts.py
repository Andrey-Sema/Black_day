"""The animals of the countryside (kit sheet "animals"): sheep, cow, horse, goat, pig, dog, deer
and hens, each standing, grazing in two moments and running in two strides, modelled as one
smooth body (limbs and trunk fused, then softened) with wool, manes, horns and markings.

    for each kind:  <blender python> tools/art/bake_beasts.py --raw=DIR --only=KIND
    python3 tools/art/bake_beasts.py --pack=DIR [--preview=/tmp/b.png]
    python3 tools/art/pack_environment_atlas.py

Camera, light and grade are the houses' (bake_homesteads.py). Animals face east, the
`_w` cells face west (never mirrored: light and shadow come from the west). Units are field px.
"""
import json
import math
import sys
from pathlib import Path

ART = Path(__file__).resolve().parent
sys.path.insert(0, str(ART))
import bake_homesteads as BHS  # noqa: E402  (options, palette and packing are shared)

CELL_W, CELL_H, FOOT = 80, 50, 12
POSES = ["stand", "graze_a", "graze_b", "run_a", "run_b"]
SCALE = 3
DENSITY = 6

# length and height of the trunk, radii (rump, belly, chest), leg radii, neck length and
# radius, head length and radius, colours: coat, legs, muzzle.
KINDS = {
    "sheep": dict(l=9.5, h=8.2, r=(3.9, 4.5, 4.0), leg=(1.0, .62), neck=(3.4, 1.9), head=(3.8, 1.55),
                  coat="wool", limb="sheep_face", face="sheep_face"),
    "cow": dict(l=18.0, h=13.6, r=(5.4, 6.4, 5.8), leg=(2.2, 1.05), neck=(7.0, 3.1), head=(6.6, 2.3),
                coat="cow", limb="cow", face="cow"),
    "horse": dict(l=15.5, h=16.0, r=(5.0, 4.9, 5.2), leg=(2.1, .85), neck=(10.0, 2.9),
                  head=(7.2, 2.0), coat="bay", limb="bay_dark", face="bay"),
    "goat": dict(l=9.0, h=8.8, r=(2.7, 3.1, 2.8), leg=(.9, .5), neck=(4.6, 1.3), head=(3.6, 1.15),
                 coat="goat", limb="goat_dark", face="goat"),
    "pig": dict(l=11.5, h=6.6, r=(4.0, 4.5, 4.0), leg=(1.35, .8), neck=(2.4, 3.1), head=(4.6, 2.3),
                coat="pig", limb="pig", face="pig"),
    "dog": dict(l=7.6, h=6.6, r=(1.6, 1.75, 2.0), leg=(.8, .45), neck=(3.2, 1.15), head=(3.6, 1.15),
                coat="dog", limb="dog", face="dog"),
    "deer": dict(l=11.5, h=13.4, r=(3.2, 3.0, 3.4), leg=(1.35, .5), neck=(7.6, 1.45), head=(4.4, 1.2),
                 coat="deer", limb="deer", face="deer"),
}


def _materials():
    from bd import paint
    M = BHS.materials()

    def fur(name, colour, **k):
        return paint.material(name, colour, **{**dict(vary=0, mottle=(.78, 1.12), mottle_scale=.35,
                              cavity=.45, cavity_reach=1.5, wear=.1, bump=.35, soft=True), **k})
    M["wool"] = fur("wool", "d8cfb8", bump=1.0, cavity=.7)
    M["sheep_face"] = fur("sheep face", "4a4038")
    M["bay"] = fur("bay", "7a4a2c", rough=.6)
    M["bay_dark"] = fur("bay dark", "4a2f20", rough=.6)
    M["mane"] = fur("mane", "2c211b", bump=.8)
    M["goat"] = fur("goat", "c9bda3", bump=.7)
    M["goat_dark"] = fur("goat dark", "6b5a48")
    M["pig"] = fur("pig", "c99482", rough=.6)
    M["dog"] = fur("dog", "6f5138")
    M["deer"] = fur("deer", "8f6238")
    M["pale"] = fur("pale", "ddd0b2")
    M["hoof"] = fur("hoof", "2e2823")
    M["horn"] = fur("horn", "b8a888")
    M["cow"] = fur("cow", "8a5231")
    _patches(M["cow"], "e6dcc8", .5, .17)
    _patches(M["dog"], "d9cdb4", .6, .3)
    return M


def _patches(mat, colour, level, scale):
    """White markings with a crisp, wandering edge."""
    from bd import paint
    nt = mat.node_tree
    bsdf = nt.nodes.get("Principled BSDF")
    link = bsdf.inputs["Base Color"].links[0]
    noise = nt.nodes.new("ShaderNodeTexNoise")
    noise.inputs["Scale"].default_value = scale
    noise.inputs["Detail"].default_value = 1.0
    where = nt.nodes.new("ShaderNodeTexCoord")  # the animal's own: every pose has the same spots
    nt.links.new(where.outputs["Object"], noise.inputs["Vector"])
    step = nt.nodes.new("ShaderNodeMapRange")
    step.inputs["From Min"].default_value = level
    step.inputs["From Max"].default_value = level + .03
    nt.links.new(noise.outputs["Fac"], step.inputs["Value"])
    mix = nt.nodes.new("ShaderNodeMixRGB")
    mix.inputs[2].default_value = (*paint.linear(colour), 1)
    nt.links.new(step.outputs["Result"], mix.inputs[0])
    nt.links.new(link.from_socket, mix.inputs[1])
    nt.links.new(mix.outputs[0], bsdf.inputs["Base Color"])


class Flesh:
    """Limbs and trunk of one colour, fused into a smooth skin."""

    west = False  # the animal is built facing east; this turns the whole of it

    def __init__(self, mat, offset, collection, detail=.34, smooth=5):
        import bmesh
        self.bm = bmesh.new()
        self.mat, self.offset, self.collection = mat, offset, collection
        self.detail, self.smooth = detail, smooth

    def ball(self, at, r, squash=(1, 1, 1)):
        import bmesh
        from mathutils import Matrix
        move = Matrix.Translation(at) @ Matrix.Diagonal((*squash, 1))
        bmesh.ops.create_icosphere(self.bm, subdivisions=3, radius=r, matrix=move)

    def limb(self, a, ra, c, rc):
        import bmesh
        from mathutils import Matrix, Vector
        a, c = Vector(a), Vector(c)
        d = c - a
        turn = d.to_track_quat('Z', 'Y').to_matrix().to_4x4()
        bmesh.ops.create_cone(self.bm, cap_ends=True, segments=14, radius1=ra, radius2=rc,
                              depth=d.length, matrix=Matrix.Translation((a + c) / 2) @ turn)
        self.ball(a, ra)
        self.ball(c, rc)

    def chain(self, points):
        for (a, ra), (c, rc) in zip(points, points[1:]):
            self.limb(a, ra, c, rc)

    def finish(self, curls=0.0):
        import bmesh
        import bpy
        mesh = bpy.data.meshes.new(self.mat.name)
        if self.west:
            for v in self.bm.verts:
                v.co.x = -v.co.x
            bmesh.ops.reverse_faces(self.bm, faces=self.bm.faces)
        self.bm.to_mesh(mesh)
        self.bm.free()
        obj = bpy.data.objects.new(self.mat.name, mesh)
        obj.location = self.offset
        mesh.materials.append(self.mat)
        self.collection.objects.link(obj)
        fuse = obj.modifiers.new("fuse", 'REMESH')
        fuse.mode, fuse.voxel_size, fuse.use_smooth_shade = 'VOXEL', self.detail, True
        soft = obj.modifiers.new("soft", 'SMOOTH')
        soft.factor, soft.iterations = .5, self.smooth
        if curls:
            texture = bpy.data.textures.new("curls", 'VORONOI')
            texture.noise_scale = 1.5
            rough = obj.modifiers.new("curls", 'DISPLACE')
            rough.texture, rough.strength, rough.mid_level = texture, -curls, .3
            rough.texture_coords = 'GLOBAL'


def leg(coat, flesh, hoof, top, r, swing, bend, h, side, forward):
    """Hip or shoulder to hoof: `swing` radians forward, `bend` at the knee."""
    x, y, z = top
    upper, lower = h * .5, h * .5
    knee = (x + math.sin(swing) * upper, y + side * .1, z - math.cos(swing) * upper)
    low = swing - bend if forward else swing + bend
    foot = (knee[0] + math.sin(low) * lower, y + side * .1, knee[2] - math.cos(low) * lower)
    if abs(swing) < .3 and foot[2] != 0:  # standing: the hoof on the ground
        foot = (foot[0], foot[1], 0.0)
        if not forward:  # the hock stands back
            knee = (knee[0] - h * .09, knee[1], knee[2])
    thigh = tuple(a + (c - a) * .45 for a, c in zip((x, y, z), knee))
    full = 1.75 if not forward else 1.45
    shin = tuple(a + (c - a) * .6 for a, c in zip(thigh, knee))
    coat.chain([((x, y, z), r[0] * full), (thigh, r[0] * full * .72), (shin, r[1] * 1.45)])
    flesh.chain([(shin, r[1] * 1.4), (knee, r[1] * 1.3), (tuple(a + (c - a) * .4 for a, c in zip(knee, foot)), r[1] * .92),
                 (foot, r[1])])
    hoof.limb((foot[0], foot[1], foot[2] + r[1] * .9), r[1] * 1.12,
              (foot[0] + r[1] * .25, foot[1], foot[2] + r[1] * .2), r[1] * 1.3)


def beast(kind, pose, M, offset, home):
    k = KINDS[kind]
    running = pose.startswith("run")
    coat = Flesh(M[k["coat"]], offset, home, smooth=4 if kind == "sheep" else 6)
    limbs = coat if k["limb"] == k["coat"] else Flesh(M[k["limb"]], offset, home, .26, 3)
    face = limbs if k["face"] == k["limb"] else coat
    hoof = Flesh(M["hoof"], offset, home, .2, 1)
    trim = Flesh(M["mane"], offset, home, .24, 2)
    l, h, (rump, belly, chest) = k["l"], k["h"], k["r"]
    lift = {"run_a": 1.6, "run_b": .4}.get(pose, 0.0) * h / 13.0
    top = h + lift
    # the trunk
    coat.chain([((-l * .46, 0, top + rump * .1), rump * .94), ((-l * .22, 0, top), belly * .9),
                ((l * .08, 0, top - belly * .1), belly), ((l * .4, 0, top - .1), chest * .97)])
    if kind in ("horse", "cow", "deer"):
        coat.ball((-l * .5, 0, top + rump * .12), rump * .98)
        coat.ball((l * .36, 0, top + chest * .28), chest * .82)
    # the legs
    r = k["leg"]
    spread = min(rump, chest) * .52
    swings = {"stand": (.05, .02, -.03, .06), "graze_a": (.16, -.12, -.03, .06),
              "graze_b": (.2, -.02, -.08, .1), "run_a": (-.55, -.3, .62, .4),
              "run_b": (.95, .72, -.85, -.62)}[pose]
    bends = (1.15, .9, .75, .5) if pose == "run_a" else (.12, .25, .5, .35) \
        if pose == "run_b" else (0, 0, .1, .1)
    for i, (x, side, forward) in enumerate(((l * .4, -1, True), (l * .37, 1, True),
                                            (-l * .47, -1, False), (-l * .5, 1, False))):
        length = top - r[1] * .3 if not running else h * .93
        leg(coat, limbs, hoof, (x, side * spread, top - r[0] * .4), r, swings[i], bends[i],
            length - r[0] * .4, side, forward)
    # neck and head
    n, nr = k["neck"]
    hl, hr = k["head"]
    base = (l * .46, 0, top + chest * .42)
    if pose.startswith("graze"):
        ahead = .3 if pose == "graze_b" else 0.0
        reach = math.hypot(n, 0)
        drop = min(base[2] - hr * 1.5 - (1.1 if pose == "graze_b" else .2), reach * .98)
        crown = (base[0] + math.sqrt(max(reach ** 2 - drop ** 2, 1.5)) + ahead + 1.0, 0,
                 max(base[2] - drop, hr * 1.6 + hl * .35))
        nose = (crown[0] + hl * .55, 0, max(crown[2] - hl * .8, hr * .6))
    else:
        rise = .95 if kind in ("horse", "deer", "goat", "dog") else .35
        if running:
            rise *= .72
        crown = (base[0] + math.cos(rise) * n, 0, base[2] + math.sin(rise) * n)
        nose = (crown[0] + hl * .86, 0, crown[2] - hl * (.52 if kind != "pig" else .3))
    mid = tuple((a + c) / 2 for a, c in zip(base, crown))
    arch = nr * (.35 if kind in ("horse", "cow") else .1)
    coat.chain([((base[0] - nr * .8, 0, base[2] - nr * .8), nr * 1.6),
                ((mid[0], 0, mid[2] + arch), nr * 1.1), (crown, max(nr * .66, hr * .8))])
    face.chain([(crown, hr), (tuple(a + (c - a) * .45 for a, c in zip(crown, nose)), hr * .82),
                (nose, hr * (.62 if kind != "pig" else .72))])
    # ears, eyes
    for side in (-1, 1):
        ear = (crown[0] - hr * .3, side * hr * .8, crown[2] + hr * .7)
        size = {"pig": 1.0, "cow": .9, "deer": .95}.get(kind, .62) * hr
        out = .9 if kind in ("cow", "sheep", "deer", "pig") else .35
        tip = (ear[0] - size * .3 + (size if kind == "pig" else 0), ear[1] + side * size * out * 1.6,
               ear[2] + size * (1.2 if out < .5 else .35))
        face.limb(ear, hr * .32, tip, hr * .14)
        hoof.ball((crown[0] + hl * .22, side * hr * .74, crown[2] - hl * .02), hr * .17)
    hoof.ball((nose[0] + hr * .4, -hr * .15, nose[2] + hr * .1), hr * .2)
    # what makes each its own
    tail = (-l / 2 - rump * .86, 0, top + rump * .35)
    sway = {"graze_b": 1.6, "run_a": -2.6, "run_b": -3.4}.get(pose, 0.0)
    if kind == "horse":
        for q in range(7):
            t = q / 6
            at = tuple(a + (c - a) * t for a, c in zip(base, crown))
            up = .55 if pose.startswith("graze") else .8
            trim.limb((at[0] - nr * .55, -.6, at[2] + nr * up), 1.0,
                      (at[0] - nr * .3, -nr * .95, at[2] - nr * .2), .7)
        trim.ball((crown[0] + .8, -.3, crown[2] + hr * .9), .9)
        trim.chain([(tail, .9), ((tail[0] - 1.3 + sway * .5, 0, tail[2] - 3.4), 1.3),
                    ((tail[0] - 1.6 + sway, 0, tail[2] - (7.0 if not running else 3.0)), 1.15),
                    ((tail[0] - 1.4 + sway * 1.2, 0, tail[2] - (10.5 if not running else 3.8)), .5)])
    elif kind == "cow":
        for side in (-1, 1):
            horn = Flesh(M["horn"], offset, home, .2, 1)
            horn.chain([((crown[0], side * hr * .7, crown[2] + hr * .7), .55),
                        ((crown[0] + .5, side * hr * 1.7, crown[2] + hr * 1.3), .45),
                        ((crown[0] + 1.4, side * hr * 1.8, crown[2] + hr * 2.0), .25)])
            horn.finish()
        coat.chain([(tail, .5), ((tail[0] - .8 + sway * .4, 0, tail[2] - 5.5), .4)])
        trim.ball((tail[0] - .8 + sway * .6, 0, tail[2] - 6.6), .95)
        pale = Flesh(M["pig"], offset, home, .3, 3)
        pale.ball((-l * .24, 0, top - belly * .88), 2.0)
        pale.finish()
    elif kind == "deer":
        horn = Flesh(M["horn"], offset, home, .18, 1)
        for side in (-1, 1):
            a = (crown[0] - .2, side * .7, crown[2] + hr * .8)
            points = [a, (a[0] - 1.6, side * 2.0, a[2] + 3.0), (a[0] - .8, side * 3.0, a[2] + 6.2)]
            horn.chain(list(zip(points, (.42, .36, .2))))
            horn.limb(points[1], .32, (points[1][0] + 2.0, side * 2.2, points[1][2] + 1.8), .16)
            horn.limb(points[0], .34, (a[0] + 1.6, side * 1.2, a[2] + 1.8), .16)
        horn.finish()
        pale = Flesh(M["pale"], offset, home, .3, 2)
        pale.ball((-l / 2 - rump * .72, 0, top - .2), rump * .42)
        pale.finish()
    elif kind == "goat":
        horn = Flesh(M["horn"], offset, home, .18, 1)
        for side in (-1, 1):
            a = (crown[0] - .2, side * .5, crown[2] + hr * .7)
            horn.chain([(a, .4), ((a[0] - 1.2, side * .8, a[2] + 1.8), .34),
                        ((a[0] - 2.8, side * 1.0, a[2] + 1.9), .16)])
        horn.finish()
        limbs.limb((nose[0] - .7, 0, nose[2] - .5), .5, (nose[0] - .9, 0, nose[2] - 2.0), .15)
        coat.limb(tail, .5, (tail[0] - .8, 0, tail[2] + 1.2), .25)
    elif kind == "pig":
        coat.chain([(tail, .3), ((tail[0] - .9, -.6, tail[2] + .7), .28),
                    ((tail[0] - 1.3, .3, tail[2] + 1.2 + sway * .2), .22)])
    elif kind == "dog":
        coat.chain([(tail, .5), ((tail[0] - 1.8, 0, tail[2] + 1.4 + sway * .3), .5),
                    ((tail[0] - 2.4, 0, tail[2] + 3.2 + sway * .5), .3)])
    elif kind == "sheep":
        coat.ball((crown[0] - 1.1, 0, crown[2] + .7), 1.4)
        coat.limb(tail, .8, (tail[0] - .3, 0, tail[2] - 2.4), .6)
    coat.finish(curls=.8 if kind == "sheep" else 0.0)
    if limbs is not coat:
        limbs.finish()
    hoof.finish()
    if trim.bm.verts:
        trim.finish()
    else:
        trim.bm.free()


def hen(pose, M, offset, home, coat):
    """A hen: scratching (graze) or looking up."""
    body = Flesh(M[coat], offset, home, .22, 4)
    body.chain([((-1.2, 0, 2.7), 1.25), ((.9, 0, 2.6), 1.15)])
    body.limb((-1.8, 0, 3.0), .8, (-3.2, 0, 4.4), .35)
    low = {"stand": 4.8, "graze_a": 1.2, "graze_b": 2.2, "run_a": 4.2, "run_b": 4.4}[pose]
    head = (2.0 if low > 3 else 2.9, 0, low)
    body.limb((1.2, 0, 3.0), .8, head, .55)
    body.finish()
    red = Flesh(M["red"], offset, home, .14, 1)
    red.ball((head[0] + .1, 0, low + .6), .34)
    red.finish()
    legs = Flesh(M["gold_cloth"], offset, home, .14, 0)
    legs.limb((head[0] + .5, 0, low), .22, (head[0] + 1.1, 0, low - .15), .08)
    for side, dx in ((-1, .3), (1, -.3)):
        stride = dx * (3.0 if pose == "run_a" else -3.0 if pose == "run_b" else .5)
        legs.limb((0, side * .5, 1.6), .2, (stride, side * .5, 0.1), .18)
    legs.finish()


ALL = [*KINDS, "hen", "hen_dark"]


def bake():
    import bake_citadel_upgrades as U
    import env_kit as K
    from bd import look
    from bd.stage import Stage
    U.CAM_DEPTH, U.CAM_COS = BHS.CAM_DEPTH, (1 - BHS.CAM_DEPTH ** 2) ** .5
    K.DEPTH, K.COS = U.CAM_DEPTH, U.CAM_COS
    kind = BHS.ONLY
    stage = Stage(len(POSES), 2, CELL_W, CELL_H, FOOT, density=DENSITY, samples=BHS.SAMPLES)
    stage.scene.render.threads_mode = 'FIXED'
    stage.scene.render.threads = BHS.THREADS
    M = _materials()
    for i, pose in enumerate(POSES * 2):
        Flesh.west = i >= len(POSES)
        offset = stage.cell(i)
        if kind.startswith("hen"):
            hen(pose, M, offset, stage.soft, "dog" if kind == "hen_dark" else "wool")
        else:
            beast(kind, pose, M, offset, stage.soft)
    stage.sheet.camera_and_light(stage.scene, samples=BHS.SAMPLES, sky_energy=.66)
    stage.scene.objects["Sun"].data.energy = 2.8
    stage.scene.objects["Fill"].data.energy = .6
    path = Path(BHS.RAW) / f"{kind}.png"
    path.parent.mkdir(parents=True, exist_ok=True)
    K.bake_with_shadows(stage.scene, stage.sheet, path, stage.catchers, shadow=.5)
    look.finish(path, path, cell=(CELL_W * DENSITY, CELL_H * DENSITY), contrast=1.2,
                saturation=1.05)


def pack():
    from PIL import Image
    cw, ch = CELL_W * SCALE, CELL_H * SCALE
    kinds = [k for k in ALL if (Path(BHS.PACK) / f"{k}.png").exists()]
    sheet = Image.new("RGBA", (cw * len(POSES), ch * 2 * len(kinds)), (104, 116, 62, 255))
    shots = []
    for row, kind in enumerate(kinds):
        grid = Image.open(Path(BHS.PACK) / f"{kind}.png").convert("RGBA")
        grid = BHS.shrink(grid, SCALE / DENSITY)
        sheet.alpha_composite(grid, (0, row * 2 * ch))
        for i, pose in enumerate(POSES + [f"{p}_w" for p in POSES]):
            x, y = (i % len(POSES)) * cw, (i // len(POSES)) * ch
            cell = grid.crop((x, y, x + cw, y + ch))
            box = cell.getchannel("A").point(lambda v: 255 if v > 5 else 0).getbbox()
            foot = ((cw / 2 - box[0]) / SCALE, (ch - FOOT * SCALE - box[1]) / SCALE)
            shots.append((f"{kind}_{pose}", cell.crop(box), foot))
    if BHS.PREVIEW:
        sheet.convert("RGB").save(BHS.PREVIEW)
        return
    kit_path = BHS.OUT_DIR / "kit.json"
    kit = json.loads(kit_path.read_text())
    BHS.shelve(kit, "animals", shots, 1024, SCALE)
    kit_path.write_text(json.dumps(kit, indent=1, sort_keys=True) + "\n")


if __name__ == "__main__":
    pack() if BHS.PACK else bake()
