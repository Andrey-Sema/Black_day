"""Bakes the houses of the countryside and the village (tools/art/homestead_houses.py) and the
landmarks beside them (bake_buildings.py, bake_hamlet.py), all with one camera, one light and
the courtyard's palette, into the kit's sheets "village" and "buildings".

    for each name:  <blender python> tools/art/bake_homesteads.py --raw=DIR --only=NAME
    python3 tools/art/bake_homesteads.py --pack=DIR [--preview=/tmp/h.jpg]
    python3 tools/art/pack_environment_atlas.py

--list prints the names. A house is rendered into its own DIR/NAME.png (4 px per field px) and
DIR/NAME.json (anchors), so one can be made again alone. The pack crops, scales to the sheet's
density and writes the sheets and their entries of kit.json (rects, feet, anchors, boxes).
`<name>_burnt` is the same house after a raid: the roof fallen in, its rafters charred.
"""
import json
import sys
from pathlib import Path

ART = Path(__file__).resolve().parent
OUT_DIR = ART.parents[1] / "assets/art/environment"
sys.path.insert(0, str(ART))


def _option(name, fallback=None):
    for arg in sys.argv:
        if arg.startswith(f"--{name}="):
            return arg.split("=", 1)[1]
    return fallback


RAW, PACK, PREVIEW = _option("raw"), _option("pack"), _option("preview")
ONLY = _option("only")
SAMPLES = int(_option("samples", "40"))
THREADS = int(_option("threads", "2"))
CELL_W, CELL_H, FOOT = 176, 176, 40
DENSITY = 4  # of the render
CAM_DEPTH = .4
SCALE = 3  # of the sheets
VILLAGE = ["cottage_thatch", "cottage_stone", "farmhouse", "smithy", "bakery", "granary",
           "great_barn", "post_mill", "tavern", "carpentry", "dyer", "potter", "chapel",
           "merchant", "brewery", "beekeeper"]
BURNT = [n + "_burnt" for n in VILLAGE
         if n not in ("granary", "great_barn", "post_mill", "chapel")]
LANDMARKS = ["watchtower", "foundry", "windmill", "ruin", "fisher_hut", "hay_barn"]


# -------------------------------------------------------------------------------- bake ---

def materials():
    import bake_citadel_upgrades as U
    from bd import paint
    M = U.materials()
    mat = paint.material
    paint.PALETTE["tile"] = "7f4c39"  # weathered: a street of these must not shout
    M["tile"] = paint.library()["tile"]
    wall = dict(vary=.02, mottle=(.86, 1.08), cavity=.55, wear=.12, bump=.25)
    M["plaster_cream"] = mat("plaster cream", "e2d5b4", **wall)
    M["plaster_ochre"] = mat("plaster ochre", "d3b37c", **wall)
    M["plaster_rose"] = mat("plaster rose", "cda088", **wall)
    M["brick"] = mat("brick", "99593f", vary=.22, mottle=(.85, 1.1), cavity=.7, wear=.25)
    M["tile_slab"] = mat("tile slab", "95533c", vary=0, mottle=(.8, 1.12), cavity=.5, wear=.2,
                         scan="slate", scan_size=12)
    M["blue_paint"] = mat("blue paint", "44617a", vary=.12, cavity=.5, wear=.35)
    M["pale_boards"] = mat("pale boards", "b7a27c", vary=.16, mottle=(.85, 1.1), cavity=.6,
                           wear=.3)
    cloth = dict(vary=.06, mottle=(.86, 1.08), cavity=.45, wear=.12, bump=.1, rough=.95)
    M["gold_cloth"] = mat("gold cloth", "c8942c", **cloth)
    M["leafy_cloth"] = mat("green cloth", "55773f", **cloth)
    M["terracotta"] = mat("terracotta", "a85a38", vary=.12, cavity=.5, wear=.2)
    M["glaze"] = mat("glaze", "476a5e", vary=.15, cavity=.4, wear=.1, rough=.35)
    M["cream_pot"] = mat("cream pot", "cdb68e", vary=.08, cavity=.4, wear=.1)
    M["bread_dark"] = mat("bread dark", "8a5527", vary=.12, cavity=.3, wear=0, rough=.6)
    M["copper"] = mat("copper", "b26a40", vary=.05, cavity=.4, wear=.5, rough=.35, metal=.6)
    M["straw_rope"] = mat("straw rope", "c29c55", vary=.12, cavity=.6, wear=.2)
    M["honey"] = mat("honey", "c98a22", vary=.1, cavity=.2, wear=0, rough=.3)
    M["hop"] = mat("hop", "9cab55", vary=.15, cavity=.4, wear=0)
    M["rose"] = mat("rose", "b24a55", vary=.2, cavity=.3, wear=0)
    M["straw"] = mat("thatch coat", "9c8858", vary=.08, mottle=(.74, 1.1), mottle_scale=.09,
                     grain=(.55, .5, 3.6), cavity=.55, wear=.12, bump=.75, soft=True)
    M["leaf"] = mat("house leaf", "56703a", vary=.25, mottle=(.8, 1.15), cavity=.6, wear=.1,
                    bump=.5, soft=True)
    M["leaf_bright"] = mat("house leaf bright", "718a45", vary=.2, mottle=(.8, 1.1), cavity=.5,
                           wear=.05, bump=.4, soft=True)
    M["charred"] = mat("charred", "2d2723", vary=.15, grain=(.4, .4, 2.0), cavity=.5, wear=.35)
    M["ash"] = mat("ash", "4a443f", vary=0, mottle=(.8, 1.15), cavity=.2, wear=0)
    M["sooty"] = mat("sooty plaster", "8b7c66", vary=.02, mottle=(.45, 1.1), cavity=.6, wear=.1,
                     bump=.3)
    M["burnt_straw"] = mat("burnt straw", "5c4a33", vary=.2, mottle=(.5, 1.1), cavity=.6,
                           wear=.1, soft=True)
    M["burnt_tile"] = mat("burnt tile", "5b4238", vary=.2, mottle=(.6, 1.1), cavity=.7, wear=.1)
    return M


