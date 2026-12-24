"""The towers the player builds on the walls, in the stone and under the roof of their castle.

    blender -b -t 4 -P tools/art/castles/wall_towers.py -- --plan=/tmp/crown.json
        --out=/tmp/crown_wall_towers.png [--density=3] [--samples=24] [--kinds=catapult,arrow]

Each stands where a module of the curtain stood: a round drum from the ground, a cordon at
the wall walk, and a head that suits its weapon. Weapons that move (catapult, ballista,
cannon, mortar) and crews are the game's own layer: their towers have an empty deck, and the
second row of the picture holds its near parapet, drawn over the feet of whoever stands there.
plan: plan.py's output for the castle; its look gives the stone and the roof.
"""
import json
import math
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
source = (HERE / "bake.py").read_text().split("\nmaterials()\nmasonry()", 1)[0]
W, H, FOOT = 176, 250, 44  # a cell, world px; the foot of the tower is FOOT above its bottom
KINDS = ("catapult", "ballista", "cannon", "mortar", "bombard", "arquebus", "arrow", "crossbow",
         "watch", "trapper", "tar", "flame", "arcane", "frost", "healing")
ARGS = dict(a[2:].split("=", 1) for a in sys.argv if a.startswith("--") and "=" in a)
ONLY = ARGS["kinds"].split(",") if "kinds" in ARGS else list(KINDS)
source = source.replace("stage = Stage(1, 1, WIDTH, HEIGHT, HEIGHT - ORIGIN[1],",
                        f"stage = Stage({len(ONLY)}, 2, {W}, {H}, {FOOT},")
G = {"__file__": str(HERE / "bake.py"), "__name__": "castle_bake"}
exec(compile(source, "bake.py", "exec"), G)
B, C, M, D, stage, paint, look = (G[k] for k in ("B", "C", "M", "D", "stage", "paint", "look"))

R = 31.0  # the drum: a little brother of the castle's own round towers
WALK = 80.0
SIDES = 16
CREW = ("tar", "flame", "arcane", "frost")
GUNS = {"catapult": 110, "mortar": 93, "cannon": 125, "bombard": 117, "ballista": 110}
OPEN = CREW + tuple(GUNS)


def ring_of(r):
    return B.circle(r, SIDES, phase=math.pi / SIDES)


def body(b, h, r=R):
    """The drum: battered plinth, coursed stone, a cordon at the wall walk, arrow slits."""
    B.round_ashlar(b, M["body"], M["mortar"], 0, 0, r + 5, r + .6, 0, 13, course=6.2,
                   long=(1.4, 2.2))
    B.round_ashlar(b, M["body"], M["mortar"], 0, 0, r, r - 1, 13, h, course=5.4, long=(1.4, 2.4))
    B.band(b, M["dressed"], B.circle(r - .6, 40), 13, 2.4, 1.0)
    B.band(b, M["dressed"], B.circle(r - .8, 40), WALK + 2, 2.2, 1.2)
    for a in (-2.1, -1.05):
        B.slit(b, M["void"], 0, 0, r, a, 50, h=10, w=2.0)


def parapet(b, ring, z, front, merlon=7.6, high=7.0, wall=6.0, thick=3.6):
    """A breast wall with a merlon on every side of the ring: the near half (front) or the far.
    The near one is baked a second time by itself: the game draws it over the crew's feet."""
    for i, p in enumerate(ring):
        p0, p1 = G["Vector"]((*p, 0)), G["Vector"]((*ring[(i + 1) % len(ring)], 0))
        if ((p0.y + p1.y) < -1) != front:
            continue
        run = p1 - p0
        t = run.normalized()
        out = G["Vector"]((t.y, -t.x, 0))
        at = (p0 + p1) / 2 - out * (thick / 2)
        at.z = z + wall / 2
        B._oriented(b, M["dressed"], at, (run.length + 1.0, wall, thick), t, (0, 0, 1))
        at.z = z + wall + high / 2
        B._oriented(b, M["dressed"], at, (merlon, high, thick), t, (0, 0, 1))
        at.z = z + wall + high + .7
        B._oriented(b, M["dressed"], at, (merlon + 1.4, 1.6, thick + 1.4), t, (0, 0, 1))


