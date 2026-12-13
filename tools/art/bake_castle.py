"""The castle towers of the nine campaign acts, built with the Blender framework (tools/art/bd):
corner towers on the ring's four corners and flanking towers for the curtains
(assets/art/fortress/castle/castle_<act>.png, castles.json; CastleDress draws them).

Every tower is constructed (coursed stone laid block by block, dressed quoins and string
courses, slate, clay or shingle roofs in courses, machicolations, timber hoardings) and baked
with the curtains it stands on as holdouts: where a curtain passes in front of the tower the
picture is cut out, so the game's own wall shows there and the tower stands in the wall
instead of lying on it. The far corner towers carry the gate the wall walk coming down the
screen ends at: a flat stone bay flush with the line where the game stops drawing that walk
(`front` in castles.json), with an arched door of oak leaves, iron straps and voussoirs at
the walk's height.

    blender -b -t 4 -P tools/art/bake_castle.py -- --raw=/tmp/castle [--only=1,5] [--samples=32]
    python3 tools/art/bake_castle.py --pack=/tmp/castle [--only=1,5] [--preview=/tmp/c.jpg]

The first step renders one sheet per act (seven cells: NE, NW, SW, SE corners, N, S, W
flanks) at bd's density (4 px per world px) and grades it; the second crops the cells, halves
them to the atlas scale (2 px per screen px), grades them toward the walls' stone and writes
the atlases and castles.json (cell rects, feet, pennon finials, fronts, placement rules).
"""
import json
import math
import sys
from pathlib import Path

ART = Path(__file__).resolve().parent
ROOT = ART.parents[1]
OUT_DIR = ROOT / "assets/art/fortress/castle"
sys.path.insert(0, str(ART))

DEPTH, HEIGHT = .66, .75
CELL_W, CELL_H, FOOT = 340, 340, 84
CELLS = [("ne", (1, -1)), ("nw", (-1, -1)), ("sw", (-1, 1)), ("se", (1, 1)),
         ("n", (0, -1)), ("s", (0, 1)), ("w", (-1, 0))]
SCALE = 2  # atlas px per screen px (CastleDress.ATLAS_SCALE)

# The curtain the towers stand on (data/siege.json): the walk's height and half width.
_RULES = json.loads((ROOT / "data/siege.json").read_text())
_SIEGE = _RULES.get("siege", _RULES)
WALL_H = float(_SIEGE.get("wall_height", 80))
WALL_HALF = float(_SIEGE.get("wall_half_width", 32))
PARAPET = 8.0  # the walls' breast-work above the walk

# The pennon's pole (MarchFortress.pennon: 26 screen px) stands on the roof's apex.
POLE = 30.0
# The gate at the end of the walk: width and height (world px), and the bay it is set in.
GATE_W, GATE_H = 22.0, 30.0
BAY_HALF = WALL_HALF + 4.0
BAY_PROUD = 4.0  # the gate bay stands this far out of the body, so its recess is clear

# The acts' castles. stone: the body's colour; corner and flank: shape, radius (ground px),
# body height, top, roof. sides and rear: flanking towers per side curtain and on the rear
# curtain (between its gates); since 0.26.0 the side curtains carry none and every story
# castle has bastions on its rear, so the flanks show only in battles outside the story.
DESIGNS = {
    # 0.26.0 playtest: the corner towers read as another castle stuck on the ring and their
    # drum base showed in the courtyard. Up to the wall walk they are as wide as the curtains
    # (r = WALL_HALF, no plinth standing out), so nothing stands on the ground past the walls'
    # faces; over the gate bay the drum corbels out to `upper_r` under the old wide cone. Their
    # stone is graded all the way to the walls' (`match`).
    1: dict(name="Border keep", stone="b3a07e", roof="slate", match=1.0,
            corner=dict(shape="round", r=32, upper_r=46, h=152, top="cone", plinth_out=0.0),
            flank=dict(shape="round", r=28, h=108, top="crenel"), sides=0, rear=2),
    2: dict(name="Imperial square", stone="9c978c", roof="slate",
            corner=dict(shape="square", r=44, h=138, top="pyramid"),
            flank=dict(shape="square", r=26, h=110, top="crenel"), sides=0, rear=2),
    3: dict(name="Orchard octagons", stone="b49470", roof="tile",
            corner=dict(shape="oct", r=46, h=134, top="cone"),
            flank=dict(shape="round", r=27, h=104, top="cone"), sides=0, rear=1),
    4: dict(name="Chalk drums", stone="cbc4b0", roof="slate",
            corner=dict(shape="round", r=54, h=132, top="machicolate"),
            flank=dict(shape="round", r=28, h=104, top="crenel"), sides=0, rear=2),
    5: dict(name="Black bastions", stone="6f6a66", roof="slate",
            corner=dict(shape="bastion", r=62, h=118, top="bastion"),
            flank=dict(shape="round", r=30, h=98, top="crenel"), sides=0, rear=1),
    6: dict(name="Tarn hoardings", stone="8d907a", roof="shingle",
            corner=dict(shape="round", r=50, h=130, top="hoarding"),
            flank=dict(shape="square", r=25, h=104, top="hoarding"), sides=0, rear=2),
    7: dict(name="Fen brick", stone="a2634a", roof="shingle", brick=True,
            corner=dict(shape="square", r=44, h=130, top="hoarding"),
            flank=dict(shape="round", r=27, h=102, top="crenel"), sides=0, rear=3),
    8: dict(name="Harbour drums", stone="c2ad88", roof="tile",
            corner=dict(shape="round", r=52, h=134, top="beacon"),
            flank=dict(shape="round", r=28, h=106, top="cone"), sides=0, rear=2),
    9: dict(name="Dawn spires", stone="a9abae", roof="slate",
            corner=dict(shape="oct", r=46, h=146, top="spire"),
            flank=dict(shape="square", r=26, h=116, top="pyramid"), sides=0, rear=2),
}

