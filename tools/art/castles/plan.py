"""Castle plans: every fortress is one outline (docs/art/CASTLE_DESIGNS.md, "Цельный контур").

Curtains, bastions and platforms are united into a single polygon before anything is built, so
a wall runs into a bastion without a joint of its own: one deck, one parapet along the outer
edge, one cordon and one plinth. The union needs shapely, which Blender's Python does not
have: this script runs in the system Python and writes the parts as JSON for bake.py.

    python3 tools/art/castles/plan.py star --out=/tmp/star.json [--ruin=even|odd|all]
    python3 tools/art/castles/plan.py rules        # writes data/siege.json "castles"

Field coordinates: the front wall's line is x = 0, east positive, y from the field's north
edge down (as in the simulation). The JSON is in Blender's (x, -y).
"""
import json
import math
import random
import sys
from pathlib import Path

from shapely import constrained_delaunay_triangles
from shapely.affinity import rotate
from shapely.affinity import scale as flip
from shapely.geometry import LineString, Point, Polygon, box
from shapely.geometry.polygon import orient
from shapely.ops import unary_union
from shapely.prepared import prep

MODULE = 64
HALF = 32
FRONT = 34  # modules of the front and rear curtains
SIDE = 25  # modules of a side curtain
SPAN = FRONT * MODULE
WEST = HALF - SIDE * MODULE  # outer face of the rear curtain
GATES = (13, 20)  # of the front and of the rear alike: the castle is its own mirror image
HEIGHT = 80
AXIS = (WEST + HALF) / 2  # north to south, through the passages of the long walls
MIDDLE = SPAN / 2  # west to east


def mid(module):
    return (module + .5) * MODULE


def mirrored(points):
    """The same work on the other long side of the castle."""
    return [(x, SPAN - y) for x, y in points]


def ring():
    return box(WEST, 0, HALF, SPAN).difference(box(WEST + 64, 64, -HALF, SPAN - 64))


class Castle:
    """What bake.py builds: masses (polygon, height), towers and gates."""

    def __init__(self):
        self.masses = []  # (polygon, height, lawn polygons)
        self.outworks = []  # the same, standing before the walls: no module of the battle's
        self.towers = []
        self.gates = []
        self.guns = []
        self.details = []
        self.look = {}

    def tower(self, x, y, r=40, h=130, top="cone", shape="round", key="", **more):
        self.towers.append(dict(x=x, y=y, r=r, h=h, top=top, shape=shape, key=key, **more))

    def gate(self, x, y, face, key="", **more):
        self.gates.append(dict(x=x, y=y, face=face, key=key, **more))


def four(works):
    """The works of the north-west quarter and their mirror images in the other three."""
    out = []
    for w in works:
        for kx, ky in ((1, 1), (-1, 1), (1, -1), (-1, -1)):
            out.append(flip(w, kx, ky, origin=(AXIS, MIDDLE)))
    return out


def corners(x, y):
    """A point of the north-west quarter in all four."""
    return [(x, y), (2 * AXIS - x, y), (x, SPAN - y), (2 * AXIS - x, SPAN - y)]


def both(works):
    """The works of the north wall and their mirror images on the south one."""
    return list(works) + [flip(w, 1, -1, origin=(AXIS, MIDDLE)) for w in works]


def lee(work):
    """A work of the west wall without what would bulge into the courtyard."""
    return work.intersection(box(-9e3, -9e3, WEST + 64, 9e3))


def outer_yard(c, outline, wide=46, high=58):
    """A walled yard before each of the two passages; its wall leans against the curtain."""
    for yard, curtain in zip(both([outline]), (box(-9e3, 0, 9e3, 9e3), box(-9e3, -9e3, 9e3, SPAN))):
        wall = yard.difference(yard.buffer(-wide, join_style="mitre")).difference(curtain)
        c.outworks.append((wall, high, []))


def outer_gate(c, y, h=92, r=24, top="cone", w=92, **more):
    """The arch of the outer yards, on the road out of the passages."""
    for at, name, out in ((y, "north", -1), (SPAN - y, "south", 1)):
        c.gate(AXIS, at, name, key=name + " outer", w=w, h=h - 16)
        for side in (-1, 1):
            c.tower(AXIS + side * (w / 2 + 4), at + out * 8, r, h, top, key="flank", **more)


def field_gates(c, h=124, r=30, top="cone", **more):
    """The working gates of the front and of the rear, each between two equal towers that
    stand where the simulation has its solid turrets (RingTurretLayout)."""
    for face, line, out in (("east", 0, 1), ("west", WEST + HALF, -1)):
        side = "front" if out > 0 else "rear"
        for k in GATES:
            c.gate(line, mid(k), face, key="%s%d" % (side, k))
            for s, name in ((1, ""), (-1, " far")):
                c.tower(line + out * 52, mid(k) + s * 50, r, h, top, key="%s%d%s" % (side, k, name),
                        **more)


