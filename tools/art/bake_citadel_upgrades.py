"""The courtyard's buildings at their second level, built with the Blender framework
(tools/art/bd): every building the player raises in the keep's yard gets a grander picture for
rank 2, even those without a second rank in the rules yet (kept in reserve).

Each upgrade keeps the first level's identity (the same trade, roof material and colours) and
grows: a second storey, a tower or a wing, more of the goods that tell its trade.

    blender -b -t 4 -P tools/art/bake_citadel_upgrades.py -- --raw=/tmp/upgrades.png \
        [--samples=48] [--only=smithy,guild]
    python3 tools/art/bake_citadel_upgrades.py --pack=/tmp/upgrades.png [--preview=/tmp/u.jpg]

The first step renders the grid at bd's density (4 px per world px) and grades it; the second
crops each cell around its foot so that the foot lands where CitadelBuildings.paint() expects
it (centre, 96% down) and writes assets/art/fortress/citadel/<kind>_2.png, graded into the
battle frame like the painted first level (tools/art/grade_citadel.py), and the forge's hearth
for the game's sparks.
"""
import json
import math
import sys
from pathlib import Path

ART = Path(__file__).resolve().parent
ROOT = ART.parents[1]
OUT_DIR = ROOT / "assets/art/fortress/citadel"
sys.path.insert(0, str(ART))

CELL_W, CELL_H, FOOT = 200, 200, 36
COLUMNS = 4
# The painted first level is drawn nearly in elevation; the battle camera (depth .66) would
# turn a two-storey hall into "all roof". The yard set is baked from a lower camera: ground
# depth shows at CAM_DEPTH, heights at CAM_COS (world heights as bd.build lays them).
CAM_DEPTH = .45
CAM_COS = math.sqrt(1 - CAM_DEPTH ** 2)
Y0 = -2.0  # the south face: the foot is the middle of the front wall
FACE = Y0 - 1.0  # openings on a stone face stand on its blocks, not behind them

RAW = Path("/tmp/citadel_upgrades.png")
PACK = None
PREVIEW = None
SAMPLES = 48
ONLY = None
for arg in sys.argv:
    if arg.startswith("--samples="):
        SAMPLES = int(arg[len("--samples="):])
    if arg.startswith("--raw="):
        RAW = Path(arg[len("--raw="):])
    if arg.startswith("--pack="):
        PACK = Path(arg[len("--pack="):])
    if arg.startswith("--preview="):
        PREVIEW = Path(arg[len("--preview="):])
    if arg.startswith("--only="):
        ONLY = arg[len("--only="):].split(",")


def screen(x, y, z):
    """World point to field px from the foot (BattleSpace.project)."""
    return [round(x, 2), round(y * CAM_DEPTH - z * Z_SCALE * CAM_COS, 2)]


Z_SCALE = .998  # bd.build's world height to Blender z (HEIGHT / COS of the battle camera)


def _B():
    from bd import build
    return build


TILED = ("tile", "verdigris")


def hall(b, M, x0, x1, y1, ground, wall, rise, roof="slate", posts=None, jetty=1.2,
         overhang=3.0, upper=True):
    """The common body: a coursed stone ground floor, a jettied timber-framed plaster storey
    (`upper`; else stone to the eave) and a gable roof. Returns the upper face's y."""
    B = _B()
    y0 = Y0
    mid, w, d = (x0 + x1) / 2, x1 - x0, y1 - y0
    if not upper:
        B.stone_block(b, M["stone"], M["mortar"], x0, x1, y0, y1, 0, wall, course=2.8)
        jetty = 0.0
    else:
        B.stone_block(b, M["stone"], M["mortar"], x0, x1, y0, y1, 0, ground, course=2.8)
        b.box(M["dark"], (mid, y0 - jetty / 2 - .3, ground + .9), (w + 1.0, jetty + 1.6, 1.8))
        b.box(M["plaster"], (mid, (y0 - jetty + y1) / 2, (ground + wall) / 2),
              (w, d + jetty, wall - ground))
        span = posts or [x0 + .9 + k * (w - 1.8) / 6 for k in range(7)]
        B.timber_frame(b, M["dark"], M["beam"], x0, x1, y0 - jetty, ground + 1.8, wall, span,
                       rails=(.42,))
    B.gable_roof(b, M["underlay"], M[roof], x0, x1, y0 - jetty, y1, wall, wall + rise,
                 overhang=overhang, kind="tile" if roof in TILED else "slate", ridge=M[roof],
                 verge=M["dark"])
    return y0 - jetty


def chimney(b, M, x, y, z0, top, w=6.0):
    B = _B()
    B.stone_block(b, M["stone"], M["mortar"], x - w / 2, x + w / 2, y - w / 2, y + w / 2, z0,
                  top, course=2.1)
    b.box(M["stone"], (x, y, top + .6), (w + 1.4, w + 1.4, 1.2))
    b.box(M["soot"], (x, y, top + 1.3), (w - 1.6, w - 1.6, .4))
    return screen(x, y, top + 4)


def porch_roof(b, M, cover, x0, x1, y0, y1, z, rise):
    """A gable over a porch whose ridge runs north (a pediment faces the camera): two slabs
    of `cover` and the plaster triangle under them."""
    B = _B()
    half = (x1 - x0) / 2
    angle = math.atan2(rise / B.COS, half)
    slab = math.hypot(half + 1.5, rise / B.COS)
    mid = (x0 + x1) / 2
    for side in (-1, 1):
        cx = mid + side * (half + 1.5) / 2
        b.box(cover, (cx, (y0 + y1) / 2, z + rise / 2 + .6), (slab, y1 - y0 + 2.0, 1.2),
              (0, side * angle, 0))
    B._prism(b, M["plaster"], [(x0, z), (x1, z), (mid, z + rise - .6)], y0 + .2, y1 - y0 - .4)
    b.box(M["dark"], (mid, y0 - .1, z + .4), (x1 - x0 + 1.0, 1.2, 1.4))


def cart(b, M, x, y, load=None):
    """A two-wheeled hand cart, shafts to the west, `load` a callable filling its bed."""
    B = _B()
    b.box(M["planks"], (x, y, 4.6), (13.0, 6.0, 1.0))
    for k in (-1, 1):
        b.box(M["oak"], (x, y + k * 3.0, 5.8), (13.0, .7, 1.8))
    b.beam(M["oak"], (x - 6, y - 2.4, 4.6), (x - 14, y - 2.6, 1.4), .8)
    b.beam(M["oak"], (x - 6, y + 2.4, 4.6), (x - 14, y + 2.6, 1.4), .8)
    B.disc(b, M["iron"], x + 1.0, y - 3.9, 3.4, 3.7, .6, sides=20)
    B.disc(b, M["oak"], x + 1.0, y - 4.4, 3.4, 3.2, .7, sides=20)
    B.disc(b, M["dark"], x + 1.0, y - 4.7, 3.4, .9, .4, sides=10)
    if load:
        load()


# --------------------------------------------------------------------------- the trade ---
# The painted first level tells each trade by one or two props drawn larger than life (the
# anvil, the barrels, the leaf banner, the butt): `HERO` is how much the second level grows
# its own, and the emblems below are cut big enough to read at the game's 110 px.

HERO = 1.7


def lit_window(b, M, x, y, zc, w=5.0, h=6.0, shutters=True):
    """A casement with warm light behind the glass: the house is lived in."""
    B = _B()
    B.window(b, M, x, y, zc, w=w, h=h, shutters=shutters)
    b.box(M["lit"], (x, y - .35, zc), (w - .3, .06, h - .3))


def star(b, mat, x, y, cz, r, points=8, depth=.8):
    """A flat star facing the camera (the guild's)."""
    B = _B()
    outline = []
    for k in range(points * 2):
        a = math.pi / 2 + k * math.pi / points
        rr = r if k % 2 == 0 else r * .45
        outline.append((x + rr * math.cos(a), cz + rr * math.sin(a) * B.ROUND))
    B._prism(b, mat, outline, y, depth)


def leaf(b, M, x, y, cz, s):
    """The healers' leaf: a broad green blade on its stem, the midrib and veins dark."""
    B = _B()
    outline = []
    for k in range(20):
        t = k / 19
        a = t * math.pi
        outline.append((x + math.sin(a) * s * .42, cz - s * .5 + t * s))
    for k in range(19, -1, -1):
        t = k / 19
        a = t * math.pi
        outline.append((x - math.sin(a) * s * .42, cz - s * .5 + t * s))
    B._prism(b, M["leaf_bright"], outline, y, .5)
    b.box(M["leaf_dark"], (x, y - .35, cz - s * .1), (.45, .2, s * 1.1))
    for k in range(3):
        z = cz - s * .25 + k * s * .22
        for side in (-1, 1):
            b.beam(M["leaf_dark"], (x, y - .35, z), (x + side * s * .26, y - .35, z + s * .14),
                   .3, .2)


def blade(b, M, a, c, width=1.1, steel="steel"):
    """A sword from hilt end `a` to point `c`: a steel blade, a gilt cross guard, a grip."""
    a, c = list(a), list(c)
    d = [c[i] - a[i] for i in range(3)]
    grip = [a[i] + d[i] * .2 for i in range(3)]
    b.beam(M[steel], grip, c, width, .35)
    b.beam(M["oak"], a, grip, width * .6, .5)
    n = math.hypot(d[0], d[2]) or 1.0
    px, pz = -d[2] / n, d[0] / n
    g = [grip[0], grip[1] - .2, grip[2]]
    b.beam(M["gold"], (g[0] - px * 3.0, g[1], g[2] - pz * 3.0),
           (g[0] + px * 3.0, g[1], g[2] + pz * 3.0), .9, .5)


def crossed_swords(b, M, x, y, cz, s, steel="white"):
    """Two swords crossed point up, for the soldiers' banners (embroidered pale on the
    cloth, so they read on a dark field)."""
    for side in (-1, 1):
        blade(b, M, (x + side * s * .45, y, cz - s * .5), (x - side * s * .45, y, cz + s * .55),
              width=s * .15, steel=steel)


def signboard(b, M, x, y, z, w, h, side=1):
    """A board hanging from an iron arm off a south face at `y` (east for side 1)."""
    b.box(M["iron"], (x - side * w * .55, y - 1.0, z + h / 2 + 2.0), (w * 1.3, .7, .7))
    for k in (-1, 1):
        b.box(M["iron"], (x + k * w * .35, y - 1.0, z + h / 2 + 1.0), (.3, .3, 2.0))
    b.box(M["oak"], (x, y - 1.2, z), (w, .9, h))
    b.box(M["dark"], (x, y - 1.0, z), (w + 1.0, .7, h + 1.0))
    return y - 1.75


def heater(b, M, x, y, cz, r, field, charge):
    """A heater shield facing the camera, a cross of `charge` on `field`, an iron rim."""
    B = _B()
    outline = [(x - r, cz + r), (x + r, cz + r)]
    for k in range(1, 12):
        t = k / 12
        outline.append((x + r * math.cos(t * math.pi / 2), cz + r - r * 2.1 * math.sin(t * math.pi / 2)))
    outline.append((x, cz - r * 1.25))
    for k in range(11, 0, -1):
        t = k / 12
        outline.append((x - r * math.cos(t * math.pi / 2), cz + r - r * 2.1 * math.sin(t * math.pi / 2)))
    B._prism(b, M["iron"], [(px + (px - x) * .12, pz + (pz - cz) * .12) for px, pz in outline],
             y + .3, .6)
    B._prism(b, field, outline, y - .2, .6)
    b.box(charge, (x, y - .6, cz - r * .1), (r * .42, .3, r * 2.0))
    b.box(charge, (x, y - .6, cz + r * .25), (r * 1.8, .3, r * .42))


def bell(b, M, x, y, z, r):
    """A bronze bell hung by its crown, its mouth flared, the clapper below."""
    for k in range(6):
        t = k / 5
        rr = r * (.45 + .55 * t ** 1.6)
        b.log(M["gold"], (x, y, z - t * r * 1.5), (x, y, z - t * r * 1.5 - r * .32), rr, 16)
    b.log(M["gold"], (x, y, z - r * 1.85), (x, y, z - r * 1.95), r * 1.08, 16)
    b.box(M["iron"], (x, y, z + .8), (r * .5, r * .5, 1.6))
    b.log(M["iron"], (x, y, z - r * 1.9), (x, y, z - r * 2.3), r * .18, 8)


