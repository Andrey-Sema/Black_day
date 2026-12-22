"""The countryside's buildings, built with the Blender framework (tools/art/bd): two cottages,
a barn, a chapel, a watchtower, a foundry, a windmill and a burnt ruin. The landmarks that are
not houses (tents, beacon, pier, boats, bridge, standing stones) are on their own sheet,
baked by bake_environment.py --only=landmarks.

    blender -b -t 4 -P tools/art/bake_buildings.py -- --raw=/tmp/buildings_raw.png [--samples=40]
    python3 tools/art/bake_buildings.py --pack=/tmp/buildings_raw.png [--preview=/tmp/b.jpg]

The first step renders the grid at bd's density (4 px per world px), grades it and writes the
anchors of the moving parts (chimney smoke, the mill's axle, the forge's glow) beside it as
JSON. The second crops every cell to its picture, packs the cells into
assets/art/environment/buildings.png and writes its entry of kit.json (rects, feet, anchors,
scale), like the village sheet. --preview draws them at the game's size with the feet and
anchors marked.
"""
import json
import math
import sys
from pathlib import Path

ART = Path(__file__).resolve().parent
ROOT = ART.parents[1]
OUT_DIR = ROOT / "assets/art/environment"
sys.path.insert(0, str(ART))

CELL_W, CELL_H, FOOT = 256, 256, 64
COLUMNS = 4
DEPTH, HEIGHT = .66, .75

RAW = Path("/tmp/buildings_raw.png")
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


def screen(x, y, z):
    """World point to field px from the building's foot at size 1 (BattleSpace.project)."""
    return [round(x, 2), round(y * DEPTH - z * HEIGHT, 2)]


# ------------------------------------------------------------------------------ builds ---
# Each build returns its anchors (field px from the foot): what the game animates on it.

def cottage(b, M):
    """A thatched cottage: a stone plinth, a timber-framed plaster box, a deep thatch with
    a low eave, a stone chimney through the ridge."""
    B = _B()
    rng = b.rng
    w, d, wall, rise = 50.0, 24.0, 30.0, 20.0
    x0, x1, y0, y1 = -w / 2, w / 2, -d / 2, d / 2
    B.stone_block(b, M["stone"], M["mortar"], x0 - .6, x1 + .6, y0 - .6, y1 + .6, 0, 4.5,
                  course=2.3)
    b.box(M["plaster"], (0, 0, (4.5 + wall) / 2), (w, d, wall - 4.5))
    B.timber_frame(b, M["dark"], M["beam"], x0, x1, y0, 4.5, wall,
                   [x0 + .9, -13, 1, 13, x1 - .9], rails=(.48,))
    B.door(b, M, -6.5, y0, z0=4.5, h=13.0, w=6.5)
    B.window(b, M, 7.0, y0, 13.0, w=4.6, h=5.0)
    B.window(b, M, 19.0, y0, 13.0, w=4.0, h=5.0, shutters=False)
    B.window(b, M, -19.0, y0, 22.5, w=4.0, h=4.0, shutters=False)
    B.gable_roof(b, M["underlay"], M["straw"], x0, x1, y0, y1, wall, wall + rise, overhang=4.0,
                 kind="thatch", ridge=M["straw"])
    top = wall + rise + 13
    B.stone_block(b, M["stone"], M["mortar"], 12, 18, -2, 4, wall - 4, top, course=2.1)
    b.box(M["dark"], (15, 1, top + .6), (7.4, 7.4, 1.2))
    b.box(M["oak"], (8, y0 - 3.2, 2.6), (11, 2.4, .9))
    for x in (4, 12):
        b.box(M["oak"], (x, y0 - 3.2, 1.1), (1.0, 1.0, 2.2))
    B.log_stack(b, M["log"], x0 - 4.5, -1)
    for _ in range(2):
        b.box(M["hay"], (rng.uniform(20, 28), y0 - rng.uniform(3, 6), .5),
              (rng.uniform(2, 3.5), rng.uniform(1, 2), .6), (0, 0, rng.uniform(0, 3)))
    return {"smoke": screen(15, 1, top + 4)}


