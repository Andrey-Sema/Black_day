"""Builds a castle from plan.py's parts and bakes it whole, in the battle's projection.

    blender -b -t 4 -P tools/art/castles/bake.py -- --plan=/tmp/star.json --out=/tmp/star.png
        [--density=2] [--samples=24] [--fallen=1]
        [--crop=x0,y0,x1,y1]

fallen: the castle's towers that can be brought down are ruins. The picture is
WIDTH x HEIGHT world px (plan.py's origin at ORIGIN from the top left).
"""
import json
import math
import random
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
ART = HERE.parent
sys.path.insert(0, str(ART))
ARGS = dict(a[2:].split("=", 1) for a in sys.argv if a.startswith("--") and "=" in a)
source = (ART / "bake_castle.py").read_text().rsplit("\nif MERGE is not None", 1)[0]
C = {"__file__": str(ART / "bake_castle.py"), "__name__": "bake_castle"}
exec(compile(source, "bake_castle.py", "exec"), C)  # its towers, roofs and guns

import bpy  # noqa: E402
import env_kit as K  # noqa: E402
from bd import build as B  # noqa: E402
from bd import look, paint  # noqa: E402
from bd.stage import Stage  # noqa: E402
from mathutils import Vector, noise  # noqa: E402

WIDTH, HEIGHT = 2320, 2240
ORIGIN = (1860, 680)
DENSITY = float(ARGS.get("density", 1))
PLAN = json.loads(Path(ARGS["plan"]).read_text())
LOOK = PLAN["look"]
FALLEN = ARGS.get("fallen") == "1"

stage = Stage(1, 1, WIDTH, HEIGHT, HEIGHT - ORIGIN[1],
              density=int(DENSITY) if DENSITY == int(DENSITY) else DENSITY,
              samples=int(ARGS.get("samples", 24)))
BASE = stage.cell(0) + Vector((ORIGIN[0] - WIDTH / 2, 0, 0))
D = dict(C["DESIGNS"][1], stone=LOOK["stone"], roof=LOOK["roof"])
M = C["materials"](D)


def materials():
    mat = paint.material
    M["body"] = mat("body", LOOK["stone"], vary=.16, mottle=(.8, 1.14), mottle_scale=.02,
                    cavity=.6, cavity_reach=1.2, wear=.25, scan="stone", scan_size=44,
                    tones=LOOK["tones"])
    M["dressed"] = mat("dressed", LOOK["dressed"], vary=.13, mottle=(.86, 1.08),
                       mottle_scale=.03, cavity=.55, wear=.35, scan="stone", scan_size=40)
    M["flag"] = mat("flag", LOOK["flag"], vary=.12, mottle=(.82, 1.12), mottle_scale=.02,
                    cavity=.45, cavity_reach=.8, wear=.15, scan="stone", scan_size=30,
                    tones=LOOK.get("flags", ()))
    deck = "".join("%02x" % int(int(LOOK["flag"][i:i + 2], 16) * .72) for i in (0, 2, 4))
    M["bed"] = mat("bed", deck, vary=0, cavity=.3, wear=0)
    dark = "".join("%02x" % int(int(LOOK["stone"][i:i + 2], 16) * .6) for i in (0, 2, 4))
    M["mortar"] = mat("mortar", dark, vary=.05, mottle=(.8, 1.15), cavity=.5, wear=0)
    if "roof_color" in LOOK:  # copper gone green, faded clay
        M[LOOK["roof"]] = mat("cover", LOOK["roof_color"], vary=.2, mottle=(.8, 1.15),
                              cavity=.7, cavity_reach=1.2, wear=.25)
        M[LOOK["roof"]]["quiet"] = True
    M["cloth"] = mat("cloth", LOOK["cloth"], vary=.05, cavity=.2, wear=0)
    for role in ("body", "flag", "bed", "mortar", "dressed"):
        M[role]["quiet"] = True
    M["turf"] = K.mottled("75803f", scale=.05, spread=(.7, 1.3), bump=.8)
    M["turf"]["soft"] = True
    greens = LOOK.get("greens", ("5f7436", "7c8a42", "8f9150", "4f6630"))
    M["grass"] = [K.mottled(g, scale=.4, spread=(.8, 1.2)) for g in greens]
    M["ivy"] = [K.mottled(g, scale=.3, spread=(.7, 1.3))
                for g in LOOK.get("ivy", ("3f5a28", "557032", "6d7f3c", "7a5a34"))]
    M["leaf"] = [K.mottled(g, scale=.15, spread=(.6, 1.35), occlusion=.6)
                 for g in ("4f6a2e", "667a37", "5a6a3a")]
    for group in ("grass", "ivy", "leaf"):
        for m in M[group]:
            m["soft"] = True


