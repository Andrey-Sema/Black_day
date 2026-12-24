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
from shapely.affinity import translate as shift
from shapely.geometry import LineString, MultiPoint, Point, Polygon, box
from shapely.geometry.polygon import orient
from shapely.ops import unary_union
from shapely.prepared import prep

MODULE = 64
HALF = 32
FRONT = 26  # modules of the front and rear curtains
SIDE = 25  # modules of a side curtain
SPAN = FRONT * MODULE
WEST = HALF - SIDE * MODULE  # outer face of the rear curtain
GATES = (9, 16)  # of the front and of the rear alike: the castle is its own mirror image
HEIGHT = 80
AXIS = (WEST + HALF) / 2  # north to south, through the passages of the long walls
MIDDLE = SPAN / 2  # west to east


def mid(module):
    return (module + .5) * MODULE


def mirrored(points):
    """The same work on the other long side of the castle."""
    return [(x, SPAN - y) for x, y in points]


THICK = 64  # of the curtain
SWELL = 576  # how far a long wall may step out of the straight castle (CastleShape.SWELL)


def ring(north=(), south=()):
    """The curtain: one wall round an outline. [north] is the outer line of the north wall
    from the west corner to the east one (none: straight), y negative outwards; [south] the
    same for the south wall, y counted from the castle's south edge."""
    pts = [(WEST, 0)] + list(north) + [(HALF, 0), (HALF, SPAN)]
    pts += [(x, SPAN + y) for x, y in reversed(south)] + [(WEST, SPAN)]
    whole = Polygon(pts).buffer(0)
    return whole.difference(whole.buffer(-THICK, join_style="mitre", mitre_limit=3))


def twin(north):
    """The south line that mirrors a north one."""
    return [(x, -y) for x, y in north]


def at(module):
    """The x of a side module's west edge."""
    return WEST + module * MODULE


def bow(y, rx=None, turns=(0, 180), steps=28, x=None):
    """An arc of the long wall, [y] high at its crown."""
    x, rx = AXIS if x is None else x, rx or (HALF - WEST) / 2
    out = []
    for i in range(steps + 1):
        a = math.radians(turns[0] + (turns[1] - turns[0]) * i / steps)
        out.append((x - rx * math.cos(a), -y * math.sin(a)))
    return out


class Castle:
    """What bake.py builds: masses (polygon, height), towers and gates."""

    def __init__(self):
        self.masses = []  # (polygon, height, lawn polygons)
        self.curtain = None
        self.inner = []  # walls within the court: (x, y, across), field walls of the battle
        self.drums = []  # the towers at their ends: (x, y, name of the kit's tower)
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


def side_gate(c, y, south=None, x=None, h=126, r=34, top="cone", w=108, **more):
    """The passages in the long walls (the town's road): an arch between two towers. [y] is
    the outer line of the north wall there, [south] of the south one (from its own edge)."""
    x = AXIS if x is None else x
    for line, name, out, along in ((y + HALF, "north", -1, AXIS),
                                   (SPAN + (-y if south is None else south) - HALF, "south", 1, x)):
        c.gate(along, line, name, key=name, w=w, h=h - 22)
        for s in (-1, 1):
            c.tower(along + s * (w / 2 + 4), line + out * 14, r, h, top, key="%s %d" % (name, s),
                    **more)


POSTERN = AXIS


def round_work(x, y, r):
    return Point(x, y).buffer(r, 20)


def polygon_work(x, y, r, sides, turn=0.0):
    return Polygon([(x + r * math.cos(turn + math.tau * i / sides),
                     y + r * math.sin(turn + math.tau * i / sides)) for i in range(sides)])


def ellipse(x, y, rx, ry):
    return flip(Point(x, y).buffer(1, 48), rx, ry, origin=(x, y))


def crown():
    """The twin crown: a stepped outer ring and a citadel of its own round the keep."""
    c = Castle()
    c.look = dict(stone="bfa577", dressed="ded2b2", flag="b4a785", roof="slate",
                  tones=["b0946a", "cbb48a", "a48b68", "c79f7b", "b3a585", "d2bd92", "a99a7c"],
                  cloth="9c3029", ivy_cover=.56)
    deep = 384
    north = [(at(4), 0), (at(4), -deep), (at(21), -deep), (at(21), 0)]
    c.curtain = ring(north, twin(north))
    works = [lee(round_work(WEST + 14, y, r)) for y, r in ((mid(4.5), 84), (MIDDLE, 104),
                                                           (SPAN - mid(4.5), 84))]
    c.masses.append((unary_union([c.curtain] + works), HEIGHT, []))
    side_gate(c, -deep, h=140, r=38, w=112)
    field_gates(c, h=132)
    for x, y in corners(WEST + 14, 14):
        c.tower(x, y, 56, 168, "cone", key="corner")
    for x, y in corners(at(4) + 30, 30 - deep):
        c.tower(x, y, 54, 168, "cone", key="flank")
    for x, y in corners(at(4) + 32, 32):
        c.tower(x, y, 44, 128, "crenel", key="flank")
    for x, y in corners(AXIS - 290, 24 - deep):
        c.tower(x, y, 42, 122, "hoarding", key="flank")
    c.tower(WEST - 24, MIDDLE, 46, 150, "cone", key="flank")
    citadel(c, 424, 352)
    return c