RAW = Path("/tmp/castle")
PACK = None
PREVIEW = None
SAMPLES = 32
ONLY = list(DESIGNS)
# --cells=0,1,2,3 bakes only those cells of the sheet (the rest stay empty), for a machine
# whose memory does not hold the ink pass of all seven; --merge=/tmp/a,/tmp/b then joins the
# raw sheets of such runs into --raw before --pack.
BAKE_CELLS = None
MERGE = None
for arg in sys.argv:
    if arg.startswith("--samples="):
        SAMPLES = int(arg[len("--samples="):])
    elif arg.startswith("--raw="):
        RAW = Path(arg[len("--raw="):])
    elif arg.startswith("--pack="):
        PACK = Path(arg[len("--pack="):])
    elif arg.startswith("--preview="):
        PREVIEW = Path(arg[len("--preview="):])
    elif arg.startswith("--only="):
        ONLY = [int(s) for s in arg[len("--only="):].split(",")]
    elif arg.startswith("--cells="):
        BAKE_CELLS = [int(s) for s in arg[len("--cells="):].split(",")]
    elif arg.startswith("--merge="):
        MERGE = [Path(s) for s in arg[len("--merge="):].split(",")]


def _B():
    from bd import build
    return build


# ------------------------------------------------------------------------------ shapes ---
# bd's frame: x east, y north (away from the camera), z height. A field point (x, y) is
# (x, -y) here.

def outline_of(spec, out):
    """The body's ground outline (counter-clockwise from above) for a tower whose outside
    lies along `out` (field direction)."""
    B = _B()
    r = spec["r"]
    shape = spec["shape"]
    if shape == "round":
        return B.circle(r, 40)
    if shape == "oct":
        return B.circle(r / math.cos(math.pi / 8), 8, math.pi / 8)
    if shape == "square":
        return [(-r, -r), (r, -r), (r, r), (-r, r)]
    if shape == "bastion":
        # An arrowhead on the corner: two faces meeting at the salient out on the diagonal,
        # shoulders, and flanks running back square to the two curtains.
        ox, oy = out[0], -out[1]
        u = (ox / math.sqrt(2), oy / math.sqrt(2))
        v = (-u[1], u[0])
        local = [(1.18, 0.0), (.42, .78), (-.52, .62), (-.62, 0.0), (-.52, -.62), (.42, -.78)]
        pts = [(r * (a * u[0] + b * v[0]), r * (a * u[1] + b * v[1])) for a, b in local]
        area = sum(pts[i][0] * pts[(i + 1) % 6][1] - pts[(i + 1) % 6][0] * pts[i][1]
                   for i in range(6))
        return pts if area > 0 else pts[::-1]
    raise ValueError(shape)


def front_of(spec, out):
    """How far south of the tower's centre the gate bay's face stands (field px): the walk
    coming down the screen from a far corner ends there."""
    outline = outline_of(spec, out)
    return round(max(-y for _, y in outline) + BAY_PROUD, 1)


# ------------------------------------------------------------------------------- build ---

def tower(b, M, d, spec, out, corner, far):
    """One tower at the origin. Returns the pennon's finial (x, y, z: world px)."""
    B = _B()
    shape, r, h = spec["shape"], spec["r"], spec["h"]
    outline = outline_of(spec, out)
    course = 5.4 if not d.get("brick") else 2.2
    long = (1.4, 2.4) if not d.get("brick") else (1.9, 2.3)
    body = M["body"]
    plinth = 15.0 if corner else 11.0
    # A battered plinth of larger stones, the body over it, a string course at the walk.
    upper = spec.get("upper_r")
    body_spec = spec
    if shape == "round":
        out_by = spec.get("plinth_out", 5.5)
        B.round_ashlar(b, body, M["mortar"], 0, 0, r + out_by, r + min(out_by, .6), 0, plinth,
                       course=6.2, long=(1.4, 2.2))
        # The upper drum starts over the gate bay at the walk's end, never in front of it.
        top_of_body = h if upper is None else WALL_H + GATE_H + 9.0
        B.round_ashlar(b, body, M["mortar"], 0, 0, r, r - 1.2, plinth, top_of_body,
                       course=course, long=long)
        if upper is not None:
            # Corbelled out over the walk: three stepped courses, then the upper drum.
            steps = 3
            for k in range(steps):
                ring_r = r + (upper - r) * (k + 1) / steps
                B.band(b, M["dressed"], B.circle(ring_r - 1.0, 48), top_of_body + k * 2.6,
                       2.6, 1.0)
            B.round_ashlar(b, body, M["mortar"], 0, 0, upper, upper - 1.2,
                           top_of_body + steps * 2.6, h, course=course, long=long)
            spec = dict(spec, r=upper)
            outline = outline_of(spec, out)
    else:
        # `plinth_out`: how far the battered plinth stands out of the body (0: flush with the
        # curtains, so nothing of the tower shows in the courtyard past the walls' faces).
        out_by = spec.get("plinth_out", 5.0)
        lean = out_by / plinth
        B.polygon_tower(b, body, M["mortar"], B.grown(outline, out_by) if out_by else outline,
                        0, plinth, course=6.2, lean=lean if shape != "bastion" else lean * .4)
        if shape == "bastion":
            B.polygon_tower(b, body, M["mortar"], B.grown(outline, 3.0), plinth, h,
                            course=course, lean=3.0 / (h - plinth))
        else:
            B.polygon_tower(b, body, M["mortar"], outline, plinth, h, course=course, long=long)
            if d.get("brick") or shape == "square":
                _quoins(b, M, outline, plinth, h)
    B.band(b, M["dressed"], outline if shape != "round" else B.circle(r - .6, 40),
           plinth, 2.4, 1.0)
    if corner and shape != "bastion":
        B.band(b, M["dressed"], outline if shape != "round" else B.circle(r - .8, 40),
               WALL_H + 2.0, 2.0, 1.0)
    _openings(b, M, d, spec, outline, plinth)
    finial = _top(b, M, d, spec, outline, out)
    if far:
        _gate_bay(b, M, d, body_spec, out)
    return finial


