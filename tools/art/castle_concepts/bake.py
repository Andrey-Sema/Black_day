"""Three castle concepts in the game's projection. Field coordinates: origin at the main gate,
x east, y south (as in the sim); Blender's builder takes (x, -y, z).
  blender -b -t 3 -P concepts.py -- --repo=DIR --plan=a|b|c --density=1 --samples=24 --out=x.png"""
import math, random, sys
from pathlib import Path
A = {k: v for k, v in (a[2:].split("=", 1) for a in sys.argv if a.startswith("--") and "=" in a)}
ART = Path(A["repo"]) / "tools/art"
sys.path.insert(0, str(ART))
src = (ART / "bake_castle.py").read_text().rsplit("\nif MERGE is not None", 1)[0]
C = {"__file__": str(ART / "bake_castle.py"), "__name__": "bake_castle"}
exec(compile(src, "bake_castle.py", "exec"), C)
from bd import build as B
from bd import look, paint
from bd.stage import Stage
from mathutils import Vector
sys.path.insert(0, str(Path(__file__).parent))
import plans

W, H, FOOT, GX = 2400, 1900, 960, 640
DENS = float(A.get("density", 1))
stage = Stage(1, 1, W, H, FOOT, density=int(DENS) if DENS >= 1 else DENS, samples=int(A.get("samples", 24)))
P = plans.PLANS[A["plan"]]
D = dict(C["DESIGNS"][1], **P.get("design", {}))
M = C["materials"](D)
M["tile"] = paint.material("tile c", "8a4a34", vary=.2, mottle=(.85, 1.1), cavity=.7, wear=.25)
M["tile"]["quiet"] = True
M["rock"] = paint.material("rock", "8f8672", vary=.2, mottle=(.7, 1.15), cavity=.8, cavity_reach=4, wear=.4)
base = stage.cell(0) + Vector((GX, 0, 0))
seed = [100]


def builder(x=0, y=0, z=0):
    seed[0] += 1
    b = B.Builder(seed=seed[0], offset=base + Vector((x, -y, z * B.Z)), bevel=.4)
    return b


def done(b):
    b.finish(stage.inked, soft=stage.soft, quiet=stage.quiet)


def strip(b, mat, p, q, off0, off1, z0, z1):
    """A straight bar along p->q between two offsets to the right of the run."""
    p, q = Vector((*p, 0)), Vector((*q, 0))
    t = (q - p).normalized(); n = Vector((t.y, -t.x, 0))
    mid = (p + q) / 2 + n * (off0 + off1) / 2
    mid.z = (z0 + z1) / 2
    B._oriented(b, mat, mid, ((q - p).length, z1 - z0, abs(off1 - off0)), t, (0, 0, 1))