def grain_sack(b, M, x, y, s=3.0, z=0.0):
    """A plump sack of grain: a rounded body, a gathered neck tied with cord, its mouth
    folded over (the painted level's sacks, not boxes)."""
    B = _B()
    with b.scaled((x, y, z), (1.0, .8, 1.15)):
        B.ball(b, M["sackcloth"], (x, y, z + s * .85), s)
    B.ball(b, M["sackcloth"], (x, y, z + s * 2.05), s * .42)
    b.log(M["rope"], (x, y, z + s * 1.78), (x, y, z + s * 1.92), s * .36, 10)
    B.ball(b, M["sackcloth"], (x + s * .15, y - s * .1, z + s * 2.45), s * .34)


def flame(b, mat, x, y, z0, w, h, lean=0.0, depth=.4):
    """A tongue of flame facing the camera: a round belly narrowing to a flicked tip."""
    B = _B()
    # belly (half ellipse) then the two curved flanks up to the tip
    pts = []
    for k in range(9):
        a = math.pi + k * math.pi / 8
        pts.append((x + w / 2 * math.cos(a), z0 + h * .22 + h * .22 * math.sin(a)))
    for k in range(1, 7):
        t = k / 6
        pts.append((x + w / 2 * (1 - t) ** 1.3 + lean * h * t ** 2, z0 + h * .22 + h * .78 * t))
    for k in range(5, 0, -1):
        t = k / 6
        pts.append((x - w / 2 * (1 - t) ** 1.1 + lean * h * t ** 2, z0 + h * .22 + h * .78 * t))
    B._prism(b, mat, pts, y, depth)


def pell(b, M, x, y, h=16.0):
    """A drill pell: an oak post, a leather-bound straw body with a belt, a sackcloth head,
    a crossbar for arms holding a wooden sword and a battered shield (no lantern-yellow
    straw block)."""
    B = _B()
    b.log(M["oak"], (x, y, 0), (x, y, h + 1.0), .8, 8)
    b.box(M["oak"], (x, y + .6, .5), (6.0, 1.4, 1.0))
    with b.scaled((x, y - .4, h * .6), (1.0, .7, 1.35)):
        B.ball(b, M["leather"], (x, y - .4, h * .6), 2.6)
    b.log(M["dark"], (x, y - .4, h * .55), (x, y - .4, h * .55 + .9), 2.45, 14)
    b.box(M["iron"], (x, y - 2.3, h * .55 + .45), (1.0, .4, 1.0))
    B.ball(b, M["sackcloth"], (x, y - .4, h + 1.8), 1.8)
    b.log(M["rope"], (x, y - .4, h + .2), (x, y - .4, h + .7), 1.0, 10)
    b.box(M["oak"], (x, y - .9, h * .8), (11.0, .9, .9))
    for k in (-1, 1):
        b.box(M["rope"], (x + k * 5.0, y - .9, h * .8), (.9, 1.1, 1.3))
    b.beam(M["oak"], (x + 5.2, y - 1.6, h * .8 - 1.0), (x + 7.6, y - 1.6, h * .8 + 6.0), .8, .4)
    b.box(M["oak"], (x + 5.4, y - 1.6, h * .8 - .2), (2.6, .5, .6))
    heater(b, M, x - 5.4, y - 1.4, h * .62, 2.4, M["red"], M["white"])


def butt(b, M, x, y, r=6.6, arrows=3):
    """An archery butt on its trestle: rings straw, red, white, red and gold, leaning back,
    the arrows in it slanting off to the east so they read as shafts, red fletched."""
    B = _B()
    R = B.ROUND
    for k, dx in ((-1, -r * .7), (1, r * .7)):
        b.beam(M["oak"], (x + dx, y - 1.5, 0), (x + dx * .4, y + 1.0, r * R * 1.9), .9)
    b.beam(M["oak"], (x, y + 3.5, 0), (x, y + .8, r * R * 1.8), .9)
    cz = r * R + 1.6
    for i, (name, share) in enumerate((("straw", 1.0), ("red", .8), ("white", .6),
                                       ("red", .4), ("gold", .2))):
        B.disc(b, M[name], x, y - i * .3, cz, r * share, 1.2 if i == 0 else .35, lean=.25)
    for k in range(arrows):
        a = k * 2.1 + .6
        px, pz = x + math.cos(a) * r * .3, cz + math.sin(a) * r * .3 * R
        end = (px + 4.6, y - 4.2, pz + 2.2)
        b.beam(M["oak"], (px, y - 1.4, pz), end, .32)
        b.beam(M["red"], (end[0] - .9, end[1] + .8, end[2] - .45), end, .9, .2)


def tool_rack(b, M, x, y, z):
    """Tongs and hammers hanging on pegs beside the forge."""
    b.box(M["oak"], (x, y - .6, z), (14.0, 1.0, 1.4))
    for k in range(4):
        px = x - 5.4 + k * 3.6
        b.box(M["iron"], (px, y - 1.2, z - .6), (.4, .6, 1.2))
        if k % 2 == 0:
            for side in (-1, 1):
                b.beam(M["iron"], (px, y - 1.4, z - 1.0), (px + side * .9, y - 1.4, z - 8.0), .45)
        else:
            b.box(M["oak"], (px, y - 1.4, z - 4.4), (.6, .6, 7.0))
            b.box(M["iron"], (px, y - 1.4, z - 8.4), (2.8, 1.2, 1.6))


# ------------------------------------------------------------------------------ builds ---
# Each build returns its anchors (field px from the foot) and is drawn about 120 px wide.