def _quoins(b, M, outline, z0, z1):
    """Dressed corner stones, long and short in turn, on the seen corners of a polygon."""
    rng = b.rng
    n = len(outline)
    for i in range(n):
        x, y = outline[i]
        if y > 0:
            continue
        z = z0
        k = 0
        while z < z1 - 1:
            hh = min(5.0 * rng.uniform(.9, 1.1), z1 - z)
            long_x = 6.0 if k % 2 else 3.4
            long_y = 3.4 if k % 2 else 6.0
            sx = 1 if x < 0 else -1
            sy = 1 if y < 0 else -1
            b.box(M["dressed"], (x + sx * (long_x / 2 - 1.0), y - sy * .3, z + hh / 2),
                  (long_x, 2.4, hh - .3))
            b.box(M["dressed"], (x - sx * .3, y + sy * (long_y / 2 - 1.0), z + hh / 2),
                  (2.4, long_y, hh - .3))
            z += hh
            k += 1


def _openings(b, M, d, spec, outline, plinth):
    """Arrow loops up the body and windows under the top (the archers shoot from them)."""
    B = _B()
    shape, r, h = spec["shape"], spec["r"], spec["h"]
    if shape == "round":
        for a, z in ((-1.95, 44.0), (-1.2, 64.0), (-2.45, 70.0), (-.7, 46.0), (-1.6, 98.0)):
            if z < h - 18 and (spec.get("upper_r") is None or z > WALL_H + GATE_H + 12.0):
                B.slit(b, M["void"], 0, 0, r - .3, a, z, h=8.0, w=1.5)
        if h > 110:
            for a in (-1.25, -1.9):
                B.slit(b, M["void"], 0, 0, r - .2, a, h - 14, h=7.0, w=3.0)
        return
    south = min(y for _, y in outline)
    face = [x for x, y in outline if abs(y - south) < .5]
    if len(face) < 2 or shape == "bastion":
        return
    x0, x1 = min(face), max(face)
    y = south - .9
    if x1 - x0 > 30:
        for x, z in ((x0 + (x1 - x0) * .22, 50.0), (x0 + (x1 - x0) * .78, 62.0)):
            B.loop(b, M, x, y, z, stone="dressed")
    if h > 110:
        for x in ((x0 + x1) / 2,) if x1 - x0 < 40 else (x0 + (x1 - x0) * .3,
                                                        x0 + (x1 - x0) * .7):
            B.lancet_window(b, M, x, y, h - 24, w=4.6, h=10.0, stone="dressed")


def _top(b, M, d, spec, outline, out):
    """The tower's head. Returns the finial (x, y, z) the pennon's pole rises to."""
    B = _B()
    shape, r, h, top = spec["shape"], spec["r"], spec["h"], spec["top"]
    roof = d["roof"]
    cover = M[roof]
    if top in ("cone", "pyramid", "spire"):
        # A corbelled eave course, then the roof.
        eave = outline if shape != "round" else B.circle(r - 1.0, 40)
        B.band(b, M["dressed"], eave, h - 2.5, 2.6, 1.6)
        if shape == "round":
            rise = r * 1.3
            B.cone_roof(b, M["underlay"], cover, 0, 0, h + .2, r - .4, rise, overhang=3.0)
            apex = h + rise
        else:
            rise = {"cone": 1.15, "pyramid": .95, "spire": 2.3}[top] * r
            B.polygon_roof(b, M["underlay"], cover, outline, h + .2, rise, overhang=3.2,
                           kind=roof, ridges=M["ridge"])
            apex = h + rise
            if top == "spire":
                # On the three faces the camera sees: the south one and the two diagonals.
                for turn in (-math.pi / 4, 0.0, math.pi / 4):
                    with b.turned((0, 0, 0), turn):
                        _lucarne(b, M, r, h, cover)
        b.box(M["gold"], (0, 0, apex + 1.2), (2.2, 2.2, 2.2))
        return (0.0, 0.0, apex + POLE)
    if top == "hoarding":
        gallery = B.hoarding(b, M, outline if shape != "round" else B.circle(r - 1.0, 40),
                             h, height=17.0, out=4.2)
        z = h + 17.0
        if shape == "round":
            rise = r * 1.05
            B.cone_roof(b, M["underlay"], cover, 0, 0, z, r + 4.0, rise, overhang=3.0)
        else:
            rise = r * .9
            B.polygon_roof(b, M["underlay"], cover, gallery, z, rise, overhang=2.6,
                           kind="shingle", ridges=M["ridge"])
        apex = z + rise
        b.box(M["gold"], (0, 0, apex + 1.2), (2.2, 2.2, 2.2))
        return (0.0, 0.0, apex + POLE)
    # Flat tops behind battlements: a deck of flagstones seen from above.
    if top in ("machicolate", "beacon"):
        base = outline if shape != "round" else B.circle(r - .6, _crenels(r))
        ring = B.machicolations(b, M["dressed"], M["void"], base, h, out=4.6, drop=8.0)
        B.outline_core(b, M["dressed"], ring, h + 2.2, h + 7.0, inset=.4)
        deck = h + 7.0
    else:
        ring = outline if shape != "round" else B.circle(r - .6, _crenels(r))
        if shape == "bastion":
            ring = B.grown(outline, 1.6)
            B.band(b, M["dressed"], ring, h - 3.0, 3.0, 1.8)  # the cordon
        B.outline_core(b, M["bed"], ring, h - 2, h, inset=.2)
        deck = h
    # A square deck is paved up to its parapet: a rim left open reads as a dark slot.
    _paving(b, M, B.grown(ring, -2.4 if shape == "square" else -3.0), deck)
    B.battlements(b, M["dressed"], ring, deck, merlon=5.4 if r > 35 else 4.4,
                  gap=3.6 if r > 35 else 3.0, height=6.0 if r > 35 else 5.0)
    if top == "beacon":
        # The beacon is the act's sign: larger than life, so it reads at the game's size.
        with b.scaled((0, 0, deck), 2.0):
            _brazier(b, M, 0, 0, deck)
        return (22.0, 10.0, deck + 40)
    if top == "bastion":
        return _bastion_works(b, M, d, spec, outline, out, deck)
    # A hatch to the stair on the deck.
    b.box(M["dark"], (r * .3, r * .3, deck + .4), (7.0, 7.0, .8))
    return (0.0, r * .3, deck + 26)


