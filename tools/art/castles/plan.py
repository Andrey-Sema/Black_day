"""Castle plans: every fortress is one outline (docs/art/CASTLE_DESIGNS.md, "Цельный контур").

Curtains, bastions and platforms are united into a single polygon before anything is built, so
a wall runs into a bastion without a joint of its own: one deck, one parapet along the outer
edge, one cordon and one plinth. The union needs shapely, which Blender's Python does not
have: this script runs in the system Python and writes the parts as JSON for bake.py.

    python3 tools/art/castles/plan.py star --out=/tmp/star.json [--ruin=even|odd|all]

Field coordinates: the front wall's line is x = 0, east positive, y from the field's north
edge down (as in the simulation). The JSON is in Blender's (x, -y).
"""
import json
import math
import random
import sys

from shapely import constrained_delaunay_triangles
from shapely.affinity import scale as flip
from shapely.geometry import LineString, Point, Polygon, box
from shapely.geometry.polygon import orient
from shapely.ops import unary_union
from shapely.prepared import prep

MODULE = 64
HALF = 32
FRONT = 34  # modules of the front and rear curtains
SIDE = 24  # modules of a side curtain
SPAN = FRONT * MODULE
WEST = HALF - SIDE * MODULE  # outer face of the rear curtain
GATES = (13, 20)
HEIGHT = 80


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
        self.towers = []
        self.gates = []
        self.guns = []
        self.details = []
        self.look = {}

    def tower(self, x, y, r=40, h=130, top="cone", shape="round", key="", **more):
        self.towers.append(dict(x=x, y=y, r=r, h=h, top=top, shape=shape, key=key, **more))

    def gate(self, x, y, face, key="", **more):
        self.gates.append(dict(x=x, y=y, face=face, key=key, **more))


def field_gates(c, rear, h=124, r=32, top="cone"):
    """The working gates: the near tower stands where the simulation has its solid turret."""
    for k in GATES:
        c.gate(0, mid(k), "east", key="front%d" % k)
        c.tower(2, mid(k) - 58, 34, h, top, key="front%d far" % k)
        c.tower(42, mid(k) + 52, r, h, top, key="front%d" % k)
    for k in rear:
        c.gate(WEST + HALF, mid(k), "west", key="rear%d" % k)
        c.tower(WEST + HALF - 2, mid(k) - 58, 34, h, top, key="rear%d far" % k)
        c.tower(WEST + HALF - 42, mid(k) + 52, r, h, top, key="rear%d" % k)


def side_gate(c, x, h=126, r=36, top="cone", w=104):
    """The passages in the long walls (the town's road): an arch between two towers."""
    for y, name in ((HALF, "north"), (SPAN - HALF, "south")):
        c.gate(x, y, name, key=name, w=w, h=h - 22)
        for s in (-1, 1):
            c.tower(x + s * (w / 2 + 2), y, r, h, top, key="%s %d" % (name, s))