def cottage_slate(b, M):
    """The pilot's cottage (tools/art/bd_pilot.py): a stone ground floor, a jettied timber
    upper floor, a slate roof over a narrow plan."""
    B = _B()
    rng = b.rng
    w, d, ground, wall, rise, jetty = 54.0, 26.0, 14.0, 32.0, 19.0, 1.4
    x0, x1, y0, y1 = -w / 2, w / 2, -d / 2, d / 2
    B.stone_block(b, M["stone"], M["mortar"], x0, x1, y0, y1, 0, ground, course=2.4)
    b.box(M["dark"], (0, y0 - jetty / 2 - .3, ground + .9), (w + 1.0, jetty + 1.6, 1.8))
    b.box(M["plaster"], (0, (y0 - jetty + y1) / 2, (ground + wall) / 2),
          (w, d + jetty, wall - ground))
    B.timber_frame(b, M["dark"], M["beam"], x0, x1, y0 - jetty, ground + 1.8, wall,
                   [x0 + .9, -14, 0, 14, x1 - .9], rails=(.3,))
    for x in (-20, -7, 7, 20):
        B.window(b, M, x, y0 - jetty, 22.5, w=4.4, h=5.4, shutters=x in (-7, 20))
    B.door(b, M, -11, y0, z0=0.0, h=12.0, w=6.5)
    B.window(b, M, 9, y0, 7.0, w=4.4, h=4.6, shutters=False)
    B.gable_roof(b, M["underlay"], M["slate"], x0, x1, y0 - jetty, y1, wall, wall + rise,
                 overhang=3.0, kind="slate", ridge=M["slate"], verge=M["dark"])
    top = wall + rise + 12
    B.stone_block(b, M["stone"], M["mortar"], -20, -14, -2, 4, wall - 4, top, course=2.1)
    b.box(M["dark"], (-17, 1, top + .6), (7.4, 7.4, 1.2))
    b.box(M["oak"], (5, y0 - 3.4, 3.0), (11, 2.6, .9))
    for x in (1, 9):
        b.box(M["oak"], (x, y0 - 3.4, 1.3), (1.0, 1.0, 2.6))
    for _ in range(3):
        b.box(M["stone"], (rng.uniform(14, 24), y0 - rng.uniform(2, 6), .4),
              (rng.uniform(1.5, 3), rng.uniform(1, 2), .8))
    return {"smoke": screen(-17, 1, top + 4)}


def barn(b, M):
    """The pilot's barn: tall boards on a stone plinth, a loft door under a hoist beam."""
    B = _B()
    rng = b.rng
    w, d, wall, rise = 76.0, 28.0, 36.0, 20.0
    x0, x1, y0, y1 = -w / 2, w / 2, -d / 2, d / 2
    B.stone_block(b, M["stone"], M["mortar"], x0 - 1, x1 + 1, y0 - 1, y1 + 1, 0, 5.0, course=2.5)
    b.box(M["planks"], (0, 0, (5 + wall) / 2), (w - 1, d - 1, wall - 5))
    B.boards(b, M["planks"], x0, x1, y0, 5, wall)
    for px in (x0 + .9, -21, 21, x1 - .9):
        b.box(M["dark"], (px, y0 - .8, (5 + wall) / 2), (2.2, 1.6, wall - 5))
    b.box(M["beam"], (0, y0 - .9, wall - .9), (w + 2, 1.8, 1.8))
    b.box(M["beam"], (0, y0 - .9, 5.9), (w, 1.4, 1.6))
    b.box(M["beam"], (0, y0 - .9, 24.5), (w, 1.4, 1.6))
    B.door(b, M, 2.0, y0 - 1.3, w=21.0, h=18.0, z0=5.0, leaves=2)
    B.door(b, M, 2.0, y0 - 1.3, w=7.5, h=7.5, z0=26.0)
    b.beam(M["beam"], (2.0, y0 - 1.0, wall - 1.5), (2.0, y0 - 9.0, wall - 1.5), 1.8, 1.8)
    b.box(M["iron"], (2.0, y0 - 8.4, wall - 4.5), (.3, .3, 5.0))
    B.gable_roof(b, M["underlay"], M["straw"], x0, x1, y0, y1, wall, wall + rise, overhang=4.0,
                 kind="thatch", ridge=M["straw"])
    for _ in range(3):
        b.box(M["hay"], (rng.uniform(-30, -20), y0 - rng.uniform(4, 9), .5),
              (rng.uniform(2, 4), rng.uniform(1, 3), .6), (0, 0, rng.uniform(0, 3)))
    B.log_stack(b, M["log"], x1 + 5.0, -2, rows=(2, 1), r=2.4)
    return {}