def smithy(b, M):
    """The master's forge: a stone hall with a timber upper floor and a slate roof, the
    great hearth glowing in an arched mouth under a broad stone stack, a second smaller stack,
    a lean-to coal shed, the anvil and quench tub before the door, a rack of new blades."""
    B = _B()
    x0, x1, y1 = -46.0, 28.0, 30.0
    face = hall(b, M, x0, x1, y1, 24.0, 46.0, 24.0, roof="slate",
                posts=[x0 + .9, -36, -24, -16, 4, 16, x1 - .9])
    for x in (-30.0, 10.0, 22.0):
        lit_window(b, M, x, face, 35.0, w=4.8, h=6.0, shutters=x != 22.0)
    # the forge mouth: dark inside, the fire low in it, a stone sill
    hx = -6.0
    B.arched_opening(b, M, hx, FACE, 23.0, 23.0, leaves=False)
    # the hearth inside the mouth: a raised stone bed, the coals and tongues of flame, the
    # glow thrown on the jambs
    b.box(M["soot"], (hx, FACE - 1.6, 4.0), (19.0, 2.4, 8.0))
    b.box(M["stone"], (hx, FACE - 3.0, 4.0), (21.0, .8, 8.0))
    b.box(M["ember"], (hx, FACE - 2.2, 8.6), (17.0, 1.4, 1.6))
    for dx, h, lean in ((-5.6, 6.0, -.12), (-2.4, 9.5, .08), (1.0, 11.0, -.06),
                        (4.4, 7.0, .14)):
        flame(b, M["ember"], hx + dx, FACE - 2.2, 8.4, 5.2, h, lean)
        flame(b, M["glow"], hx + dx + .2, FACE - 2.7, 8.6, 2.6, h * .6, lean)
    for k in range(9):
        B.ball(b, M["ember"] if k % 3 else M["glow"], (hx - 7.0 + k * 1.75, FACE - 2.6, 8.8),
               .9)
    b.box(M["hood"], (hx, FACE - 3.0, 19.5), (22.0, 5.0, 2.4))
    tool_rack(b, M, 13.0, FACE, 18.0)
    B.door(b, M, -33.0, FACE, w=7.0, h=14.0)
    # stacks: the hearth's broad one through the roof, a smaller one for the second forge
    smoke = chimney(b, M, hx, 10.0, 40.0, 98.0, w=12.0)
    b.box(M["stone"], (hx, 4.6, 52.0), (14.0, 2.0, 1.6))
    chimney(b, M, 18.0, 12.0, 44.0, 82.0, w=6.0)
    # lean-to coal shed on the east
    sx0, sx1 = x1, x1 + 22.0
    for x in (sx0 + 2.0, sx1 - 1.0):
        b.box(M["oak"], (x, Y0 - 3.0, 10.0), (1.6, 1.6, 20.0))
    B.gable_roof(b, M["underlay"], M["tile"], sx0, sx1, Y0 - 3.0, 16.0, 20.0, 27.0,
                 overhang=2.0, kind="tile", ridge=M["tile"], verge=M["dark"])
    b.box(M["dark"], ((sx0 + sx1) / 2, 14.0, 10.0), (sx1 - sx0, 1.0, 20.0))
    for i in range(7):
        b.box(M["soot"], (sx0 + 5 + (i % 4) * 4.0, Y0 + 2 + (i // 4) * 3.0, 1.0 + (i // 4)),
              (4.6, 4.0, 2.2 + (i % 3)), (0, 0, b.rng.uniform(-.4, .4)))
    B.log_stack(b, M["log"], sx1 - 6.0, 6.0, rows=(3, 2), r=2.2, length=10)
    # the yard, its trade drawn large: the anvil with a hammer on its face, the quench tub,
    # the grindstone, a rack of new blades, iron stock
    ax, ay = hx - 17.0, Y0 - 13.0
    with b.scaled((ax, ay, 0), HERO * 1.45):
        B.anvil(b, M, ax, ay)
        b.box(M["steel"], (ax, ay, 7.35), (5.0, 2.0, .2))
        b.box(M["oak"], (ax + .6, ay - .4, 7.8), (5.4, .7, .7), (0, .12, 0))
        b.box(M["iron"], (ax + 3.4, ay - .4, 8.1), (1.4, 1.6, 2.0))
    tx, ty = -42.0, Y0 - 9.0
    with b.scaled((tx, ty, 0), 1.3):
        b.log(M["oak"], (tx, ty, 0), (tx, ty, 4.0), 3.2, 12)
        b.log(M["water"], (tx, ty, 3.6), (tx, ty, 3.9), 2.7, 12)
        b.log(M["iron"], (tx, ty, 2.6), (tx, ty, 3.1), 3.35, 12)
    with b.scaled((20.0, Y0 - 8.0, 0), 1.05):
        B.disc(b, M["stone"], 20.0, Y0 - 9.0, 6.4, 4.2, 1.6)
        for k in (-1, 1):
            b.box(M["oak"], (20.0 + k * 3.2, Y0 - 8.0, 3.4), (1.0, 1.0, 6.8))
    with b.scaled((40.0, Y0 - 9.0, 0), 1.4):
        rack = (40.0, Y0 - 9.0)
        for k in (-1, 1):
            b.box(M["oak"], (rack[0] + k * 5.0, rack[1], 4.0), (1.2, 1.2, 8.0))
        b.box(M["oak"], (rack[0], rack[1] - .4, 7.2), (12.0, 1.0, 1.0))
        for i in range(4):
            px = rack[0] - 3.6 + i * 2.4
            blade(b, M, (px, rack[1] - 1.4, 11.0), (px + .4, rack[1] - 1.0, .6), width=1.0)
    for i in range(4):
        b.box(M["iron"], (8.0 + i * .8, Y0 - 6.0 - i * .5, .5 + i * .9), (9.0, 1.2, .8),
              (0, 0, .1))
    # the sign: a board with the anvil and crossed hammers
    front = signboard(b, M, x0 - 6.0, face, 31.0, 10.0, 9.0, side=-1)
    b.box(M["iron"], (x0 - 6.0, front, 29.4), (5.0, .4, 1.4))
    b.box(M["iron"], (x0 - 6.0, front, 28.0), (2.0, .4, 1.6))
    b.box(M["iron"], (x0 - 6.0, front, 26.9), (4.0, .4, .8))
    for side in (-1, 1):
        b.box(M["gold"], (x0 - 6.0, front - .1, 32.6), (.6, .3, 6.0), (0, side * .6, 0))
    return {"smoke": smoke, "hearth": screen(hx, Y0, 10.0)}


def warehouse(b, M):
    """The great store: a long stone ground floor with two pairs of cart doors, a timber
    loft with a hoist under a hood, a slate roof; an open shed of crates to the east and the
    yard stacked with barrels, sacks and a loaded cart."""
    B = _B()
    x0, x1, y1 = -48.0, 34.0, 32.0
    face = hall(b, M, x0, x1, y1, 22.0, 48.0, 24.0, roof="slate",
                posts=[x0 + .9, -34, -22, -14, -2, 8, 20, x1 - .9])
    for x in (-28.0, 14.0):
        lit_window(b, M, x, face, 37.0, w=4.4, h=5.0, shutters=x == -28.0)
    B.door(b, M, -30.0, FACE, w=17.0, h=17.0, leaves=2)
    B.door(b, M, 14.0, FACE, w=17.0, h=17.0, leaves=2)
    # the hoist bay: a gabled loft rising through the roof, two loading doors, the beam
    gx0, gx1 = -18.0, 2.0
    gy = face - 2.0
    b.box(M["plaster"], (-8.0, (gy + 20.0) / 2, 58.0), (gx1 - gx0, 20.0 - gy, 24.0))
    B.timber_frame(b, M["dark"], M["beam"], gx0, gx1, gy, 46.0, 70.0,
                   [gx0 + .9, -8.0, gx1 - .9], rails=(.5,), braces=False)
    b.box(M["dark"], (-8.0, gy + .4, 47.0), (gx1 - gx0 + 1.0, 2.0, 1.6))
    porch_roof(b, M, M["slate_slab"], gx0 - 1.5, gx1 + 1.5, gy - 3.0, 22.0, 70.0, 16.0)
    B.door(b, M, -8.0, face, w=8.0, h=10.0, z0=26.0)
    B.door(b, M, -8.0, gy, w=6.0, h=8.0, z0=50.0)
    b.beam(M["beam"], (-8.0, gy, 82.0), (-8.0, gy - 12.0, 82.0), 2.0)
    b.box(M["iron"], (-8.0, gy - 11.0, 64.0), (.3, .3, 36.0))
    b.box(M["dark"], (-8.0, gy - 11.0, 82.0 - 1.6), (2.0, 2.0, 1.4))
    B.sack(b, M["canvas"], -8.0, gy - 11.0, 2.4)
    b.box(M["canvas"], (-8.0, gy - 11.0, 45.0), (3.4, 3.0, 3.6))
    # open shed on the east
    sx0, sx1 = x1, x1 + 20.0
    for x in (sx0 + 2.0, sx1 - 1.0):
        b.box(M["oak"], (x, Y0 - 4.0, 11.0), (1.6, 1.6, 22.0))
    B.gable_roof(b, M["underlay"], M["slate"], sx0, sx1, Y0 - 4.0, 18.0, 22.0, 30.0,
                 overhang=2.0, kind="slate", ridge=M["slate"], verge=M["dark"])
    b.box(M["dark"], ((sx0 + sx1) / 2, 16.0, 11.0), (sx1 - sx0, 1.0, 22.0))
    for i, (dx, dy, dz) in enumerate(((5, 4, 0), (11, 4, 0), (16, 6, 0), (8, 6, 4.4),
                                      (13, 8, 4.4))):
        B.crate(b, M, sx0 + dx, Y0 + dy, 4.6, dz, b.rng.uniform(-.15, .15))
    # the yard, the store's goods drawn large: a pyramid of barrels, a heap of grain sacks
    with b.scaled((-44.0, Y0 - 10.0, 0), HERO * 1.2):
        for x, z in ((-48.4, 0), (-43.6, 0), (-38.8, 0), (-46.0, 5.5), (-41.2, 5.5)):
            B.barrel(b, M, x, Y0 - 10.0, z=z)
    with b.scaled((-8.0, Y0 - 10.0, 0), HERO * 1.15):
        for x, y, r in ((-10.2, -7.0, 2.8), (-5.4, -7.4, 2.8), (-12.8, -10.0, 3.0),
                        (-7.8, -11.0, 3.2), (-2.8, -10.2, 2.9)):
            grain_sack(b, M, x, Y0 + y, r)
    with b.scaled((44.0, Y0 - 10.0, 0), 1.25):
        cart(b, M, 44.0, Y0 - 10.0, lambda: (B.crate(b, M, 41.5, Y0 - 10.0, 4.2, 5.2),
                                            grain_sack(b, M, 47.0, Y0 - 10.0, 1.9, 5.1)))
    front = signboard(b, M, 28.0, face, 36.0, 9.0, 8.0)
    B.barrel(b, M, 28.0, front - 2.0, r=2.2, h=5.0, z=33.6)
    return {}


def guild(b, M):
    """The guild hall: a limestone palace with a domed centre in the guild's purple slate,
    a gilt lantern, two winged halls, pinnacles, lancets, the gold star over a great arched
    door and the guild's banners."""
    B = _B()
    cx0, cx1, y1 = -22.0, 22.0, 30.0
    B.stone_block(b, M["stone"], M["mortar"], cx0, cx1, Y0, y1, 0, 52.0, course=3.0)
    B.round_ashlar(b, M["stone"], M["mortar"], 0, 14.0, 16.0, 16.0, 52.0, 63.0, course=2.6)
    for i in range(6):
        a = math.pi + .45 + i * (math.pi - .9) / 5
        B.slit(b, M["lit"], 0, 14.0, 16.0, a, 57.5, h=6.0, w=2.0)
    b.log(M["stone"], (0, 14.0, 62.0), (0, 14.0, 64.0), 17.4, 24)
    B.dome_roof(b, M["underlay"], M["purple"], 0, 14.0, 64.0, 16.5, 22.0)
    b.log(M["gold"], (0, 14.0, 85.0), (0, 14.0, 92.0), 2.6, 12)
    B.cone_roof(b, M["underlay"], M["gold"], 0, 14.0, 92.0, 2.8, 4.0, overhang=.6)
    B.ball(b, M["gold"], (0, 14.0, 98.5), 1.4)
    b.box(M["gold"], (0, 14.0, 102.0), (.5, .5, 5.0))
    # wings
    for side in (-1, 1):
        wx0, wx1 = (cx0 - 32.0, cx0) if side < 0 else (cx1, cx1 + 32.0)
        B.stone_block(b, M["stone"], M["mortar"], wx0, wx1, Y0 + 2.0, y1 - 4.0, 0, 40.0,
                      course=3.0)
        B.gable_roof(b, M["underlay"], M["purple"], wx0, wx1, Y0 + 2.0, y1 - 4.0, 40.0, 58.0,
                     overhang=2.0, kind="slate", ridge=M["purple"], verge=M["stone"])
        for x in ((wx0 + wx1) / 2 - 8.0, (wx0 + wx1) / 2 + 8.0):
            B.lancet(b, M, x, FACE + 2.0, 8.0, w=4.0, h=14.0)
            b.box(M["stained"], (x, FACE + 1.6, 15.0), (3.2, .4, 12.0))
        B.banner(b, M["purple_cloth"], M["gold"], (wx0 + wx1) / 2, Y0 + 2.0, 37.0, w=9.0,
                 h=18.0)
        star(b, M["gold"], (wx0 + wx1) / 2, Y0 + .2, 29.0, 3.2)
        # pinnacles at the centre's corners
        px = cx0 if side < 0 else cx1
        B.stone_block(b, M["stone"], M["mortar"], px - 3.0, px + 3.0, Y0 - 3.0, Y0 + 3.0, 0,
                      60.0, course=3.0)
        B.pyramid_roof(b, M["underlay"], M["purple"], px, Y0, 3.0, 60.0, 9.0, overhang=.6)
        B.ball(b, M["gold"], (px, Y0, 70.5), 1.1)
    B.arched_opening(b, M, 0, FACE, 13.0, 23.0)
    for k in (-1, 1):
        b.box(M["stone"], (k * 9.5, Y0 - 1.2, 12.0), (2.4, 2.4, 24.0))
    for x in (-12.0, 12.0):
        B.lancet(b, M, x, FACE, 30.0, w=3.6, h=13.0)
        b.box(M["stained"], (x, FACE - .4, 36.0), (2.8, .4, 11.0))
    # the guild's great gilt star over the door and a cornice
    B.disc(b, M["purple_cloth"], 0, Y0 - 1.2, 40.0, 9.0, .5)
    star(b, M["gold"], 0, Y0 - 1.8, 40.0, 8.4)
    B.ball(b, M["gold"], (0, Y0 - 2.4, 40.0), 1.8)
    # a counting table before the door: coin chests and scales
    with b.scaled((0, Y0 - 12.0, 0), HERO):
        b.box(M["oak"], (0, Y0 - 12.0, 4.0), (16.0, 5.0, 1.0))
        for k in (-1, 1):
            b.box(M["oak"], (k * 7.0, Y0 - 12.0, 2.0), (1.0, 4.0, 4.0))
        b.box(M["purple_cloth"], (0, Y0 - 14.6, 3.2), (16.4, .3, 2.0))
        for x in (-5.0, 5.0):
            b.box(M["oak"], (x, Y0 - 12.0, 6.2), (4.6, 3.4, 3.4))
            b.box(M["gold"], (x, Y0 - 13.8, 6.4), (4.8, .3, .6))
            for k in range(3):
                B.disc(b, M["gold"], x - 1.2 + k * 1.2, Y0 - 12.4, 8.3 + (k % 2) * .4, .9, .5)
        b.box(M["gold"], (0, Y0 - 12.0, 8.0), (.4, .4, 7.0))
        b.box(M["gold"], (0, Y0 - 12.0, 11.4), (6.0, .4, .4))
        for k in (-1, 1):
            B.disc(b, M["gold"], k * 3.0, Y0 - 12.4, 8.6, 1.3, .3)
    b.box(M["stone"], (0, Y0 - .9, 51.5), (cx1 - cx0 + 3.0, 2.6, 1.6))
    for i in range(2):
        b.box(M["stone"], (0, Y0 - 3.0 - i * 3.0, .5 + i * 1.0), (24.0 - i * 6, 3.4, 1.0 + i))
    return {}


def infirmary(b, M):
    """The hospital: a long two-storey house under a green-glazed roof, a columned porch with
    the leaf banner, herb beds of lavender and sage, linen drying on a line."""
    B = _B()
    x0, x1, y1 = -48.0, 44.0, 30.0
    face = hall(b, M, x0, x1, y1, 22.0, 44.0, 22.0, roof="verdigris",
                posts=[x0 + .9, -38, -26, -14, 14, 26, 34, x1 - .9])
    for x in (-38.0, -26.0, 26.0, 36.0):
        lit_window(b, M, x, face, 33.0, w=4.6, h=6.0, shutters=True)
        lit_window(b, M, x, FACE, 11.0, w=4.6, h=6.0, shutters=False)
    for x in (-36.0, 36.0):
        chimney(b, M, x, 14.0, 40.0, 76.0)
    # the porch
    px0, px1 = -13.0, 13.0
    for x in (px0 + 1.4, -4.5, 4.5, px1 - 1.4):
        b.log(M["stone"], (x, Y0 - 9.0, 1.2), (x, Y0 - 9.0, 21.0), 1.3, 12)
        b.box(M["stone"], (x, Y0 - 9.0, .6), (3.4, 3.4, 1.2))
        b.box(M["stone"], (x, Y0 - 9.0, 21.6), (3.4, 3.4, 1.2))
    b.box(M["stone"], (0, Y0 - 5.0, 22.8), (px1 - px0 + 2.0, 10.0, 1.6))
    porch_roof(b, M, M["verdigris_slab"], px0 - 1.0, px1 + 1.0, Y0 - 11.0, Y0, 23.6, 11.0)
    # the healers' sign: a great linen banner with the green leaf over the porch
    B.banner(b, M["white"], M["gold"], 0, Y0 - 11.0, 40.0, w=13.0, h=17.0)
    leaf(b, M, 0, Y0 - 13.0, 32.0, 10.0)
    B.arched_opening(b, M, 0, FACE, 9.0, 16.0)
    for i in range(3):
        b.box(M["stone"], (0, Y0 - 11.0 - i * 2.6, .4 + i * .6 - 1.0), (28.0 - i * 3, 3.0, 1.0))
    # herb planters before the house, lavender and sage, drawn large
    for x, flower in ((-30.0, M["lavender"]), (-19.0, M["leaf_bright"]), (19.0, M["lavender"])):
        with b.scaled((x, Y0 - 10.0, 0), HERO * 1.3):
            b.box(M["planks"], (x, Y0 - 10.0, 1.6), (8.0, 4.0, 3.2))
            for k in (-1, 1):
                b.box(M["dark"], (x + k * 3.8, Y0 - 12.1, 1.6), (.7, .5, 3.4))
            b.box(M["soil"], (x, Y0 - 10.0, 3.3), (7.2, 3.2, .4))
            for i in range(6):
                px = x - 3.0 + i * 1.2
                B.ball(b, M["leaf"], (px, Y0 - 10.2, 4.6), 1.3)
                if flower is M["lavender"]:
                    b.box(flower, (px + .2, Y0 - 10.4, 6.8 + (i % 2) * .6), (.7, .7, 2.6))
                else:
                    B.ball(b, flower, (px, Y0 - 10.4, 6.0), 1.0)
    lx0, lx1 = 32.0, 52.0
    for x in (lx0, lx1):
        b.log(M["oak"], (x, Y0 - 8.0, 0), (x, Y0 - 8.0, 16.0), .6, 7)
    b.beam(M["rope"], (lx0, Y0 - 8.0, 15.5), (lx1, Y0 - 8.0, 15.5), .25)
    for i, x in enumerate((35.0, 41.0, 47.0)):
        b.box(M["white"], (x, Y0 - 8.2, 12.0), (5.0, .4, 7.0 - i % 2), (0, 0, .05 * (i - 1)))
    B.barrel(b, M, -46.0, Y0 - 6.0)
    return {}


def barracks(b, M):
    """The garrison's quarters: a long stone house of two storeys under red tiles, a square
    corner tower with merlons and a slate cap, the garrison's blue banners, shields on the
    wall, pells and a spear rack in the drill yard."""
    B = _B()
    x0, x1, y1 = -60.0, 30.0, 28.0
    hall(b, M, x0, x1, y1, 0.0, 44.0, 22.0, roof="tile", upper=False)
    for x in (-38.0, -26.0, 2.0, 24.0):
        lit_window(b, M, x, FACE, 33.0, w=4.0, h=5.6, shutters=False)
    for x in (-26.0, 24.0):
        lit_window(b, M, x, FACE, 13.0, w=3.6, h=4.6, shutters=False)
    B.arched_opening(b, M, -38.0, FACE, 9.0, 17.0)
    B.arched_opening(b, M, 2.0, FACE, 9.0, 17.0)
    b.box(M["stone"], ((x0 + x1) / 2, Y0 - .8, 23.0), (x1 - x0, 1.8, 1.4))
    # the garrison's colours: great blue banners with crossed swords flanking the doors
    for x in (-50.0, -12.0, 14.0):
        B.banner(b, M["blue"], M["gold"], x, FACE - .6, 40.0, w=12.0, h=24.0)
        crossed_swords(b, M, x, FACE - 2.7, 29.5, 11.0)
    for i, x in enumerate((-32.0, 8.0)):
        heater(b, M, x, FACE - .6, 24.0, 3.6, M["white"] if i else M["red"], M["blue"])
    for x in (-64.0, -50.0, -26.0):
        chimney(b, M, x + 8.0, 16.0, 40.0, 72.0, w=5.0)
    # the tower
    tx0, tx1, ty0, ty1, th = 28.0, 50.0, Y0 - 3.0, 20.0, 74.0
    B.stone_block(b, M["stone"], M["mortar"], tx0, tx1, ty0, ty1, 0, th, course=3.0)
    for i in range(6):
        b.box(M["stone"], (tx0 + 1.8 + i * 3.7, ty0 - 1.0, th - 1.2), (2.4, 2.4, 3.0))
    B.stone_block(b, M["stone"], M["mortar"], tx0 - 1.4, tx1 + 1.4, ty0 - 2.0, ty1 + 1.4, th,
                  th + 5.0, course=2.5)
    B.crenels(b, M["stone"], tx0 - 1.4, tx1 + 1.4, ty0 - 2.0, th + 5.0, size=(4.0, 2.6, 4.0),
              gap=2.6)
    B.pyramid_roof(b, M["underlay"], M["slate"], (tx0 + tx1) / 2, (ty0 + ty1) / 2, 9.5,
                   th + 5.0, 22.0, overhang=.8)
    B.pennant(b, M["blue"], M["iron"], (tx0 + tx1) / 2, (ty0 + ty1) / 2, th + 27.0, 8.0,
              length=10.0)
    for z in (18.0, 38.0, 56.0):
        b.box(M["void"], ((tx0 + tx1) / 2, ty0 + .1, z), (1.6, 1.0, 6.0))
    lit_window(b, M, (tx0 + tx1) / 2, ty0, 64.0, w=3.6, h=4.6, shutters=False)
    # the drill yard, drawn large: the spear rack before the door, two pells
    with b.scaled((-25.0, Y0 - 11.0, 0), HERO):
        B.spear_rack(b, M, -25.0, Y0 - 11.0, count=6, h=18.0, w=10.0)
    with b.scaled((-50.0, Y0 - 12.0, 0), 1.5):
        pell(b, M, -50.0, Y0 - 12.0)
    with b.scaled((20.0, Y0 - 12.0, 0), 1.5):
        pell(b, M, 20.0, Y0 - 12.0)
    B.barrel(b, M, 40.0, Y0 - 9.0)
    for i in range(3):
        b.beam(M["oak"], (36.0 + i * 1.2, Y0 - 9.0, 5.0), (35.0 + i * 1.9, Y0 - 8.0, 13.0), .5)
    return {}


def tenement(b, M):
    """The rent house grown to three storeys: a stone ground floor with an open shop under a
    striped awning, two jettied timber floors with flower boxes, a tiled roof with two
    stacks, a lantern on an iron arm."""
    B = _B()
    x0, x1, y1 = -34.0, 34.0, 26.0
    B.stone_block(b, M["stone"], M["mortar"], x0, x1, Y0, y1, 0, 20.0, course=2.6)
    faces = []
    z = 20.0
    for k, top in enumerate((38.0, 56.0)):
        jetty = 1.5 * (k + 1)
        y = Y0 - jetty
        b.box(M["dark"], (0, y + .45, z + .9), (x1 - x0 + 1.0, 2.6, 1.8))
        b.box(M["plaster"], (0, (y + y1) / 2, (z + top) / 2), (x1 - x0, y1 - y, top - z))
        B.timber_frame(b, M["dark"], M["beam"], x0, x1, y, z + 1.8, top,
                       [x0 + .9, -22, -11, 0, 11, 22, x1 - .9], rails=(.45,))
        for x in (-27.0, -6.0, 6.0, 27.0) if k == 0 else (-17.0, 0.0, 17.0):
            lit_window(b, M, x, y, z + 9.5, w=4.4, h=6.0, shutters=True)
            B.bed(b, M["oak"], M["leaf"], x, y - 1.8, 6.0, 1.6, clumps=3, flower=M["red"])
        faces.append(y)
        z = top
    B.gable_roof(b, M["underlay"], M["tile"], x0, x1, faces[-1], y1, 56.0, 78.0,
                 overhang=3.0, kind="tile", ridge=M["tile"], verge=M["dark"])
    smoke = chimney(b, M, -22.0, 12.0, 50.0, 88.0, w=5.0)
    chimney(b, M, 22.0, 12.0, 50.0, 86.0, w=5.0)
    # the shop
    B.arched_opening(b, M, -12.0, FACE, 18.0, 16.0, leaves=False)
    # the stall before the shop, its goods drawn large: apples, cabbages, loaves, pumpkins
    with b.scaled((-12.0, Y0 - 7.0, 0), HERO):
        b.box(M["oak"], (-12.0, Y0 - 7.0, 4.0), (14.0, 4.6, 1.0))
        for k in (-1, 1):
            b.box(M["oak"], (-12.0 + k * 6.2, Y0 - 7.0, 2.0), (1.0, 4.0, 4.0))
        for i, goods in enumerate(("apple", "leaf_bright", "bread", "pumpkin")):
            cx = -17.0 + i * 3.4
            b.box(M["planks"], (cx, Y0 - 7.0, 5.2), (3.0, 3.2, 1.4))
            for k in range(4):
                B.ball(b, M[goods], (cx - .7 + (k % 2) * 1.4, Y0 - 7.4 + (k // 2) * 1.0,
                                     6.4 + (k // 2) * .5), .85)
        B.barrel(b, M, -21.0, Y0 - 9.0, r=1.6, h=3.6)
        for k in range(3):
            B.ball(b, M["apple"], (-21.4 + k * .8, Y0 - 9.0, 3.9), .7)
    for i in range(8):
        cloth = M["red"] if i % 2 else M["white"]
        b.box(cloth, (-19.0 + i * 2.0, Y0 - 4.0, 18.5), (2.0, 8.0, .5), (-.38, 0, 0))
    for i in range(8):
        cloth = M["red"] if i % 2 else M["white"]
        b.box(cloth, (-19.0 + i * 2.0, Y0 - 7.8, 16.4), (2.0, .4, 1.8))
    B.arched_opening(b, M, 14.0, FACE, 8.0, 14.0)
    lit_window(b, M, 26.0, FACE, 9.0, w=4.0, h=5.0, shutters=False)
    b.box(M["iron"], (x1 + 3.0, faces[0] - 1.0, 30.0), (6.0, .6, .6))
    b.box(M["iron"], (x1 + 5.0, faces[0] - 1.0, 27.0), (.4, .4, 5.0))
    b.box(M["glow"], (x1 + 5.0, faces[0] - 1.0, 23.6), (2.2, 2.2, 3.0))
    for x, y in ((-30.0, -7.0), (-26.0, -9.0)):
        B.barrel(b, M, x, Y0 + y, r=2.0, h=4.6)
    B.crate(b, M, 28.0, Y0 - 7.0, 4.0)
    return {"smoke": smoke}


def quarry(b, M):
    """The stone quarry at full work: a cut outcrop in ledges, a treadwheel crane lifting a
    block over it, stacks of squared blocks, a loaded cart and the masons' ladder."""
    B = _B()
    rng = b.rng
    # the outcrop: a rounded hill of weathered rock (flattened boulders), cut back in square
    # steps on the south where the masons work, grass and shrubs on its crown
    crown = []
    for i in range(16):
        x = -50.0 + i * 4.2 + rng.uniform(-2, 2)
        y = rng.uniform(12.0, 26.0)
        r = rng.uniform(9.0, 13.0) * (1.0 - abs(x + 20.0) / 80.0)
        z = max(2.0, 14.0 - abs(x + 20.0) * .3)
        with b.scaled((x, y, z), (1.2, .9, .8)):
            B.ball(b, M["rock"], (x, y, z), r)
        crown.append((x, y, z + r * .8))
    for x0, x1, top, y in ((-50.0, -34.0, 9.0, 6.0), (-34.0, -12.0, 15.0, 4.0),
                           (-12.0, 8.0, 11.0, 6.0)):
        b.box(M["rock"], ((x0 + x1) / 2, y + 6.0, top / 2), (x1 - x0, 12.0, top))
        B.ashlar(b, M["rock"], x0, x1, y, 0, top, 5.5, face=-1, depth=2.4, rough=.8,
                 long=(1.0, 1.8))
    for x, y, z in crown[1:-1:2]:
        B.ball(b, M["leaf"], (x + rng.uniform(-2, 2), y, z - .6), rng.uniform(1.6, 2.6))
    # treadwheel crane on the east
    wx, wy, wz, wr = 32.0, 2.0, 15.0, 11.0
    for y in (wy - 2.5, wy + 2.5):
        rim = [(wx + wr * math.cos(a), y, wz + wr * math.sin(a) * B.ROUND)
               for a in (math.tau * k / 20 for k in range(20))]
        for k in range(20):
            b.beam(M["oak"], rim[k], rim[(k + 1) % 20], 1.4, 1.2)
        for k in range(0, 20, 4):
            b.beam(M["oak"], (wx, y, wz), rim[k], .9)
    for k in range(0, 20, 2):
        a = math.tau * k / 20
        b.box(M["planks"], (wx + (wr - .6) * math.cos(a), wy, wz + (wr - .6) * math.sin(a)
                            * B.ROUND), (1.2, 5.4, .6), (0, -a, 0))
    b.log(M["dark"], (wx, wy - 6.0, wz), (wx, wy + 6.0, wz), 1.2, 8)
    for x in (wx - 7.0, wx + 7.0):
        b.beam(M["beam"], (x, wy - 5.0, 0), (wx, wy - 5.0, wz + 1.0), 1.6)
        b.beam(M["beam"], (x, wy + 5.0, 0), (wx, wy + 5.0, wz + 1.0), 1.6)
    # the crane, the quarry's sign: a heavy boom leaning out over the rock from an A-frame,
    # its tackle lifting a block, the rope run back to the treadwheel
    tip = (-6.0, wy - 7.0, 66.0)
    for y in (wy - 9.0, wy - 5.0):
        b.beam(M["oak"], (wx - 6.0, y, 0), (tip[0], y, tip[2]), 3.4)
    for t in (.3, .55, .8):
        z = tip[2] * t
        x = wx - 6.0 + (tip[0] - wx + 6.0) * t
        b.beam(M["oak"], (x, wy - 9.0, z), (x, wy - 5.0, z), 1.4)
    for y in (wy - 10.0, wy - 4.0):
        b.beam(M["oak"], (wx + 8.0, y, 0), (wx - 13.0, y, 42.0), 2.6)
    b.beam(M["oak"], (wx + 6.0, wy - 7.0, 8.0), (wx - 6.5, wy - 7.0, 8.0), 1.6)
    b.box(M["iron"], (tip[0], tip[1], tip[2] - 1.5), (4.0, 6.0, 3.0))
    b.beam(M["rope"], (tip[0], tip[1], tip[2] - 3.0), (tip[0], tip[1], 44.0), .6)
    b.beam(M["rope"], (tip[0], tip[1], tip[2] - 1.0), (wx, wy, wz + 2.0), .45)
    for side in (-1, 1):
        b.beam(M["rope"], (tip[0], tip[1], 44.0), (tip[0] + side * 4.5, tip[1], 39.5), .45)
    b.box(M["cut"], (tip[0], tip[1], 35.5), (10.0, 7.0, 8.0))
    # stacks of squared blocks, freshly cut and pale, drawn large before the face
    with b.scaled((0.0, Y0 - 10.0, 0), HERO):
        for layer, n in enumerate((3, 2, 1)):
            for i in range(n):
                x = (i - (n - 1) / 2) * 7.0
                b.box(M["cut"], (x, Y0 - 10.0, 2.2 + layer * 4.4), (6.6, 5.0, 4.2),
                      (0, 0, rng.uniform(-.04, .04)))
    with b.scaled((-36.0, Y0 - 9.0, 0), 1.4):
        for layer, n in enumerate((3, 2)):
            for i in range(n):
                x = -36.0 + (i - (n - 1) / 2) * 7.0
                b.box(M["cut"], (x, Y0 - 9.0, 2.2 + layer * 4.4), (6.6, 5.0, 4.2),
                      (0, 0, rng.uniform(-.05, .05)))
    # the masons' tools on the blocks
    b.beam(M["oak"], (-16.0, Y0 - 13.0, .6), (-8.0, Y0 - 15.0, .6), .7)
    b.box(M["iron"], (-16.4, Y0 - 13.0, .9), (1.4, 2.4, 1.2))
    cart(b, M, 44.0, Y0 - 12.0, lambda: b.box(M["cut"], (44.0, Y0 - 12.0, 7.4),
                                              (8.0, 4.4, 4.0)))
    for k in (-1, 1):
        b.beam(M["oak"], (-22.0 + k * 2.2, Y0 - 1.0, 0), (-21.0 + k * 2.2, 8.0, 24.0), .8)
    for i in range(7):
        z = 3.0 + i * 3.0
        y = Y0 - 1.0 + (9.0 * z / 24.0)
        b.box(M["oak"], (-21.5 + z / 24.0, y, z), (5.0, .7, .7))
    for i in range(10):
        b.box(M["rock"], (rng.uniform(-40, 30), Y0 - rng.uniform(4, 16), .4),
              (rng.uniform(1, 2.5), rng.uniform(1, 2), .8), (0, 0, rng.uniform(0, 3)))
    return {}


def tiltyard(b, M):
    """The lists made a tournament ground: a roofed grandstand in the knights' colours, the
    tilt barrier painted in red and white, a quintain, pennants and a rack of lances."""
    B = _B()
    gx0, gx1, gy0, gy1 = -50.0, 12.0, 4.0, 26.0
    for x in (gx0 + 1, -30.0, -10.0, gx1 - 1):
        b.box(M["dark"], (x, gy0, 17.0), (1.8, 1.8, 34.0))
        b.box(M["dark"], (x, gy1, 21.0), (1.8, 1.8, 42.0))
    for tier in range(4):
        y = gy0 + 2.5 + tier * 5.0
        b.box(M["planks"], ((gx0 + gx1) / 2, y, 4.0 + tier * 4.5), (gx1 - gx0, 5.0, 1.0))
        b.box(M["dark"], ((gx0 + gx1) / 2, y - 2.6, 2.0 + tier * 4.5), (gx1 - gx0, .6, 4.0))
    # a pale board behind the tiers, so the stand is not a black hole under the canopy
    b.box(M["plaster"], ((gx0 + gx1) / 2, gy1 - 1.2, 20.0), (gx1 - gx0, .6, 34.0))
    # the crowd: townsfolk in bright cloth along the tiers
    folk = ("red", "blue", "white", "gold", "leaf_bright", "purple_cloth", "pumpkin")
    for tier in range(3):
        y = gy0 + 2.5 + tier * 5.0
        z = 4.5 + tier * 4.5
        x = gx0 + 3.0 + tier * 1.1
        while x < gx1 - 2.5:
            if b.rng.random() < .82:
                cloth = M[folk[b.rng.randrange(len(folk))]]
                b.box(cloth, (x, y, z + 1.6), (2.0, 1.6, 3.0), (0, 0, b.rng.uniform(-.1, .1)))
                B.ball(b, M["skin"], (x, y - .1, z + 3.9), .8)
                if b.rng.random() < .35:
                    b.beam(cloth, (x + .6, y - .4, z + 2.6), (x + 1.4, y - .6, z + 5.6), .5)
            x += 3.1 + b.rng.uniform(-.3, .4)
    # striped canopy sloping up to the back, a scalloped valance
    angle = math.atan2(8.0 * B.ROUND * .6, gy1 - gy0)
    for i in range(16):
        cloth = M["red"] if i % 2 else M["white"]
        x = gx0 - 2.0 + (i + .5) * (gx1 - gx0 + 4.0) / 16
        b.box(cloth, (x, (gy0 + gy1) / 2 - 1.0, 38.5), ((gx1 - gx0 + 4.0) / 16, gy1 - gy0 + 6,
                                                        .6), (angle, 0, 0))
        b.box(cloth, (x, gy0 - 3.8, 34.8), ((gx1 - gx0 + 4.0) / 16 - .1, .4, 2.6))
    for x in (-40.0, -20.0, 2.0):
        B.banner(b, M["blue"], M["gold"], x, gy0 - .6, 30.0, w=6.0, h=11.0, emblem=M["gold"])
    for x in (gx0 + 1, gx1 - 1):
        B.pennant(b, M["red"], M["oak"], x, gy0, 34.0, 12.0, length=9.0)
    # the knights' shields hung along the stand
    for i, x in enumerate((-44.0, -30.0, -16.0, -2.0)):
        heater(b, M, x, gy0 - 3.4, 22.0, 3.2, (M["blue"], M["red"], M["white"], M["gold"])[i],
               (M["gold"], M["white"], M["red"], M["blue"])[i])
    # the tilt: a painted barrier of boards in red and white, tall striped posts, drawn
    # large at the front of the lists
    with b.scaled((0.0, Y0 - 12.0, 0), (1.0, 1.0, 1.6)):
        for i in range(15):
            x = -54.0 + i * 8.0
            b.box(M["red"] if i % 2 else M["white"], (x, Y0 - 12.0, 5.5), (1.8, 1.8, 11.0))
            b.box(M["gold"], (x, Y0 - 12.0, 11.3), (2.2, 2.2, .8))
        for i in range(14):
            x = -50.0 + i * 8.0
            b.box(M["white"] if i % 2 else M["red"], (x, Y0 - 12.6, 6.6), (6.2, .8, 4.6))
        b.box(M["oak"], (2.0, Y0 - 12.8, 9.4), (114.0, 1.0, 1.2))
        b.box(M["oak"], (2.0, Y0 - 12.8, 3.8), (114.0, 1.0, 1.2))
    # quintain
    qx = 36.0
    b.log(M["oak"], (qx, 10.0, 0), (qx, 10.0, 22.0), 1.1, 8)
    b.box(M["oak"], (qx + 3.0, 10.0, 21.0), (12.0, 1.2, 1.2), (0, 0, .2))
    B.disc(b, M["blue"], qx - 2.6, 8.8, 19.0, 3.0, .6)
    b.box(M["gold"], (qx - 2.6, 8.4, 19.0), (.6, .3, 4.0))
    b.box(M["rope"], (qx + 8.6, 11.2, 18.0), (.3, .3, 3.0))
    B.sack(b, M["canvas"], qx + 8.6, 11.2, 1.8)
    b.box(M["canvas"], (qx + 8.6, 11.2, 14.4), (2.8, 2.4, 3.2))
    # lances
    for i in range(5):
        x = 22.0 + i * 1.8
        b.beam(M["red"] if i % 2 else M["white"], (x, Y0 - 4.0, 0), (x + 1.4, 2.0, 30.0), .7)
    b.box(M["oak"], (25.6, Y0 - 1.0, 12.0), (12.0, 1.0, 1.0))
    for x in (20.0, 31.0):
        b.box(M["oak"], (x, Y0 - 1.0, 6.5), (1.0, 1.0, 13.0))
    B.pennant(b, M["blue"], M["oak"], 50.0, 4.0, 0, 34.0, length=9.0)
    B.barrel(b, M, 44.0, Y0 - 4.0)
    return {}


def tiltyard_base(b, M):
    """The lists at their first level: a canopied box for the judge, a tall quintain with its
    shield and sandbag, a rack of striped lances and the painted tilt before them. Few large
    things, so the trade reads at the 108 px the game draws (the old picture was one low rail)."""
    B = _B()
    # The judge's box: a boarded stage on posts, blue hangings, a striped canopy.
    x0, x1, y0, y1, deck = 6.0, 50.0, 6.0, 24.0, 13.0
    b.box(M["planks"], ((x0 + x1) / 2, (y0 + y1) / 2, deck), (x1 - x0, y1 - y0, 1.6))
    b.box(M["plaster"], ((x0 + x1) / 2, y1 - 1.0, deck + 14.0), (x1 - x0, .8, 27.0))
    for i in range(9):
        x = x0 + (i + .5) * (x1 - x0) / 9
        b.box(M["planks"], (x, y0 - .4, deck / 2), ((x1 - x0) / 9 * .93, 1.2, deck - .6))
    for x in (x0 + 1, x1 - 1):
        for y, tall in ((y0 - 1.0, 41.0), (y1, 47.0)):
            b.box(M["oak"], (x, y, tall / 2), (2.4, 2.4, tall))
    b.box(M["oak"], ((x0 + x1) / 2, y0 - 1.4, deck + 8.4), (x1 - x0, 1.6, 1.8))
    b.box(M["oak"], ((x0 + x1) / 2, y0 - 1.4, deck + .6), (x1 - x0 + 2, 2.2, 2.2))
    for i in range(5):  # the hanging over the rail
        x = x0 + 5.6 + i * (x1 - x0 - 11.2) / 4
        b.box(M["blue"], (x, y0 - 2.4, deck + 3.8), (7.4, .6, 7.4))
        b.box(M["gold"], (x, y0 - 2.8, deck + .8), (7.4, .5, 1.3))
        b.box(M["white"], (x, y0 - 2.8, deck + 4.4), (2.4, .5, 2.4), (0, math.pi / 4, 0))
    chair = (x0 + x1) / 2
    b.box(M["red"], (chair, y0 + 8.0, deck + 12.0), (8.0, 1.2, 20.0))
    b.box(M["gold"], (chair, y0 + 8.0, deck + 22.4), (9.0, 1.6, 1.4))
    slope = math.atan2(8.0 * B.ROUND * .6, y1 - y0)
    count = 9
    for i in range(count):
        cloth = M["white"] if i % 2 else M["red"]
        wide = (x1 - x0 + 8.0) / count
        x = x0 - 4.0 + (i + .5) * wide
        b.box(cloth, (x, (y0 + y1) / 2 - 1.0, 45.0), (wide, y1 - y0 + 8.0, .8), (slope, 0, 0))
        b.box(cloth, (x, y0 - 4.8, 39.0), (wide - .15, .6, 5.4))
        b.box(cloth, (x, y0 - 4.8, 36.0), (wide * .5, .6, 2.6))
    for x in (x0 + 1, x1 - 1):
        B.pennant(b, M["blue"], M["oak"], x, y1, 46.0, 15.0, length=13.0, depth=4.6)
    # The quintain: a post, a swinging arm, the shield to hit and the sandbag that hits back.
    qx, qy = -33.0, 2.0
    b.log(M["oak"], (qx, qy, 0), (qx, qy, 42.0), 1.9, 12)
    b.box(M["iron"], (qx, qy, 40.0), (4.6, 4.6, 2.0))
    for side in (-1, 1):
        b.beam(M["oak"], (qx + side * 9.0, qy, 0), (qx, qy, 13.0), 2.0)
    b.beam(M["oak"], (qx - 15.0, qy, 37.0), (qx + 13.0, qy, 37.0), 2.6)
    heater(b, M, qx - 12.0, qy - 2.2, 30.0, 8.2, M["blue"], M["gold"])
    b.box(M["rope"], (qx + 11.6, qy, 32.0), (.7, .7, 9.0))
    b.box(M["canvas"], (qx + 11.6, qy, 24.0), (6.0, 5.0, 8.6), (0, .06, .1))
    b.box(M["rope"], (qx + 11.6, qy, 28.6), (4.0, 3.6, 1.2))
    # Lances, painted in turn, leaning on their rack.
    for i in range(5):
        x = -15.0 + i * 3.6
        lance = M["red"] if i % 2 == 0 else M["white"]
        b.beam(lance, (x, Y0 - 2.0, 0), (x + 2.2, 5.0, 47.0), 1.35)
        b.beam(M["steel"], (x + 2.2, 5.0, 47.0), (x + 2.5, 5.4, 51.5), 1.5)
        b.box(M["steel"], (x + .5, Y0 - .6, 11.0), (2.6, 2.6, 2.2))
    b.box(M["dark"], (-7.0, Y0 - .4, 19.0), (20.0, 1.6, 2.0))
    for x in (-17.0, 3.0):
        b.box(M["dark"], (x, Y0 - .4, 10.0), (1.8, 1.8, 20.0))
    # The tilt along the front: painted boards between posts with gilded heads.
    front = Y0 - 13.0
    for i in range(8):
        x = -49.0 + i * 14.0
        b.box(M["dark"], (x, front, 7.6), (2.6, 2.6, 15.2))
        B.ball(b, M["gold"], (x, front, 17.0), 2.2)
    for i in range(14):
        x = -45.5 + i * 7.0
        cloth = M["white"] if i % 2 else M["red"]
        for k in (-1, 0, 1):  # three painted boards to a panel, each its own tone
            b.box(cloth, (x + k * 2.25, front - .8 - .15 * (k == 0), 8.4), (2.1, 1.1, 7.6))
    for z in (3.6, 13.0):
        b.box(M["oak"], (0, front - 1.0, z), (99.0, 1.6, 1.8))
    return {}


def school_hall(b, M, dressed):
    """A closed schoolhouse. The projecting gable and arched entrance stay in the same
    place; a slate belfry and a second practice station mark the research upgrade."""
    B = _B()
    x, y, span = -9, -10, 51 if dressed else 45
    # The stone lower school and plaster gallery sit behind the master's projecting porch.
    eave = 50 if dressed else 45
    face = hall(b, M, -span, span, 24, 23, eave, 15,
                posts=[-span + 1, -span + 8, -24, 7, 21, span - 9, span - 1])
    for wx in (-span + 15, 14, (21 + span - 9) / 2):
        lit_window(b, M, wx, face - .85, (23 + eave) / 2 + 1, w=6.4, h=8,
                   shutters=dressed or wx > 21)
    for wx in (-span + 13, 14, 29):
        B.window(b, M, wx, FACE, 14, w=6, h=7, shutters=False)
    for px in (-span + 1, 7, span - 1):
        b.box(M["dark"], (px, FACE, 12), (2, 2.2, 24))
        B.stone_block(b, M["stone"], M["mortar"], px - 2, px + 2, FACE - 2, 0, 0, 6, course=2)
    chimney(b, M, span - 11, 12, eave - 1, eave + 25, w=7)
    B.school_porch(b, M, x, y, eave + 9, 21)
    # Stone threshold, counter and practice butts are on the yard, not inside the doorway.
    for i in range(3):
        b.box(M["stone"], (x, y - 2.1 - i * 1.8, 1.45 - i * .55), (17 + 2 * i, 2.4, 1))
    B.display_rack(b, M, -span + 11, -12)
    B.barrel(b, M, -span + 22, -13, r=3.2, h=7)
    for side in (-1, 1):
        B.banner(b, M["blue"], M["gold"], x + side * 11, y - 1.5, 26, w=5.5, h=13)
    for px in (12, span - 3):
        b.box(M["oak"], (px, -7, 6), (1.7, 1.7, 12))
    for z in (4, 9):
        b.box(M["beam"], ((span + 9) / 2, -7, z), (span - 12, 1.4, 1.6))
    butt(b, M, 23 if dressed else 28, -14, r=9.3, arrows=2)
    if dressed:
        butt(b, M, 43, -12, r=7.5, arrows=1)
        # A small school bell under a hipped slate roof, not a second gatehouse.
        xx = -39
        B.stone_block(b, M["stone"], M["mortar"], xx - 7, xx + 7, 3, 17, 48, 67, course=2.2)
        for dx in (-6, 6):
            b.box(M["dark"], (xx + dx, 3, 73), (1.7, 2.0, 14))
        b.box(M["dark"], (xx, 3, 80), (15, 2.4, 2.2))
        b.box(M["void"], (xx, 7, 73), (13, 2, 13))
        bell(b, M, xx, 2, 78, 4.1)
        B.pyramid_roof(b, M["underlay"], M["slate"], xx, 10, 8, 81, 12, overhang=1.5)
        B.pennant(b, M["blue"], M["dark"], xx, 10, 93, 9, length=14, depth=3.4)
    return {}


def school(b, M):
    return school_hall(b, M, True)


def school_base(b, M):
    return school_hall(b, M, False)


def war_school(b, M):
    """The war school become an academy: a long timber-framed hall on stone, a central gate
    tower with a clock and a slate spire, the order's banners, pells and racks in the yard."""
    B = _B()
    x0, x1, y1 = -54.0, 54.0, 28.0
    face = hall(b, M, x0, x1, y1, 22.0, 44.0, 20.0, roof="slate",
                posts=[x0 + .9, -44, -32, -22, 22, 32, 44, x1 - .9])
    for x in (-46.0, -38.0, -28.0, 28.0, 38.0, 46.0):
        lit_window(b, M, x, face, 33.0, w=4.0, h=5.6, shutters=False)
    for x in (-38.0, 38.0):
        B.arched_opening(b, M, x, FACE, 8.0, 15.0)
    # the gate tower
    tx0, tx1, th = -15.0, 15.0, 76.0
    B.stone_block(b, M["stone"], M["mortar"], tx0, tx1, Y0 - 5.0, 22.0, 0, th, course=3.0)
    B.arched_opening(b, M, 0, FACE - 5.0, 13.0, 22.0)
    B.disc(b, M["plaster"], 0, Y0 - 5.6, 50.0, 6.0, .6)
    B.disc(b, M["gold"], 0, Y0 - 5.9, 50.0, 6.6, .3)
    B.disc(b, M["plaster"], 0, Y0 - 6.3, 50.0, 5.6, .5)
    b.box(M["iron"], (0, Y0 - 7.0, 51.8), (.6, .3, 3.8))
    b.box(M["iron"], (1.3, Y0 - 7.0, 50.0), (2.8, .3, .6))
    for k in (-1, 1):
        b.box(M["void"], (k * 6.0, Y0 - 4.9, 64.0), (3.0, 1.0, 7.0))
        B.banner(b, M["blue"], M["gold"], k * 22.0 - k * 2.0, face, 43.0, w=10.0, h=21.0)
        crossed_swords(b, M, k * 20.0, face - 2.1, 33.0, 8.0)
    b.box(M["stone"], (0, (Y0 - 5.0 + 22.0) / 2, th + .7), (tx1 - tx0 + 2.4, 29.4, 1.4))
    B.pyramid_roof(b, M["underlay"], M["slate"], 0, (Y0 - 5.0 + 22.0) / 2, 13.5, th + 1.4,
                   30.0, overhang=1.0)
    B.ball(b, M["gold"], (0, (Y0 - 5.0 + 22.0) / 2, th + 33.0), 1.3)
    B.pennant(b, M["blue"], M["iron"], 0, (Y0 - 5.0 + 22.0) / 2, th + 33.0, 6.0, length=9.0)
    # the yard
    for x in (-27.0, 27.0):
        with b.scaled((x, Y0 - 12.0, 0), HERO):
            pell(b, M, x, Y0 - 12.0)
    with b.scaled((-48.0, Y0 - 9.0, 0), 1.4):
        B.spear_rack(b, M, -48.0, Y0 - 9.0, count=5, h=18.0, w=10.0)
    with b.scaled((47.0, Y0 - 9.0, 0), 1.4):
        B.spear_rack(b, M, 47.0, Y0 - 9.0, count=5, h=18.0, w=10.0)
    return {}


def cathedral(b, M):
    """The cathedral: a tall west tower with paired belfry arches and a slender slate spire,
    a portal with a rose window above, a buttressed nave of lancets, a round apse."""
    B = _B()
    tx0, tx1, ty0, ty1, th = -50.0, -24.0, Y0 - 2.0, 22.0, 84.0
    nx0, nx1, ny0, ny1, nw = tx1, 38.0, Y0 + 2.0, 28.0, 46.0
    B.stone_block(b, M["stone"], M["mortar"], nx0, nx1, ny0, ny1, 0, nw, course=3.0)
    for x in (-12.0, 6.0, 24.0):
        B.lancet(b, M, x + 3.0, ny0 - 1.0, 12.0, w=4.4, h=22.0)
        b.box(M["stained"], (x + 3.0, ny0 - 1.4, 22.0), (3.6, .4, 20.0))
    for x in (-21.0, -3.0, 15.0, 33.0):
        B.stone_block(b, M["stone"], M["mortar"], x - 2.0, x + 2.0, ny0 - 4.0, ny0, 0,
                      nw - 10.0, course=3.0)
        b.box(M["stone"], (x, ny0 - 2.0, nw - 9.2), (4.6, 4.6, 1.4), (-.3, 0, 0))
        B.pyramid_roof(b, M["underlay"], M["slate"], x, ny0 - 2.0, 2.2, nw - 8.5, 6.0,
                       overhang=.3)
    B.gable_roof(b, M["underlay"], M["slate"], nx0, nx1, ny0, ny1, nw, nw + 26.0, overhang=2.0,
                 kind="slate", ridge=M["slate"], verge=M["stone"])
    B.round_ashlar(b, M["stone"], M["mortar"], nx1 + 1.0, 14.0, 13.0, 13.0, 0, nw - 6.0,
                   course=3.0)
    for a in (-1.9, -1.25):
        B.slit(b, M["stained"], nx1 + 1.0, 14.0, 13.0, a, 22.0, h=14.0, w=2.4)
    B.cone_roof(b, M["underlay"], M["slate"], nx1 + 1.0, 14.0, nw - 6.0, 13.0, 15.0,
                overhang=1.5)
    # the tower
    B.stone_block(b, M["stone"], M["mortar"], tx0, tx1, ty0, ty1, 0, th, course=3.0)
    for x in (tx0 - 1.5, tx1 + 1.5):
        B.stone_block(b, M["stone"], M["mortar"], x - 2.2, x + 2.2, ty0 - 2.0, ty0 + 4.0, 0,
                      th - 14.0, course=3.0)
    cx = (tx0 + tx1) / 2
    B.arched_opening(b, M, cx, ty0 - 1.0, 12.0, 24.0)
    b.box(M["stone"], (cx, ty0 - 1.2, 1.0), (18.0, 3.0, 2.0))
    # rose window
    B.disc(b, M["stone"], cx, ty0 - .5, 40.0, 7.2, 1.2)
    B.disc(b, M["stained_red"], cx, ty0 - 1.0, 40.0, 5.6, .6)
    B.disc(b, M["stained"], cx, ty0 - 1.2, 40.0, 3.2, .4)
    for k in range(6):
        a = k * math.pi / 3
        b.beam(M["stone"], (cx, ty0 - 1.4, 40.0),
               (cx + 5.6 * math.cos(a), ty0 - 1.4, 40.0 + 5.6 * math.sin(a) * B.ROUND), .7)
    B.disc(b, M["stone"], cx, ty0 - 1.6, 40.0, 1.4, .4)
    # the belfry: one great open arch and the bell in it, gilt, the sign of the house
    B.arched_opening(b, M, cx, ty0 - 1.0, 14.0, 20.0, z0=th - 25.0, leaves=False)
    b.box(M["oak"], (cx, ty0 - 2.0, th - 7.0), (14.0, 1.4, 1.4))
    bell(b, M, cx, ty0 - 2.6, th - 8.0, 4.4)
    b.box(M["stone"], (cx, (ty0 + ty1) / 2, th + .7), (tx1 - tx0 + 2.4, ty1 - ty0 + 2.4, 1.4))
    for x in (tx0 - 1.0, tx1 + 1.0):
        B.pyramid_roof(b, M["underlay"], M["slate"], x, ty0, 2.4, th + 1.4, 9.0, overhang=.3)
    B.pyramid_roof(b, M["underlay"], M["slate"], cx, (ty0 + ty1) / 2, 11.0, th + 1.4, 48.0,
                   overhang=.6)
    top = th + 1.4 + 48.0
    b.box(M["gold"], (cx, (ty0 + ty1) / 2, top + 5.0), (.8, .8, 10.0))
    b.box(M["gold"], (cx, (ty0 + ty1) / 2, top + 7.0), (5.0, .8, .8))
    for i in range(3):
        b.box(M["stone"], (cx, ty0 - 4.0 - i * 2.8, .5 + i * .4 - .9), (22.0 - i * 3, 3.0, 1.0))
    return {}


def armory(b, M):
    """The arsenal: a fortress block with a crenellated front between two round turrets under
    slate cones, an iron-strapped gate with its portcullis raised, shields and banners,
    racks of polearms, a field gun and shot in the yard."""
    B = _B()
    x0, x1, y1, wall = -32.0, 32.0, 30.0, 46.0
    B.stone_block(b, M["stone"], M["mortar"], x0, x1, Y0, y1, 0, wall, course=3.0)
    B.gable_roof(b, M["underlay"], M["slate"], x0, x1, Y0 + 3.0, y1, wall - 2.0, wall + 18.0,
                 overhang=1.0, kind="slate", ridge=M["slate"])
    for i in range(10):
        b.box(M["stone"], (x0 + 2.6 + i * 6.5, Y0 - 1.0, wall - 1.2), (2.4, 2.4, 3.0))
    B.stone_block(b, M["stone"], M["mortar"], x0 - 1.0, x1 + 1.0, Y0 - 2.0, Y0 + 2.0, wall,
                  wall + 4.0, course=2.5)
    B.crenels(b, M["stone"], x0 - 1.0, x1 + 1.0, Y0 - 2.0, wall + 4.0, size=(4.4, 2.6, 4.4),
              gap=3.0)
    B.arched_opening(b, M, 0, FACE, 15.0, 24.0)
    for i in range(5):
        b.box(M["iron"], (-6.0 + i * 3.0, Y0 - 1.6, 20.5), (.6, .5, 4.0))
    b.box(M["iron"], (0, Y0 - 1.6, 19.0), (14.0, .5, .6))
    for k in (-1, 1):
        x = k * 19.0
        heater(b, M, x, FACE - .8, 31.0, 6.0, M["blue"], M["gold"])
        B.banner(b, M["blue"], M["gold"], k * 10.0, Y0, 40.0, w=5.0, h=11.0, emblem=M["gold"])
        lit_window(b, M, k * 19.0, FACE, 14.0, w=3.0, h=5.0, shutters=False)
        # turret
        tx = k * 38.0
        B.round_ashlar(b, M["stone"], M["mortar"], tx, 8.0, 11.0, 10.0, 0, 62.0, course=3.0)
        for i in range(9):
            a = math.pi + .25 + i * (math.pi - .5) / 8
            b.box(M["stone"], (tx + math.cos(a) * 10.6, 8.0 + math.sin(a) * 10.6, 61.0),
                  (2.2, 2.2, 2.6), (0, 0, a))
        B.round_ashlar(b, M["stone"], M["mortar"], tx, 8.0, 12.0, 12.0, 62.0, 66.0,
                       course=2.0)
        B.cone_roof(b, M["underlay"], M["slate"], tx, 8.0, 66.0, 11.0, 22.0, overhang=1.0)
        B.pennant(b, M["blue"], M["iron"], tx, 8.0, 66.0 + 22.0, 7.0, length=8.0)
        for a, z in ((-1.6 - k * .3, 22.0), (-1.4 - k * .4, 44.0)):
            B.slit(b, M["void"], tx, 8.0, 10.5, a, z)
    # the yard, the arsenal's stock drawn large: racks of polearms, a pile of shot, a gun
    with b.scaled((-40.0, Y0 - 14.0, 0), 1.5):
        B.spear_rack(b, M, -40.0, Y0 - 14.0, count=6, h=20.0, w=12.0)
    with b.scaled((40.0, Y0 - 14.0, 0), 1.5):
        B.spear_rack(b, M, 40.0, Y0 - 14.0, count=6, h=20.0, w=12.0, head="iron")
    with b.scaled((-16.0, Y0 - 10.0, 0), HERO * 1.2):
        B.shot_pile(b, M["iron"], -16.0, Y0 - 10.0)
    # a field gun on its carriage
    gx, gy = 16.0, Y0 - 12.0
    with b.scaled((gx, gy, 0), 1.6):
        b.box(M["oak"], (gx - 2.0, gy, 3.6), (12.0, 3.4, 2.0), (0, .16, 0))
        b.log(M["bronze"], (gx - 7.0, gy, 3.4), (gx + 6.0, gy, 6.0), 1.5, 12)
        b.log(M["bronze"], (gx - 7.6, gy, 3.3), (gx - 6.6, gy, 3.5), 1.9, 12)
        B.disc(b, M["oak"], gx - 1.0, gy - 2.2, 3.4, 3.4, .8, sides=16)
        B.disc(b, M["iron"], gx - 1.0, gy - 2.6, 3.4, 1.0, .4, sides=8)
    for x in (30.0, 27.0):
        B.barrel(b, M, x, Y0 - 6.0, r=2.0, h=5.0)
    return {}


def mercenary_camp(b, M):
    """The mercenaries' camp grown into a fort: a palisade with a watch platform, two great
    pavilions in their colours, a campfire, the company's tall standard, racks and stores."""
    B = _B()
    B.palisade(b, M["log"], -58.0, 58.0, 34.0, 20.0)
    # watch platform
    px, py = 46.0, 24.0
    for dx in (-5.0, 5.0):
        for dy in (-4.0, 4.0):
            b.log(M["log"], (px + dx, py + dy, 0), (px + dx, py + dy, 32.0), 1.0, 7)
    b.box(M["planks"], (px, py, 30.0), (14.0, 12.0, 1.2))
    for dx in (-6.0, 0.0, 6.0):
        b.box(M["planks"], (px + dx, py - 6.0, 33.0), (5.6, .8, 5.0))
    b.box(M["straw"], (px, py, 41.0), (16.0, 14.0, 1.4), (.1, 0, 0))
    for dx in (-6.0, 6.0):
        b.box(M["log"], (px + dx, py - 5.5, 37.0), (.9, .9, 8.0))
    # pavilions
    # the pavilions, the camp's sign, brought forward and drawn large
    with b.scaled((-26.0, 6.0, 0), 1.35):
        B.tent(b, M["canvas"], M["red"], M["oak"], -26.0, 6.0, 15.0, 13.0, 19.0, stripes=10,
               door=M["void"])
        B.pennant(b, M["red"], M["oak"], -26.0, 6.0, 36.0, 10.0, length=10.0)
    with b.scaled((20.0, 8.0, 0), 1.35):
        B.tent(b, M["canvas"], M["blue"], M["oak"], 20.0, 8.0, 12.0, 11.0, 16.0, stripes=9,
               door=M["void"])
        B.pennant(b, M["blue"], M["oak"], 20.0, 8.0, 31.0, 9.0, length=8.0)
    # the company standard
    b.log(M["oak"], (-4.0, 2.0, 0), (-4.0, 2.0, 62.0), .8, 8)
    b.box(M["gold"], (-4.0, 2.0, 62.6), (1.4, 1.4, 1.2))
    B.banner(b, M["red"], M["gold"], 1.6, 3.6, 60.0, w=10.0, h=16.0, emblem=M["gold"])
    b.box(M["oak"], (1.6, 2.0, 60.4), (11.0, .8, .8))
    # campfire
    fx, fy = -2.0, Y0 - 9.0
    for i in range(7):
        a = i * math.tau / 7
        b.box(M["rock"], (fx + math.cos(a) * 4.4, fy + math.sin(a) * 3.2, .9), (2.0, 1.8, 1.8))
    for a in (.3, 1.4, 2.5):
        b.log(M["log"], (fx - 3.0 * math.cos(a), fy - 2.0 * math.sin(a), .8),
              (fx + 3.0 * math.cos(a), fy + 2.0 * math.sin(a), 2.6), .8, 7)
    b.box(M["glow"], (fx, fy, 2.4), (3.0, 2.4, 2.6))
    b.box(M["ember"], (fx, fy, .6), (5.0, 3.6, .6))
    for k in (-1, 1):
        b.box(M["iron"], (fx + k * 4.0, fy, 4.0), (.5, .5, 8.0))
    b.box(M["iron"], (fx, fy, 8.0), (8.6, .5, .5))
    # stores and weapons
    with b.scaled((-50.0, Y0 - 8.0, 0), HERO):
        B.spear_rack(b, M, -50.0, Y0 - 8.0, count=5, h=18.0, w=10.0)
    with b.scaled((38.0, Y0 - 8.0, 0), 1.5):
        for x, y in ((36.0, -6.0), (40.0, -9.0), (33.0, -10.0)):
            B.barrel(b, M, x, Y0 + y)
    B.crate(b, M, 46.0, Y0 - 7.0, 4.6, 0, .2)
    B.crate(b, M, 46.0, Y0 - 7.0, 4.0, 4.6, -.1)
    for x in (-16.0, 8.0):
        b.box(M["log"], (x, Y0 - 8.0, 1.6), (8.0, 2.6, 3.2), (0, 0, .2 if x > 0 else -.15))
    return {}


BUILDS = [("smithy", smithy), ("warehouse", warehouse), ("guild", guild),
          ("infirmary", infirmary), ("barracks", barracks), ("tenement", tenement),
          ("quarry", quarry), ("tiltyard", tiltyard), ("school", school),
          ("war_school", war_school), ("cathedral", cathedral), ("armory", armory),
          ("mercenary_camp", mercenary_camp), ("school_base", school_base),
          ("tiltyard_base", tiltyard_base)]


# -------------------------------------------------------------------------------- bake ---

def materials():
    from bd import paint
    # The painted yard's colours (sampled from the first level): warm stone, grey-violet
    # slate, terracotta; the heraldry and the trade's goods bright against them.
    paint.PALETTE.update(stone="ae9b7c", mortar="74644f", plaster="dccaa2", slate="555865",
                         tile="95533c", shutter="4f6f5a", hay="b49a62")
    M = paint.library()
    mat = paint.material
    M["soot"] = mat("soot", "2c2622", vary=.12, cavity=.4, wear=.1)
    M["cut"] = mat("cut stone", "d2c4a0", vary=.1, mottle=(.92, 1.06), cavity=.5, wear=.3,
                   scan="stone", scan_size=40)
    M["rock"] = mat("rock", "aca38a", vary=.22, mottle=(.8, 1.12), cavity=.8, wear=.45,
                    scan="stone", scan_size=34)
    M["bronze"] = mat("bronze", "8c6a3a", vary=.1, cavity=.5, wear=.5, rough=.5, metal=.4)
    M["gold"] = mat("gold", "d0a040", vary=.08, cavity=.5, wear=.6, rough=.42, metal=.55)
    M["steel"] = mat("steel", "9aa0a4", vary=.06, cavity=.4, wear=.5, rough=.38, metal=.6)
    M["purple"] = mat("purple slate", "6c4f92", vary=.2, mottle=(.88, 1.12), cavity=.75,
                      cavity_reach=1.2, wear=.3, scan="slate", scan_size=12)
    M["verdigris"] = mat("verdigris", "557563", vary=.18, mottle=(.85, 1.1), cavity=.7,
                         cavity_reach=1.2, wear=.25)
    M["verdigris_slab"] = mat("verdigris slab", "557563", vary=0, mottle=(.85, 1.1),
                              cavity=.5, wear=.2)
    cloth = dict(vary=.06, mottle=(.86, 1.08), cavity=.45, wear=.12, bump=.1, rough=.95)
    M["blue"] = mat("blue cloth", "2c4596", **cloth)
    M["red"] = mat("red cloth", "b0372a", **cloth)
    M["cloth"] = M["red"]
    M["white"] = mat("linen", "ebe3cc", **cloth)
    M["purple_cloth"] = mat("purple cloth", "5d3f8a", **cloth)
    M["canvas"] = mat("canvas", "b8a682", **cloth)
    fruit = dict(vary=.15, cavity=.3, wear=0, rough=.55)
    M["apple"] = mat("apple", "b3352a", **fruit)
    M["bread"] = mat("bread", "b98242", **fruit)
    M["pumpkin"] = mat("pumpkin", "cc7a2c", **fruit)
    M["skin"] = mat("skin", "c79a76", vary=.25, cavity=.2, wear=0, rough=.7)
    M["leather"] = mat("leather", "6e4a30", vary=.12, cavity=.5, wear=.35, rough=.7)
    M["sackcloth"] = mat("sackcloth", "b09868", **dict(cloth, bump=.3))
    M["rope"] = mat("rope", "8a7653", vary=0, cavity=.3, wear=0)
    M["leaf"] = mat("leaf", "5c7a36", vary=.25, mottle=(.8, 1.15), cavity=.6, wear=.1,
                    bump=.5)
    M["leaf_dark"] = mat("stem", "3d4a2a", vary=.1, cavity=.3, wear=0)
    M["lavender"] = mat("lavender", "8a6fc0", vary=.2, cavity=.5, wear=.1, bump=.5)
    M["soil"] = mat("soil", "4a3a2b", vary=.1, cavity=.4, wear=0, bump=.5)
    M["water"] = mat("water", "38484c", vary=0, cavity=0, wear=0, rough=.15)
    M["yew"] = mat("yew", "a2703f", vary=.08, cavity=.3, wear=.4, rough=.6)
    M["hood"] = mat("hood", "6b5f52", vary=.15, cavity=.6, wear=.2)
    M["slate_slab"] = mat("slate slab", "58606c", vary=0, mottle=(.85, 1.12), cavity=.5,
                          wear=.2, scan="slate", scan_size=12)
    M["leaf_bright"] = mat("leaf bright", "4f9a3c", vary=0, cavity=.3, wear=0)
    M["glass"] = mat("glass", "3b4a58", vary=.25, cavity=.2, wear=.2, rough=.25)
    for name, base, colour, strength in (
            ("glow", "e8a040", (1.0, .6, .18), 1.5), ("ember", "b8481c", (.95, .3, .07), 1.3),
            ("lit", "a0703a", (1.0, .62, .28), .4), ("stained", "35508f", (.25, .4, .9), .35),
            ("stained_red", "963434", (.9, .25, .2), .35)):
        glow = mat(name, base, vary=0, cavity=0, wear=0)
        bsdf = glow.node_tree.nodes.get("Principled BSDF")
        bsdf.inputs["Emission Color"].default_value = (*colour, 1)
        bsdf.inputs["Emission Strength"].default_value = strength
        M[name] = glow
    return M


def bake():
    from bd import build, look
    from bd.stage import Stage
    import env_kit as K
    K.DEPTH, K.COS = CAM_DEPTH, CAM_COS
    build.ROUND = 1 / (Z_SCALE * CAM_COS)
    # The original painted level is opt-in. A normal upgrade bake still writes only rank II.
    builds = [x for x in BUILDS if (not x[0].endswith("_base") if ONLY is None else x[0] in ONLY)]
    rows = math.ceil(len(builds) / COLUMNS)
    columns = min(COLUMNS, len(builds))
    stage = Stage(columns, rows, CELL_W, CELL_H, FOOT, samples=SAMPLES)
    M = materials()
    # Larger courses than the countryside: at the yard's size small blocks read as noise.
    stone_block = build.stone_block

    def coarse(*a, course=3.2, **k):
        return stone_block(*a, course=course * 1.35, **k)
    build.stone_block = coarse
    pyramid = build.pyramid_roof

    def big_slates(*a, tile=(4.6, 2.7, 5.4, .6), **k):
        return pyramid(*a, tile=tile, **k)
    build.pyramid_roof = big_slates
    anchors = []
    for index, (name, make) in enumerate(builds):
        b = build.Builder(seed=700 + BUILDS.index((name, make)), offset=stage.cell(index))
        anchors.append(make(b, M))
        is_school = name in ("school_base", "school")
        if is_school:
            for key in ("stone", "slate", "cut"):
                M[key]["quiet"] = True
        b.finish(stage.inked, soft=stage.soft, quiet=stage.quiet if is_school else None)
    # No baked cast shadow: CitadelBuildings.paint() lays its own soft ellipse, as for the
    # painted first level.
    stage.sheet.camera_and_light(stage.scene, samples=stage.samples, sky_energy=.62)
    # A harder sun and a weaker fill than the countryside: the painted yard has deep door
    # and eave shadows and bright sunlit faces.
    stage.scene.objects["Sun"].data.energy = 2.8
    stage.scene.objects["Fill"].data.energy = .5
    stage.ink(thickness=2.4, alpha=.95, color=(.09, .055, .03))
    for obj in stage.catchers:
        obj.hide_render = True
    if "--no-denoise" in sys.argv:  # Debian Blender builds without OpenImageDenoise
        stage.scene.cycles.use_denoising = False
    stage.sheet.render(stage.scene, str(RAW))
    density = K.SCALE
    look.finish(RAW, RAW, cell=(CELL_W * density, CELL_H * density), saturation=1.12)
    RAW.with_suffix(".json").write_text(json.dumps({
        "props": [n for n, _ in builds], "columns": columns, "density": density,
        "anchors": anchors,
    }, indent=1))


# -------------------------------------------------------------------------------- pack ---

# The battle-frame grade of tools/art/grade_citadel.py: hue kept, saturation no higher than
# the painted yard's, highlights under white, a little meadow bounce light.
TARGET_SAT, MIN_FACTOR, CEIL, AIR, AIR_SHARE = .48, .82, .965, (122, 116, 76), .025
LUM_SPAN = (.14, .64)  # luminance at the 10th and 90th percentiles, as the painted level
FOOT_DOWN = .96  # CitadelBuildings.sprite_bounds: the foot is 96% down the picture
MARGIN = 6


def _grade(img):
    import numpy as np
    from PIL import ImageEnhance
    a = np.asarray(img, dtype=np.float32) / 255.0
    rgb = a[..., :3][a[..., 3] > .9]
    sat = float(np.mean((rgb.max(1) - rgb.min(1)) / np.maximum(rgb.max(1), 1e-6)))
    factor = min(1.0, max(MIN_FACTOR, TARGET_SAT / sat)) if sat > 0 else 1.0
    alpha = img.getchannel("A")
    out = np.asarray(ImageEnhance.Color(img.convert("RGB")).enhance(factor),
                     dtype=np.float32) / 255.0
    # The painted level's value range: dark doors and eaves, bright sunlit faces.
    lum = out[..., :3] @ np.array([.299, .587, .114], dtype=np.float32)
    lo, hi = np.percentile(lum[np.asarray(alpha) > 230], (10, 90))
    gain = (LUM_SPAN[1] - LUM_SPAN[0]) / max(hi - lo, 1e-3)
    out = (out - lo) * min(gain, 1.25) + LUM_SPAN[0]
    out = out * CEIL * (1 - AIR_SHARE) + np.array(AIR, dtype=np.float32) / 255.0 * AIR_SHARE
    from PIL import Image
    graded = Image.fromarray((np.clip(out, 0, 1) * 255 + .5).astype(np.uint8), "RGB")
    graded.putalpha(alpha)
    return graded


def pack(raw):
    """Crops each cell around its foot (centre, FOOT_DOWN), grades it and writes the
    `<kind>_2.png` sprites and the hearth anchors (as fractions of the picture)."""
    from PIL import Image
    meta = json.loads(raw.with_suffix(".json").read_text())
    density, columns = meta["density"], meta["columns"]
    grid = Image.open(raw).convert("RGBA")
    cw, ch = CELL_W * density, CELL_H * density
    result = {}
    shots = []
    for i, name in enumerate(meta["props"]):
        cell = grid.crop(((i % columns) * cw, (i // columns) * ch,
                          (i % columns + 1) * cw, (i // columns + 1) * ch))
        box = cell.getchannel("A").point(lambda v: 255 if v > 3 else 0).getbbox()
        # The picture's foot is the front of its yard, as on the painted first level: the
        # goods before the door stand on the plot's ground line, the house just behind it.
        fx, fy = cw / 2, ch - FOOT * density
        half = max(fx - box[0], box[2] - fx) + MARGIN
        if name == "school":
            if half > 242:
                raise ValueError("Upgraded school exceeds its original 121 px plot")
            half = 242
        top, bottom = box[1] - MARGIN, box[3] + MARGIN
        foot = top + (bottom - top) * FOOT_DOWN
        crop = (round(fx - half), round(top), round(fx + half), round(bottom))
        shot = _grade(cell.crop(crop))
        if name == "tiltyard_base":
            # The canvas and the 96% ground line of the painted lists it replaces.
            path = OUT_DIR / "tiltyard.png"
            shot = shot.crop(shot.getchannel("A").getbbox())
            # Bare timber has none of the pale walls the grade counts on: lift its shades to
            # the honey oak of the painted yard, reds a little more than blues.
            lift = [[round(255 * (v / 255) ** g) for v in range(256)] for g in (.68, .72, .78)]
            shot = Image.merge("RGBA", [*(band.point(t) for band, t in
                                          zip(shot.split()[:3], lift)), shot.getchannel("A")])
            size = (443, 291)
            scale = min((size[0] - 10) / shot.width, (size[1] * FOOT_DOWN - 4) / shot.height)
            shot = shot.resize((round(shot.width * scale), round(shot.height * scale)),
                               Image.LANCZOS)
            whole = Image.new("RGBA", size)
            whole.alpha_composite(shot, ((size[0] - shot.width) // 2,
                                         round(size[1] * FOOT_DOWN) - shot.height))
            shot = whole
        elif name == "school_base":
            # Preserve the guild-sized canvas, 108 px plot and 96% ground line used by
            # CitadelBuildings and UiIcons. Trim only transparency; never stretch the hall.
            path = OUT_DIR / "school.png"
            scaled = shot.resize((381, round(shot.height * 381 / shot.width)), Image.LANCZOS)
            shot = Image.new("RGBA", (381, 405))
            offset = round(405 * FOOT_DOWN) - scaled.getchannel("A").getbbox()[3]
            if offset < 0 or offset + scaled.height > shot.height:
                raise ValueError("School exceeds its painted canvas")
            shot.alpha_composite(scaled, (0, offset))
        else:
            path = OUT_DIR / f"{name}_2.png"
        shot.save(path, optimize=True)
        entry = {"size": list(shot.size)}
        for key, (ax, ay) in meta["anchors"][i].items():
            # field px from the foot -> fraction of the picture's width from the foot
            ay += (fy - foot) / density
            entry[key] = [round(ax * density / shot.width, 4), round(ay * density / shot.width, 4)]
        result[name] = entry
        if not name.endswith("_base"):
            shots.append((name, shot))
        width = 108 if name.endswith("_base") else shot.width / density
        print(f"{path.name}: {shot.size}, world width {width:.0f} px")
    (raw.with_suffix(".anchors.json")).write_text(json.dumps(result, indent=1))
    print(json.dumps(result))
    if PREVIEW and shots:
        preview(shots)


def preview(shots):
    """First and second levels side by side at the game's size (108 px wide, shown 2x)."""
    from PIL import Image, ImageDraw
    pairs = []
    for name, shot in shots:
        first = Image.open(OUT_DIR / f"{name}.png").convert("RGBA") \
            if (OUT_DIR / f"{name}.png").exists() else None
        if name == "tenement":
            first = Image.open(OUT_DIR / "income_house.png").convert("RGBA")
        pairs.append((name, first, shot))
    w = 108 * 2 * 2 + 60
    sheet = Image.new("RGBA", (w * 3, 280 * math.ceil(len(pairs) / 3)), (104, 116, 78, 255))
    draw = ImageDraw.Draw(sheet)
    for i, (name, first, second) in enumerate(pairs):
        ox, oy = (i % 3) * w + 10, (i // 3) * 280 + 10
        for k, im in enumerate((first, second)):
            if im is None:
                continue
            z = 216 / im.width
            small = im.resize((216, round(im.height * z)), Image.LANCZOS)
            if small.height > 250:
                small = small.resize((round(216 * 250 / small.height), 250), Image.LANCZOS)
            sheet.alpha_composite(small, (ox + k * 230, oy + 262 - small.height))
        draw.text((ox, oy), name, fill=(255, 255, 255, 255))
    sheet.convert("RGB").save(PREVIEW, quality=90)


if __name__ == "__main__":
    if PACK is not None:
        pack(PACK)
    else:
        bake()
