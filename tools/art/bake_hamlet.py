"""The farms of the countryside (living countryside, docs/art/COUNTRYSIDE.md): a fisher's hut
with nets and a boat, a farmstead long house, a village forge, a granary on staddle stones and
an open hay barn, built with the Blender framework (tools/art/bd) like bake_buildings.py.
CountrysideSets puts them in the locality's sets (farmstead, mill yard, willows by the water).

    blender -b -t 4 -P tools/art/bake_hamlet.py -- --raw=/tmp/hamlet_raw.png [--samples=40]
    python3 tools/art/bake_hamlet.py --pack=/tmp/hamlet_raw.png [--preview=/tmp/h.jpg]

The first step renders the grid at bd's density, grades it and writes the anchors (smoke, the
forge's glow) beside it; the second crops and shelf-packs the cells into
assets/art/environment/hamlet.png and writes its entry of kit.json (rects, feet, anchors,
scale), as bake_buildings.py does for buildings.png.
"""
import json
import math
import sys
from pathlib import Path

ART = Path(__file__).resolve().parent
sys.path.insert(0, str(ART))
import bake_buildings as BB  # noqa: E402  (pack, preview and materials are shared)

CELL_W, CELL_H, FOOT = 256, 256, 64
COLUMNS = 3
RAW = Path("/tmp/hamlet_raw.png")
PACK = None
PREVIEW = None
SAMPLES = 40
for arg in sys.argv:
    if arg.startswith("--samples="):
        SAMPLES = int(arg[len("--samples="):])
    if arg.startswith("--raw="):
        RAW = Path(arg[len("--raw="):])
    if arg.startswith("--pack="):
        PACK = Path(arg[len("--pack="):])
    if arg.startswith("--preview="):
        PREVIEW = Path(arg[len("--preview="):])

screen = BB.screen


def _B():
    from bd import build
    return build


def fisher_hut(b, M):
    """A low boarded hut on a stone footing with a reed-thatch roof, nets drying on poles,
    a boat turned over on trestles and a fish rack: what it does reads from its yard."""
    B = _B()
    rng = b.rng
    w, d, wall, rise = 38.0, 20.0, 20.0, 18.0
    x0, x1, y0, y1 = -w / 2, w / 2, -d / 2, d / 2
    B.stone_block(b, M["stone"], M["mortar"], x0 - .5, x1 + .5, y0 - .5, y1 + .5, 0, 3.5,
                  course=2.2)
    b.box(M["planks"], (0, 0, (3.5 + wall) / 2), (w, d, wall - 3.5))
    B.boards(b, M["planks"], x0, x1, y0, 3.5, wall)
    B.door(b, M, -8.0, y0, z0=3.5, h=12.0, w=6.0)
    B.window(b, M, 7.0, y0, 12.5, w=4.2, h=4.4)
    B.gable_roof(b, M["underlay"], M["straw"], x0, x1, y0, y1, wall, wall + rise, overhang=3.5,
                 kind="thatch", ridge=M["straw"])
    top = wall + rise + 5
    B.stone_block(b, M["stone"], M["mortar"], -15, -10, -1, 4, wall - 4, top, course=2.0)
    # Nets on three poles east of the hut, sagging between them.
    poles = (x1 + 6, x1 + 16, x1 + 26)
    for px in poles:
        b.log(M["log"], (px, y0 - 6, 0), (px, y0 - 6, 18), .7, 7)
    for a, c in zip(poles, poles[1:]):
        for k in range(5):
            z = 16.5 - k * 2.6
            b.beam(M["dark"], (a, y0 - 6, z), ((a + c) / 2, y0 - 6, z - 2.5), .35, .35)
            b.beam(M["dark"], ((a + c) / 2, y0 - 6, z - 2.5), (c, y0 - 6, z), .35, .35)
    # A boat keel up on two trestles to the west.
    for tx in (x0 - 20, x0 - 8):
        b.beam(M["oak"], (tx - 2, y0 - 10, 0), (tx, y0 - 10, 5), .8, .8)
        b.beam(M["oak"], (tx + 2, y0 - 10, 0), (tx, y0 - 10, 5), .8, .8)
    b.solid(M["planks"], [
        (x0 - 26, y0 - 10, 5.5), (x0 - 2, y0 - 10, 5.5), (x0 - 4, y0 - 13, 7.5),
        (x0 - 24, y0 - 13, 7.5), (x0 - 4, y0 - 7, 7.5), (x0 - 24, y0 - 7, 7.5),
        (x0 - 14, y0 - 10, 10.5)], [(0, 1, 2, 3), (0, 3, 6), (1, 6, 2), (3, 2, 6), (0, 5, 4, 1),
                                    (0, 6, 5), (1, 4, 6), (5, 6, 4)])
    # A rack of fish drying beside the door.
    b.beam(M["oak"], (-14, y0 - 3, 9), (-2, y0 - 3, 9), .8, .8)
    for k in range(6):
        fx = -13 + k * 2.2
        b.box(M["iron"], (fx, y0 - 3, 7.0), (.9, .5, 3.0), (0, rng.uniform(-.1, .1), 0))
    B.barrel(b, M, x1 + 3, y0 - 2)
    return {"smoke": screen(-12.5, 1.5, top + 3)}