def chapel(b, M):
    """A limestone chapel: a west bell tower with a slate spire, a buttressed nave with
    lancets, a round apse, graves in the churchyard."""
    B = _B()
    rng = b.rng
    nx0, nx1, y0, y1, wall, rise = -14.0, 40.0, -12.0, 12.0, 30.0, 20.0
    B.stone_block(b, M["stone"], M["mortar"], nx0, nx1, y0, y1, 0, wall, course=3.0)
    for x in (-1.0, 13.0, 27.0):
        B.lancet(b, M, x + 6.5, y0, 10.0, w=3.0, h=11.0)
    for x in (-1.0, 13.0, 27.0, 39.0):
        B.stone_block(b, M["stone"], M["mortar"], x - 1.8, x + 1.8, y0 - 3.2, y0, 0, wall - 9,
                      course=3.0)
        b.box(M["stone"], (x, y0 - 1.6, wall - 8.4), (4.2, 3.8, 1.2))
    B.gable_roof(b, M["underlay"], M["slate"], nx0, nx1, y0, y1, wall, wall + rise,
                 overhang=2.0, kind="slate", ridge=M["slate"])
    B.round_ashlar(b, M["stone"], M["mortar"], nx1 + 1, 0, 10.5, 10.5, 0, wall - 6, course=3.0)
    B.cone_roof(b, M["underlay"], M["slate"], nx1 + 1, 0, wall - 6, 10.5, 12.0, overhang=1.5)
    tx0, tx1, ty0, ty1, th = -36.0, -14.0, -11.0, 11.0, 64.0
    B.stone_block(b, M["stone"], M["mortar"], tx0, tx1, ty0, ty1, 0, th, course=3.0)
    for k in (-1, 1):
        x = (tx0 + tx1) / 2 + k * 4.5
        b.box(M["void"], (x, ty0 + .2, th - 9), (3.4, 1.2, 9.0))
        b.beam(M["stone"], (x - 2.4, ty0 - .4, th - 4.5), (x, ty0 - .4, th - 2.6), 1.4, 1.4)
        b.beam(M["stone"], (x + 2.4, ty0 - .4, th - 4.5), (x, ty0 - .4, th - 2.6), 1.4, 1.4)
    b.box(M["stone"], ((tx0 + tx1) / 2, ty0 - .5, th - 14), (tx1 - tx0 + 1, 2.0, 1.2))
    b.box(M["stone"], ((tx0 + tx1) / 2, 0, th + .6), (tx1 - tx0 + 1.6, ty1 - ty0 + 1.6, 1.2))
    cx = (tx0 + tx1) / 2
    B.pyramid_roof(b, M["underlay"], M["slate"], cx, 0, (tx1 - tx0) / 2, th + 1.2, 34.0)
    top = th + 1.2 + 34.0
    b.box(M["iron"], (cx, 0, top + 4), (.8, .8, 8.0))
    b.box(M["iron"], (cx, 0, top + 5.5), (4.5, .8, .8))
    B.door(b, M, cx, ty0, z0=0.0, h=13.0, w=6.5)
    B.lancet(b, M, cx, ty0, 26.0, w=2.6, h=8.0)
    for i in range(4):
        x, y = -2 + i * 12 + rng.uniform(-2, 2), y0 - 22 + (i % 2) * 5
        b.box(M["stone"], (x, y, 4.0), (5.0, 1.6, 8.0), (0, rng.uniform(-.08, .08), 0))
        b.box(M["stone"], (x, y, 8.4), (2.0, 1.4, 1.0))
    return {}


