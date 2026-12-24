"""The woods: single trees (sheet "trees" of the countryside kit) and seamless tiles of forest
seen from the battle camera (assets/art/environment/ground/forest*.png), both of the same
trees, grown leaf by leaf (woods_trees.py).

    for each kind:  <blender python> tools/art/bake_woods.py --raw=DIR --only=oak
    for each tile:  <blender python> tools/art/bake_woods.py --raw=DIR --only=forest_birch
    python3 tools/art/bake_woods.py --pack=DIR [--preview=FILE] [--tiles]
    python3 tools/art/pack_environment_atlas.py

A tile repeats without a seam: the trees stand over one period of it and every tree near an
edge is stood again a period over (the copies share their meshes).
"""
import json
import math
import random
import sys
from pathlib import Path

ART = Path(__file__).resolve().parent
sys.path.insert(0, str(ART))
import bake_homesteads as BHS  # noqa: E402  (options and the pack are shared)
import woods_trees as T  # noqa: E402

CELL_W, CELL_H, FOOT = 200, 150, 40
DENSITY = 4
SCALE = 3
# One period of a tile on screen (field px); 2 px of the picture each.
WIDTH, TALL = 384, 256
GROUND = BHS.OUT_DIR / "ground"
# Tile: its trees (kind: share), how many stand in a period, their size, the floor's colours.
TILES = {
    "forest": ({"oak": 5, "beech": 3, "birch": 1, "poplar": .5}, 92, .82, ("4a4d2b", "3a4224")),
    "forest_birch": ({"birch": 6, "beech": 1, "oak": .7, "scots": .5}, 104, .86,
                     ("667036", "525c2f")),
    "forest_pine": ({"pine": 7, "scots": 1.6, "birch": .4}, 128, .8, ("423f2a", "343722")),
    "forest_autumn": ({"oak_autumn": 4, "beech_autumn": 3, "birch_autumn": 2, "oak": 1}, 92, .82,
                      ("6b5230", "55462a")),
}


def _materials():
    import bpy
    import env_kit as K
    leaf = bpy.data.materials.new("leaf")
    leaf.use_nodes = True
    nt = leaf.node_tree
    tint = nt.nodes.new("ShaderNodeAttribute")
    tint.attribute_name = "tint"
    shader = nt.nodes["Principled BSDF"]
    shader.inputs["Roughness"].default_value = .72
    shader.inputs["Specular IOR Level"].default_value = .25
    through = nt.nodes.new("ShaderNodeBsdfTranslucent")
    mix = nt.nodes.new("ShaderNodeMixShader")
    mix.inputs[0].default_value = .24
    nt.links.new(tint.outputs["Color"], shader.inputs["Base Color"])
    nt.links.new(tint.outputs["Color"], through.inputs["Color"])
    nt.links.new(shader.outputs[0], mix.inputs[1])
    nt.links.new(through.outputs[0], mix.inputs[2])
    nt.links.new(mix.outputs[0], nt.nodes["Material Output"].inputs[0])
    barks = {}

    def bark(kind):
        colour = T.BARKS.get(kind, T.BARK)
        if colour not in barks:
            spread = (.35, 1.1) if kind.startswith("birch") else (.6, 1.25)
            barks[colour] = K.mottled(colour, .5, spread=spread, bump=1.2, rough=.95,
                                      grain=(1.0, 1.0, 1.9 if kind.startswith("birch") else .25),
                                      local=True)
        return barks[colour]
    return leaf, bark


def _light(scene, sheet):
    sheet.camera_and_light(scene, samples=BHS.SAMPLES, sky_energy=.72)
    scene.objects["Sun"].data.energy = 3.0
    scene.objects["Fill"].data.energy = .45
    scene.render.threads_mode = 'FIXED'
    scene.render.threads = BHS.THREADS


def _stand(scene, meshes, x, y, size=1.0, turn=0.0):
    import bpy
    for mesh in meshes:
        obj = bpy.data.objects.new(mesh.name, mesh)
        obj.location = (x, y, 0)
        obj.scale = (size, size, size)
        obj.rotation_euler = (0, 0, turn)
        scene.collection.objects.link(obj)


def single():
    import env_kit as K
    from bd import look
    makes = T.KINDS[BHS.ONLY]
    K.SCALE = DENSITY
    scene = K.reset()
    sheet = K.Sheet(len(makes), 1, CELL_W, CELL_H, FOOT)
    leaf, bark = _materials()
    catchers = []
    for i, make in enumerate(makes):
        sheet.cell(i)
        south, north = -FOOT / K.DEPTH * .95, (CELL_H - FOOT) / K.DEPTH * .95
        catchers.append(sheet.place(K.shadow_catcher(
            "ground", (0, (south + north) / 2, 0), (CELL_W * .98, north - south))))
        meshes = make().meshes(BHS.ONLY, bark(BHS.ONLY), leaf, K.up(1.0))
        _stand(scene, meshes, sheet.offset.x, sheet.offset.y)
    _light(scene, sheet)
    path = Path(BHS.RAW) / f"{BHS.ONLY}.png"
    path.parent.mkdir(parents=True, exist_ok=True)
    K.bake_with_shadows(scene, sheet, path, catchers, shadow=.5)
    look.finish(path, path, cell=(CELL_W * DENSITY, CELL_H * DENSITY), contrast=1.2,
                saturation=1.05)