def _crenels(r):
    """Sides of a drum's parapet: one merlon and one embrasure on each."""
    return max(12, round(math.tau * r / 9.0))


def _paving(b, M, ring, z):
    """Flagstones over a deck inside `ring`: a slab of mortar and stones in staggered rows."""
    xs = [p[0] for p in ring]
    ys = [p[1] for p in ring]
    B = _B()
    B.outline_core(b, M["bed"], ring, z - 1.0, z, inset=0)
    rng = b.rng
    y = min(ys)
    row = 0
    while y < max(ys):
        hh = 4.2 * rng.uniform(.85, 1.15)
        x = min(xs) - (2.5 if row % 2 else 0)
        while x < max(xs):
            w = 6.0 * rng.uniform(.8, 1.3)
            cx, cy = x + w / 2, y + hh / 2
            if _inside(ring, cx, cy, margin=2.0):
                b.box(M["flag"], (cx, cy, z + .25), (w - .3, hh - .3, .6))
            x += w
        y += hh
        row += 1


def _inside(outline, x, y, margin=0.0):
    n = len(outline)
    for i in range(n):
        (x0, y0), (x1, y1) = outline[i], outline[(i + 1) % n]
        ex, ey = x1 - x0, y1 - y0
        length = math.hypot(ex, ey) or 1
        if (ex * (y - y0) - ey * (x - x0)) / length < margin:
            return False
    return True


def _brazier(b, M, x, y, z):
    """The harbour beacon: an iron basket on a stone pedestal, its fire and the glow."""
    B = _B()
    B.stone_block(b, M["dressed"], M["mortar"], x - 5, x + 5, y - 5, y + 5, z, z + 5,
                  course=2.5)
    top = z + 5
    for i in range(10):
        a = math.tau * i / 10
        b.beam(M["iron"], (x + 3.2 * math.cos(a), y + 3.2 * math.sin(a), top),
               (x + 6.0 * math.cos(a), y + 6.0 * math.sin(a), top + 9.0), .8)
    for zz in (top + 3.0, top + 8.6):
        k = 3.2 + 2.8 * (zz - top) / 9.0
        for i in range(12):
            a0, a1 = math.tau * i / 12, math.tau * (i + 1) / 12
            b.beam(M["iron"], (x + k * math.cos(a0), y + k * math.sin(a0), zz),
                   (x + k * math.cos(a1), y + k * math.sin(a1), zz), .7)
    b.box(M["ember"], (x, y, top + 3.5), (8.0, 8.0, 3.0))
    rng = b.rng
    for i in range(7):
        a = math.tau * i / 7
        px, py = x + 2.4 * math.cos(a), y + 2.4 * math.sin(a)
        tall = rng.uniform(7, 12)
        b.solid(M["glow"], [(px - 1.8, py, top + 4), (px + 1.8, py, top + 4),
                            (px, py - 1.6, top + 4), (px + rng.uniform(-1, 1), py, top + 4 + tall)],
                [(0, 2, 1), (0, 1, 3), (1, 2, 3), (2, 0, 3)])
    b.solid(M["flame"], [(x - 2.4, y - 1, top + 5), (x + 2.4, y - 1, top + 5),
                         (x, y + 1.5, top + 5), (x, y - .5, top + 19)],
            [(0, 2, 1), (0, 1, 3), (1, 2, 3), (2, 0, 3)])