def watchtower(b, M):
    """A round stone watchtower: a battered base, arrow slits, a corbelled parapet with
    merlons round a slate cone."""
    B = _B()
    cx, cy, r, h = 0.0, 4.0, 17.0, 82.0
    B.round_ashlar(b, M["stone"], M["mortar"], cx, cy, r + 2.5, r + 2.5, 0, 6, course=3.0)
    B.round_ashlar(b, M["stone"], M["mortar"], cx, cy, r + .8, r, 6, h, course=3.2)
    for i in range(14):
        a = math.pi + .2 + i * (math.pi - .4) / 13
        out = (math.cos(a), math.sin(a))
        b.box(M["stone"], (cx + out[0] * (r + 1.0), cy + out[1] * (r + 1.0), h + 1.5),
              (2.4, 2.4, 3.0), (0, 0, a))
    B.round_ashlar(b, M["stone"], M["mortar"], cx, cy, r + 2.4, r + 2.4, h + 3, h + 8,
                   course=2.5)
    B.merlons(b, M["stone"], cx, cy, r + 2.4, h + 8, count=12, size=(5.0, 2.6, 5.0))
    B.cone_roof(b, M["underlay"], M["slate"], cx, cy, h + 6, r - 1.0, 28.0, overhang=1.0)
    b.box(M["iron"], (cx, cy, h + 6 + 28 + 4), (.7, .7, 8.0))
    B.door(b, M, cx, cy - r - .4, z0=6.0, h=12.0, w=6.0)
    b.box(M["stone"], (cx, cy - r - 4, 3.0), (10, 6, 6.0))
    for a, z in ((-1.85, 36.0), (-1.25, 52.0), (-2.2, 66.0), (-.95, 70.0)):
        B.slit(b, M["void"], cx, cy, r, a, z)
    return {}


def foundry(b, M):
    """A bell foundry: a stone shop with a wide open front glowing at the hearth, a tile
    roof, a tall brick stack, a mould and its lifting frame in the yard."""
    B = _B()
    rng = b.rng
    x0, x1, y0, y1, wall, rise = -42.0, 22.0, -15.0, 15.0, 26.0, 18.0
    ox0, ox1, oh = -28.0, -2.0, 18.0
    b.box(M["mortar"], ((x0 + x1) / 2, 0, wall / 2), (x1 - x0 - .6, y1 - y0 - .6, wall))
    B.ashlar(b, M["stone"], x0, ox0, y0 + .9, 0, wall, 2.8, face=-1, depth=1.8)
    B.ashlar(b, M["stone"], ox1, x1, y0 + .9, 0, wall, 2.8, face=-1, depth=1.8)
    B.ashlar(b, M["stone"], ox0, ox1, y0 + .9, oh, wall, 2.8, face=-1, depth=1.8)
    B.ashlar(b, M["stone"], y0, y1, x0 + .9, 0, wall, 2.8, face=-1, depth=1.8, along='y')
    B.ashlar(b, M["stone"], y0, y1, x1 - .9, 0, wall, 2.8, face=1, depth=1.8, along='y')
    # the dark inside stands in front of the shop's core, a little behind the stone face
    b.box(M["void"], ((ox0 + ox1) / 2, y0 - .2, oh / 2), (ox1 - ox0, 1.0, oh))
    b.box(M["glow"], ((ox0 + ox1) / 2 - 4, y0 - .8, 2.4), (8, .6, 3.0))
    b.box(M["stone"], ((ox0 + ox1) / 2 - 4, y0 - 1.4, .8), (11, 1.6, 1.6))
    b.box(M["beam"], ((ox0 + ox1) / 2, y0 - .6, oh + 1.0), (ox1 - ox0 + 4, 2.2, 2.0))
    for x in (ox0 - .8, ox1 + .8):
        b.box(M["beam"], (x, y0 - .6, oh / 2), (2.0, 2.0, oh))
    B.gable_roof(b, M["underlay"], M["tile"], x0, x1, y0, y1, wall, wall + rise, overhang=2.5,
                 kind="tile", ridge=M["tile"], verge=M["dark"])
    sx, sy, top = 32.0, 8.0, 96.0
    B.round_ashlar(b, M["brick"], M["mortar"], sx, sy, 8.5, 6.5, 0, top, course=2.0,
                   long=(1.0, 1.6))
    b.log(M["soot"], (sx, sy, top - 10), (sx, sy, top + .5), 6.9, 14)
    b.log(M["soot"], (sx, sy, top - .5), (sx, sy, top + 1.6), 7.4, 14)
    mx, my = -50.0, -28.0
    for i, rr in enumerate((6.5, 5.2, 3.8, 2.2)):
        b.log(M["bronze"], (mx, my, i * 3.0), (mx, my, i * 3.0 + 3.0), rr, 14)
    for x in (mx - 11, mx + 11):
        b.box(M["oak"], (x, my, 13), (1.8, 1.8, 26))
    b.box(M["oak"], (mx, my, 26.5), (25, 2.0, 2.0))
    b.box(M["iron"], (mx, my, 20), (.4, .4, 12))
    B.log_stack(b, M["log"], 12.0, -26.0, rows=(3, 2), r=2.4)
    for _ in range(5):
        b.box(M["soot"], (rng.uniform(-30, 0), y0 - rng.uniform(3, 9), .3),
              (rng.uniform(2, 4), rng.uniform(1.5, 3), .5), (0, 0, rng.uniform(0, 3)))
    return {"smoke": screen(sx, sy, top + 6), "glow": [round((ox0 + ox1) / 2, 2), 10.0]}