def star():
    """The star fort: a hexagon of brick, its two long walls drawn out to a point, a bastion on
    every corner of it, so that every face is swept from the next one."""
    c = Castle()
    c.look = dict(stone="9c6a50", dressed="cbbd9d", flag="a89b80", roof="slate", brick=True,
                  tones=["8a5340", "a8694c", "b98263", "7d4c40", "a5795f", "93584a"],
                  cloth="2f5f8f", moat=True)
    peak = SWELL - 40
    north = [(AXIS - 60, -peak), (AXIS + 60, -peak)]
    c.curtain = ring(north, twin(north))
    slope = math.atan2(peak, AXIS - 60 - WEST)
    ear = Polygon([(WEST - 150, -150), (WEST + 150, -230), (WEST + 262, -120), (WEST + 180, -10),
                   (WEST + 64, 150), (WEST + 64, 268), (WEST - 20, 268), (WEST - 96, 196)])
    east = flip(ear, -1, 1, origin=(AXIS, MIDDLE)).difference(box(HALF + 44, -9e3, 9e3, 9e3))
    ears = [ear, east] + [flip(e, 1, -1, origin=(AXIS, MIDDLE)) for e in (ear, east)]
    point = Polygon([(AXIS - 330, -peak + 190), (AXIS - 238, -peak - 40), (AXIS - 62, -peak - 40),
                     (AXIS - 62, -peak + 64), (AXIS - 230, -peak + 214)])
    points = four([point])
    spur = Polygon([(WEST + 64, 708), (WEST - 40, 708), (WEST - 190, MIDDLE), (WEST - 40, 956),
                    (WEST + 64, 956)])
    along = [Polygon([(-106, 40), (-106, 0), (0, -140), (106, 0), (106, 40)])]
    rays = four([shift(rotate(p, -math.degrees(slope), origin=(0, 0)),
                       (WEST + AXIS - 60) / 2 + 26, -peak / 2 - 6) for p in along])
    bastions = ears + points + rays + [spur]
    mass = unary_union([c.curtain] + bastions)
    lawns = [p.buffer(-34, join_style="mitre") for p in bastions]
    c.masses.append((mass, HEIGHT, lawns))
    side_gate(c, -peak)
    field_gates(c)
    for x, y in corners(WEST + 34, -24):
        c.tower(x, y, 46, 150, "cone", key="corner")
    for x, y in corners(AXIS - 226, -peak + 62):
        c.tower(x, y, 36, 138, "cone", key="flank")
    c.tower(WEST - 70, MIDDLE, 40, 138, "cone", key="flank")
    # Sentry boxes on the salients.
    for x, y in (corners(WEST - 122, -132) + [(WEST - 164, MIDDLE)]):
        if x < AXIS:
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
    """The three wards: the upper one steps out to the north-west, the lower one to the south;
    a wall across the court and one down it part them, all of square granite works."""
    c = Castle()
    c.look = dict(stone="8f8b80", dressed="b9b19c", flag="9a9484", roof="shingle",
                  tones=["7c7a74", "a09a8a", "87807a", "a89c84", "70706c", "94866f"],
                  cloth="4f7040", ivy_cover=.62)
    top, mid_ward, low = 560, 192, 512
    north = [(WEST, -top), (at(8), -top), (at(8), -top + 144), (at(11), -top + 144), (at(11), 0)]
    south = [(at(4), 0), (at(4), mid_ward), (at(15), mid_ward), (at(15), low), (at(22), low),
             (at(22), 0)]
    c.curtain = ring(north, south)
    works = [lee(box(WEST - 62, y - 90, WEST + 64, y + 90)) for y in (mid(4), SPAN - mid(4))]
    works.append(lee(box(WEST - 120, MIDDLE - 128, WEST + 64, MIDDLE + 128)))
    c.masses.append((unary_union([c.curtain] + works), HEIGHT, []))
    square = dict(shape="square")
    side_gate(c, 0, mid_ward, h=132, r=32, top="hoarding", **square)
    field_gates(c, h=126, r=26, top="pyramid", **square)
    for x, y in corners(WEST + 8, 8):
        c.tower(x, y, 52, 172, "pyramid", key="corner", **square)
    great = dict(key="flank", **square)
    for x, y in ((WEST + 12, 12 - top), (at(8) - 32, 26 - top)):
        c.tower(x, y, 54, 190, "pyramid", **great)
    c.tower(at(4), 24 - top, 38, 150, "crenel", **great)
    c.tower(at(11) - 32, 176 - top, 46, 160, "pyramid", **great)
    c.tower(at(11) - 32, 34, 38, 128, "crenel", **great)
    c.tower(at(4) + 32, SPAN - 34, 36, 124, "crenel", **great)
    c.tower(at(4) + 30, SPAN + mid_ward - 30, 46, 156, "pyramid", **great)
    c.tower(at(9.5), SPAN + mid_ward - 30, 34, 128, "crenel", **great)
    c.tower(at(15) + 32, SPAN + mid_ward - 30, 40, 140, "crenel", **great)
    for x in (at(15) + 30, at(22) - 30):
        c.tower(x, SPAN + low - 30, 46, 160, "pyramid", **great)
    c.tower(at(22) - 32, SPAN - 34, 38, 128, "crenel", **great)
    c.tower(WEST - 62, MIDDLE, 46, 142, "hoarding", **great)
    # The upper ward's own wall, and the wall between the middle and the lower ward.
    across(c, at(1) + 100, at(10) - 100, 96, gaps=())
    along(c, at(17), 160, SPAN - 96, gaps=[(mid(k), 1) for k in GATES])
    c.drums += [(at(17), mid(k) + s * (GAP / 2 + 6), "small") for k in GATES for s in (-1, 1)]
    c.drums += [(at(17), y, "great") for y in (150, SPAN - 90)] + [(at(10) - 92, 96, "great")]
    return c