def builder(x=0.0, y=0.0, z=0.0, seed=1, **more):
    return B.Builder(seed=seed, offset=BASE + Vector((x, -y, z * B.Z)), **more)


def done(b):
    return b.finish(stage.inked, soft=stage.soft, quiet=stage.quiet)


FACES = []  # (a, b, z0, z1) of the faces the camera sees, for the ivy


def prism(b, op):
    """An extruded polygon with holes; the caps come triangulated from the plan."""
    z0, z1 = op["z0"], op["z1"]
    bm, layer, _ = b._bm(M[op["mat"]])
    made, low, high = [], {}, {}
    key = lambda q: (round(q[0], 3), round(q[1], 3))
    for ring in op["rings"]:
        for q in ring:
            if key(q) not in low:
                low[key(q)] = bm.verts.new((q[0], q[1], z0))
                high[key(q)] = bm.verts.new((q[0], q[1], z1))
                made += [low[key(q)], high[key(q)]]
    caps = op["tris"] or [op["rings"][0]]
    for cap in caps:
        keys = [key(q) for q in cap]
        if all(k in low for k in keys) and len(set(keys)) == len(keys):
            face(bm, [high[k] for k in keys])
            face(bm, [low[k] for k in reversed(keys)])
    for ring in op["rings"]:
        n = len(ring)
        for i in range(n):
            p, q = key(ring[i]), key(ring[(i + 1) % n])
            if p != q:
                face(bm, [low[p], low[q], high[q], high[p]])
    b._tag(made, layer, op["v"])


def face(bm, verts):
    try:
        bm.faces.new(verts)
    except ValueError:
        pass  # the same face twice


def tuft(b, op):
    rng = b.rng
    x, y, z = op["at"]
    for _ in range(4):
        a = rng.uniform(0, math.tau)
        r = op["s"] * .35
        tip = (x + math.cos(a) * r * 1.6, y + math.sin(a) * r, z + op["s"] * rng.uniform(.7, 1.3))
        w = .55
        px, py = x + math.cos(a) * r * .4, y + math.sin(a) * r * .4
        b.solid(rng.choice(M["grass"]), [(px - w, py, z), (px + w, py, z), tip], [(0, 1, 2)])


def shrub(op, rng):
    x, y, z = op["at"]
    s = op["s"]
    for _ in range(4):
        r = s * rng.uniform(.45, .75)
        o = K.blob("shrub", (x + rng.uniform(-s, s) * .5, y + rng.uniform(-s, s) * .4,
                             (z + r * .5) * B.Z), r, rng.choice(M["leaf"]), rng, squash=.85)
        K.leafy(o, size=3.0, strength=.3)
        o.location += BASE
        move(o)


def move(o, home=None):
    for c in list(o.users_collection):
        c.objects.unlink(o)
    (home or stage.soft).objects.link(o)


def masonry():
    b = builder(seed=11, bevel=.3)
    green = builder(seed=12, bevel=0)
    rng = random.Random(3)
    for op in PLAN["ops"]:
        kind = op["op"]
        if kind == "prism":
            prism(b, op)
        elif kind == "box":
            along, across, tall = op["size"]  # _oriented wants the height before the depth
            B._oriented(b, M[op["mat"]], Vector(op["at"]), (along, tall, across),
                        Vector((*op["t"], 0)), (0, 0, 1), op["v"])
        elif kind == "face":
            long = (1.9, 2.6) if LOOK.get("brick") else (1.2, 2.3)
            course = 4.6 if LOOK.get("brick") else op["course"]
            B.face_ashlar(b, M["body"], op["a"], op["b"], op["z0"], op["z1"], course,
                          long=long)
            FACES.append((op["a"], op["b"], op["z0"], op["z1"]))
            relief(b, op)
        elif kind == "tuft":
            tuft(green, op)
        else:
            shrub(op, rng)
    done(b)
    done(green)


def relief(b, op):
    """Buttresses, loops and blind arches: a long wall is never one flat sheet."""
    a, c = Vector((*op["a"], 0)), Vector((*op["b"], 0))
    length = (c - a).length
    if length < 150:
        return
    t = (c - a) / length
    n = Vector((t.y, -t.x, 0))
    bays = max(1, round(length / 96))
    for i in range(1, bays):
        at = a + t * (length * i / bays)
        for low, tall, deep in ((0, 34, 8.0), (34, 58, 4.5)):
            z = low
            while z < tall:
                q = at + n * deep / 2
                q.z = z + 2.8
                B._oriented(b, M["body"], q, (13, 5.3, deep), t, (0, 0, 1), b.rng.random())
                z += 5.6
            q = at + n * (deep / 2 + .6)
            q.z = tall + .6
            B._oriented(b, M["dressed"], q, (15, 2.4, deep + 1.2), t, (0, 0, 1))
    for i in range(bays):
        at = a + t * (length * (i + .5) / bays) + n * .9
        at.z = 46
        B._oriented(b, M["void"], at, (2.4, 14, 1.4), t, (0, 0, 1))
        for dz, w, h in ((-8.6, 8, 3), (8.6, 8, 3)):
            q = at + n * .3
            q.z = 46 + dz
            B._oriented(b, M["dressed"], q, (w, h, 1.6), t, (0, 0, 1))