def windmill(b, M):
    """A tower mill: a tapering limestone tower, a thatched cap, the sails' hub on the south
    (the game turns the sails on it)."""
    B = _B()
    cx, cy, h = 0.0, 4.0, 66.0
    B.round_ashlar(b, M["stone"], M["mortar"], cx, cy, 19.0, 13.5, 0, h, course=3.0)
    b.log(M["dark"], (cx, cy, h - 1), (cx, cy, h + 2.5), 15.5, 18)
    B.cone_roof(b, M["underlay"], M["straw"], cx, cy, h + 2.5, 14.0, 20.0, kind="thatch",
                overhang=2.5)
    hub = (cx, cy - 18.5, h - 3)
    b.log(M["dark"], (cx, cy - 12, h - 3), hub, 2.6, 10)
    b.box(M["dark"], hub, (4.6, 1.6, 4.6))
    B.door(b, M, cx, cy - 18.6, z0=0.0, h=12.0, w=6.5)
    B.window(b, M, cx + 3, cy - 16.0, 38.0, w=3.0, h=4.0, shutters=False)
    B.log_stack(b, M["log"], -22.0, -14.0, rows=(2, 1), r=2.2)
    b.box(M["hay"], (17, -16, 1.6), (6, 4, 3.2))
    b.box(M["hay"], (21, -12, 1.4), (5, 4, 2.8), (0, 0, .4))
    return {"axle": screen(*hub)}


def ruin(b, M):
    """A burnt cottage: a stone shell broken to ragged heights, charred beams fallen across,
    rubble and ash."""
    B = _B()
    rng = b.rng
    x0, x1, y0, y1 = -26.0, 26.0, -14.0, 14.0
    for _ in range(9):
        b.box(M["ash"], (rng.uniform(-20, 20), rng.uniform(-10, 10), .15),
              (rng.uniform(8, 16), rng.uniform(6, 12), .3), (0, 0, rng.uniform(0, 3)))
    # the gable end standing on the west, the rest broken lower and lower to the east
    B.stone_block(b, M["stone"], M["mortar"], x0, x0 + 5, y0, y1, 0, 30, course=2.6)
    x = x0 + 5
    while x < x1:
        step = rng.uniform(5, 9)
        top = max(3.0, 26 - (x - x0) * .42 + rng.uniform(-5, 4))
        B.stone_block(b, M["stone"], M["mortar"], x, min(x + step, x1), y0, y0 + 4.0, 0, top,
                      course=2.6)
        x += step
    for yy in (y0 + 4, y0 + 12):
        top = rng.uniform(6, 14)
        B.stone_block(b, M["stone"], M["mortar"], x1 - 4, x1, yy, yy + 8, 0, top, course=2.6)
    B.stone_block(b, M["stone"], M["mortar"], x0 + 5, x1 - 10, y1 - 4, y1, 0, 9, course=2.6)
    b.box(M["void"], (-8, y0 + 1.0, 6.5), (6.5, 1.0, 13))
    b.box(M["void"], (8, y0 + 1.0, 9.5), (4.0, 1.0, 5.0))
    for _ in range(6):
        a = (rng.uniform(-18, 16), rng.uniform(-8, 10), rng.uniform(.5, 3))
        c = (a[0] + rng.uniform(-16, 16), a[1] + rng.uniform(-8, 8), rng.uniform(5, 20))
        b.beam(M["charred"], a, c, 2.2, 2.0)
    for _ in range(16):
        b.box(M["stone"], (rng.uniform(-30, 30), rng.uniform(-22, 18), .8),
              (rng.uniform(2, 4), rng.uniform(1.5, 3), rng.uniform(1, 2.2)),
              (rng.uniform(-.3, .3), rng.uniform(-.3, .3), rng.uniform(0, 3)))
    return {}


