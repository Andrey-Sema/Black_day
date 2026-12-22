"""Packs the bakes of one castle (bake.py) for the game: the empty court is cut out, so each
sheet keeps the four bands of masonry and nothing else.

    python3 tools/art/castles/pack.py crown=1 star=2 wards=3 --from=<dir> --density=1.5

<dir> holds <name>_<sheet>.png for the sheets intact, even, odd, all (the modules in ruins)
and fallen (the towers that can be brought down). Writes keeps/<number>_<sheet>.png and
keeps/keeps.json: the bands and the towers, in screen px from the front wall line's north
end (CastleArt draws them)."""
import json
import sys
from pathlib import Path

from PIL import Image

import plan

OUT = Path(__file__).resolve().parents[3] / "assets/art/fortress/keeps"
SHEETS = ("intact", "even", "odd", "all", "fallen")
ORIGIN = (1860, 350)  # of bake.py's canvas
SIZE = (2320, 1960)
WEST_IN = plan.WEST + 224  # how far a work of the rear and the front reaches into the court
EAST_IN = -192
NORTH = 72  # below the inner foot of the north wall and its gatehouse
SOUTH = round((plan.SPAN - 64) * .66) - 190  # above the towers of the south wall


def content(sheets):
    """The part of the canvas any of the pictures draws on, screen px from the origin."""
    boxes = [s.getchannel("A").point(lambda a: 255 if a > 6 else 0).getbbox() for s in sheets]
    scale = sheets[0].width / SIZE[0]
    return (int(min(b[0] for b in boxes) / scale) - ORIGIN[0] - 4,
            int(min(b[1] for b in boxes) / scale) - ORIGIN[1] - 4,
            int(max(b[2] for b in boxes) / scale) - ORIGIN[0] + 4,
            int(max(b[3] for b in boxes) / scale) - ORIGIN[1] + 4)


def bands(edges):
    """The bands of masonry; the upright ones are cut in two to lie side by side."""
    left, top, right, bottom = edges
    middle = (NORTH + SOUTH) // 2
    return dict(north=(left, top, right, NORTH), south=(left, SOUTH, right, bottom),
                west=(left, NORTH, WEST_IN, middle), west_low=(left, middle, WEST_IN, SOUTH),
                east=(EAST_IN, NORTH, right, middle), east_low=(EAST_IN, middle, right, SOUTH))


def tower_boxes(castle):
    """The silhouette of every tower the battle can bring down, by its name in the game."""
    boxes = {}
    for t in castle.towers:
        key = t["key"]
        if key == "corner":
            key = ("n" if t["y"] < plan.SPAN / 2 else "s") + ("w" if t["x"] < plan.AXIS else "e")
        elif not key[-1:].isdigit() or key[:4] not in ("fron", "rear"):
            continue
        r, foot = t["r"] + 12, 0 if key[-1:].isdigit() else plan.HEIGHT
        top = (t["y"] - r) * .66 - t["h"] * .75 - t["r"] * 2.3
        bottom = (t["y"] + r) * .66 - foot * .75
        boxes[key] = [round(t["x"] - r), round(top), round(2 * r), round(bottom - top)]
    return boxes


def main():
    args = dict(a[2:].split("=", 1) for a in sys.argv[1:] if a.startswith("--"))
    density = float(args.get("density", 1.5))
    source = Path(args["from"])
    index_path = OUT / "keeps.json"
    index = json.loads(index_path.read_text()) if index_path.exists() else {}
    index["_doc"] = "The castles drawn whole (tools/art/castles/pack.py; CastleArt)."
    index["density"] = density
    for pair in (a for a in sys.argv[1:] if not a.startswith("--")):
        name, number = pair.split("=")
        bakes = [Image.open(source / f"{name}_{sheet}.png").convert("RGBA") for sheet in SHEETS]
        area = bands(content(bakes))
        at, y, x = {}, 0, 0
        for band in ("north", "south"):
            at[band] = (0, y)
            y += round((area[band][3] - area[band][1]) * density) + 4
        for band in ("west", "west_low", "east", "east_low"):
            at[band] = (x, y)
            x += round((area[band][2] - area[band][0]) * density) + 4
        width = max(x, round((area["north"][2] - area["north"][0]) * density))
        height = y + round((area["west_low"][3] - area["west_low"][1]) * density) + 2
        width, height = (width + 3) // 4 * 4, (height + 3) // 4 * 4
        print(name, width, height)
        for sheet, bake in zip(SHEETS, bakes):
            out = Image.new("RGBA", (width, height))
            for band, box in area.items():
                crop = [round((v + o) * density) for v, o in zip(box, ORIGIN * 2)]
                out.paste(bake.crop(crop), at[band])
            out.save(OUT / f"{number}_{sheet}.png", optimize=True)
        index[number] = dict(
            name=name, towers=tower_boxes(plan.PLANS[name]()),
            bands={n: dict(area=[a[0], a[1], a[2] - a[0], a[3] - a[1]], at=list(at[n]))
                   for n, a in area.items()})
    index_path.write_text(json.dumps(index, indent=1) + "\n")


main()