def merlons(b, p, q, off, z, big=1.0):
    p, q = Vector((*p, 0)), Vector((*q, 0))
    L = (q - p).length
    t = (q - p) / L; n = Vector((t.y, -t.x, 0))
    strip(b, M["dressed"], p[:2], q[:2], off - 2, off + 2, z, z + 4)
    pitch = 13 * big
    k = max(1, int(L // pitch))
    for i in range(k):
        at = p + t * ((i + .5) * L / k) + n * off
        at.z = z + 7.5
        B._oriented(b, M["dressed"], at, (7.6 * big, 8, 4), t, (0, 0, 1))


def wall(p, q, h, th, z0=0, buttress=True, inner=True):
    """A curtain p->q (field), outside on the right of the run seen from above in bd's frame."""
    b = builder()
    p, q = (p[0], -p[1]), (q[0], -q[1])
    P0, Q0 = Vector((*p, 0)), Vector((*q, 0))
    t = (Q0 - P0).normalized(); n = Vector((t.y, -t.x, 0)); L = (Q0 - P0).length
    o = lambda v, k: ((v + n * k).x, (v + n * k).y)
    half = th / 2
    outline = [o(P0, half), o(Q0, half), o(Q0, -half), o(P0, -half)]
    area = sum(outline[i][0] * outline[(i + 1) % 4][1] - outline[(i + 1) % 4][0] * outline[i][1] for i in range(4))
    if area < 0:
        outline = outline[::-1]
    top = z0 + h
    B.polygon_tower(b, M["body"], M["mortar"], outline, 0, top, course=7.4)
    # battered foot and a string course under the walk on the seen faces
    for i in range(4):
        a, c = outline[i], outline[(i + 1) % 4]
        if B.face_seen(a, c):
            strip(b, M["dressed"], a, c, 0, 3.2, 0, 7)
            strip(b, M["dressed"], a, c, 0, 2.0, top - 6, top - 3)
            ln = math.dist(a, c)
            if ln > 150 and buttress:
                e = (Vector((*c, 0)) - Vector((*a, 0))) / ln
                m = Vector((e.y, -e.x, 0))
                k = int(ln // 150)
                for j in range(1, k):
                    at = Vector((*a, 0)) + e * (j * ln / k)
                    for hh, d in ((top * .42, 9), (top * .74, 5.5)):
                        c2 = at + m * d / 2; c2.z = hh / 2
                        B._oriented(b, M["body"], c2, (15, hh, d), e, (0, 0, 1))
                    s = at + e * (ln / k / 2) + m * .8; s.z = top * .56
                    B._oriented(b, M["void"], s, (2.4, 13, 1.5), e, (0, 0, 1))
    # paved walk
    rng = b.rng
    s = 0.0
    while s < L:
        w = min(9 * rng.uniform(.8, 1.3), L - s + .1)
        k = -half + 5 + rng.uniform(-3, 0)
        while k < half - 4:
            d = 9 * rng.uniform(.8, 1.2)
            at = P0 + t * (s + w / 2) + n * min(k + d / 2, half - 6); at.z = top + .3
            B._oriented(b, M["flag"], at, (w - .5, .8, d - .5), t, (0, 0, 1))
            k += d
        s += w
    strip(b, M['bed'], p, q, -half + .5, half - .5, top - .5, top + .15)
    merlons(b, p, q, half - 2.5, top)
    if inner:
        strip(b, M["dressed"], p, q, -half + 1, -half + 4, top, top + 4)
    done(b)


def drum(x, y, r=46, h=150, top="cone", z=0, roof=None, upper=None, shape="round"):
    b = builder(x, y)
    d = dict(D, roof=roof or D["roof"])
    spec = dict(shape=shape, r=r, h=h + z, top=top)
    if upper:
        spec["upper_r"] = upper
    fin = C["tower"](b, M, d, spec, (0, 1), True, False)
    if P.get("pennons", True) and top in ("cone", "pyramid", "spire"):
        b.beam(M["dark"], (0, 0, fin[2] - 30), (0, 0, fin[2] + 4), 1.8)
        b.solid(M["pennon"], [(0, 0, fin[2] + 3), (0, 0, fin[2] - 10), (30, -2, fin[2] - 5), (0, .6, fin[2] - 3)], [(0, 1, 2), (0, 2, 3), (1, 3, 2), (0, 3, 1)])
    done(b)


def slab(outline, h, z0=0, course=8, lean=.06, guns=(), open_edges=()):
    """A solid platform (bastion) with a paved deck; parapet = indices of edges with a breast."""
    b = builder()
    o = [(x, -y) for x, y in outline]
    area = sum(o[i][0] * o[(i + 1) % len(o)][1] - o[(i + 1) % len(o)][0] * o[i][1] for i in range(len(o)))
    order = list(range(len(o)))
    if area < 0:
        o = o[::-1]
    B.polygon_tower(b, M["body"], M["mortar"], B.grown(o, lean * h), 0, z0 + h, course=course, lean=lean)
    B.band(b, M["dressed"], o, z0 + h - 9, 4, 2.4, block=12)
    top = z0 + h
    C["_paving"].__globals__["_paving"](b, M, B.grown(o, -5), top)
    n = len(o)
    for i in range(n):
        a, c = o[i], o[(i + 1) % n]
        key = tuple(sorted(((round(a[0]), round(-a[1])), (round(c[0]), round(-c[1])))))
        if key in open_edges:
            continue
        strip(b, M["dressed"], a, c, -11, -1, top, top + 7)  # a thick gun parapet
        ln = math.dist(a, c)
        e = (Vector((*c, 0)) - Vector((*a, 0))) / ln; m = Vector((e.y, -e.x, 0))
        k = max(1, int(ln // 34))
        for j in range(k):
            at = Vector((*a, 0)) + e * ((j + .5) * ln / k) - m * 6; at.z = top + 11
            B._oriented(b, M["dressed"], at, (22, 9, 10), e, (0, 0, 1))
    for gx, gy, aim in guns:
        with b.scaled((gx, -gy, top), 1.8):
            C["_gun"](b, M, gx, -gy, top + .5, (math.cos(aim), -math.sin(aim)) if P.get("aimvec", True) else aim)
    done(b)


def gatehouse(x, y, face="east", h=120, r=40, gap=58, roof=None, z=0, depth=90, top="cone"):
    """Twin drums and a block over the passage. east: the way runs along x; south: along y."""
    off = gap / 2 + r * .75
    if face == "east":
        drum(x, y - off, r, h + 26, top, z, roof)
        block(x - 4, y, 74, gap + 12, h, z, arch=None)
        drum(x, y + off, r, h + 26, top, z, roof)
    else:
        block(x, y - depth * .3, gap + 12, depth, h, z, arch="south")
        drum(x - off, y, r, h + 26, top, z, roof)
        drum(x + off, y, r, h + 26, top, z, roof)


def block(x, y, w, d, h, z=0, arch=None, roof=None, crenel=True, windows=0, rise=.5):
    b = builder(x, y)
    o = [(-w / 2, -d / 2), (w / 2, -d / 2), (w / 2, d / 2), (-w / 2, d / 2)]
    B.polygon_tower(b, M["body"], M["mortar"], o, 0, h + z, course=6.6)
    C["_quoins"](b, M, o, 0, h + z)
    B.band(b, M["dressed"], o, h + z - 6, 3, 1.6)
    if arch:
        B.arched_opening(b, M, 0, -d / 2 - 2.0, 34, 50, z0=z, fill="void", stone="dressed")
        B.band(b, M["dressed"], [(-26, -d / 2), (26, -d / 2), (26, 0), (-26, 0)], z + 60, 3, 2.5)
        for sx in (-1, 1):
            B.banner(b, M["pennon"], M["gold"], sx * (w / 2 - 12), -d / 2 - 2.5, z + h - 14, w=11, h=34)
    for k in range(windows):
        wx = -w / 2 + (k + .5) * w / windows
        for wz in range(int(z + 50), int(h + z - 22), 44):
            B.lancet_window(b, M, wx, -d / 2 - 2.2, wz, w=9, h=20, stone="dressed")
    if roof:
        B.polygon_roof(b, M["underlay"], M[roof], o, h + z + .2, rise * min(w, d), overhang=4, kind="slate", ridges=M["ridge"])
    else:
        C["_paving"](b, M, B.grown(o, -4), h + z)
        B.battlements(b, M["dressed"], o, h + z, merlon=8, gap=5, height=8, thick=3.4)
    done(b)


def rocks(points, size=(30, 60), rise=40):
    """Living rock at the foot of a raised ward: crags along a polyline."""
    import env_kit as K
    rng = random.Random(5)
    for (x0, y0), (x1, y1) in zip(points, points[1:]):
        L = math.dist((x0, y0), (x1, y1)); s = 0
        while s < L:
            r = rng.uniform(*size)
            x = x0 + (x1 - x0) * s / L + rng.uniform(-8, 8); y = y0 + (y1 - y0) * s / L + rng.uniform(-6, 20)
            o = K.crag("crag", (0, 0, 0), (r, r * .75, rise * rng.uniform(.5, 1.2) * B.Z), M["rock"], rng)
            o.location = base + Vector((x, -y, -2))
            for c in list(o.users_collection):
                c.objects.unlink(o)
            stage.quiet.objects.link(o)
            s += r * rng.uniform(.8, 1.3)


M["pennon"] = paint.material("pennon", "3f6fa8", vary=0, cavity=0, wear=0)
plans.build(A["plan"], globals())
out = Path(A["out"])
stage.bake(out, ink=A.get("ink", "0") == "1")
look.finish(out, out)
print("DONE", out)