BUILDS = [("cottage", cottage), ("cottage_slate", cottage_slate), ("barn", barn),
          ("chapel", chapel), ("watchtower", watchtower), ("foundry", foundry),
          ("windmill", windmill), ("ruin", ruin)]

def _B():
    from bd import build
    return build


# -------------------------------------------------------------------------------- bake ---

def materials():
    from bd import paint
    M = paint.library()
    M["brick"] = paint.material("brick", "8d5a44", vary=.22, mottle=(.85, 1.1), cavity=.7,
                                wear=.25)
    M["soot"] = paint.material("soot", "2c2622", vary=.1, cavity=.4, wear=.1)
    M["charred"] = paint.material("charred", "2d2723", vary=.15, grain=(.4, .4, 2.0),
                                  cavity=.5, wear=.35)
    M["ash"] = paint.material("ash", "3a3430", vary=0, mottle=(.8, 1.15), cavity=.2, wear=0)
    M["bronze"] = paint.material("bronze", "8c6a3a", vary=.1, cavity=.5, wear=.5, rough=.5,
                                 metal=.4)
    glow = paint.material("glow", "e07a32", vary=0, cavity=0, wear=0)
    bsdf = glow.node_tree.nodes.get("Principled BSDF")
    bsdf.inputs["Emission Color"].default_value = (1.0, .42, .12, 1)
    bsdf.inputs["Emission Strength"].default_value = 1.2
    M["glow"] = glow
    return M


def bake():
    from bd import build, look
    from bd.stage import Stage
    rows = math.ceil(len(BUILDS) / COLUMNS)
    stage = Stage(COLUMNS, rows, CELL_W, CELL_H, FOOT, samples=SAMPLES)
    M = materials()
    anchors = []
    for index, (name, make) in enumerate(BUILDS):
        b = build.Builder(seed=300 + index, offset=stage.cell(index))
        anchors.append(make(b, M))
        b.finish(stage.inked, soft=stage.soft)
    stage.bake(RAW)
    density = stage.sheet_density()
    look.finish(RAW, RAW, cell=(CELL_W * density, CELL_H * density))
    RAW.with_suffix(".json").write_text(json.dumps({
        "props": [n for n, _ in BUILDS], "density": density, "anchors": anchors,
    }, indent=1))


# -------------------------------------------------------------------------------- pack ---

PAD = 8
ATLAS_W = 2048


def _kept(sheet, density, replaced):
    """The cells already packed on `sheet` (picture, foot, anchors), but those in `replaced`."""
    from PIL import Image
    entry = json.loads((OUT_DIR / "kit.json").read_text())[sheet]
    if entry["scale"] != density:
        raise SystemExit(f"{sheet}: scale {entry['scale']} is not the bake's {density}")
    atlas = Image.open(OUT_DIR / f"{sheet}.png").convert("RGBA")
    shots = []
    for name, rect, foot, anchors in zip(entry["props"], entry["rects"], entry["feet"],
                                         entry["anchors"]):
        if name not in replaced:
            x, y, w, h = rect
            shots.append((name, atlas.crop((x, y, x + w, y + h)), tuple(foot), anchors))
    return shots