def river():
    """The river castle: pale chalk, both long walls one great bow, slender towers under red
    cones all along it."""
    c = Castle()
    c.look = dict(stone="cfc8b4", dressed="e6dfc9", flag="bdb59e", roof="tile",
                  tones=["bdb7a4", "d8d0b8", "c4baa0", "b3b0a2", "dcd3bd", "c9bda2"],
                  cloth="b8862f", ivy_cover=.52, moat=True)
    high = 520
    north = bow(high)[1:-1]
    c.curtain = ring(north, twin(north))
    works = [lee(round_work(WEST + 6, y, 112)) for y in (mid(4), SPAN - mid(4))]
    works.append(lee(round_work(WEST - 14, MIDDLE, 118)))
    works += corners_round(WEST + 18, 18, 84)
    c.masses.append((unary_union([c.curtain] + works), HEIGHT, []))
    side_gate(c, -high, h=150, r=30, w=100)
    field_gates(c, h=142, r=28)
    for x, y in corners(WEST + 12, 12):
        c.tower(x, y, 46, 186, "cone", key="corner")
    for turn in (22, 43, 65):
        a = math.radians(turn)
        for x, y in corners(AXIS - math.cos(a) * 776, -math.sin(a) * (high - 24)):
            c.tower(x, y, 32, 140 + turn * .3, "cone", key="flank")
    for y, x in ((mid(4), WEST - 62), (MIDDLE, WEST - 84), (SPAN - mid(4), WEST - 62)):
        c.tower(x, y, 30, 156, "cone", key="flank")
    return c


def forge():
    """The cinder keep: an eight-sided cogwheel of dark stone, teeth all along its slanting and
    its long faces, iron and embers on its corners."""
    c = Castle()
    c.look = dict(stone="6d6660", dressed="98897a", flag="7d746a", roof="slate",
                  tones=["5d5854", "7a6c61", "685d58", "84705f", "57585a", "74695c"],
                  cloth="b04a24", ivy_cover=.3)
    eight = math.pi / 8
    high, cut = 480, at(8)
    north = [(cut, -high), (2 * AXIS - cut, -high)]
    c.curtain = ring(north, twin(north))
    slope = math.degrees(math.atan2(high, cut - WEST))

    def tooth(x, y, wide, deep, turn):
        """A cog on the curtain at (x, y), narrower at its tip, turned with the wall."""
        cog = Polygon([(x - wide / 2, y + 60), (x - wide / 2, y), (x - wide * .34, y - deep),
                       (x + wide * .34, y - deep), (x + wide / 2, y), (x + wide / 2, y + 60)])
        return rotate(cog, turn, origin=(x, y))

    def on(t):
        return WEST + (cut - WEST) * t, -high * t

    works = four([polygon_work(WEST + 20, 20, 100, 8, eight), polygon_work(cut + 6, 26 - high, 92,
                                                                           8, eight)]
                 + [tooth(*on(t), 112, 84, -slope) for t in (.36, .66)]
                 + [tooth(AXIS - 176, -high, 112, 84, 0)])
    works += [tooth(WEST, y, 120, 92, -90) for k in (3, 6) for y in (mid(k), SPAN - mid(k))]
    works.append(lee(polygon_work(WEST - 4, MIDDLE, 122, 8, eight)))
    c.masses.append((unary_union([c.curtain] + works), HEIGHT, []))
    eightfold = dict(shape="oct")
    side_gate(c, -high, h=124, r=34, top="machicolate", w=112)
    field_gates(c, h=122, r=30, top="machicolate")
    for x, y in corners(WEST + 12, 12):
        c.tower(x, y, 56, 142, "beacon", key="corner", **eightfold)
    for x, y in corners(cut + 6, 26 - high):
        c.tower(x, y, 54, 142, "beacon", key="flank", **eightfold)
    c.tower(WEST - 52, MIDDLE, 50, 146, "beacon", key="flank", **eightfold)
    return c