def towers():
    for i, t in enumerate(PLAN["towers"]):
        b = builder(t["x"], t["y"], seed=200 + i, bevel=.35)
        fallen = FALLEN and t["key"] in ("corner",) or FALLEN and t["key"][:4] in ("fron", "rear") \
            and "far" not in t["key"]
        if t.get("corbel"):
            for k in range(3):
                r = t["r"] - 6 + k * 2
                B.round_ashlar(b, M["dressed"], M["mortar"], 0, 0, r, r + 2, 66 + k * 5,
                               71 + k * 5, course=4)
            B.round_ashlar(b, M["body"], M["mortar"], 0, 0, t["r"], t["r"], 80, t["h"], course=4.6)
            for a in (-2.2, -1.57, -.9):
                B.slit(b, M["void"], 0, 0, t["r"], a, t["h"] - 14, h=9, w=1.8)
            B.cone_roof(b, M["underlay"], M[D["roof"]], 0, 0, t["h"], t["r"], t["r"] * 1.5,
                        overhang=2.4)
            pennon(b, t["h"] + t["r"] * 1.5, .7)
            done(b)
            continue
        if fallen:
            broken(b, t)
            done(b)
            continue
        spec = dict(shape=t["shape"], r=t["r"], h=t["h"], top=t["top"])
        design = dict(D, roof=t.get("roof", D["roof"]))
        tip = C["tower"](b, M, design, spec, (0, 1), True, False)
        FACES.append(((t["x"], -t["y"], t["r"]), None, 0, t["h"] - 14))
        if t["top"] in ("cone", "pyramid", "spire", "hoarding"):
            pennon(b, tip[2] - C["POLE"], 1.0)
        done(b)


def rocks():
    """Living rock at the foot of the long walls: the castle stands on its hill."""
    rng = random.Random(5)
    stone = paint.material("rock", "827b6c", vary=.2, mottle=(.7, 1.15), cavity=.7,
                           cavity_reach=4, wear=.3)
    for (x0, y0), (x1, y1) in LOOK.get("rocks", ()):
        length, s = math.dist((x0, y0), (x1, y1)), 0.0
        while s < length:
            r = rng.uniform(16, 38)
            at = (x0 + (x1 - x0) * s / length, y0 + (y1 - y0) * s / length + rng.uniform(-8, 8))
            o = K.crag("crag", (0, 0, 0), (r, r * .7, r * rng.uniform(.6, 1.1)), stone, rng)
            o.location = BASE + Vector((at[0], -at[1], -2))
            move(o, stage.quiet)
            if rng.random() < .5:
                shrub(dict(at=(at[0] + r * .6, -at[1] - r * .5, 0), s=rng.uniform(8, 15)), rng)
            s += r * rng.uniform(.9, 1.6)


def pennon(b, z, k):
    b.beam(M["dark"], (0, 0, z - 4), (0, 0, z + 27 * k), 1.6)
    top = z + 26 * k
    b.solid(M["cloth"], [(0, 0, top), (0, 0, top - 11 * k), (24 * k, -2, top - 6 * k),
                         (0, .6, top - 3)], [(0, 1, 2), (0, 2, 3), (1, 3, 2), (0, 3, 1)])


def broken(b, t):
    """A tower brought down: a ragged stump on the wall's height and its stones about it."""
    rng = b.rng
    r = t["r"]
    B.round_ashlar(b, M["body"], M["mortar"], 0, 0, r, r - 1, 0, 58, course=5.4)
    for i in range(26):
        a = math.tau * i / 26
        tall = 58 + rng.uniform(0, 24) * (1.2 + math.sin(a + 1))
        b.box(M["body"], (math.cos(a) * (r - 4), math.sin(a) * (r - 4), (56 + tall) / 2),
              (r * .3, 9, tall - 56), (0, 0, a + math.pi / 2))
    for _ in range(40):
        a, d, s = rng.uniform(0, math.tau), rng.uniform(0, r * .8), rng.uniform(4, 11)
        b.box(M["body"], (math.cos(a) * d, math.sin(a) * d, 60 + rng.uniform(0, 6)),
              (s * 1.3, s, s * .8), [rng.uniform(-.5, .5) for _ in range(3)])