def _lucarne(b, M, apothem, eave, cover):
    """A dormer on a spire's south face, standing on the slope just above the eave: a stone
    front with a round-headed light, cheeks running back into the spire and its own gabled
    roof with a ridge, so the spire reads as a roof with rooms in it, not a cone of slate."""
    w, wall, gable, deep = 13.0, 10.5, 7.0, 19.0
    front = -(apothem + 2.6)  # out over the eave course, which runs at the face + 3.2
    back = front + deep  # well inside the slope
    z0 = eave + 1.0
    z1, z2 = z0 + wall, z0 + wall + gable
    half = w / 2
    outline = [(-half, z0), (half, z0), (half, z1), (0.0, z2), (-half, z1)]
    verts = [(x, front, z) for x, z in outline] + [(x, back, z) for x, z in outline]
    faces = [(4, 3, 2, 1, 0), (5, 6, 7, 8, 9)] + [(i, (i + 1) % 5, 5 + (i + 1) % 5, 5 + i)
                                                  for i in range(5)]
    b.solid(M["dressed"], verts, faces)
    # The light: a dark round-headed opening in a dressed surround, a sill under it.
    light = 4.6
    for side in (-1, 1):
        b.box(M["dressed"], (side * (light / 2 + .9), front - .5, z0 + 4.4), (1.8, 1.2, 7.6))
    b.box(M["void"], (0, front - .3, z0 + 4.0), (light, .8, 6.4))
    for k in range(6):
        a = math.pi * (k + .5) / 6
        b.box(M["void"], (light / 2 * math.cos(a), front - .3,
                          z0 + 7.2 + light / 2 * math.sin(a) * .8), (1.3, .8, 1.3))
    b.box(M["dressed"], (0, front - .5, z0 + 10.2), (light + 3.4, 1.2, 1.2))
    b.box(M["dressed"], (0, front - .9, z0 + .4), (light + 3.6, 2.0, .9))
    # Its roof: two slabs from the cheeks to a ridge, proud of the front, and a finial.
    lip, t = 1.6, 1.3
    for side in (-1, 1):
        x0, zl, zu = side * (half + 1.5), z1 - 1.0, z2 + .6
        quad = [(x0, zl), (0.0, zu), (0.0, zu + t), (x0, zl + t)]
        pts = [(x, front - lip, z) for x, z in quad] + [(x, back, z) for x, z in quad]
        b.solid(cover, pts, [(0, 1, 2, 3), (7, 6, 5, 4), (0, 4, 5, 1), (1, 5, 6, 2),
                             (2, 6, 7, 3), (3, 7, 4, 0)])
    b.log(M["ridge"], (0, front - lip, z2 + t + .4), (0, back, z2 + t + .4), .8, sides=6)
    b.box(M["gold"], (0, front - lip + .4, z2 + t + 1.6), (1.4, 1.4, 1.8))


def _bastion_works(b, M, d, spec, outline, out, deck):
    """The bastion's platform: a guns at the embrasures of the faces, a stack of shot and
    the sentry turret (guérite) corbelled out at the salient."""
    B = _B()
    r = spec["r"]
    ox, oy = out[0], -out[1]
    u = (ox / math.sqrt(2), oy / math.sqrt(2))
    v = (-u[1], u[0])
    for side in (-1, 1):
        gx = r * (.45 * u[0] + side * .32 * v[0])
        gy = r * (.45 * u[1] + side * .32 * v[1])
        aim = (u[0] + side * .55 * v[0], u[1] + side * .55 * v[1])
        _gun(b, M, gx, gy, deck, aim)
    B.shot_pile(b, M["iron"], -u[0] * r * .2, -u[1] * r * .2 - 4, r=1.6)
    # The guérite: a small drum on corbels over the salient, roofed in slate.
    tip = (r * 1.06 * u[0], r * 1.06 * u[1])
    for k in range(3):
        rr = 4.0 + k * 1.6
        B.round_ashlar(b, M["dressed"], M["mortar"], tip[0], tip[1], rr, rr + 1.4,
                       deck - 9 + k * 3, deck - 6 + k * 3, course=3.0)
    B.round_ashlar(b, M["body"], M["mortar"], tip[0], tip[1], 8.0, 8.0, deck, deck + 17,
                   course=3.4)
    B.slit(b, M["void"], tip[0], tip[1], 8.0, -math.pi / 2, deck + 9, h=5.0, w=1.4)
    B.cone_roof(b, M["underlay"], M["slate"], tip[0], tip[1], deck + 17, 8.0, 12.0,
                overhang=1.6)
    return (tip[0], tip[1], deck + 30 + POLE)


def _gun(b, M, x, y, z, aim):
    """A cannon on a wooden carriage pointing along `aim` (an xy direction)."""
    length = math.hypot(*aim)
    ax, ay = aim[0] / length, aim[1] / length
    b.box(M["oak"], (x, y, z + 2.2), (6.0, 6.0, 2.6), (0, 0, math.atan2(ay, ax)))
    for side in (-1, 1):
        px, py = x - ay * side * 3.4, y + ax * side * 3.4
        b.log(M["dark"], (px - ay * side * .6, py + ax * side * .6, z + 2.2),
              (px + ay * side * .6, py - ax * side * .6, z + 2.2), 2.2, 10)
    b.log(M["iron"], (x - ax * 4, y - ay * 4, z + 4.4), (x + ax * 7, y + ay * 7, z + 5.0), 1.6,
          10)


def _gate_bay(b, M, d, spec, out):
    """The far corner's gate: a flat bay flush with `front` where the walk coming down the
    screen ends, its face rising from the walk with the gate, a coping and battlements or
    a pent roof against the tower."""
    B = _B()
    y = -front_of(spec, out)
    shape = spec["shape"]
    depth = 22.0 if shape != "square" else BAY_PROUD + 2.0
    bastion = shape == "bastion"
    top = WALL_H + GATE_H + 8.0 if not bastion else spec["h"] - 3.0
    x0, x1 = -BAY_HALF, BAY_HALF
    brick = d.get("brick")
    recess = 2.4
    # The core stands back behind the face's blocks so the gate's leaves show in their recess.
    b.box(M["mortar"], (0, y + (recess + .6 + depth) / 2, top / 2),
          (x1 - x0 - 1.8, depth - recess - .6, top))
    hole = B.gate_hole(BAY_HALF, GATE_W, GATE_H, WALL_H)
    B.face_ashlar(b, M["body"], (x0, y), (x1, y), WALL_H - 6, top,
                  course=5.4 if not brick else 2.2,
                  long=(1.4, 2.4) if not brick else (1.9, 2.3), holes=(hole,))
    for side in (-1, 1):
        # Quoins on the bay's front corners.
        z = WALL_H - 6
        k = 0
        while z < top - 1:
            hh = min(5.0, top - z)
            wide = 4.8 if k % 2 else 2.8
            b.box(M["dressed"], (side * (BAY_HALF - wide / 2 + .9), y - .3, z + hh / 2),
                  (wide, 2.2, hh - .3))
            b.box(M["dressed"], (side * (BAY_HALF + .2), y + (6.0 if k % 2 else 3.4) / 2 - 1.1,
                                 z + hh / 2), (2.2, 6.0 if k % 2 else 3.4, hh - .3))
            z += hh
            k += 1
    B.band(b, M["dressed"], [(x0, y), (x1, y), (x1, y + depth), (x0, y + depth)],
           top - 1.0, 2.4, 1.2)
    if not bastion:  # a bastion's own cordon and parapet run over its gate
        _bay_walk(b, M, x0, x1, y, depth, top)
    B.gate_door(b, M, 0.0, y, w=GATE_W, h=GATE_H, z0=WALL_H, stone="dressed", recess=recess)
    _lantern(b, M, y)