def bridge():
    """The bridge castle: rose sandstone, a walled bridgehead before each long wall."""
    c = Castle()
    c.look = dict(stone="b98d78", dressed="dcc8ae", flag="b09c86", roof="shingle",
                  tones=["a87c69", "c79c84", "b58674", "cfac90", "9d7768", "c2a28c"],
                  cloth="35557f", ivy_cover=.5, moat=True)
    out = 416
    north = [(at(8), 0), (at(8), -out), (at(17), -out), (at(17), 0)]
    c.curtain = ring(north, twin(north))
    works = four([box(WEST - 54, -54, WEST + 140, 172)])
    works = [w if w.centroid.x < AXIS else w.difference(box(HALF + 44, -9e3, 9e3, 9e3))
             for w in works]
    works.append(lee(box(WEST - 84, MIDDLE - 120, WEST + 64, MIDDLE + 120)))
    c.masses.append((unary_union([c.curtain] + works), HEIGHT, []))
    square = dict(shape="square")
    side_gate(c, -out, h=140, r=34, w=112)
    field_gates(c, h=130)
    for x, y in corners(WEST + 8, 8):
        c.tower(x, y, 50, 166, "pyramid", key="corner", **square)
    for x, y in corners(at(8) + 26, 26 - out):
        c.tower(x, y, 44, 150, "pyramid", key="flank", **square)
    for x, y in corners(at(8) + 32, 32):
        c.tower(x, y, 40, 126, "crenel", key="flank", **square)
    for x, y in corners(at(4), 28):
        c.tower(x, y, 38, 128, "crenel", key="flank", **square)
    c.tower(WEST - 34, MIDDLE, 40, 140, "hoarding", key="flank", **square)
    return c


def bells():
    """The bell castle: three great petals to the north and three to the south, greenish stone,
    copper roofs and one bell tower over all."""
    c = Castle()
    c.look = dict(stone="8f9684", dressed="c9c7ae", flag="a1a38f", roof="slate",
                  roof_color="5f8f7c", tones=["7f8878", "9fa38c", "8a8d7a", "aaa88f", "757f74",
                                              "98977f"], cloth="7a3b6e", ivy_cover=.6)
    rose = unary_union([ellipse(AXIS, -170, 330, 390), ellipse(AXIS - 500, -40, 300, 370),
                        ellipse(AXIS + 500, -40, 300, 370)]).union(box(WEST, -20, HALF, SPAN / 2))
    rose = rose.intersection(box(WEST, -9e3, HALF, SPAN / 2))
    line = [p for p in list(orient(rose).exterior.coords)[:-1] if p[1] < -21]
    c.curtain = ring([(WEST, -20)] + sorted(line) + [(HALF, -20)],
                     twin([(WEST, -20)] + sorted(line) + [(HALF, -20)]))
    works = corners_round(WEST + 14, 14, 104)
    works += [lee(round_work(WEST - 4, y, 112)) for y in (mid(4), SPAN - mid(4))]
    works.append(lee(round_work(WEST - 26, MIDDLE, 128)))
    lawns = [w.buffer(-42) for w in works]
    c.masses.append((unary_union([c.curtain] + works), HEIGHT, lawns))
    eightfold = dict(shape="oct")
    side_gate(c, -560, h=136, r=34)
    field_gates(c, h=128)
    for x, y in corners(WEST + 6, 6):
        c.tower(x, y, 50, 168, "spire", key="corner", **eightfold)
    for x, y in corners(AXIS - 500, -384):
        c.tower(x, y, 40, 150, "spire", key="flank", **eightfold)
    for x, y in corners(AXIS - 275, -300):
        c.tower(x, y, 36, 136, "spire", key="flank", **eightfold)
    c.tower(WEST - 70, MIDDLE, 48, 236, "spire", key="flank", **eightfold)
    return c


# ------------------------------------------------------------------- walls in the court ---

PIECE = 120  # a field wall of the battle (siege.json field_wall_length)
GAP = 116  # the way through a wall of the court


def across(c, x0, x1, y, gaps):
    """A wall of the court from west to east, whole pieces between its gaps."""
    lay_wall(c, x0, x1, y, gaps, True)