def farmstead(b, M):
    """A farmstead long house: house and byre under one long thatch, a stone end with the
    chimney, a byre door with a dung heap, a garden bed and a cart before it."""
    B = _B()
    rng = b.rng
    w, d, wall, rise = 72.0, 24.0, 26.0, 20.0
    x0, x1, y0, y1 = -w / 2, w / 2, -d / 2, d / 2
    B.stone_block(b, M["stone"], M["mortar"], x0 - .6, x1 + .6, y0 - .6, y1 + .6, 0, 4.5,
                  course=2.3)
    B.stone_block(b, M["stone"], M["mortar"], x0, x0 + 24, y0, y1, 4.5, wall, course=2.6)
    b.box(M["plaster"], (12, 0, (4.5 + wall) / 2), (w - 24, d, wall - 4.5))
    B.timber_frame(b, M["dark"], M["beam"], x0 + 24, x1, y0, 4.5, wall,
                   [x0 + 24.6, 0, 18, x1 - .9], rails=(.5,))
    B.door(b, M, -20.0, y0, z0=4.5, h=13.0, w=6.5)
    B.window(b, M, -6.0, y0, 15.0, w=4.6, h=5.0)
    B.window(b, M, x0 + 6, y0, 15.0, w=4.2, h=4.6)
    B.door(b, M, 24.0, y0, z0=0.0, h=17.0, w=11.0, leaves=2)
    B.gable_roof(b, M["underlay"], M["straw"], x0, x1, y0, y1, wall, wall + rise, overhang=4.0,
                 kind="thatch", ridge=M["straw"])
    top = wall + rise + 10
    B.stone_block(b, M["stone"], M["mortar"], x0 + 3, x0 + 10, -2, 5, wall - 4, top,
                  course=2.1)
    b.box(M["dark"], (x0 + 6.5, 1.5, top + .6), (8, 8, 1.2))
    for k in range(4):
        b.box(M["hay"], (36 + rng.uniform(-2, 2), y0 - 6 - rng.uniform(0, 3), 1.2 + k * .5),
              (6 - k, 4 - k * .6, 1.4))
    B.bed(b, M["log"], M["oak"], -6, y0 - 14, 26, 6, clumps=7)
    B.log_stack(b, M["log"], x0 - 4.5, -1)
    return {"smoke": screen(x0 + 6.5, 1.5, top + 4)}