def _bay_walk(b, M, x0, x1, y, depth, top):
    """A walk of flagstones over the gate behind a crenellated parapet."""
    B = _B()
    _paving(b, M, [(x0 + 1, y + 1), (x1 - 1, y + 1), (x1 - 1, y + depth), (x0 + 1, y + depth)],
            top + .4)
    B.battlements(b, M["dressed"], [(x0, y), (x1, y), (x1, y + depth + 4), (x0, y + depth + 4)],
                  top + .4, merlon=5.0, gap=3.6, height=5.4, thick=2.4)


def _lantern(b, M, y):
    """A lantern on its bracket beside the gate."""
    lx = GATE_W / 2 + 7.0
    b.box(M["iron"], (lx - 1.4, y - 1.6, WALL_H + GATE_H - 5), (3.0, 1.0, .6))
    b.box(M["iron"], (lx, y - 2.6, WALL_H + GATE_H - 7.4), (2.4, 2.4, 3.6))
    b.box(M["glow"], (lx, y - 3.9, WALL_H + GATE_H - 7.4), (1.4, .3, 2.2))


# ------------------------------------------------------------------------- the curtains ---

def holdouts(stage, collection, offset, cell, out, far):
    """The curtains at this tower as holdouts, inside the tower's own cell: they cut the tower
    where they stand in front of it and cast nothing (the game draws the walls and their
    shadows). A curtain is its walk (a block up to the walk's height) and the breast-work
    along both its edges."""
    import bmesh
    import bpy
    from mathutils import Matrix, Vector
    from bd.build import Z
    half_x = CELL_W / 2 * .97
    south = -FOOT / DEPTH * .95
    north = (CELL_H - FOOT) / DEPTH * .95
    ox, oy = out[0], -out[1]
    runs = []  # (axis, centre line, from, to): a curtain along x or y
    if cell in ("ne", "nw", "sw", "se"):
        runs.append(("x", 0.0, 0.0, -ox * half_x))
        start = -front_of_cell(cell) if far else 0.0
        runs.append(("y", 0.0, start, south if oy > 0 else north))
    elif cell == "w":
        runs.append(("y", REACH["w"], south, north))
    else:
        runs.append(("x", -oy * REACH[cell], -half_x, half_x))
    boxes = []
    for axis, line, a, c in runs:
        lo, hi = min(a, c), max(a, c)
        length, mid = hi - lo, (lo + hi) / 2
        for across, width, z0, z1 in ((0.0, WALL_HALF * 2, 0.0, WALL_H),
                                      (-WALL_HALF + 2.0, 4.0, WALL_H, WALL_H + PARAPET),
                                      (WALL_HALF - 2.0, 4.0, WALL_H, WALL_H + PARAPET)):
            if axis == "x":
                boxes.append(((mid, line + across, (z0 + z1) / 2), (length, width, z1 - z0)))
            else:
                boxes.append(((line + across, mid, (z0 + z1) / 2), (width, length, z1 - z0)))
    for center, size in boxes:
        mesh = bpy.data.meshes.new("curtain")
        obj = bpy.data.objects.new("curtain", mesh)
        bm = bmesh.new()
        c = Vector(center) + Vector(offset)
        bmesh.ops.create_cube(bm, size=1.0, matrix=Matrix.Translation(
            Vector((c.x, c.y, c.z * Z))) @ Matrix.Diagonal((size[0], size[1], size[2] * Z, 1)))
        bm.to_mesh(mesh)
        bm.free()
        collection.objects.link(obj)
        stage.holdout(obj)


FRONTS = {}
REACH = {}


def front_of_cell(cell):
    return FRONTS[cell]


# -------------------------------------------------------------------------------- bake ---