def along(c, x, y0, y1, gaps):
    lay_wall(c, y0, y1, x, gaps, False)


def lay_wall(c, start, end, line, gaps, lies):
    cuts = sorted(g[0] for g in gaps)
    froms = [start] + [g + GAP / 2 for g in cuts]
    tos = [g - GAP / 2 for g in cuts] + [end]
    for i, (a, b) in enumerate(zip(froms, tos)):
        n = int((b - a + 1) // PIECE)
        # The pieces keep to the gap (the outer stretches) or to the middle.
        base = (a + b - n * PIECE) / 2 if not gaps else b - n * PIECE if i == 0 else a if i == len(froms) - 1 else (a + b - n * PIECE) / 2
        for k in range(n):
            s = base + (k + .5) * PIECE
            c.inner.append((s, line, True) if lies else (line, s, False))


def citadel(c, rx, ry):
    """The inner ring round the keep, a way through the middle of each of its four walls."""
    for y in (MIDDLE - ry, MIDDLE + ry):
        across(c, AXIS - rx, AXIS + rx, y, gaps=((AXIS, 1),))
    for x in (AXIS - rx, AXIS + rx):
        along(c, x, MIDDLE - ry + 32, MIDDLE + ry - 32, gaps=((MIDDLE, 1),))
        c.drums += [(x, y, "great") for y in (MIDDLE - ry, MIDDLE + ry)]
        c.drums += [(x, MIDDLE + s * (GAP / 2 + 6), "small") for s in (-1, 1)]
    c.drums += [(AXIS + s * (GAP / 2 + 6), y, "small") for s in (-1, 1)
                for y in (MIDDLE - ry, MIDDLE + ry)]


# Where the kit's pieces stand on the canvas (field px), far enough apart to be cut out.
KIT = dict(across=(-1300, 300), along=(-760, 120), great=(-420, 360), small=(-200, 360))


def kit(castle):
    """The pieces the walls of the court are laid of, in the castle's own stone: a run along
    the screen and one down it, three pieces each, and the towers of their ends."""
    c = Castle()
    c.look = dict(castle.look)
    c.look.pop("rocks", None)
    x, y = KIT["across"]
    c.masses.append((box(x, y - 32, x + 3 * PIECE, y + 32), HEIGHT, []))
    x, y = KIT["along"]
    c.masses.append((box(x - 32, y, x + 32, y + 3 * PIECE), HEIGHT, []))
    shape, top = ("square", "pyramid") if castle.towers[0]["shape"] == "square" else (
        "round", "cone")
    c.tower(*KIT["great"], 46, 136, top, shape=shape)
    c.tower(*KIT["small"], 25, 106, top, shape=shape)
    return c


def corners_round(x, y, r):
    """Round corner works; the eastern ones keep to the wall's face, the lanes are before it."""
    return [w if w.centroid.x < AXIS else w.difference(box(HALF + 44, -9e3, 9e3, 9e3))
            for w in four([round_work(x, y, r)])]


# ----------------------------------------------------------------- what the battle takes ---

SCREEN_DEPTH, SCREEN_HEIGHT = .66, .75
PARAPET = 15  # a soldier's feet from the outer edge of the deck
APART = 32  # between the two ranks
ABREAST = 27  # between two soldiers of a rank, at the least where one rank holds all four
CLOSE = 22  # between any two soldiers
NEAR = 76  # from the middle of a module to the middle of its four, along the wall
HOLE = 90  # an empty piece of a parapet that a player takes for a mistake
PLAIN = [16, 16, -16, -16, 16, 48, 16, 48]


CLEAR = 125  # a soldier before a tower reaches this far up it on screen (HEIGHT included)


def onscreen(x, y, z):
    return x, y * SCREEN_DEPTH - z * SCREEN_HEIGHT


def silhouette(tower):
    """What a tower covers on screen from the walk up, as bake_castle.tower builds it: the
    body, the eaves or the parapet and the tip of the roof."""
    x, y, r, h = (tower[k] for k in "xyrh")
    square, top = tower["shape"] == "square", tower["top"]
    turns = [(-1, -1), (1, -1), (1, 1), (-1, 1)] if square else [
        (math.cos(i * math.tau / 24), math.sin(i * math.tau / 24)) for i in range(24)]

    def ring(out, z):
        return [onscreen(x + dx * (r + out), y + dy * (r + out), z) for dx, dy in turns]

    points = ring(0, HEIGHT) + ring(0, h)
    if top == "hoarding":
        points += ring(4.2, h) + ring(7, h + 14)
        points.append(onscreen(x, y, h + 17 + r * (.9 if square else 1.05)))
    elif top in ("cone", "pyramid", "spire"):
        rise = {"cone": 1.15, "pyramid": .95, "spire": 2.3}[top] if square else 1.3
        points += ring(3.2, h - 3.2 * rise)
        points.append(onscreen(x, y, h + r * rise))
    else:
        points += ring(5 if top in ("machicolate", "beacon") else 0, h + 6)
    return MultiPoint(points).convex_hull


def roofs(castle):
    """The part of every tower that stands over any soldier before it: CastleRoofs draws it
    above the soldiers, so the tower hides those behind it. [the tower's name in the battle,
    x, y, x, y...], screen px from CastleArt.origin()."""
    rows = []
    for t in castle.towers:
        if t.get("corbel"):
            continue
        foot = onscreen(0, t["y"] + t["r"], CLEAR)[1]
        shape = silhouette(t).intersection(box(-9e3, -9e3, 9e3, foot))
        key = t["key"]
        if key == "corner":
            key = ("n" if t["y"] < MIDDLE else "s") + ("w" if t["x"] < AXIS else "e")
        elif not key[-1:].isdigit() or key[:4] not in ("fron", "rear"):
            key = ""
        rows.append([key] + [round(v, 1) for p in shape.exterior.coords[:-1] for v in p])
    return rows


def hidden(tower, x, y):
    """Whether a soldier at (x, y) of the deck would stand inside a tower or behind it."""
    r = tower["r"] * (1.12 if tower["shape"] == "square" else 1.0)
    dx, dy = abs(x - tower["x"]), y - tower["y"]
    near = max(dx, abs(dy)) if tower["shape"] == "square" else math.hypot(dx, dy)
    if near < r + 11:  # nor leaning on its foot
        return True
    if dy > 0 or dx > r + 5:
        return False
    if "shade" not in tower:
        tower["shade"] = prep(silhouette(tower))
    return tower["shade"].contains(Point(onscreen(x, y, HEIGHT)))


def stretches(castle, mass, run):
    """The run's outer parapet between its towers: lists of places a px apart, each (the
    soldier at the parapet, the one behind him or None), west to east or north to south."""
    axis = 1 if run == "rear" else 0
    start, count = (0, FRONT) if run == "rear" else (WEST, SIDE)
    deck = prep(mass.buffer(1 - PARAPET))

    def free(x, y):
        return deck.contains(Point(x, y)) and not any(hidden(w, x, y) for w in castle.towers)

    def own(x, y):
        if not start <= (x, y)[axis] < start + count * MODULE:
            return False
        if run == "rear":
            return x < WEST + MODULE
        return y < MODULE if run == "north" else y > SPAN - MODULE

    found = []
    outer = unary_union([Polygon(p.exterior) for p in polygons(mass)]).buffer(-PARAPET)
    for part in polygons(outer):
        edge = part.exterior
        row = [edge.interpolate(i).coords[0] for i in range(int(edge.length))]
        turn = 1 if edge.is_ccw else -1
        places = []
        for i, (x, y) in enumerate(row):
            (ax, ay), (bx, by) = row[i - 3], row[(i + 3) % len(row)]
            long = math.hypot(bx - ax, by - ay) or 1
            back = (x - turn * (by - ay) / long * APART, y + turn * (bx - ax) / long * APART)
            good = own(x, y) and free(x, y)
            places.append(((x, y), back if free(*back) else None) if good else None)
        if None in places:  # begin beside a gap, so that no stretch is cut in two
            cut = places.index(None)
            places = places[cut:] + places[:cut]
        piece = []
        for place in places + [None]:
            if place:
                piece.append(place)
            elif piece:
                found.append(piece)
                piece = []
    return [f if f[0][0][axis] <= f[-1][0][axis] else f[::-1] for f in found]


def foursomes(places, most=99):
    """A stretch shared out evenly among soldiers, in fours: two and two, or in one rank where
    that seats as many; as many fours as stand with elbow room, [most] at the most."""
    best = None
    for double in (False, True):
        for files in range(1, len(places) // ABREAST + 1):
            line = []
            for i in range(files):
                front, behind = places[int(len(places) * (i + .5) / files)]
                line.append(front)
                if double and behind and all(math.dist(behind, p) >= CLOSE for p in line):
                    line.append(behind)
            holds = min(len(line) // 4, most)
            rank = (holds, 4 * holds - len(line), len(places) / files)
            if holds and (best is None or rank > best[0]):
                best = rank, line
    if best is None:
        return []
    line = best[1]
    for odd in range(len(line) % 4):  # left over, from both ends in turn
        line.pop(0 if odd % 2 else -1)
    return [line[i:i + 4] for i in range(0, len(line), 4)]


def share_modules(wanted, modules):
    """Pairs (point, module), both in their own order, no farther than NEAR apart: as many as
    possible, of those the ones in the fewest unbroken rows (a big squad of foot needs four
    modules side by side), and of those the closest."""
    ends = {}  # by the last pair: (count, -rows, -cost), pairs
    for i, at in enumerate(wanted):
        for k, (index, middle) in enumerate(modules):
            if abs(middle - at) > NEAR:
                continue
            choices = [((c, r - 1, d), pairs) for (j, m), ((c, r, d), pairs) in ends.items()
                       if j < i and m < k and modules[m][0] != index - 1]
            choices += [((c, r, d), pairs) for (j, m), ((c, r, d), pairs) in ends.items()
                        if j < i and m < k and modules[m][0] == index - 1]
            (c, r, d), pairs = max(choices + [((0, -1, 0.0), [])], key=lambda way: way[0])
            ends[i, k] = (c + 1, r, d - (middle - at) ** 2), pairs + [(i, k)]
    return max(ends.values(), key=lambda way: way[0])[1] if ends else []


def hole(places, taken):
    """The longest piece of a stretch (px) with nobody near."""
    longest = now = 0
    for p, _ in places:
        now = 0 if any(math.dist(p, q) < 40 for q in taken) else now + 1
        longest = max(longest, now)
    return longest


def seats(castle, mass, run, count):
    """Where the garrison of a run stands, by module: the four soldiers' px outside the run's
    line, then their px along the module; None for a module without places. Every stretch
    between two towers is shared out evenly, however it bends, and its fours go to the modules
    nearest to them."""
    start = 0 if run == "rear" else WEST
    axis = 1 if run == "rear" else 0
    free = [k for k in range(count) if run != "rear" or k not in GATES]
    walls = stretches(castle, mass, run)
    most = [99] * len(walls)
    while True:
        fours = [(f, w) for w, places in enumerate(walls) if most[w]
                 for f in foursomes(places, most[w])]
        fours.sort(key=lambda pair: sum(p[axis] for p in pair[0]) / 4)
        whose, fours = [w for _, w in fours], [f for f, _ in fours]
        middle = [sum(p[axis] for p in f) / 4 for f in fours]
        pairs = share_modules(middle, [(k, start + (k + .5) * MODULE) for k in free])
        # A flank has more room than modules over it: those it gets are spread along all of it.
        thin = [w for w, places in enumerate(walls) if hole(
            places, [p for i, _ in pairs if whose[i] == w for p in fours[i]]) >= HOLE]
        cut = [(w, sum(whose[i] == w for i, _ in pairs)) for w in thin]
        cut = [(w, n) for w, n in cut if n < min(most[w], whose.count(w))]
        if not cut:
            break
        for w, n in cut:
            most[w] = n
    rows = [None] * count
    for i, m in pairs:
        k, four = free[m], fours[i]
        out = [(WEST + HALF - x if run == "rear" else HALF - y if run == "north"
                else y - SPAN + HALF, (x, y)[axis] - start - k * MODULE) for x, y in four]
        if out[0][0] - out[1][0] > 20 and out[2][0] - out[3][0] > 20:
            out = [out[0], out[2], out[1], out[3]]  # both ranks: the outer two first
        rows[k] = [round(o) for o, _ in out] + [round(t) for _, t in out]
    return rows


def spare(castle, mass, rows):
    """Places along the inner edge of the rear walk for the modules a tower keeps from the
    parapet: the tower stands on the outer half and the paving behind it is free (playtest
    0.34.0). One rank, all inside the wall's line: SiegeRing keeps ladders off such a module."""
    deck = prep(mass.buffer(-1))
    inner = PLAIN[2]
    x = WEST + HALF - inner
    taken = [(WEST + HALF - o, k * MODULE + t) for k, row in enumerate(rows) if row
             for o, t in zip(row[:4], row[4:])]
    stretch, found = [], []
    for y in range(SPAN + 1):
        if y < SPAN and deck.contains(Point(x, y)) and not any(
                hidden(w, x, y) for w in castle.towers) and all(
                math.dist((x, y), p) >= ABREAST for p in taken):
            stretch.append(((x, y), None))
        elif stretch:
            found += foursomes(stretch)
            stretch = []
    free = [(k, (k + .5) * MODULE) for k, row in enumerate(rows) if not row and k not in GATES]
    for i, m in share_modules([sum(y for _, y in f) / 4 for f in found], free):
        k = free[m][0]
        rows[k] = [inner] * 4 + [round(y - k * MODULE) for _, y in found[i]]
    return rows


def same(row, plain):
    return bool(row) and all(abs(a - b) <= 2 for a, b in zip(row, plain))


def watches(castle):
    """The drawn towers that shoot beside those of the corners and the gates (RingTurrets):
    from the middle of the court, the radius, and the run and the module they stand or fall
    with."""
    rows = []
    for w in castle.towers:
        x, y, key = w["x"], w["y"], w["key"]
        if key == "corner" or key.startswith(("front", "rear")):
            continue
        run = "north" if y < MIDDLE else "south"
        if x < WEST + HALF + 24 and HALF < y < SPAN - HALF:
            run = "rear"
        k = int(y // MODULE) if run == "rear" else int((x - WEST) // MODULE)
        k = min(max(k, 0), (FRONT if run == "rear" else SIDE) - 1)
        rows.append([round(x - AXIS), round(y - MIDDLE), w["r"], run, k])
    return rows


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
        standing = seats(castle, mass, run, count)
        if run == "rear":
            standing = spare(castle, mass, standing)
        for k, row in enumerate(standing):
            if not same(row, PLAIN):  # compared with the wall's own line below
                rows[str(k)] = row or []
        places[run] = rows
    out = {"rear_gates": list(GATES), "side_gate": SIDE // 2, "bastions": bastions}
    for run in ("north", "south"):
        swells = [swell(castle.curtain, run, k) for k in range(SIDE)]
        out[run] = {"out": [a for a, _ in swells], "deep": [b for _, b in swells]}
        for k, (o, _) in enumerate(swells):  # a place on the plain curtain follows its line
            if same(places[run].get(str(k)), [o + p for p in PLAIN[:4]] + PLAIN[4:]):
                del places[run][str(k)]
    out["places"] = places
    out["towers"] = watches(castle)
    if castle.inner:
        out["inner"] = [[round(x - AXIS), round(y - MIDDLE), int(lies)]
                        for x, y, lies in castle.inner]
        out["guards"] = [[round(x - AXIS), round(y - MIDDLE), int(size == "great")]
                         for x, y, size in castle.drums]  # its towers, over the court
    return out


def swell(curtain, run, k):
    """How far module [k]'s wall stands out of the straight castle and how much deeper than a
    curtain its masonry reaches back: the slice of the outline over the module."""
    x0, _, x1, _ = curtain.bounds
    half = box(x0, -9e3, x1, MIDDLE) if run == "north" else box(x0, MIDDLE, x1, 9e3)
    strip = box(at(k) + 1, -9e3, at(k + 1) - 1, 9e3).intersection(half)
    clear = [p for p in polygons(strip.difference(curtain)) if p.bounds[1] > -8e3
             and p.bounds[3] < 8e3]
    wall = curtain.intersection(strip)
    side = 1 if run == "north" else -1
    edge = 0 if run == "north" else SPAN
    outer = -wall.bounds[1] if run == "north" else wall.bounds[3] - SPAN
    # The inner face: where the court's ground is open over the whole module.
    inner = -9e3
    for p in clear:
        for x, y in p.exterior.coords:
            if abs(y - MIDDLE) > 1 and at(k) < x < at(k + 1):
                inner = max(inner, (y - edge) * side) if abs(y - MIDDLE) > 40 else inner
    inner = THICK if inner < -8e3 else min(inner, THICK)
    return math.ceil(outer), max(0, math.floor(inner + outer - THICK))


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


CORNER_BEND = 25.0  # degrees: a gentler joint belongs to a curved wall and is no corner


def bend(a, c, b):
    """How far the outline a-c-b turns at c, in degrees."""
    turn = math.atan2(b[1] - c[1], b[0] - c[0]) - math.atan2(c[1] - a[1], c[0] - a[0])
    return abs(math.degrees((turn + math.pi) % math.tau - math.pi))


def quoins(p, whole, gone, h):
    """Dressed stones, long and short in turn, on every corner of the outline. The joints of a
    curve get none: there they stood as ladders of ribs all along the wall."""
    for poly in polygons(whole):
        poly = orient(poly)
        for r in [poly.exterior] + list(poly.interiors):
            pts = list(r.coords)[:-1]
            for i, c in enumerate(pts):
                a, b = pts[i - 1], pts[(i + 1) % len(pts)]
                if gone.contains(Point(c)) or bend(a, c, b) < CORNER_BEND:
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
    keeps = path.parents[1] / "assets/art/fortress/keeps/roofs.json"
    rows = [f'"{n}": ' + json.dumps(roofs(make())) for n, make in enumerate(PLANS.values(), 1)]
    keeps.write_text("{\n" + ",\n".join(rows) + "\n}\n", encoding="utf-8")


def main():
    if sys.argv[1] == "rules":
        write_rules()
        return
    args = dict(a[2:].split("=", 1) for a in sys.argv if a.startswith("--"))
    name = sys.argv[1].removesuffix("_court")
    castle = PLANS[name]()
    castle = castle if name == sys.argv[1] else kit(castle)
    ops = parts(castle, args.get("ruin"))
    json.dump(dict(look=castle.look, ops=ops, towers=castle.towers, gates=castle.gates,
                   guns=castle.guns, postern=POSTERN), open(args["out"], "w"))
    print(len(ops), "parts")


if __name__ == "__main__":
    main()