def ruin_of(build, make):
    """The house `make` after the fire."""
    def burnt(b, M):
        import bake_citadel_upgrades as U
        import homestead_houses as H
        whole = build.gable_roof
        porch = U.porch_roof
        rng = b.rng
        hearth = []

        def fallen(b, deck, cover, x0, x1, y0, y1, z_eave, z_ridge, overhang=3.0, kind="slate",
                   **_):
            yc = (y0 + y1) / 2
            hearth.append(((x0 + x1) / 2, yc, z_eave + 2.0, x1 - x0))
            b.box(M["soot"], ((x0 + x1) / 2, yc, z_eave + .3), (x1 - x0 - 2.0, y1 - y0 - 2.0, .8))
            b.beam(M["charred"], (x0 - 1, yc, z_ridge), (x0 + (x1 - x0) * .62, yc, z_ridge - 1), 2.0)
            x = x0
            while x <= x1:
                lost = rng.random()
                top = 1.0 if x < x0 + (x1 - x0) * .6 else rng.uniform(.3, .8)
                if lost > .14:
                    b.beam(M["charred"], (x, y0 - overhang, z_eave - 1.5),
                           (x + rng.uniform(-.8, .8), y0 + (yc - y0) * top,
                            z_eave + (z_ridge - z_eave) * top), 1.7)
                b.beam(M["charred"], (x, y1, z_eave), (x, yc, z_ridge - 1), 1.7)
                x += 5.4
            share = .3 * (x1 - x0)
            stuff = M["burnt_straw"] if kind == "thatch" else M["burnt_tile"]
            if kind == "thatch":
                build.gable_roof = whole
                H.thatch(b, {**M, "straw": stuff}, x0, x0 + share, y0, y1, z_eave, z_ridge - z_eave)
                build.gable_roof = fallen
                return
            whole(b, deck, stuff, x0, x0 + share, y0, y1, z_eave, z_ridge, overhang=overhang,
                  kind=kind, ridge=None, verge=None)

        def bare(b, M_, cover, x0, x1, y0, y1, z, rise):
            mid = (x0 + x1) / 2
            for y in (y0, (y0 + y1) / 2, y1 - 2):
                for side in (-1, 1):
                    b.beam(M["charred"], (mid + side * (x1 - x0) / 2, y, z), (mid, y, z + rise), 1.7)
            hearth.append((mid, (y0 + y1) / 2, z + 2.0, x1 - x0))

        dead = dict(M)
        for key in ("plaster", "plaster_cream", "plaster_ochre", "plaster_rose"):
            dead[key] = M["sooty"]
        for key in ("lit", "stained", "glow", "ember"):
            dead[key] = M["void"]
        for key in ("dark", "beam", "oak", "shutter", "blue_paint"):
            dead[key] = M["charred"]
        for key in ("leaf", "leaf_bright", "rose", "hop"):
            dead[key] = M["burnt_straw"]
        build.gable_roof, U.porch_roof = fallen, bare
        try:
            make(b, dead)
        finally:
            build.gable_roof, U.porch_roof = whole, porch
        for k in range(9):
            a = (rng.uniform(-30, 30), rng.uniform(-14, -6), rng.uniform(.6, 1.6))
            c = (a[0] + rng.uniform(-12, 12), a[1] + rng.uniform(-4, 4), a[2] + rng.uniform(0, 3))
            b.beam(M["charred"], a, c, 1.7)
        for k in range(10):
            b.box(M["ash"], (rng.uniform(-34, 34), rng.uniform(-14, -4), .2),
                  (rng.uniform(4, 9), rng.uniform(2, 5), .4), (0, 0, rng.uniform(0, 3)))
        at = max(hearth, key=lambda h: h[3])
        return {"fire": U.screen(at[0], at[1], at[2])}

    return burnt


