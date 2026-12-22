"""A quick look at a baked castle on the meadow: ways, moat, buildings and trees.

    python3 tools/art/castles/preview.py star /tmp/star.png /tmp/view.jpg

The picture is for judging the masonry; the game draws its own ground.
"""
import json
import math
import random
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter
from shapely.ops import unary_union

sys.path.insert(0, str(Path(__file__).resolve().parent))
import plan  # noqa: E402

ROOT = Path(__file__).resolve().parents[3]
ART = ROOT / "assets/art"
WIDTH, HEIGHT = 2320, 2240
ORIGIN = (1860, 680)
NOISE = np.random.default_rng(4)


def pt(x, y, z=0.0):
    return ORIGIN[0] + x, ORIGIN[1] + y * .66 - z * .75


def noise(scale):
    n = NOISE.random((HEIGHT // scale + 2, WIDTH // scale + 2)) * 255
    img = Image.fromarray(n.astype("uint8")).resize((WIDTH, HEIGHT), Image.BICUBIC)
    return np.asarray(img, float) / 255


GRAIN = noise(9) * .55 + noise(40) * .45


def tile(path, k=1.0, light=1.0):
    t = Image.open(ART / path).convert("RGB")
    t = t.resize((int(t.width * k), int(t.height * k)), Image.LANCZOS)
    out = Image.new("RGB", (WIDTH, HEIGHT))
    for x in range(0, WIDTH, t.width):
        for y in range(0, HEIGHT, t.height):
            out.paste(t, (x, y))
    return out.point(lambda v: int(min(255, v * light)))


def lay(ground, texture, mask, blur=5, rough=.5, strength=1.0):
    m = np.asarray(mask.filter(ImageFilter.GaussianBlur(blur)), float) / 255
    m = np.clip((m - .5 + (GRAIN - .5) * rough) * 5 + .5, 0, 1) * strength
    return Image.composite(texture, ground, Image.fromarray((m * 255).astype("uint8")))


def filled(shape):
    m = Image.new("L", (WIDTH, HEIGHT), 0)
    d = ImageDraw.Draw(m)
    for g in plan.polygons(shape):
        d.polygon([pt(*p) for p in g.exterior.coords], fill=255)
        for r in g.interiors:
            d.polygon([pt(*p) for p in r.coords], fill=0)
    return m


def ways(lines, width):
    return unary_union([plan.LineString(l).buffer(width / 2) for l in lines])


def main():
    name, sheet, out = sys.argv[1:4]
    castle = plan.PLANS[name]()
    outline = unary_union([plan.Polygon(m.exterior) for m, _, _ in castle.masses])
    grass = tile("terrain/stonewatch/grass.png", .9)
    tone = noise(260)[..., None]
    g = np.asarray(grass, float) * (.86 + .3 * tone) * np.array([1.02, 1.0, .9])
    g = Image.fromarray(np.clip(g, 0, 255).astype("uint8"))
    pave = tile("terrain/march/fortress_paving.png", .6, .92)
    water = tile("terrain/stonewatch/water.png", .8, .8)
    earth = tile("terrain/stonewatch/track.png", .8, .95)
    if castle.look.get("moat"):
        wet = outline.buffer(105)
        dams = plan.box(plan.WEST - 900, 60, plan.WEST - 40, plan.SPAN - 60).union(
            plan.box(20, -20, 900, plan.SPAN + 20)).union(outline)
        g = lay(g, pave, filled(wet.buffer(20).difference(dams)), 4, .25)
        g = lay(g, water, filled(wet.difference(dams)), 3, .1)
    court = plan.box(plan.WEST + 50, 50, -20, plan.SPAN - 50)
    g = lay(g, earth, filled(court), 14, .9, .3)
    mids = [plan.mid(k) for k in plan.GATES]
    rears = [y["y"] for y in castle.gates if y["face"] == "west"]
    px = plan.POSTERN
    lines = [[(500, y), (-250, y), (-420, 1088)] for y in mids]
    lines += [[(plan.WEST - 330, y), (plan.WEST + 220, y), (-1000, 1088)] for y in rears]
    lines += [[(px, -330), (px, 700), (-900, 1000)], [(px, plan.SPAN + 330), (px, 1500),
                                                     (-900, 1180)]]
    lines += [[(-200, 180), (-200, 2000)], [(-1330, 180), (-1330, 2000)],
              [(-1330, 200), (-200, 200)], [(-1330, 1990), (-200, 1990)]]
    square = plan.box(-1010, 960, -470, 1240).buffer(40)
    g = lay(g, pave, filled(ways(lines, 46).union(square)))
    shade = Image.new("L", (WIDTH, HEIGHT), 0)
    d = ImageDraw.Draw(shade)
    for mass, h, _ in castle.masses:
        for i in range(1, 9):
            dx, dy = h * .94 * i / 8, h * .24 * i / 8 / .66
            for p in plan.polygons(plan.unary_union([mass])):
                d.polygon([(x + dx, y + dy * .66) for x, y in
                           (pt(*q) for q in p.exterior.coords)], fill=92)
                for r in p.interiors:
                    pass
    yard = Image.new("L", (WIDTH, HEIGHT), 0)
    ImageDraw.Draw(yard).polygon([pt(plan.WEST + 64 + 76, 64 + 26), pt(-32, 90),
                                  pt(-32, plan.SPAN - 64), pt(plan.WEST + 140, plan.SPAN - 64)],
                                 fill=255)
    shade.paste(0, (0, 0), yard)
    built = placed(castle)
    layer = Image.new("RGBA", (WIDTH, HEIGHT))
    d = ImageDraw.Draw(shade)
    for path, w, x, y in sorted(built, key=lambda b: b[3]):
        s = Image.open(ART / path).convert("RGBA")
        s = s.crop(s.getbbox())
        s = s.resize((int(w), int(s.height * w / s.width)), Image.LANCZOS)
        a, b = pt(x, y)
        d.polygon([(a - w * .46, b - 6), (a + w * .46, b - 4), (a + w * .46 + s.height * .38,
                   b - s.height * .3), (a + s.height * .38, b - s.height * .34)], fill=92)
        layer.alpha_composite(s, (int(a - w / 2), int(b - s.height)))
    dark = Image.new("RGB", (WIDTH, HEIGHT), (24, 22, 14))
    g = Image.composite(dark, g, shade.filter(ImageFilter.GaussianBlur(4))).convert("RGBA")
    walls = Image.open(sheet).convert("RGBA").resize((WIDTH, HEIGHT), Image.LANCZOS)
    near = walls.copy()  # the south wall stands before the court's buildings
    g.alpha_composite(walls)
    g.alpha_composite(layer)
    near.paste((0, 0, 0, 0), (0, 0, WIDTH, int(pt(0, plan.SPAN - 64, 88)[1])))
    g.alpha_composite(near)
    g.convert("RGB").save(out, quality=90)


def placed(castle):
    """The game's buildings and some of its trees, off the ways."""
    c = "fortress/citadel/"
    row = [("cathedral_2", 136, -1180, 420), ("guild_2", 112, -1010, 420),
           ("school_2", 116, -560, 420), ("war_school_2", 112, -380, 420),
           ("barracks_2", 135, -1180, 760), ("market_2", 120, -560, 740),
           ("warehouse_2", 118, -380, 740), ("smithy_2", 112, -1180, 1480),
           ("armory_2", 104, -1010, 1480), ("infirmary_2", 112, -560, 1480),
           ("tenement_2", 86, -390, 1480), ("quarry_2", 110, -1180, 1820),
           ("tiltyard_2", 124, -1010, 1820), ("house_2", 90, -600, 1820),
           ("house_3", 66, -470, 1820), ("house", 66, -360, 1820),
           ("mercenary_camp_2", 120, -1180, 1120), ("stable", 110, -380, 1130)]
    built = [(c + n + ".png", w, x, y) for n, w, x, y in row]
    built.append(("fortress/grounded/keep_3.png", 215, -740, 1130))
    return built


if __name__ == "__main__":
    main()