def side_gate(c, h=126, r=34, top="cone", w=108, **more):
    """The passages in the long walls (the town's road): an arch between two towers."""
    for y, name, out in ((HALF, "north", -1), (SPAN - HALF, "south", 1)):
        c.gate(POSTERN, y, name, key=name, w=w, h=h - 22)
        for s in (-1, 1):
            c.tower(POSTERN + s * (w / 2 + 4), y + out * 14, r, h, top, key="%s %d" % (name, s),
                    **more)


POSTERN = AXIS


def round_work(x, y, r):
    return Point(x, y).buffer(r, 20)


def polygon_work(x, y, r, sides, turn=0.0):
    return Polygon([(x + r * math.cos(turn + math.tau * i / sides),
                     y + r * math.sin(turn + math.tau * i / sides)) for i in range(sides)])


def crown():
    """The twin crown: round works everywhere, the great ones carrying a second drum."""
    c = Castle()
    c.look = dict(stone="bfa577", dressed="ded2b2", flag="b4a785", roof="slate",
                  tones=["b0946a", "cbb48a", "a48b68", "c79f7b", "b3a585", "d2bd92", "a99a7c"],
                  cloth="9c3029", ivy_cover=.56)
    flanks = (AXIS - 520, AXIS - 288)
    works = four([round_work(WEST + 24, 24, 92)] + [round_work(x, 14, 76) for x in flanks]
                 + [round_work(WEST + 14, mid(6), 84)])
    works = [w for w in works if not (w.centroid.x > AXIS and 200 < w.centroid.y < SPAN - 200)]
    works.append(round_work(WEST + 14, MIDDLE, 118))
    c.masses.append((unary_union([ring()] + works), HEIGHT, []))
    side_gate(c, h=140, r=38, w=112)
    field_gates(c, h=132)
    for x, y in corners(WEST + 14, 14):
        c.tower(x, y, 56, 168, "cone", key="corner")
    c.tower(WEST - 40, MIDDLE, 46, 150, "cone", key="flank")
    return c


def star():
    """The star fort: ten salients of brick, so that every face is swept from the next one."""
    c = Castle()
    c.look = dict(stone="9c6a50", dressed="cbbd9d", flag="a89b80", roof="slate", brick=True,
                  tones=["8a5340", "a8694c", "b98263", "7d4c40", "a5795f", "93584a"],
                  cloth="2f5f8f", moat=True)
    ear = Polygon([(WEST, 192), (WEST - 66, 160), (WEST - 52, -206), (WEST + 196, -84),
                   (WEST + 150, 0), (WEST + 150, 64), (WEST + 64, 150), (WEST + 64, 192)])
    ray = Polygon([(AXIS - 552, 64), (AXIS - 552, 0), (AXIS - 410, -204), (AXIS - 268, 0),
                   (AXIS - 268, 64)])
    side = [Polygon([(WEST + 64, y - 158), (WEST, y - 158), (WEST - 150, y), (WEST, y + 158),
                     (WEST + 64, y + 158)]) for y in (512, SPAN - 512)]
    spur = Polygon([(WEST + 64, 964), (WEST - 60, 964), (WEST - 200, MIDDLE), (WEST - 60, 1212),
                    (WEST + 64, 1212)])
    bastions = four([ear, ray]) + side + [spur]
    mass = unary_union([ring()] + bastions)
    lawns = [p.buffer(-34, join_style="mitre") for p in bastions]
    c.masses.append((mass, HEIGHT, lawns))
    # A ravelin before each passage, open at its back, the road out through its point.
    outer_yard(c, Polygon([(AXIS - 250, 64), (AXIS - 250, -120), (AXIS - 62, -400),
                           (AXIS + 62, -400), (AXIS + 250, -120), (AXIS + 250, 64)]))
    side_gate(c)
    outer_gate(c, -376)
    field_gates(c)
    for x, y in corners(WEST + 24, 12):
        c.tower(x, y, 44, 150, "cone", key="corner")
    # Sentry boxes on the salients.
    for x, y in (corners(WEST - 36, -178) + corners(AXIS - 410, -178)
                 + [(WEST - 176, MIDDLE), (WEST - 126, 512), (WEST - 126, SPAN - 512)]):
        c.tower(x, y, 13, 112, "cone", key="sentry", corbel=True)
    for p in bastions:
        guns(c, p, mass)
    return c


