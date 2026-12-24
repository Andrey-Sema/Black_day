"""The towers the player builds on the walls, in the stone and under the roof of their castle.

    blender -b -t 4 -P tools/art/castles/wall_towers.py -- --plan=/tmp/crown.json
        --out=/tmp/crown_wall_towers.png [--density=3] [--samples=24] [--kinds=catapult,arrow]

Each stands where a module of the curtain stood: a square body from the ground, a string
course at the wall walk, and a head that suits its weapon. Weapons that move (catapult,
ballista, cannon, mortar) are the game's own layer: their towers have an empty deck.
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
                        f"stage = Stage({len(ONLY)}, 1, {W}, {H}, {FOOT},")
G = {"__file__": str(HERE / "bake.py"), "__name__": "castle_bake"}
exec(compile(source, "bake.py", "exec"), G)
B, C, M, D, stage, paint, look = (G[k] for k in ("B", "C", "M", "D", "stage", "paint", "look"))

R = 33.0  # half the module and a little: the tower stands a hand out of the curtain
WALK = 80.0


def square(r):
    return [(-r, -r), (r, -r), (r, r), (-r, r)]


def body(b, h):
    """The trunk: battered plinth, coursed stone with quoins, a string course at the walk."""
    o = square(R)
    B.polygon_tower(b, M["body"], M["mortar"], B.grown(o, 3.5), 0, 13, course=6.2, lean=3.5 / 13)
    B.polygon_tower(b, M["body"], M["mortar"], o, 13, h, course=5.4, long=(1.4, 2.4))
    C["_quoins"](b, M, o, 13, h)
    B.band(b, M["dressed"], o, 13, 2.4, 1.0)
    B.band(b, M["dressed"], o, WALK + 2, 2.2, 1.2)
    B.loop(b, M, 0, -R - .9, 46, stone="dressed")


def deck(b, h, out=7.0, merlon=7.0, gap=5.0, high=7.0):
    """An open fighting deck carried out on machicolations. Returns its height."""
    ring = B.machicolations(b, M["dressed"], M["void"], square(R), h, out=out, drop=10.0,
                            spacing=8.0)
    B.outline_core(b, M["dressed"], ring, h + 2.2, h + 7.0, inset=.4)
    C["_paving"](b, M, B.grown(ring, -.6), h + 7)
    B.battlements(b, M["dressed"], ring, h + 7, merlon=merlon, gap=gap, height=high, thick=3.2)
    return h + 7


def windows(b, h, xs=(-14, 14)):
    for x in xs:
        B.lancet_window(b, M, x, -R - .9, h - 21, w=6, h=13, stone="dressed")


def roof(b, h, rise, cover, eave=4.0, r=R):
    B.band(b, M["dressed"], square(r), h - 2.5, 2.6, 1.8)
    kind = cover if cover in ("slate", "tile", "shingle") else "slate"
    B.polygon_roof(b, M["underlay"], M[cover], square(r), h + .2, rise, overhang=eave, kind=kind,
                   ridges=M["ridge"])
    b.box(M["gold"], (0, 0, h + rise + 1.4), (2.6, 2.6, 2.8))


def loggia(b, h, tall=22.0, posts=4):
    """An open storey: stone piers under the roof, the archers' dark gallery between them."""
    B.band(b, M["dressed"], square(R), h, 3.0, 2.2)
    b.box(M["void"], (0, 0, h + tall / 2), (R * 1.7, R * 1.7, tall))
    for k in range(posts):
        p = -R + 4 + (2 * R - 8) * k / (posts - 1)
        for x, y in ((p, -R + 3), (-R + 3, p), (R - 3, p)):
            b.box(M["body"], (x, y, h + tall / 2), (6.5, 6.5, tall))
    for k in range(posts - 1):  # breast-work between the piers
        p = -R + 4 + (2 * R - 8) * (k + .5) / (posts - 1)
        wide = (2 * R - 8) / (posts - 1) - 5
        b.box(M["dressed"], (p, -R + 2, h + 4), (wide, 3.5, 8))
    return h + tall