def bake(name):
    import os

    import bake_buildings as BB
    import bake_citadel_upgrades as U
    import bake_hamlet as BH
    import env_kit as K
    import homestead_houses as H
    from bd import build, look
    from bd.stage import Stage
    # A little lower than the courtyard's bake: the fronts tell the trades, not the roofs.
    U.CAM_DEPTH, U.CAM_COS = CAM_DEPTH, (1 - CAM_DEPTH ** 2) ** .5
    K.DEPTH, K.COS = U.CAM_DEPTH, U.CAM_COS
    build.ROUND = 1 / (U.Z_SCALE * U.CAM_COS)
    U.screen = BB.screen = BH.screen = H.screen
    laid = build.gable_roof

    def gable_roof(b, deck, cover, x0, x1, y0, y1, z_eave, z_ridge, kind="slate", **k):
        if kind == "thatch":  # the cottages' soft coat of straw, not courses of bundles
            H.thatch(b, M, x0, x1, y0, y1, z_eave, z_ridge - z_eave)
        else:
            laid(b, deck, cover, x0, x1, y0, y1, z_eave, z_ridge, kind=kind, **k)
    build.gable_roof = gable_roof
    plain = name.removesuffix("_burnt")
    make = getattr(H, plain, None) or getattr(BB, plain, None) or getattr(BH, plain)
    if plain != name:
        make = ruin_of(build, make)
    stage = Stage(1, 1, CELL_W, CELL_H, FOOT, density=DENSITY, samples=SAMPLES)
    stage.scene.render.threads_mode = 'FIXED'
    stage.scene.render.threads = THREADS
    M = materials()
    stone_block = build.stone_block

    def coarse(*a, course=3.2, **k):
        return stone_block(*a, course=course * 1.25, **k)
    build.stone_block = coarse
    order = VILLAGE + BURNT + LANDMARKS
    seed = 900 + order.index(plain)
    b = build.Builder(seed=seed, offset=stage.cell(0))
    anchors = make(b, M)
    b.finish(stage.inked, soft=stage.soft)
    stage.sheet.camera_and_light(stage.scene, samples=SAMPLES, sky_energy=.62)
    stage.scene.objects["Sun"].data.energy = 2.8
    stage.scene.objects["Fill"].data.energy = .5
    stage.ink(thickness=2.2, alpha=.9, color=(.09, .055, .03))
    path = Path(RAW) / f"{name}.png"
    os.makedirs(RAW, exist_ok=True)
    K.bake_with_shadows(stage.scene, stage.sheet, path, stage.catchers, shadow=.55)
    look.finish(path, path, saturation=1.1)
    path.with_suffix(".json").write_text(json.dumps(anchors))


# -------------------------------------------------------------------------------- pack ---

PAD = 6


def _shot(name):
    """One house cropped to its picture at the sheet's density: picture, foot, solid box."""
    import bake_citadel_upgrades as U
    from PIL import Image
    folder = Path(PACK)
    cell = U._grade(Image.open(folder / f"{name}.png").convert("RGBA"))
    out = shrink(cell, SCALE / DENSITY)
    box = out.getchannel("A").point(lambda v: 255 if v > 5 else 0).getbbox()
    solid = out.getchannel("A").point(lambda v: 255 if v > 225 else 0).getbbox()
    fx, fy = CELL_W * SCALE / 2, (CELL_H - FOOT) * SCALE
    bounds = [(solid[0] - fx) / SCALE, (solid[1] - fy) / SCALE,
              (solid[2] - solid[0]) / SCALE, (solid[3] - solid[1]) / SCALE]
    anchors = json.loads((folder / f"{name}.json").read_text())
    return out.crop(box), ((fx - box[0]) / SCALE, (fy - box[1]) / SCALE), anchors, bounds