def forge(b, M):
    """A village forge: a squat stone smithy with a big hearth chimney and an open lean-to on
    posts where the anvil, the quench tub and the bellows stand in the light of the hearth."""
    B = _B()
    w, d, wall, rise = 40.0, 22.0, 24.0, 16.0
    x0, x1, y0, y1 = -w / 2, w / 2, -d / 2, d / 2
    B.stone_block(b, M["stone"], M["mortar"], x0, x1, y0, y1, 0, wall, course=2.8)
    B.door(b, M, -9.0, y0, z0=0.0, h=13.0, w=6.5)
    B.window(b, M, 8.0, y0, 13.0, w=4.0, h=4.0, shutters=False)
    B.gable_roof(b, M["underlay"], M["slate"], x0, x1, y0, y1, wall, wall + rise, overhang=2.5,
                 kind="slate", ridge=M["slate"])
    top = wall + rise + 12
    B.stone_block(b, M["stone"], M["mortar"], 10, 18, -3, 5, wall - 6, top, course=2.2)
    b.box(M["soot"], (14, 1, top + .6), (9, 9, 1.2))
    # The lean-to on the east side: four posts, a sloping plank roof, the hearth's mouth.
    lx0, lx1, ly0 = x1, x1 + 24, y0 - 2
    for px in (lx0 + 2, lx1):
        for py in (ly0, y1 - 2):
            b.log(M["log"], (px, py, 0), (px, py, 18 if px > lx0 + 5 else 22), .9, 7)
    b.solid(M["planks"], [(lx0, ly0 - 3, 22.5), (lx1 + 3, ly0 - 3, 18.5), (lx1 + 3, y1, 18.5),
                          (lx0, y1, 22.5), (lx0, ly0 - 3, 21.5), (lx1 + 3, ly0 - 3, 17.5),
                          (lx1 + 3, y1, 17.5), (lx0, y1, 21.5)],
            [(0, 1, 2, 3), (4, 7, 6, 5), (0, 4, 5, 1), (1, 5, 6, 2), (2, 6, 7, 3), (3, 7, 4, 0)])
    b.box(M["glow"], (lx0 + .2, 0, 6.0), (1.0, 7.0, 5.0))
    B.stone_block(b, M["stone"], M["mortar"], lx0, lx0 + 6, -5, 5, 0, 4, course=2.0)
    B.anvil(b, M, lx0 + 12, ly0 + 3)
    B.barrel(b, M, lx1 - 3, ly0 + 2, r=2.6, h=4.0)
    b.box(M["dark"], (lx0 + 18, y1 - 6, 3.0), (6.0, 4.0, 3.0))
    for k in range(3):
        b.box(M["iron"], (lx0 + 6 + k * 3, ly0 - 1, 1.0), (2.2, .6, 2.0), (0, .3 * k, 0))
    return {"smoke": screen(14, 1, top + 4), "glow": [round(lx0 + 1, 2), 8.0]}


def granary(b, M):
    """A granary raised on staddle stones against rats: a boarded box on mushroom stones,
    a steep tiled roof, a ladder to the door and sacks waiting at its foot."""
    B = _B()
    rng = b.rng
    w, d, lift, wall, rise = 32.0, 22.0, 8.0, 24.0, 18.0
    x0, x1, y0, y1 = -w / 2, w / 2, -d / 2, d / 2
    for sx in (x0 + 3, 0, x1 - 3):
        for sy in (y0 + 3, y1 - 3):
            b.log(M["stone"], (sx, sy, 0), (sx, sy, lift - 1.6), 1.4, 9)
            B.disc(b, M["stone"], sx, sy, lift - 1.0, 3.0, thick=1.6)
    b.box(M["dark"], (0, 0, lift + .6), (w + 1, d + 1, 1.2))
    b.box(M["planks"], (0, 0, (lift + 1.2 + wall) / 2), (w, d, wall - lift - 1.2))
    B.boards(b, M["planks"], x0, x1, y0, lift + 1.2, wall)
    B.door(b, M, 4.0, y0, z0=lift + 1.2, h=10.0, w=6.0)
    B.gable_roof(b, M["underlay"], M["tile"], x0, x1, y0, y1, wall, wall + rise, overhang=2.5,
                 kind="tile", ridge=M["tile"])
    for k in range(5):
        z = 1.2 + k * 2.2
        b.box(M["oak"], (4.0, y0 - 2.0 - (5 - k) * 1.1, z), (5.0, .6, .6))
    b.beam(M["oak"], (1.6, y0 - 8.0, 0), (1.6, y0 - 1.0, lift + 1), .7, .7)
    b.beam(M["oak"], (6.4, y0 - 8.0, 0), (6.4, y0 - 1.0, lift + 1), .7, .7)
    for k in range(4):
        B.sack(b, M["hay"], -10 + k * 3.2 + rng.uniform(-.4, .4), y0 - 5 - (k % 2) * 2.4,
               lie=k % 2 == 1)
    return {}