def deck(b, h, out=6.0):
    """A fighting deck on corbels, floored with dark planks. Returns its height."""
    ring = B.machicolations(b, M["dressed"], M["void"], ring_of(R), h, out=out, drop=10.0,
                            spacing=7.0)
    z = h + 7
    B.outline_core(b, M["dressed"], ring, h + 2.2, z - 1.2, inset=.4)
    B.outline_core(b, M["dark"], B.grown(ring, -2.6), h + 3, z - .6, inset=0)
    r = R + out - 3.4
    y = -r
    while y < r:
        half = math.sqrt(max(0.0, r * r - min(abs(y), abs(y + 5.4)) ** 2)) - .6
        if half > 3:
            cut = b.rng.uniform(-.4, .4) * half
            for x0, x1 in ((-half, cut), (cut, half)):
                b.box(M["floor"], ((x0 + x1) / 2, y + 2.7, z - .4), (x1 - x0 - .5, 4.9, 1.4))
        y += 5.4
    parapet(b, ring, z, False)
    parapet(b, ring, z, True)
    return z


def cone(b, z, r, rise, cover, over=4.0, flag=False):
    kind = cover if cover in ("slate", "tile", "shingle") else "slate"
    B.cone_roof(b, M["underlay"], M[cover], 0, 0, z, r, rise, kind=kind, overhang=over)
    if flag:
        G["pennon"](b, z + rise, .8)
    else:
        b.box(M["gold"], (0, 0, z + rise + 1.4), (2.4, 2.4, 3.4))


def gallery(b, h, r, tall, posts=10, wood=True):
    """An open storey under the roof: posts round a dark inside, a breast work between them."""
    B.band(b, M["dressed"], B.circle(r - 1, 40), h - 1, 3.0, 2.0)
    B.outline_core(b, M["void"], B.circle(r - 9, 20), h, h + tall, inset=0)
    B.outline_core(b, M["planks" if wood else "dressed"], B.circle(r - 1, 24), h, h + 7, inset=0)
    for k in range(posts):
        a = math.tau * (k + .5) / posts - math.pi / 2
        x, y = (r - 1.6) * math.cos(a), (r - 1.6) * math.sin(a)
        if wood:
            b.log(M["beam"], (x, y, h), (x, y, h + tall), 1.7, 8)
            for s in (-1, 1):  # the braces that carry the eave
                x1, y1 = (r - 1.6) * math.cos(a + s * .2), (r - 1.6) * math.sin(a + s * .2)
                b.log(M["beam"], (x, y, h + tall - 7), (x1, y1, h + tall), 1.0, 6)
        else:
            b.box(M["body"], (x, y, h + tall / 2), (6.0, 6.0, tall))
    ring = B.circle(r, 24)
    B.band(b, M["beam" if wood else "dressed"], ring, h + 6.4, 1.8, .8)
    return h + tall


def standard(b, z, cloth):
    """The crew's colours: a tall banner on a pole at the back of the deck."""
    b.log(M["beam"], (0, 24, z), (0, 24, z + 48), 1.3, 8)
    b.log(M["beam"], (-10, 23, z + 45), (10, 23, z + 45), .9, 6)
    B.banner(b, M[cloth], M["gold"], 0, 23, z + 44, w=18, h=34)