def tile():
    import env_kit as K
    name = BHS.ONLY
    shares, count, size, floor = TILES[name]
    K.SCALE = 2
    scene = K.reset()
    rng = random.Random(name)
    period = TALL / K.DEPTH
    import bpy
    bpy.ops.mesh.primitive_plane_add(size=1.0)
    plane = bpy.context.active_object
    plane.scale = (WIDTH * 4, period * 4, 1)
    plane.data.materials.append(K.mottled(floor[0], .05, spread=(.5, 1.2), local=False))
    leaf, bark = _materials()
    shapes = {}
    for kind in shares:
        shapes[kind] = [make().meshes(kind, bark(kind), leaf, K.up(1.0)) for make in T.KINDS[kind]]
    ferns = [T.thicket(60 + k, T.tones(*floor, "5d6c34", "6c7a3c"), 9.0).meshes(
        "under", bark("oak"), leaf, K.up(1.0)) for k in range(4)]

    def copies(x, y):
        for dx in (-WIDTH, 0, WIDTH):
            for dy in (-period, 0, period):
                cx, cy = x + dx - WIDTH / 2, y + dy - period / 2
                if (-WIDTH / 2 - 110 < cx < WIDTH / 2 + 60
                        and -period / 2 - 190 < cy < period / 2 + 80):
                    yield cx, cy
    columns = max(1, round(math.sqrt(count * WIDTH / period)))
    rows = max(1, round(count / columns))
    kinds, weights = list(shares), list(shares.values())
    # Kinds keep company: a tree is mostly of the kind its part of the tile has.
    groves = [(rng.uniform(0, WIDTH), rng.uniform(0, period), rng.choices(kinds, weights)[0])
              for _ in range(9)]

    def near(x, y):
        def gap(g):
            dx, dy = abs(x - g[0]), abs(y - g[1])
            return math.hypot(min(dx, WIDTH - dx), min(dy, period - dy))
        return min(groves, key=gap)[2]
    for r in range(rows):
        for c in range(columns):
            x = (c + .5 * (r % 2) + .25 + rng.uniform(-.34, .34)) * WIDTH / columns % WIDTH
            y = (r + .5 + rng.uniform(-.36, .36)) * period / rows
            kind = near(x, y) if rng.random() < .6 else rng.choices(kinds, weights)[0]
            meshes = rng.choice(shapes[kind])
            scale, turn = size * rng.uniform(.78, 1.16), rng.uniform(0, math.tau)
            for cx, cy in copies(x, y):
                _stand(scene, meshes, cx, cy, scale, turn)
    for _ in range(count):
        x, y = rng.uniform(0, WIDTH), rng.uniform(0, period)
        meshes, turn, scale = rng.choice(ferns), rng.uniform(0, math.tau), rng.uniform(.7, 1.3)
        for cx, cy in copies(x, y):
            _stand(scene, meshes, cx, cy, scale, turn)
    sheet = K.Sheet(1, 1, WIDTH, TALL, TALL / 2)
    _light(scene, sheet)
    scene.render.film_transparent = False
    path = Path(BHS.RAW) / f"{name}.png"
    path.parent.mkdir(parents=True, exist_ok=True)
    sheet.render(scene, path)


def _tone(image, light, colour, warm=1.0):
    """The leaves' last grade: the trees at the edge and the canopy tile must be one wood."""
    import numpy as np
    from PIL import Image
    a = np.asarray(image, np.float32).copy()
    rgb = (a[..., :3] / 255) ** light
    grey = (rgb @ np.array([.3, .55, .15], np.float32))[..., None]
    rgb = (grey + (rgb - grey) * colour) * np.array([1.0, 1.0, warm], np.float32)
    a[..., :3] = np.clip(rgb, 0, 1) * 255
    return Image.fromarray(a.astype(np.uint8), image.mode)


def pack():
    import bake_citadel_upgrades as U
    from PIL import Image
    shots = []
    for kind, makes in T.KINDS.items():
        source = Path(BHS.PACK) / f"{kind}.png"
        if not source.exists():
            continue
        grid = BHS.shrink(U._grade(Image.open(source).convert("RGBA")), SCALE / DENSITY)
        w, h = CELL_W * SCALE, CELL_H * SCALE
        for i in range(len(makes)):
            cell = _tone(grid.crop((i * w, 0, i * w + w, h)), 1.14, 1.08, .95)
            box = cell.getchannel("A").point(lambda v: 255 if v > 5 else 0).getbbox()
            foot = ((w / 2 - box[0]) / SCALE, (h - FOOT * SCALE - box[1]) / SCALE)
            shots.append((kind, cell.crop(box), foot))
    if BHS.PREVIEW:
        per = 7
        sheet = Image.new("RGBA", (per * 330, -(-len(shots) // per) * 330), (98, 112, 60, 255))
        for i, (_, im, foot) in enumerate(shots):
            sheet.alpha_composite(im, (max(0, int((i % per) * 330 + 130 - foot[0] * SCALE)),
                                       max(0, int((i // per) * 330 + 290 - foot[1] * SCALE))))
        sheet.convert("RGB").save(BHS.PREVIEW)
        return
    for name in TILES:
        source = Path(BHS.PACK) / f"{name}.png"
        if source.exists():
            _tone(Image.open(source).convert("RGB"), .86,
                  .92 if name == "forest_autumn" else 1.28).save(GROUND / f"{name}.png", optimize=True)
    kit_path = BHS.OUT_DIR / "kit.json"
    kit = json.loads(kit_path.read_text())
    BHS.shelve(kit, "trees", shots, 2064, SCALE)
    kit_path.write_text(json.dumps(kit, indent=1, sort_keys=True) + "\n")


if __name__ == "__main__":
    if BHS.PACK:
        pack()
    elif BHS.ONLY in TILES:
        tile()
    else:
        single()