def gates():
    for i, g in enumerate(PLAN["gates"]):
        b = builder(g["x"], g["y"], seed=400 + i, bevel=.35)
        if g["face"] in ("east", "west"):
            block(b, 72, 84, 96)
        else:
            w, h = g["w"], g["h"]
            block(b, w, 96, h)
            z = 30
            B.arched_opening(b, M, 0, -49.5, 40, 56, z0=0, fill="void", stone="dressed")
            for k in range(-2, 3):  # the raised portcullis' teeth
                b.box(M["iron"], (k * 7, -51, 44), (1.6, 1.4, 16))
            b.box(M["iron"], (0, -51, 47), (32, 1.4, 1.6))
            for s in (-1, 1):
                B.banner(b, M["cloth"], M["gold"], s * (w / 2 - 14), -50.5, h - 14, w=12, h=38)
                B.lancet_window(b, M, s * 14, -50.2, h - 26, w=6, h=13, stone="dressed")
        done(b)


def block(b, w, d, h):
    o = [(-w / 2, -d / 2), (w / 2, -d / 2), (w / 2, d / 2), (-w / 2, d / 2)]
    B.polygon_tower(b, M["body"], M["mortar"], o, 0, h, course=5.4)
    C["_quoins"](b, M, o, 0, h)
    B.band(b, M["dressed"], o, h - 6, 3, 1.6)
    C["_paving"](b, M, B.grown(o, -4), h)
    B.battlements(b, M["dressed"], o, h, merlon=9, gap=6, height=8, thick=4)


def guns():
    for i, (x, y, nx, ny) in enumerate(PLAN["guns"]):
        b = builder(x, y, 0, seed=600 + i)
        with b.scaled((0, 0, 80), 1.7):
            C["_gun"](b, M, 0, 0, 80.5, (nx, -ny))
        if i % 2:
            B.shot_pile(b, M["iron"], -nx * 16 + 12, ny * 16, r=1.8)
        done(b)


def ivy():
    """Ivy climbs the masonry in colonies: thick at the foot, thinning to single shoots."""
    b = builder(seed=9, bevel=0)
    rng = b.rng
    cover = LOOK.get("ivy_cover", .58)
    for a, c, z0, z1 in FACES:
        if c is None:
            x, y, r = a
            length = math.pi * r
            place = lambda s, x=x, y=y, r=r: (
                x + r * math.cos(math.pi + s / r), y + r * math.sin(math.pi + s / r),
                math.cos(math.pi + s / r), math.sin(math.pi + s / r))
        else:
            length = math.dist(a, c)
            t = ((c[0] - a[0]) / length, (c[1] - a[1]) / length)
            place = lambda s, a=a, t=t: (a[0] + t[0] * s, a[1] + t[1] * s, t[1], -t[0])
        for _ in range(int(length * (z1 - z0) * .09)):
            s, z = rng.uniform(0, length), rng.uniform(z0, z1)
            x, y, nx, ny = place(s)
            colony = noise.noise(Vector((x * .009, y * .009, 3.1)))
            reach = (colony + cover - .38) * 190 * (1 + .6 * noise.noise(
                Vector((x * .05, y * .05, 7.7))))
            if z > reach or rng.random() > .35 + .65 * (1 - z / max(reach, 1)):
                continue
            size = rng.uniform(2.0, 3.8)
            out = rng.uniform(.8, 2.6)
            px, py = x + nx * out, y + ny * out
            tx, ty = -ny, nx
            turn = rng.uniform(-.8, .8)
            dx, dz = math.sin(turn) * size, -math.cos(turn) * size
            wx, wz = math.cos(turn) * size * .42, math.sin(turn) * size * .42
            pts = [(px - tx * dx * .5, py - ty * dx * .5, z - dz * .5),
                   (px + tx * wx + nx, py + ty * wx + ny, z + wz),
                   (px + tx * dx * .6 + nx * 1.2, py + ty * dx * .6 + ny * 1.2, z + dz * .6),
                   (px - tx * wx + nx, py - ty * wx + ny, z - wz)]
            b.solid(rng.choice(M["ivy"]), pts, [(0, 1, 2, 3)])
    done(b)


materials()
masonry()
towers()
gates()
guns()
rocks()
ivy()
for catcher in stage.catchers:
    catcher.hide_render = True
stage.sheet.camera_and_light(stage.scene, samples=stage.samples)
if "crop" in ARGS:  # x0,y0,x1,y1 of the canvas, world px: a quick look at one place
    x0, y0, x1, y1 = (float(v) for v in ARGS["crop"].split(","))
    render = stage.scene.render
    render.use_border = render.use_crop_to_border = True
    render.border_min_x, render.border_max_x = x0 / WIDTH, x1 / WIDTH
    render.border_min_y, render.border_max_y = 1 - y1 / HEIGHT, 1 - y0 / HEIGHT
out = Path(ARGS["out"])
stage.sheet.render(stage.scene, str(out))
if ARGS.get("grade", "1") == "1":
    look.finish(out, out, contrast=1.2, saturation=1.05)
print("DONE", out)