def guns(c, work, mass, spacing=92):
    """Cannon behind the parapet of every outer face of a bastion."""
    edge = mass.exterior
    p = orient(work)
    pts = list(p.exterior.coords)
    middle = mass.centroid
    for a, b in zip(pts, pts[1:]):
        length = math.dist(a, b)
        half = ((a[0] + b[0]) / 2, (a[1] + b[1]) / 2)
        if length < 120 or edge.distance(Point(half)) > 1:
            continue
        nx, ny = (b[1] - a[1]) / length, (a[0] - b[0]) / length
        if nx * (half[0] - middle.x) + ny * (half[1] - middle.y) < 0:
            nx, ny = -nx, -ny
        n = max(1, int(length // spacing) - 1)
        for i in range(n):
            t = (i + 1) / (n + 1)
            c.guns.append((a[0] + (b[0] - a[0]) * t - nx * 22, a[1] + (b[1] - a[1]) * t - ny * 22,
                           nx, ny))


def wards():
    """The three wards: two walled outer wards step out before the passages, all of square
    works of rough granite under timber galleries, with a hall in the west wall."""
    c = Castle()
    c.look = dict(stone="8f8b80", dressed="b9b19c", flag="9a9484", roof="shingle",
                  tones=["7c7a74", "a09a8a", "87807a", "a89c84", "70706c", "94866f"],
                  cloth="4f7040", ivy_cover=.62)
    works = four([box(WEST - 62, -62, WEST + 150, 192), box(AXIS - 560, -46, AXIS - 420, 64),
                  box(WEST - 78, 330, WEST + 64, 560)])
    works = [w for w in works if not (w.centroid.x > AXIS and 200 < w.centroid.y < SPAN - 200)]
    works.append(box(WEST - 150, 960, WEST + 64, 1216))
    c.masses.append((unary_union([ring()] + works), HEIGHT, []))
    yard = unary_union([box(AXIS - 470, -240, AXIS + 470, 64), box(AXIS - 270, -424, AXIS + 270, 0)])
    outer_yard(c, yard)
    square = dict(shape="square")
    side_gate(c, h=132, r=32, top="hoarding", **square)
    outer_gate(c, -400, r=26, h=96, top="pyramid", **square)
    field_gates(c, h=126, r=26, top="pyramid", **square)
    for x, y in corners(WEST + 6, 6):
        c.tower(x, y, 52, 172, "pyramid", key="corner", **square)
    for x, y in corners(AXIS - 446, -216):
        c.tower(x, y, 30, 94, "crenel", key="flank", **square)
    for x, y in corners(AXIS - 246, -400):
        c.tower(x, y, 28, 104, "pyramid", key="flank", **square)
    c.tower(WEST - 84, MIDDLE, 48, 142, "hoarding", key="flank", **square)
    return c


def ellipse(x, y, rx, ry):
    return flip(Point(x, y).buffer(1, 48), rx, ry, origin=(x, y))


def river():
    """The river castle: pale chalk, round yards swelling out of the long walls and a crowd of
    slender towers under red cones all along them."""
    c = Castle()
    c.look = dict(stone="cfc8b4", dressed="e6dfc9", flag="bdb59e", roof="tile",
                  tones=["bdb7a4", "d8d0b8", "c4baa0", "b3b0a2", "dcd3bd", "c9bda2"],
                  cloth="b8862f", ivy_cover=.52, moat=True)
    works = four([round_work(WEST + 18, 18, 84)])
    works += [lee(round_work(WEST + 6, y, 128)) for y in (mid(6), SPAN - mid(6))]
    works.append(lee(round_work(WEST - 14, MIDDLE, 126)))
    c.masses.append((unary_union([ring()] + works), HEIGHT, []))
    rx, ry = 560, 420
    outer_yard(c, ellipse(AXIS, 0, rx, ry), wide=40)
    side_gate(c, h=150, r=30, w=100)
    outer_gate(c, -ry + 20, h=104, r=22, w=88)
    field_gates(c, h=142, r=28)
    for x, y in corners(WEST + 12, 12):
        c.tower(x, y, 46, 186, "cone", key="corner")
    for turn in (14, 34, 56):
        a = math.radians(turn)
        for x, y in corners(AXIS - math.cos(a) * (rx - 16), -math.sin(a) * (ry - 16)):
            c.tower(x, y, 24, 112 + turn * .3, "cone", key="flank")
    for y, x in ((mid(6), WEST - 74), (MIDDLE, WEST - 88), (SPAN - mid(6), WEST - 74)):
        c.tower(x, y, 30, 156, "cone", key="flank")
    return c


def forge():
    """The cinder keep: a great cogwheel of dark stone, a tooth between every two embrasures,
    iron and embers on its eight-sided corners."""
    c = Castle()
    c.look = dict(stone="6d6660", dressed="98897a", flag="7d746a", roof="slate",
                  tones=["5d5854", "7a6c61", "685d58", "84705f", "57585a", "74695c"],
                  cloth="b04a24", ivy_cover=.3)
    eight = math.pi / 8

    def tooth(x, y, wide, deep, turn):
        """A cog on the curtain at (x, y), narrower at its tip; turned to the north or west."""
        cog = Polygon([(x - wide / 2, y + 64), (x - wide / 2, y), (x - wide * .34, y - deep),
                       (x + wide * .34, y - deep), (x + wide / 2, y), (x + wide / 2, y + 64)])
        return rotate(cog, -90, origin=(x, y)) if turn else cog

    works = four([polygon_work(WEST + 20, 20, 112, 8, eight)]
                 + [tooth(x, 0, 126, 104, False) for x in (AXIS - 540, AXIS - 374, AXIS - 208)])
    works += [tooth(WEST, y, 126, 104, True) for k in (3.5, 6.5, 9.5)
              for y in (mid(k), SPAN - mid(k))]
    works.append(lee(polygon_work(WEST - 4, MIDDLE, 134, 8, eight)))
    c.masses.append((unary_union([ring()] + works), HEIGHT, []))
    eightfold = dict(shape="oct")
    side_gate(c, h=124, r=34, top="machicolate", w=112)
    half = polygon_work(AXIS, 0, 420, 8, eight).buffer(0)
    outer_yard(c, flip(half, .964, 1, origin=(AXIS, 0)), wide=50)  # its feet on the second cogs
    outer_gate(c, -366, r=28, h=94, top="machicolate", w=100)
    for x, y in corners(AXIS - 362, -164) + corners(AXIS - 156, -366):
        c.tower(x, y, 32, 98, "crenel", key="flank", **eightfold)
    field_gates(c, h=122, r=30, top="machicolate")
    for x, y in corners(WEST + 12, 12):
        c.tower(x, y, 58, 142, "beacon", key="corner", **eightfold)
    c.tower(WEST - 60, MIDDLE, 52, 146, "beacon", key="flank", **eightfold)
    return c


def bridge():
    """The bridge castle: rose sandstone, long barbicans carrying the road out of the walls."""
    c = Castle()
    c.look = dict(stone="b98d78", dressed="dcc8ae", flag="b09c86", roof="shingle",
                  tones=["a87c69", "c79c84", "b58674", "cfac90", "9d7768", "c2a28c"],
                  cloth="35557f", ivy_cover=.5, moat=True)
    works = four([box(WEST - 54, -54, WEST + 140, 192), box(AXIS - 500, -46, AXIS - 350, 64)])
    works += [box(AXIS - 104, -170, AXIS + 104, 64), box(AXIS - 104, SPAN - 64, AXIS + 104,
                                                         SPAN + 170),
              box(WEST - 84, 960, WEST + 64, 1216)]
    c.masses.append((unary_union([ring()] + works), HEIGHT, []))
    square = dict(shape="square")
    side_gate(c, h=140, r=34, w=112)
    for y, name in ((-128, "north"), (SPAN + 128, "south")):
        c.gate(AXIS, y, name, key=name + " outer", w=96, h=96)
        for s in (-1, 1):
            c.tower(AXIS + s * 68, y, 32, 112, "crenel", key="flank", **square)
    field_gates(c, h=130)
    for x, y in corners(WEST + 8, 8):
        c.tower(x, y, 50, 166, "pyramid", key="corner", **square)
    c.tower(WEST - 34, MIDDLE, 40, 140, "hoarding", key="flank", **square)
    return c


def bells():
    """The bell castle: a rose of round petals in greenish stone, copper roofs and one great
    bell tower over all."""
    c = Castle()
    c.look = dict(stone="8f9684", dressed="c9c7ae", flag="a1a38f", roof="slate",
                  roof_color="5f8f7c", tones=["7f8878", "9fa38c", "8a8d7a", "aaa88f", "757f74",
                                              "98977f"], cloth="7a3b6e", ivy_cover=.6)
    petals = [round_work(WEST + 14, 14, 116)]
    petals += [round_work(x, -20, r) for x, r in ((AXIS - 545, 118), (AXIS - 350, 132),
                                                  (AXIS - 160, 104))]
    works = four(petals)
    works += [lee(round_work(WEST - 4, y, 124)) for k in (4, 7.6) for y in (mid(k), SPAN - mid(k))]
    works.append(lee(round_work(WEST - 26, MIDDLE, 138)))
    lawns = [w.buffer(-42) for w in works]
    c.masses.append((unary_union([ring()] + works), HEIGHT, lawns))
    eightfold = dict(shape="oct")
    side_gate(c, h=136, r=34)
    outer_yard(c, unary_union([ellipse(AXIS, -210, 200, 200),
                                box(AXIS - 342, -60, AXIS + 342, 64)]
                              + [ellipse(AXIS + k * 215, -120, 180, 170) for k in (-1, 1)]))
    outer_gate(c, -392, h=100)
    for x, y in corners(AXIS - 190, -272) + corners(AXIS - 372, -130):
        c.tower(x, y, 24, 112, "spire", key="flank", **eightfold)
    field_gates(c, h=128)
    for x, y in corners(WEST + 6, 6):
        c.tower(x, y, 50, 168, "spire", key="corner", **eightfold)
    c.tower(WEST - 74, MIDDLE, 48, 236, "spire", key="flank", **eightfold)
    return c


# ----------------------------------------------------------------- what the battle takes ---

SCREEN_DEPTH, SCREEN_HEIGHT = .66, .75
PARAPET = 15  # a soldier's feet from the outer edge of the deck
APART = 28  # between the two ranks of a file
PLAIN = [16, 16, -16, -16]


def on_wall(run, along, out):
    """The field point [out] px outside a run's line (the middle of the plain curtain)."""
    if run == "rear":
        return WEST + HALF - out, along
    return along, HALF - out if run == "north" else SPAN - HALF + out


def hidden(tower, x, y):
    """Whether a soldier at (x, y) of the deck would stand inside a tower or behind it."""
    r = tower["r"] * (1.12 if tower["shape"] == "square" else 1.0)
    dx, dy = abs(x - tower["x"]), y - tower["y"]
    near = max(dx, abs(dy)) if tower["shape"] == "square" else math.hypot(dx, dy)
    if near < r + 9:
        return True
    if dy > 0 or dx > r + 5:
        return False
    roof = {"cone": 1.5, "spire": 2.4, "pyramid": 1.4}.get(tower["top"], .25) * tower["r"]
    top = tower["y"] * SCREEN_DEPTH - (tower["h"] + roof * (1 - dx / (r + 6))) * SCREEN_HEIGHT
    top -= tower["r"] * SCREEN_DEPTH * .5
    return top < y * SCREEN_DEPTH - HEIGHT * SCREEN_HEIGHT


def seats(castle, mass, run, k):
    """Where the four soldiers of a module stand: px outside the run's line, the outer rank's
    two first. They follow the parapet and keep clear of the towers; None if they cannot."""
    start = (0 if run == "rear" else WEST) + k * MODULE
    deck = prep(mass.buffer(-PARAPET))
    files = []
    for t in (.25, .75):
        along = start + MODULE * t
        free = [o for o in range(-20, 260, 2)
                if deck.contains(Point(on_wall(run, along, o)))
                and not any(hidden(w, *on_wall(run, along, o)) for w in castle.towers)]
        ranks = [(o, o - APART - gap) for o in free for gap in (4, 0, 8, 16)
                 if o - APART - gap in free]
        if not ranks:
            return None
        files.append(max(ranks, key=lambda pair: (pair[0], -abs(pair[0] - pair[1] - 32))))
    return [files[0][0], files[1][0], files[0][1], files[1][1]]


def rules(castle):
    """The castle's row of data/siege.json "castles": the rear gates, the bastions' depth in
    every module and the soldiers' places where they differ from the plain curtain's, all read
    off the drawn outline."""
    mass = unary_union([m for m, _, _ in castle.masses])
    depths = []
    for k in range(FRONT):
        strip = box(WEST - 400, k * MODULE, WEST, (k + 1) * MODULE)
        depths.append(round(mass.intersection(strip).area / MODULE / 4) * 4)
    bastions, k = [], 0
    while k < FRONT:
        if depths[k] < 16:
            k += 1
            continue
        first = k
        while k < FRONT and depths[k] >= 16:
            k += 1
        bastions.append({"from": first, "depths": depths[first:k]})
    places = {}
    for run, count in (("north", SIDE), ("rear", FRONT), ("south", SIDE)):
        rows = {}
        for k in range(count):
            row = seats(castle, mass, run, k)
            if row != PLAIN:
                rows[str(k)] = row or []
        places[run] = rows
    return {"rear_gates": list(GATES), "bastions": bastions, "places": places}


PLANS = {"crown": crown, "star": star, "wards": wards, "river": river, "forge": forge,
         "bridge": bridge, "bells": bells}


# --------------------------------------------------------------------------- the parts ---

def polygons(shape):
    if shape.is_empty:
        return []
    if shape.geom_type == "Polygon":
        return [shape]
    return [g for g in getattr(shape, "geoms", []) if g.geom_type == "Polygon"]


class Parts:
    """Blender-space primitives of the unions."""

    def __init__(self, seed):
        self.ops = []
        self.rng = random.Random(seed)

    def prism(self, mat, shape, z0, z1, least=1.0):
        for p in polygons(shape):
            if p.area < least:
                continue
            p = orient(p)
            tris = [list(t.exterior.coords)[:3] for t in constrained_delaunay_triangles(p).geoms] \
                if p.interiors or len(p.exterior.coords) > 5 else []
            rings = [list(p.exterior.coords)[:-1]] + [list(r.coords)[:-1] for r in p.interiors]
            self.ops.append(dict(op="prism", mat=mat, rings=rings, tris=tris, z0=z0, z1=z1,
                                 v=self.rng.random()))

    def box(self, mat, at, size, t=(1, 0)):
        self.ops.append(dict(op="box", mat=mat, at=at, size=size, t=t, v=self.rng.random()))

    def face(self, mat, a, b, z0, z1, course):
        self.ops.append(dict(op="face", mat=mat, a=a, b=b, z0=z0, z1=z1, course=course))


def edges(shape):
    """Edges of every ring with the outside on the right hand."""
    for p in polygons(shape):
        p = orient(p)
        for r, outer in [(p.exterior, True)] + [(i, False) for i in p.interiors]:
            pts = list(r.coords)
            for i in range(len(pts) - 1):
                if math.dist(pts[i], pts[i + 1]) > .5:
                    yield pts[i], pts[i + 1], outer


def jagged(rng, area, tooth=9.0):
    """A breach's outline: the module's rectangle with a torn edge."""
    x0, y0, x1, y1 = area
    pts = []
    corners = [(x0, y0), (x1, y0), (x1, y1), (x0, y1), (x0, y0)]
    for a, b in zip(corners, corners[1:]):
        n = max(1, int(math.dist(a, b) // 12))
        for i in range(n):
            t = i / n
            pts.append((a[0] + (b[0] - a[0]) * t + rng.uniform(-tooth, tooth) * .5,
                        a[1] + (b[1] - a[1]) * t + rng.uniform(-tooth, tooth) * .5))
    return Polygon(pts).buffer(0)


def modules():
    """Rectangles of every module by run: name, index, box."""
    out = []
    for k in range(FRONT):
        out.append(("front", k, (-HALF - 60, k * MODULE, HALF + 60, (k + 1) * MODULE)))
        out.append(("rear", k, (WEST - 260, k * MODULE, WEST + 70, (k + 1) * MODULE)))
    for k in range(SIDE):
        x = WEST + k * MODULE
        out.append(("north", k, (x, -460, x + MODULE, 70)))
        out.append(("south", k, (x, SPAN - 70, x + MODULE, SPAN + 460)))
    return out


def ruins(which, rng):
    """The ground laid open: every even or odd module, or all, but never the four corners."""
    torn = []
    for run, k, area in modules():
        last = (FRONT if run in ("front", "rear") else SIDE) - 1
        if k in (0, last) or (which != "all" and k % 2 != (which == "odd")):
            continue
        torn.append(jagged(rng, area))
    return unary_union(torn)


def parts(castle, ruin=None):
    p = Parts(5)
    rng = p.rng
    gone = flip(ruins(ruin, rng), 1, -1, origin=(0, 0)) if ruin else Polygon()
    standing = [t for t in castle.towers if not t.get("corbel")]
    drums = unary_union([Point(t["x"], -t["y"]).buffer(t["r"] - 1, 24) for t in standing]
                        + [gate_box(g) for g in castle.gates])
    torn = gone
    for mass, h, lawns in castle.masses + castle.outworks:
        gone = torn if h == HEIGHT else Polygon()
        mass = flip(mass, 1, -1, origin=(0, 0)).simplify(.01)
        whole = mass
        mass = mass.difference(gone)
        inner = whole.buffer(-1.2, join_style="mitre").difference(gone.buffer(1.2))
        p.prism("mortar", inner, 0, h - .6)
        for a, b, outer in edges(mass):
            if b[0] - a[0] > .3:  # the face turns south, to the camera
                p.face("body", a, b, 0, h, 7.0)
        # One plinth, one cordon and one parapet round the whole outline.
        rim = mass.exterior if mass.geom_type == "Polygon" else None
        outside = Polygon(whole.exterior)
        shell = outside.buffer(3.2, join_style="mitre").difference(outside).difference(gone)
        cordon = outside.buffer(2.4, join_style="mitre").difference(outside).difference(gone)
        court = unary_union([Polygon(r) for r in whole.interiors])
        yard = court.buffer(-2.2, join_style="mitre")
        for z0, z1, shape in ((0, 7, shell), (h - 9, h - 5, cordon),
                              (0, 6, court.difference(yard).difference(gone)),
                              (h - 5, h - 1.5, court.difference(yard).difference(gone))):
            p.prism("dressed", blocks(shape, 22, rng), z0, z1)
        clear = whole.difference(drums).difference(gone)
        breast = whole.difference(outside.buffer(-6, join_style="mitre")).intersection(clear)
        p.prism("dressed", blocks(breast, 26, rng), h, h + 5)
        kerb = whole.intersection(court.buffer(4, join_style="mitre")).intersection(clear)
        p.prism("dressed", blocks(kerb, 26, rng), h, h + 4)
        merlons(p, outside, clear, h + 5)
        # Lawns on the earth of the bastions, a kerb round them, flagstones on the rest.
        green = unary_union([flip(g, 1, -1, origin=(0, 0)) for g in lawns]) if lawns else Polygon()
        green = green.intersection(clear.buffer(-7)).buffer(-6).buffer(6)
        edge = green.buffer(2.5).difference(green).intersection(clear)
        p.prism("dressed", blocks(edge, 20, rng), h, h + 1.8)
        p.prism("turf", green, h - .5, h + .9)
        walk = whole.buffer(-2).difference(green.buffer(2)).difference(drums).difference(gone)
        p.prism("bed", walk, h - .7, h)
        flags(p, walk, h)
        quoins(p, whole, gone, h)
        heaps(p, whole.intersection(gone), rng)
        tufts(p, green, h + .9, rng, .012)
        tufts(p, walk.difference(walk.buffer(-9)), h + .3, rng, .0035)
        shrubs(p, green, h + .9, rng)
    return p.ops


def gate_box(g):
    x, y = g["x"], -g["y"]
    if g["face"] in ("east", "west"):
        return box(x - HALF - 2, y - 40, x + HALF + 2, y + 40)
    return box(x - g["w"] / 2, y - 48, x + g["w"] / 2, y + 48)


def blocks(shape, step, rng):
    """Cuts a long band into dressed blocks, each its own tone."""
    out = []
    for g in polygons(shape):
        x0, y0, x1, y1 = g.bounds
        cut = prep(g)
        x = x0
        while x < x1:
            w = step * rng.uniform(.7, 1.3)
            y = y0
            while y < y1:
                d = step * rng.uniform(.7, 1.3)
                cell = box(x, y, x + w - .35, y + d - .35)
                if cut.intersects(cell):
                    out += polygons(g.intersection(cell))
                y += d
            x += w
    return Several(out)


class Several:
    """A bag of polygons that never merge (shapely would unite touching ones)."""

    def __init__(self, geoms):
        self.geoms = [g for g in geoms if g.area > .4]
        self.is_empty = not self.geoms
        self.geom_type = "GeometryCollection"


def merlons(p, outside, clear, z, size=9.0, gap=6.5, thick=5.0, tall=8.0):
    """Merlons along every outer edge, a corner merlon where two edges meet."""
    room = prep(clear.buffer(.5))
    ring = orient(outside).exterior
    pts = list(ring.coords)
    inset = orient(outside.buffer(-thick / 2 - .5, join_style="mitre")).exterior
    for a, b in zip(pts, pts[1:]):
        length = math.dist(a, b)
        if length < size:
            continue
        t = ((b[0] - a[0]) / length, (b[1] - a[1]) / length)
        n = (t[1], -t[0])
        count = max(1, round((length - size) / (size + gap)))
        pitch = (length - size) / count
        for i in range(count + 1):
            s = size / 2 + i * pitch
            x = a[0] + t[0] * s - n[0] * (thick / 2 + .5)
            y = a[1] + t[1] * s - n[1] * (thick / 2 + .5)
            if room.contains(Point(x, y)):
                w = size * p.rng.uniform(.94, 1.06)
                p.box("dressed", (x, y, z + tall / 2), (w, thick, tall * p.rng.uniform(.93, 1.05)),
                      t)
                p.box("dressed", (x, y, z + tall + .6), (w + 1.2, thick + 1.4, 1.3), t)
    return inset


def flags(p, walk, h, w=11.0, d=9.0):
    """One grid of flagstones over every deck, so a paving never changes at a joint."""
    rng = p.rng
    for g in polygons(walk):
        near = prep(g)
        x0, y0, x1, y1 = g.bounds
        y = math.floor(y0 / d) * d
        row = 0
        while y < y1:
            x = math.floor(x0 / w) * w - (w * .5 if row % 2 else 0)
            while x < x1:
                ww = w * rng.uniform(.8, 1.25)
                cell = box(x + .25, y + .25, x + ww - .25, y + d - .25)
                if near.contains(cell):
                    p.box("flag", ((2 * x + ww) / 2, y + d / 2, h + .15), (ww - .5, d - .5, .7))
                elif near.intersects(cell):
                    p.prism("flag", g.intersection(cell), h - .2, h + .5, 3.0)
                x += ww
            y += d
            row += 1


def quoins(p, whole, gone, h):
    """Dressed stones, long and short in turn, on every corner of the outline."""
    for poly in polygons(whole):
        poly = orient(poly)
        for r in [poly.exterior] + list(poly.interiors):
            pts = list(r.coords)[:-1]
            for i, c in enumerate(pts):
                a, b = pts[i - 1], pts[(i + 1) % len(pts)]
                if gone.contains(Point(c)):
                    continue
                for q, sign in ((a, 1), (b, -1)):
                    length = math.dist(q, c)
                    if length < 24:
                        continue
                    t = ((q[0] - c[0]) / length, (q[1] - c[1]) / length)
                    n = (-t[1] * sign, t[0] * sign)  # outwards of the edge
                    if n[1] > .2:
                        continue
                    z, k = 7.0, sign > 0
                    while z < h - 10:
                        long = 13 if k else 7.5
                        at = (c[0] + t[0] * long / 2 + n[0] * .5, c[1] + t[1] * long / 2
                              + n[1] * .5, z + 3)
                        p.box("dressed", at, (long, 2.6, 5.7), t)
                        z += 6.0
                        k = not k


def heaps(p, torn, rng):
    """Rubble where a module lies in ruins: a low bank of blocks, none in the way of a man."""
    for g in polygons(torn):
        near = prep(g)
        x0, y0, x1, y1 = g.bounds
        for _ in range(int(g.area / 26)):
            x, y = rng.uniform(x0, x1), rng.uniform(y0, y1)
            if not near.contains(Point(x, y)):
                continue
            s = rng.uniform(3, 10)
            a = rng.uniform(0, math.pi)
            p.box(rng.choice(("body", "body", "dressed", "mortar")),
                  (x, y, rng.uniform(0, 5) + s * .2), (s * 1.3, s, s * .7),
                  (math.cos(a), math.sin(a)))
        p.prism("mortar", g.buffer(-3), 0, 2.5)


def tufts(p, area, z, rng, share):
    for g in polygons(area):
        near = prep(g)
        x0, y0, x1, y1 = g.bounds
        for _ in range(int((x1 - x0) * (y1 - y0) * share)):
            x, y = rng.uniform(x0, x1), rng.uniform(y0, y1)
            if near.contains(Point(x, y)):
                p.ops.append(dict(op="tuft", at=(x, y, z), s=rng.uniform(2.0, 4.6)))


def shrubs(p, area, z, rng):
    for g in polygons(area):
        near = prep(g.buffer(-10))
        x0, y0, x1, y1 = g.bounds
        for _ in range(max(1, int(g.area / 2600))):
            x, y = rng.uniform(x0, x1), rng.uniform(y0, y1)
            if near.contains(Point(x, y)):
                p.ops.append(dict(op="shrub", at=(x, y, z), s=rng.uniform(6, 13)))


def write_rules():
    """Puts every castle's row into data/siege.json: run it after any change of a plan."""
    path = Path(__file__).resolve().parents[3] / "data/siege.json"
    lines = path.read_text(encoding="utf-8").splitlines()
    at = next(i for i, line in enumerate(lines) if line.startswith('  "castles"')) + 2
    rows = [f'    "{n}": ' + json.dumps(dict(name=name, **rules(make())))
            for n, (name, make) in enumerate(PLANS.items(), 1)]
    text = "\n".join(lines[:at] + [",\n".join(rows), "  }", "}"]) + "\n"
    json.loads(text)
    path.write_text(text, encoding="utf-8")


def main():
    if sys.argv[1] == "rules":
        write_rules()
        return
    args = dict(a[2:].split("=", 1) for a in sys.argv if a.startswith("--"))
    castle = PLANS[sys.argv[1]]()
    ops = parts(castle, args.get("ruin"))
    json.dump(dict(look=castle.look, ops=ops, towers=castle.towers, gates=castle.gates,
                   guns=castle.guns, postern=POSTERN), open(args["out"], "w"))
    print(len(ops), "parts")


if __name__ == "__main__":
    main()