def build(b, kind):
    M_ = M
    if kind in ("catapult", "ballista", "cannon", "mortar", "bombard"):
        # The weapon layer stands on the deck: FortressArtillery.RISE over screen px a unit (3/4).
        h = {"catapult": 110, "mortar": 93, "cannon": 125, "bombard": 117}.get(kind, 110)
        body(b, h)
        high = 9.0 if kind in ("cannon", "bombard") else 6.0
        deck(b, h, out=9.0 if kind == "catapult" else 7.0, high=high)
        if kind in ("cannon", "mortar", "bombard"):
            for x in (-17, 17):
                b.box(M_["iron"], (x, -R - 1.2, 62), (8, 1.2, 8))
        if kind == "bombard":  # not a layer of its own: the great gun lies on its bed for good
            z = h + 7
            b.box(M_["beam"], (-2, 0, z + 3), (50, 22, 6))
            b.log(M_["iron"], (-20, 0, z + 11), (4, 0, z + 13), 6.5, sides=16)
            b.log(M_["iron"], (4, 0, z + 13), (40, 0, z + 16), 9.0, sides=16)
            for x in (6, 17, 28, 39):
                b.log(M_["iron"], (x, 0, z + 13.2 + (x - 6) / 12), (x + 3, 0, z + 13.4 + (x - 6) / 12),
                      10.4, sides=16)
        B.banner(b, M_["cloth"], M_["gold"], 0, -R - 1.4, 76, w=13, h=30)
    elif kind == "arquebus":
        body(b, 108)
        gallery = B.hoarding(b, M_, square(R), 108, height=19, out=6)
        B.polygon_roof(b, M_["underlay"], M_[D["roof"]], gallery, 127, 44, overhang=3,
                       kind=D["roof"], ridges=M_["ridge"])
    elif kind == "arrow":
        body(b, 112)
        roof(b, loggia(b, 112), 54, D["roof"])
    elif kind == "crossbow":
        body(b, 104)
        z = deck(b, 104)
        b.box(M_["dressed"], (0, 5, z + 9), (34, 26, 18))
        with b.scaled((0, 5, z + 18), 1.0):
            B.polygon_roof(b, M_["underlay"], M_[D["roof"]],
                           [(-17, -8), (17, -8), (17, 18), (-17, 18)], z + 18, 17, overhang=3,
                           kind=D["roof"], ridges=M_["ridge"])
    elif kind == "watch":
        body(b, 136)
        windows(b, 128)
        roof(b, loggia(b, 136, 18, 3), 52, D["roof"], 3)
        G["pennon"](b, 136 + 18 + 52, 1.0)
    elif kind == "trapper":
        body(b, 100)
        gallery = B.hoarding(b, M_, square(R), 100, height=18, out=5)
        B.polygon_roof(b, M_["underlay"], M_["shingle"], gallery, 118, 46, overhang=3,
                       kind="shingle", ridges=M_["ridge"])
    elif kind in ("tar", "flame", "arcane", "frost"):
        # Their crews stand on the deck (TowerCasterArt): it stays open, the banner tells them.
        body(b, 118)
        deck(b, 118)
        cloth = {"tar": "dark", "flame": "ember"}.get(kind, kind)
        B.banner(b, M_[cloth], M_["gold"], 0, -R - 1.4, 86, w=17, h=36)
    elif kind == "healing":
        body(b, 118)
        windows(b, 116, (-15, 0, 15))
        roof(b, 118, 52, kind)


def main():
    G["materials"]()
    for name, colour in (("arcane", "5b4a86"), ("frost", "4f7f9e"), ("healing", "5f8a72"),
                         ("ember", "c0662b")):
        M[name] = paint.material(name, colour, vary=.2, mottle=(.8, 1.15), cavity=.7,
                                 cavity_reach=1.2, wear=.25)
        M[name]["quiet"] = True
    for i, kind in enumerate(ONLY):
        b = B.Builder(seed=700 + i, offset=stage.cell(i), bevel=.35)
        build(b, kind)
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