def pack(raw, sheet="buildings", keep=False):
    """Crops the grid's cells to their pictures and shelf-packs them (Pillow, outside Blender)
    into `sheet`.png and its kit.json entry. `keep` packs the cells already on the sheet too
    (bake_hamlet.py adds its farms to buildings.png: one atlas, no extra draw call); a new
    cell replaces the old one of its name."""
    from PIL import Image
    meta = json.loads(raw.with_suffix(".json").read_text())
    density = meta["density"]
    grid = Image.open(raw).convert("RGBA")
    cw, ch = CELL_W * density, CELL_H * density
    shots = _kept(sheet, density, meta["props"]) if keep else []
    for i, name in enumerate(meta["props"]):
        cell = grid.crop(((i % COLUMNS) * cw, (i // COLUMNS) * ch,
                          (i % COLUMNS + 1) * cw, (i // COLUMNS + 1) * ch))
        box = cell.getchannel("A").point(lambda v: 255 if v > 3 else 0).getbbox()
        shot = cell.crop(box)
        foot = ((cw / 2 - box[0]) / density, (ch - FOOT * density - box[1]) / density)
        shots.append((name, shot, foot, meta["anchors"][i]))
    order = sorted(range(len(shots)), key=lambda k: -shots[k][1].height)
    rects = [None] * len(shots)
    x = y = PAD
    shelf = 0
    for k in order:
        im = shots[k][1]
        if x + im.width + PAD > ATLAS_W:
            x, y, shelf = PAD, y + shelf + PAD, 0
        rects[k] = (x, y, im.width, im.height)
        x += im.width + PAD
        shelf = max(shelf, im.height)
    atlas = Image.new("RGBA", (ATLAS_W, y + shelf + PAD), (0, 0, 0, 0))
    for (_, im, *_), (rx, ry, _, _) in zip(shots, rects):
        atlas.alpha_composite(im, (rx, ry))
    atlas.save(OUT_DIR / f"{sheet}.png", optimize=True)
    kit_path = OUT_DIR / "kit.json"
    kit = json.loads(kit_path.read_text())
    kit[sheet] = {
        "scale": density,
        "props": [s[0] for s in shots],
        "rects": [list(r) for r in rects],
        "feet": [[round(s[2][0], 2), round(s[2][1], 2)] for s in shots],
        "anchors": [s[3] for s in shots],
    }
    kit_path.write_text(json.dumps(kit, indent=1, sort_keys=True) + "\n")
    print(f"{sheet}.png", atlas.size)
    if PREVIEW:
        preview(shots, density)


def preview(shots, density):
    """Every building at its game size (BUILDING_SIZE 1.3) on grass, its foot and anchors
    marked: the check that the moving parts sit where the picture has them."""
    from PIL import Image, ImageDraw
    z = 1.3 * 2 / density  # at twice the game's field px, like a 2x screenshot
    imgs = [(s[0], s[1].resize((round(s[1].width * z), round(s[1].height * z)), Image.LANCZOS),
             s[2], s[3]) for s in shots]
    per = 4
    rows = [imgs[i:i + per] for i in range(0, len(imgs), per)]
    width = max(sum(im.width + 24 for _, im, *_ in r) + 24 for r in rows)
    height = sum(max(im.height for _, im, *_ in r) + 24 for r in rows) + 24
    sheet = Image.new("RGBA", (width, height), (104, 116, 78, 255))
    draw = ImageDraw.Draw(sheet)
    y = 24
    for r in rows:
        x = 24
        for _, im, foot, anchors in r:
            sheet.alpha_composite(im, (x, y))
            fx, fy = x + foot[0] * 1.3 * 2, y + foot[1] * 1.3 * 2
            draw.ellipse((fx - 3, fy - 3, fx + 3, fy + 3), outline=(255, 255, 255, 255))
            for ax, ay in anchors.values():
                px, py = fx + ax * 1.3 * 2, fy + ay * 1.3 * 2
                draw.line((px - 6, py, px + 6, py), fill=(255, 40, 40, 255), width=2)
                draw.line((px, py - 6, px, py + 6), fill=(255, 40, 40, 255), width=2)
            x += im.width + 24
        y += max(im.height for _, im, *_ in r) + 24
    sheet.convert("RGB").save(PREVIEW, quality=88)


if __name__ == "__main__":
    if PACK is not None:
        pack(PACK)
    else:
        bake()