def shrink(picture, factor):
    """Scales a picture premultiplied, so no dark rim bleeds in from the empty ground."""
    import numpy as np
    from PIL import Image
    a = np.asarray(picture, dtype=np.float32) / 255.0
    a = np.dstack([a[..., :3] * a[..., 3:4], a[..., 3]])
    size = (round(picture.width * factor), round(picture.height * factor))
    a = np.stack([np.asarray(Image.fromarray(a[..., k]).resize(size, Image.LANCZOS))
                  for k in range(4)], -1)
    alpha = np.clip(a[..., 3:4], 0, 1)
    rgb = np.clip(a[..., :3] / np.maximum(alpha, 1e-4), 0, 1)
    return Image.fromarray((np.concatenate([rgb, alpha], -1) * 255 + .5).astype(np.uint8), "RGBA")


def shelve(kit, sheet, shots, width, scale):
    """Packs (name, picture, foot, anchors, box) shots into `sheet`.png and its kit entry."""
    from PIL import Image
    rects = [None] * len(shots)
    x = y = PAD
    shelf = 0
    for k in sorted(range(len(shots)), key=lambda k: -shots[k][1].height):
        im = shots[k][1]
        if x + im.width + PAD > width:
            x, y, shelf = PAD, y + shelf + PAD, 0
        rects[k] = [x, y, im.width, im.height]
        x += im.width + PAD
        shelf = max(shelf, im.height)
    picture = Image.new("RGBA", (width, y + shelf + PAD), (0, 0, 0, 0))
    for shot, rect in zip(shots, rects):
        picture.paste(shot[1], rect[:2])
    picture.save(OUT_DIR / f"{sheet}.png", optimize=True)
    kit[sheet] = {
        "scale": scale, "props": [s[0] for s in shots], "rects": rects,
        "feet": [[round(v, 2) for v in s[2]] for s in shots],
    }
    if len(shots[0]) > 3:
        kit[sheet]["anchors"] = [s[3] for s in shots]
        kit[sheet]["boxes"] = [[round(v, 2) for v in s[4]] for s in shots]
    print(f"{sheet}.png", picture.size)


def pack():
    kit_path = OUT_DIR / "kit.json"
    kit = json.loads(kit_path.read_text())
    shelve(kit, "village", [(n, *_shot(n)) for n in VILLAGE + BURNT], 2064, SCALE)
    shelve(kit, "buildings", [(n, *_shot(n)) for n in LANDMARKS], 2064, SCALE)
    kit_path.write_text(json.dumps(kit, indent=1, sort_keys=True) + "\n")


def contact(folder, out):
    """The rendered houses at twice the game's size on grass, their feet marked."""
    global PACK
    from PIL import Image, ImageDraw
    PACK = folder
    names = [n for n in VILLAGE + BURNT + LANDMARKS if (Path(folder) / f"{n}.png").exists()]
    if ONLY:
        names = ONLY.split(",")
    z = 1.3 * 2 / SCALE
    per = 4
    cw, ch = 330, 330
    sheet = Image.new("RGBA", (cw * per, ch * -(-len(names) // per)), (104, 116, 62, 255))
    draw = ImageDraw.Draw(sheet)
    for i, name in enumerate(names):
        im, foot, anchors, _ = _shot(name)
        im = im.resize((round(im.width * z), round(im.height * z)), Image.LANCZOS)
        fx, fy = (i % per) * cw + cw // 2, (i // per) * ch + ch - 60
        sheet.alpha_composite(im, (max(0, round(fx - foot[0] * 2.6)), max(0, round(fy - foot[1] * 2.6))))
        for ax, ay in anchors.values():
            draw.ellipse((fx + ax * 2.6 - 2, fy + ay * 2.6 - 2, fx + ax * 2.6 + 2, fy + ay * 2.6 + 2),
                         fill=(255, 40, 40, 255))
        draw.text(((i % per) * cw + 6, (i // per) * ch + ch - 16), name, fill=(255, 255, 255, 255))
    sheet.convert("RGB").save(out, quality=90)


if __name__ == "__main__":
    if "--list" in sys.argv:
        print(" ".join(VILLAGE + BURNT + LANDMARKS))
    elif PACK and PREVIEW:
        contact(PACK, PREVIEW)
    elif PACK:
        pack()
    else:
        bake(ONLY)