POSTERN = WEST + (SIDE // 3 + .5) * MODULE


def star():
    c = Castle()
    c.look = dict(stone="9c6a50", dressed="cbbd9d", flag="a89b80", roof="slate", brick=True,
                  tones=["8a5340", "a8694c", "b98263", "7d4c40", "a5795f", "93584a"],
                  cloth="2f5f8f", moat=True)
    nw = [(WEST + 40, 384), (WEST, 384), (WEST - 96, 384), (WEST - 176, -176), (WEST + 384, -96),
          (WEST + 384, 0), (WEST + 384, 64), (WEST + 150, 64), (WEST + 64, 150),
          (WEST + 64, 384)]
    ne = [(HALF, 40), (HALF, -170), (-300, -96), (-300, 64), (-140, 64), (-32, 150), (HALF, 150)]
    w = [(WEST + 64, 896), (WEST - 88, 896), (WEST - 184, 1088), (WEST - 88, 1280),
         (WEST + 64, 1280)]
    bastions = [Polygon(p) for p in (nw, mirrored(nw), ne, mirrored(ne), w)]
    mass = unary_union([ring()] + bastions)
    lawns = [p.buffer(-34, join_style="mitre") for p in bastions]
    c.masses.append((mass, HEIGHT, lawns))
    side_gate(c, POSTERN)
    field_gates(c, (10, 23))
    # Cavaliers: gun towers rising out of the bastions' gorges.
    for x, y in ((WEST + 30, 40), (WEST + 30, SPAN - 40)):
        c.tower(x, y, 50, 150, "cone", key="corner")
    for x, y in ((-50, 30), (-50, SPAN - 30)):
        c.tower(x, y, 46, 146, "cone", key="corner")
    c.tower(WEST + 20, 1088, 46, 138, "machicolate", key="flank")
    # Sentry boxes on the salients.
    for x, y in ((WEST - 160, -158), (WEST - 160, SPAN + 158), (WEST - 166, 1088),
                 (HALF - 16, -150), (HALF - 16, SPAN + 150)):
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


def round_work(x, y, r):
    return Point(x, y).buffer(r, 20)


def crown():
    """The twin crown: round works everywhere, each carrying a second, narrower drum."""
    c = Castle()
    c.look = dict(stone="bfa577", dressed="ded2b2", flag="b4a785", roof="slate",
                  tones=["b0946a", "cbb48a", "a48b68", "c79f7b", "b3a585", "d2bd92", "a99a7c"],
                  cloth="9c3029", ivy_cover=.56)
    works = [round_work(WEST + 22, 18, 96), round_work(HALF - 88, 18, 88),
             round_work(WEST + 6, mid(5), 92), round_work(WEST + 10, 1088, 132)]
    works += [round_work(x, 6, 66) for x in (-1240, -560, -330)]
    works += [round_work(WEST + 6, SPAN - mid(5), 92)]
    works += [round_work(p.centroid.x, SPAN - p.centroid.y, r)
              for p, r in ((works[0], 96), (works[1], 88), *((w, 66) for w in works[4:7]))]
    c.masses.append((unary_union([ring()] + works), HEIGHT, []))
    side_gate(c, POSTERN, h=140, r=40, w=112)
    field_gates(c, (10, 23), h=132, r=32)
    for y in (18, SPAN - 18):
        c.tower(WEST + 30, y, 60, 172, "cone", key="corner")
        c.tower(HALF - 90, y, 56, 166, "cone", key="corner")
    for y in (mid(5), SPAN - mid(5)):
        c.tower(WEST + 14, y, 50, 132, "machicolate", key="flank")
    c.tower(WEST + 4, 1088, 74, 160, "cone", key="flank")
    for x, top, h in ((-1240, "machicolate", 128), (-560, "cone", 138), (-330, "machicolate", 128)):
        c.tower(x, 12, 42, h, top, key="flank")
        c.tower(x, SPAN - 12, 42, h, top, key="flank")
    return c


def wards():
    """The three wards: square works of rough granite, timber galleries, a hall in the wall."""
    c = Castle()
    c.look = dict(stone="8f8b80", dressed="b9b19c", flag="9a9484", roof="shingle",
                  tones=["7c7a74", "a09a8a", "87807a", "a89c84", "70706c", "94866f"],
                  cloth="4f7040", ivy_cover=.62)
    works = [(WEST - 96, -70, WEST + 150, 192), (WEST - 96, SPAN - 192, WEST + 150, SPAN + 70),
             (HALF - 170, -60, HALF, 150), (HALF - 170, SPAN - 150, HALF, SPAN + 60),
             (WEST - 128, 832, WEST + 64, 1344), (-690, -56, -560, 64), (-330, -90, -250, 64),
             (-1290, SPAN - 64, -1140, SPAN + 90), (-690, SPAN - 64, -400, SPAN + 56)]
    c.masses.append((unary_union([ring()] + [box(*w) for w in works]), HEIGHT, []))
    side_gate(c, POSTERN, h=132, r=34, w=108)
    square = dict(shape="square")
    for k in GATES:
        c.gate(0, mid(k), "east", key="front%d" % k)
        c.tower(-2, mid(k) - 60, 34, 128, "hoarding", key="front%d far" % k, **square)
        c.tower(40, mid(k) + 54, 32, 128, "pyramid", key="front%d" % k, **square)
    for k in (8, 25):
        c.gate(WEST + HALF, mid(k), "west", key="rear%d" % k)
        c.tower(WEST + HALF, mid(k) - 60, 34, 128, "hoarding", key="rear%d far" % k, **square)
        c.tower(WEST + HALF - 40, mid(k) + 54, 32, 128, "pyramid", key="rear%d" % k, **square)
    for y in (24, SPAN - 24):
        c.tower(WEST + 22, y, 62, 176, "pyramid", key="corner", **square)
        c.tower(HALF - 74, y, 54, 164, "pyramid", key="corner", **square)
    c.tower(WEST - 20, 1088, 62, 148, "hoarding", key="flank", **square)
    for x, y, r, top in ((-625, 4, 44, "hoarding"), (-290, -20, 34, "crenel"),
                         (-1215, SPAN + 20, 50, "crenel"), (-625, SPAN - 4, 42, "hoarding"),
                         (-455, SPAN - 4, 36, "crenel")):
        c.tower(x, y, r, 138 if top == "hoarding" else 122, top, key="flank", **square)
    return c


def polygon_work(x, y, r, sides, turn=0.0):
    return Polygon([(x + r * math.cos(turn + math.tau * i / sides),
                     y + r * math.sin(turn + math.tau * i / sides)) for i in range(sides)])


def both(works):
    """The works of the north wall and their mirror images on the south one."""
    out = list(works)
    for w in works:
        out.append(Polygon([(x, SPAN - y) for x, y in w.exterior.coords]))
    return out


def river():
    """The river castle: pale chalk, a crowd of tall slender towers under red cones."""
    c = Castle()
    c.look = dict(stone="cfc8b4", dressed="e6dfc9", flag="bdb59e", roof="tile",
                  tones=["bdb7a4", "d8d0b8", "c4baa0", "b3b0a2", "dcd3bd", "c9bda2"],
                  cloth="b8862f", ivy_cover=.52, moat=True)
    works = both([round_work(WEST + 16, 16, 74), round_work(HALF - 70, 16, 70)]
                 + [round_work(x, 4, 50) for x in (-1290, -1130, -700, -520, -340, -190)])
    works += [round_work(WEST + 14, y, 78) for y in (mid(5), SPAN - mid(5), mid(16) + 32)]
    c.masses.append((unary_union([ring()] + works), HEIGHT, []))
    side_gate(c, POSTERN, h=150, r=30, w=100)
    field_gates(c, (10, 23), h=142, r=30)
    for y in (16, SPAN - 16):
        c.tower(WEST + 22, y, 48, 186, "cone", key="corner")
        c.tower(HALF - 72, y, 46, 182, "cone", key="corner")
        for i, x in enumerate((-1290, -1130, -700, -520, -340, -190)):
            c.tower(x, y, 32, 150 + 12 * (i % 2), "cone", key="flank")
    for y in (mid(5), mid(16) + 32, SPAN - mid(5)):
        c.tower(WEST + 14, y, 44, 162, "cone", key="flank")
    return c


def forge():
    """The cinder keep: low eight-sided works of dark stone, iron and embers."""
    c = Castle()
    c.look = dict(stone="6d6660", dressed="98897a", flag="7d746a", roof="slate",
                  tones=["5d5854", "7a6c61", "685d58", "84705f", "57585a", "74695c"],
                  cloth="b04a24", ivy_cover=.3)
    eight = math.pi / 8
    works = both([polygon_work(WEST + 10, 10, 118, 8, eight),
                  polygon_work(HALF - 98, 10, 106, 8, eight)]
                 + [polygon_work(x, 0, 78, 8, eight) for x in (-1180, -610, -350)])
    works += [polygon_work(WEST + 6, 1088, 150, 8, eight),
              polygon_work(WEST + 8, 1088 - 320, 1, 8), polygon_work(WEST + 8, 1088 + 320, 1, 8)]
    c.masses.append((unary_union([ring()] + works), HEIGHT, []))
    eightfold = dict(shape="oct")
    side_gate(c, POSTERN, h=124, r=36, top="machicolate", w=112)
    field_gates(c, (9, 24), h=126, r=33, top="machicolate")
    for y in (12, SPAN - 12):
        c.tower(WEST + 22, y, 64, 142, "beacon", key="corner", **eightfold)
        c.tower(HALF - 96, y, 58, 138, "machicolate", key="corner", **eightfold)
        for x in (-1180, -610, -350):
            c.tower(x, y, 44, 120, "crenel", key="flank", **eightfold)
    c.tower(WEST + 2, 1088, 78, 150, "machicolate", key="flank", **eightfold)
    return c


def bridge():
    """The bridge castle: rose sandstone, long barbicans carrying the road out of the walls."""
    c = Castle()
    c.look = dict(stone="b98d78", dressed="dcc8ae", flag="b09c86", roof="shingle",
                  tones=["a87c69", "c79c84", "b58674", "cfac90", "9d7768", "c2a28c"],
                  cloth="35557f", ivy_cover=.5, moat=True)
    works = both([box(WEST - 60, -60, WEST + 130, 190), box(HALF - 150, -56, HALF, 150),
                  box(POSTERN - 104, -170, POSTERN + 104, 64), box(-620, -44, -480, 64),
                  box(-330, -44, -210, 64)])
    works += [box(WEST - 72, 960, WEST + 64, 1216)]
    c.masses.append((unary_union([ring()] + works), HEIGHT, []))
    side_gate(c, POSTERN, h=140, r=36, w=112)
    square = dict(shape="square")
    for y, name in ((-128, "north"), (SPAN + 128, "south")):
        c.gate(POSTERN, y, name, key=name + " outer", w=96, h=96)
        for s in (-1, 1):
            c.tower(POSTERN + s * 68, y, 32, 112, "crenel", key="flank", **square)
    field_gates(c, (11, 22), h=132, r=32)
    for y in (24, SPAN - 24):
        c.tower(WEST + 30, y, 58, 168, "pyramid", key="corner", **square)
        c.tower(HALF - 72, y, 54, 160, "pyramid", key="corner", **square)
        c.tower(-550, y - 20 if y < 99 else y + 20, 42, 132, "hoarding", key="flank", **square)
        c.tower(-270, y - 20 if y < 99 else y + 20, 38, 124, "crenel", key="flank", **square)
    c.tower(WEST - 6, 1088, 52, 142, "hoarding", key="flank", **square)
    return c


def bells():
    """The bell castle: greenish stone, copper roofs and one great bell tower over all."""
    c = Castle()
    c.look = dict(stone="8f9684", dressed="c9c7ae", flag="a1a38f", roof="slate",
                  roof_color="5f8f7c", tones=["7f8878", "9fa38c", "8a8d7a", "aaa88f", "757f74",
                                              "98977f"], cloth="7a3b6e", ivy_cover=.6)
    works = both([polygon_work(WEST + 14, 14, 112, 6), polygon_work(HALF - 104, 14, 104, 6)]
                 + [polygon_work(x, 0, 72, 6) for x in (-1200, -640, -240)])
    works += [polygon_work(WEST + 8, y, 104, 6, math.pi / 6) for y in (mid(5), SPAN - mid(5))]
    works += [polygon_work(WEST + 6, 1088, 140, 6)]
    c.masses.append((unary_union([ring()] + works), HEIGHT, []))
    side_gate(c, POSTERN, h=136, r=36, w=108)
    field_gates(c, (10, 23), h=132, r=32)
    eightfold = dict(shape="oct")
    for y in (14, SPAN - 14):
        c.tower(WEST + 24, y, 54, 170, "spire", key="corner", **eightfold)
        c.tower(HALF - 98, y, 52, 162, "spire", key="corner", **eightfold)
        for x in (-1200, -640, -240):
            c.tower(x, y, 38, 128, "crenel", key="flank", **eightfold)
    for y in (mid(5), SPAN - mid(5)):
        c.tower(WEST + 8, y, 46, 136, "machicolate", key="flank", **eightfold)
    c.tower(WEST + 2, 1088, 62, 236, "spire", key="flank", **eightfold)
    return c


def rules(castle):
    """The castle's row of data/siege.json "castles": the rear gates and the bastions' depth
    in every module, read off the outline, so the battle's masonry is the drawn one."""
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
    gates = [int(g["y"] // MODULE) for g in castle.gates if g["face"] == "west"]
    return {"rear_gates": sorted(gates), "bastions": bastions}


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
        out.append(("north", k, (x, -260, x + MODULE, 70)))
        out.append(("south", k, (x, SPAN - 70, x + MODULE, SPAN + 260)))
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
    for mass, h, lawns in castle.masses:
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


def main():
    if sys.argv[1] == "rules":
        for name, make in PLANS.items():
            print(name, json.dumps(rules(make())))
        return
    args = dict(a[2:].split("=", 1) for a in sys.argv if a.startswith("--"))
    castle = PLANS[sys.argv[1]]()
    ops = parts(castle, args.get("ruin"))
    json.dump(dict(look=castle.look, ops=ops, towers=castle.towers, gates=castle.gates,
                   guns=castle.guns, postern=POSTERN), open(args["out"], "w"))
    print(len(ops), "parts")


if __name__ == "__main__":
    main()