def materials(d):
    from bd import paint
    paint._cache.clear()  # every act's stage starts from an empty file
    M = paint.library()
    mat = paint.material
    stone = d["stone"]
    rgb = [int(stone[i:i + 2], 16) for i in (0, 2, 4)]
    light = "".join("%02x" % min(255, int(c * 1.1 + 8)) for c in rgb)
    dark = "".join("%02x" % int(c * .62) for c in rgb)
    if d.get("brick"):
        M["body"] = mat("brick %s" % stone, stone, vary=.24, mottle=(.84, 1.12), cavity=.75,
                        cavity_reach=1.1, wear=.25)
        M["dressed"] = mat("dressed brick", "b8a688", vary=.14, cavity=.6, wear=.35,
                           scan="stone", scan_size=40)
    else:
        M["body"] = mat("stone %s" % stone, stone, vary=.22, mottle=(.84, 1.12), cavity=.75,
                        cavity_reach=1.4, wear=.35, scan="stone", scan_size=44)
        M["dressed"] = mat("dressed %s" % stone, light, vary=.12, mottle=(.9, 1.08),
                           cavity=.6, wear=.4, scan="stone", scan_size=40)
    M["mortar"] = mat("mortar %s" % stone, dark, vary=0, cavity=.5, wear=0)
    M["flag"] = mat("flag %s" % stone, stone, vary=.14, mottle=(.88, 1.08), cavity=.55,
                    cavity_reach=.8, wear=.2, scan="stone", scan_size=30)
    M["bed"] = mat("bed %s" % stone, "".join("%02x" % int(c * .8) for c in rgb), vary=0,
                   cavity=.3, wear=0)
    M["gold"] = mat("brass", "b08a48", vary=.08, cavity=.4, wear=.6, rough=.45, metal=.5)
    M["shingle"] = mat("shingle", "6c5440", vary=.14, mottle=(.88, 1.1), grain=(.3, .3, 3.0),
                       cavity=.5, cavity_reach=1.0, wear=.3, scan="planks", scan_size=14)
    # The roof's deck shows between the courses: the cover's own colour in shade, not black
    # (a near-black deck read as missing tiles).
    deck = {"slate": "3a3f48", "tile": "5a3428", "shingle": "3e3024"}[d["roof"]]
    M["underlay"] = mat("deck %s" % d["roof"], deck, vary=0, cavity=.3, wear=0)
    M["ridge"] = mat("ridge", "3c3a3a", vary=.1, cavity=.4, wear=.3)
    M["ember"] = mat("ember", "8a3414", vary=0, cavity=0, wear=0)
    for role in ("body", "mortar", "flag", "bed", "slate", "tile", "shingle", "underlay"):
        M[role]["quiet"] = True
    for name, base, colour, strength in (("glow", "f0a040", (1.0, .55, .16), 2.2),
                                         ("flame", "ffd070", (1.0, .8, .4), 3.0)):
        glow = mat(name, base, vary=0, cavity=0, wear=0)
        bsdf = glow.node_tree.nodes.get("Principled BSDF")
        bsdf.inputs["Emission Color"].default_value = (*colour, 1)
        bsdf.inputs["Emission Strength"].default_value = strength
        M[name] = glow
    return M


def bake():
    import bpy
    from bd import build, look
    from bd.stage import Stage
    RAW.mkdir(parents=True, exist_ok=True)
    for act in ONLY:
        d = DESIGNS[act]
        stage = Stage(len(CELLS), 1, CELL_W, CELL_H, FOOT, samples=SAMPLES)
        M = materials(d)
        cuts = bpy.data.collections.new("curtains")
        stage.scene.collection.children.link(cuts)
        meta = {"cells": []}
        for index, (cell, out) in enumerate(CELLS):
            if BAKE_CELLS is not None and index not in BAKE_CELLS:
                continue
            corner = cell in ("ne", "nw", "sw", "se")
            spec = d["corner"] if corner else d["flank"]
            far = corner and out[1] < 0
            FRONTS[cell] = front_of(spec, out) if corner else 0.0
            REACH[cell] = round(spec["r"] * .62, 1)
            offset = stage.cell(index)
            b = build.Builder(seed=act * 100 + index, offset=offset, bevel=.3)
            finial = tower(b, M, d, spec, out, corner, far)
            b.finish(stage.inked, soft=stage.soft, quiet=stage.quiet)
            holdouts(stage, cuts, offset, cell, out, far)
            meta["cells"].append({"cell": cell, "finial": finial, "front": FRONTS[cell],
                                  "reach": REACH[cell], "index": index})
        path = RAW / ("castle_%d.png" % act)
        stage.bake(path)
        density = stage.sheet_density()
        look.finish(path, path, cell=(CELL_W * density, CELL_H * density))
        meta["density"] = density
        path.with_suffix(".json").write_text(json.dumps(meta, indent=1))
        print("baked act", act, path)


# -------------------------------------------------------------------------------- pack ---
# The walls' stone (assets/art/fortress/march): mean luminance and warmth. The towers keep
# their act's stone but come part of the way to the walls' light and hue, so a tower and the
# curtain beside it read as one masonry.
WALL_LUMA = 118.0
WALL_HUE = (1.102, 0.987, 0.800)
GRADE_HUE = .4
GRADE_LIGHT = .75
GRADE_SATURATION = .82  # the render's stone is livelier than the painted walls


def grade(img, match=None):
    """Brings the tower's stone toward the walls': part of the way, or `match` of it (1: all
    the way, for an act whose towers must read as the walls' own masonry)."""
    import numpy as np
    from PIL import Image
    rgba = np.asarray(img).astype(np.float64)
    body = rgba[..., 3] > 200
    if not body.any():
        return img
    luma = rgba[..., :3] @ np.array([.299, .587, .114])
    mean = luma[body].mean()
    light = GRADE_LIGHT if match is None else match
    tone = GRADE_HUE if match is None else match
    rgb = rgba[..., :3] + light * (WALL_LUMA - mean)
    hue = rgba[..., :3][body].mean(axis=0) / mean
    rgb = rgb * (1.0 + tone * (np.array(WALL_HUE) / hue - 1.0))
    grey = (rgb @ np.array([.299, .587, .114]))[..., None]
    rgb = grey + (rgb - grey) * GRADE_SATURATION
    # The baked cast shadow keeps its own ink: only the body is graded.
    k = np.clip((rgba[..., 3:4] - 150.0) / 100.0, 0.0, 1.0)
    rgb = rgb * k + rgba[..., :3] * (1 - k)
    out = np.concatenate([np.clip(rgb, 0, 255), rgba[..., 3:4]], axis=2)
    return Image.fromarray(out.round().astype(np.uint8), "RGBA")


HAZE = 24


def haze(v):
    return 0 if v < HAZE else min(v, 2 * (v - HAZE))