def hay_barn(b, M):
    """An open hay barn: a thatched roof on oak posts over a stack of hay, a hay cart and a
    pitchfork leaning on a post, so the farm's harvest stands under cover."""
    B = _B()
    rng = b.rng
    w, d, wall, rise = 56.0, 26.0, 24.0, 16.0
    x0, x1, y0, y1 = -w / 2, w / 2, -d / 2, d / 2
    for px in (x0 + 1, -9.5, 9.5, x1 - 1):
        for py in (y0 + 1, y1 - 1):
            b.log(M["log"], (px, py, 0), (px, py, wall), 1.1, 8)
    for py in (y0 + 1, y1 - 1):
        b.beam(M["beam"], (x0, py, wall - .8), (x1, py, wall - .8), 1.6, 1.6)
    B.gable_roof(b, M["underlay"], M["straw"], x0, x1, y0, y1, wall, wall + rise, overhang=3.5,
                 kind="thatch", ridge=M["straw"])
    for k in range(6):
        hx = x0 + 6 + k * 8.5 + rng.uniform(-1, 1)
        B.ball(b, M["hay"], (hx, rng.uniform(-3, 3), 6.0 + rng.uniform(0, 3)),
               rng.uniform(6.0, 7.5))
    b.box(M["hay"], (0, 0, 4.5), (w - 8, d - 6, 9.0))
    # A hay cart before the barn, half loaded.
    cx, cy = x1 - 6, y0 - 12
    b.box(M["planks"], (cx, cy, 5.0), (16, 8, 1.2))
    for side in (-1, 1):
        b.box(M["planks"], (cx, cy + side * 4, 6.8), (16, .6, 3.0))
        b.log(M["dark"], (cx - 4, cy + side * 4.8, 3.2), (cx - 4, cy + side * 5.6, 3.2), 3.2, 12)
    b.beam(M["oak"], (cx - 8, cy, 5.0), (cx - 16, cy, 2.0), .8, .8)
    B.ball(b, M["hay"], (cx + 2, cy, 9.0), 4.2)
    b.beam(M["oak"], (x0 + 2.5, y0 - 1, 0), (x0 + 4.5, y0 - 1, 15), .45, .45)
    return {}


BUILDS = [("fisher_hut", fisher_hut), ("farmstead", farmstead), ("forge", forge),
          ("granary", granary), ("hay_barn", hay_barn)]


def bake():
    from bd import build, look
    from bd.stage import Stage
    rows = math.ceil(len(BUILDS) / COLUMNS)
    stage = Stage(COLUMNS, rows, CELL_W, CELL_H, FOOT, samples=SAMPLES)
    M = BB.materials()
    anchors = []
    for index, (name, make) in enumerate(BUILDS):
        b = build.Builder(seed=700 + index, offset=stage.cell(index))
        anchors.append(make(b, M))
        b.finish(stage.inked, soft=stage.soft)
    stage.bake(RAW)
    density = stage.sheet_density()
    look.finish(RAW, RAW, cell=(CELL_W * density, CELL_H * density))
    RAW.with_suffix(".json").write_text(json.dumps({
        "props": [n for n, _ in BUILDS], "density": density, "anchors": anchors,
    }, indent=1))


if __name__ == "__main__":
    if PACK is not None:
        BB.COLUMNS = COLUMNS
        BB.PREVIEW = PREVIEW
        BB.pack(PACK, sheet="buildings", keep=True)
    else:
        bake()