def build(b, kind):
    cover = D["roof"]
    if kind in GUNS:
        # The weapon layer stands on the deck: FortressArtillery.RISE over screen px a unit (3/4).
        h = GUNS[kind]
        body(b, h)
        z = deck(b, h, out=8.0)
        if kind == "bombard":  # not a layer of its own: the great gun lies on its bed for good
            b.box(M["beam"], (-2, 0, z + 3), (50, 22, 6))
            b.log(M["iron"], (-20, 0, z + 11), (4, 0, z + 13), 6.5, sides=16)
            b.log(M["iron"], (4, 0, z + 13), (40, 0, z + 16), 9.0, sides=16)
            for x in (6, 17, 28, 39):
                b.log(M["iron"], (x, 0, z + 13.2 + (x - 6) / 12),
                      (x + 3, 0, z + 13.4 + (x - 6) / 12), 10.4, sides=16)
        elif kind != "catapult":  # shot and powder beside the gun
            for k in range(6):
                b.log(M["iron"], (-20 + 4 * (k % 3), 20 + 4 * (k // 3), z + 1),
                      (-20 + 4 * (k % 3), 20 + 4 * (k // 3), z + 3.4), 1.9, 8)
            b.log(M["planks"], (16, 21, z), (16, 21, z + 9), 4.2, 12)
    elif kind in CREW:
        body(b, 112)
        z = deck(b, 112)
        standard(b, z, {"tar": "dark", "flame": "ember"}.get(kind, kind))
        if kind in ("tar", "flame"):  # the pot they fire from
            for x in (-5, 5):
                b.log(M["iron"], (x, 8, z), (0, 8, z + 9), .8, 6)
            b.log(M["iron"], (0, 8, z + 5), (0, 8, z + 12), 6.0, 14)
            b.log(M["void" if kind == "tar" else "ember"], (0, 8, z + 12), (0, 8, z + 12.6), 5.0,
                  14)
    elif kind == "arrow":
        body(b, 112)
        cone(b, gallery(b, 108, R + 3, 31), R + 1, 52, cover)
    elif kind == "crossbow":
        body(b, 98)
        cone(b, gallery(b, 96, R + 3, 29, 9, False), R + 3, 36, cover)
    elif kind == "watch":
        body(b, 142, R - 6)
        cone(b, gallery(b, 138, R - 2, 27, 8), R - 3, 48, cover, flag=True)
    elif kind == "trapper":
        body(b, 98)
        B.hoarding(b, M, ring_of(R), 98, height=26, out=6)
        cone(b, 124, R + 6, 40, "shingle", over=3)
    elif kind == "healing":
        body(b, 114)
        for a in (-2.2, -1.57, -.94):
            B.slit(b, M["lit"] if "lit" in M else M["void"], 0, 0, R, a, 98, h=14, w=4.0)
        cone(b, 114, R + 1, 54, kind)
        B.banner(b, M["dressed"], M["gold"], 0, -R - 2.0, 80, w=15, h=30, emblem=M["healing"])


def near_side(b, kind):
    """Only the parapet between the camera and the crew."""
    if kind in OPEN:
        out = 8.0 if kind in GUNS else 6.0
        h = GUNS.get(kind, 112)
        parapet(b, B.grown(ring_of(R), out), h + 7, True)


def main():
    G["materials"]()
    for name, colour in (("arcane", "5b4a86"), ("frost", "4f7f9e"), ("healing", "5f8a72"),
                         ("ember", "c0662b")):
        M[name] = paint.material(name, colour, vary=.2, mottle=(.8, 1.15), cavity=.7,
                                 cavity_reach=1.2, wear=.25)
        M[name]["quiet"] = True
    # Weathered boards, light enough for a dark robe or a gun to stand out on them.
    M["floor"] = paint.material("floor", "9c8362", vary=.22, mottle=(.85, 1.12), cavity=.6,
                                cavity_reach=1.0, wear=.2)
    M["floor"]["quiet"] = True
    for i, kind in enumerate(ONLY):
        b = B.Builder(seed=700 + i, offset=stage.cell(i), bevel=.35)
        build(b, kind)
        G["done"](b)
        b = B.Builder(seed=900 + i, offset=stage.cell(len(ONLY) + i), bevel=.35)
        near_side(b, kind)
        G["done"](b)
    out = Path(ARGS["out"])
    for catcher in stage.catchers:  # the ground shadow is the game's own (TowerArt.cast)
        catcher.hide_render = True
    stage.catchers.clear()
    stage.bake(out, ink=False)
    look.finish(out, out, contrast=1.2, saturation=1.05)
    out.with_suffix(".json").write_text(json.dumps(dict(
        kinds=ONLY, cell=[W, H], foot=FOOT, density=G["DENSITY"])))
    print("DONE", out)


main()