def own_shadow(alpha):
    """Keep only what touches the tower: the sheet is one scene, so a tall neighbour's
    shadow falls into this cell as a loose patch with no body in it."""
    import numpy as np
    from PIL import Image
    a = np.asarray(alpha)
    seen = a > 0
    keep = a > 200
    while True:
        grown = keep.copy()
        grown[1:] |= keep[:-1]
        grown[:-1] |= keep[1:]
        grown[:, 1:] |= keep[:, :-1]
        grown[:, :-1] |= keep[:, 1:]
        grown &= seen
        if (grown == keep).all():
            break
        keep = grown
    return Image.fromarray(np.where(keep, a, 0).astype(np.uint8), "L")


def pack(raw):
    from PIL import Image
    index_path = OUT_DIR / "castles.json"
    index = json.loads(index_path.read_text()) if index_path.exists() else {}
    boards = []
    for act in ONLY:
        d = DESIGNS[act]
        meta = json.loads((raw / ("castle_%d.json" % act)).read_text())
        density = meta["density"]
        grid = Image.open(raw / ("castle_%d.png" % act)).convert("RGBA")
        cw, ch = CELL_W * density, CELL_H * density
        cells = []
        for i, entry in enumerate(meta["cells"]):
            cell = grid.crop((i * cw, 0, (i + 1) * cw, ch))
            # The catcher leaves a faint haze of alpha over the cell, square at the holdouts'
            # edges: only a real shadow stays, its soft rim eased in from the cut.
            alpha = own_shadow(cell.getchannel("A").point(haze))
            cell.putalpha(alpha)
            box = alpha.point(lambda v: 255 if v > 0 else 0).getbbox()
            part = cell.crop(box)
            k = SCALE / density
            part = part.resize((max(1, round(part.width * k)), max(1, round(part.height * k))),
                               Image.LANCZOS)
            foot = ((cw / 2 - box[0]) * k, (ch - FOOT * density - box[1]) * k)
            fx, fy, fz = entry["finial"]
            finial = (round(fx, 1), round(-fy * DEPTH - fz * HEIGHT, 1))
            cells.append((entry, grade(part, d.get("match")), foot, finial))
        width = sum(p.width for _, p, *_ in cells) + 4 * len(cells)
        height = max(p.height for _, p, *_ in cells)
        sheet = Image.new("RGBA", (width, height), (0, 0, 0, 0))
        rows = {}
        x = 0
        for entry, part, foot, finial in cells:
            sheet.alpha_composite(part, (x, 0))
            row = {"rect": [x, 0, part.width, part.height],
                   "foot": [round(foot[0], 1), round(foot[1], 1)],
                   "finial": list(finial)}
            if entry["cell"] in ("ne", "nw", "sw", "se"):
                row["front"] = entry["front"]
            rows[entry["cell"]] = row
            x += part.width + 4
        sheet.save(OUT_DIR / ("castle_%d.png" % act), optimize=True)
        index[str(act)] = {
            "name": d["name"],
            "atlas": "castle_%d.png" % act,
            "sides": d["sides"],
            "rear": d["rear"],
            # A corner tower stands on the corner itself, both curtains running into it.
            "corner_reach": 0.0,
            "flank_reach": meta["cells"][6]["reach"],
            "cells": rows,
        }
        boards.append(sheet)
        print("act", act, sheet.size)
    doc = ("Castle dressing per act (tools/art/bake_castle.py): cells ne, nw, sw, se are the "
           "ring's corner towers, n, s, w the flanking towers of the north, south and rear "
           "curtains. foot is the tower's ground centre in the cell (px, 2 px per screen px), "
           "finial the flag's foot from it in screen px, front how far south of its centre a "
           "corner tower's gate bay stands (field px: the walk coming down the screen ends "
           "there); sides and rear count the flanking towers per curtain; corner_reach and "
           "flank_reach push the towers out of the wall line (field px).")
    out = {"_doc": doc}
    out.update({k: index[k] for k in sorted((k for k in index if k.isdigit()), key=int)})
    index_path.write_text(json.dumps(out, indent="\t") + "\n")
    if PREVIEW:
        w = max(s.width for s in boards)
        h = sum(s.height + 8 for s in boards)
        board = Image.new("RGBA", (w, h), (104, 116, 78, 255))
        y = 0
        for s in boards:
            board.alpha_composite(s, (0, y))
            y += s.height + 8
        board.convert("RGB").save(PREVIEW, quality=90)


def merge(parts, raw):
    """Joins the raw sheets of --cells runs: each run's own cells, in sheet order."""
    from PIL import Image
    raw.mkdir(parents=True, exist_ok=True)
    for act in ONLY:
        sheet = None
        cells = {}
        density = None
        for part in parts:
            meta = json.loads((part / ("castle_%d.json" % act)).read_text())
            density = meta["density"]
            grid = Image.open(part / ("castle_%d.png" % act)).convert("RGBA")
            sheet = sheet or Image.new("RGBA", grid.size, (0, 0, 0, 0))
            cw = CELL_W * density
            for entry in meta["cells"]:
                i = entry["index"]
                box = (i * cw, 0, (i + 1) * cw, grid.height)
                sheet.paste(grid.crop(box), box[:2])
                cells[i] = entry
        assert sorted(cells) == list(range(len(CELLS))), "every cell baked once"
        sheet.save(raw / ("castle_%d.png" % act))
        meta = {"cells": [cells[i] for i in sorted(cells)], "density": density}
        (raw / ("castle_%d.json" % act)).write_text(json.dumps(meta, indent=1))
        print("merged act", act)


if MERGE is not None:
    merge(MERGE, RAW)
elif PACK is not None:
    pack(PACK)
else:
    bake()
