"""Packs the bakes of one castle (bake.py) for the game: the court and the meadow are cut out,
so each sheet keeps the masonry and nothing else.

    python3 tools/art/castles/pack.py crown=1 star=2 wards=3 --from=<dir> --density=1.5

<dir> holds <name>_<sheet>.png for the sheets intact, even, odd, all (the modules in ruins)
and fallen (the towers that can be brought down). Writes keeps/<number>_<sheet>.webp and
keeps/keeps.json: the cells of the sheets and the towers, in screen px from the front wall line's north
end (CastleArt draws them)."""
import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image

import plan

# Four times smaller than PNG; the colours move by 2 of 255 on average, the alpha not at all.
PACKED = dict(quality=96, alpha_quality=100, method=6)
OUT = Path(__file__).resolve().parents[3] / "assets/art/fortress/keeps"
SHEETS = ("intact", "even", "odd", "all", "fallen")
ORIGIN = (1860, 680)  # of bake.py's canvas
SIZE = (2320, 2240)
WEST_IN = plan.WEST + 224  # how far a work of the rear and the front reaches into the court
EAST_IN = -192
NORTH = 72  # below the inner foot of the north wall and its gatehouse
SOUTH = round((plan.SPAN - 64) * .66) - 190  # above the towers of the south wall


def load(path):
    """A bake without its black cracks: where two blocks share a face the ray tracer finds no
    light between them. Stone next to the crack takes its place."""
    pixels = np.asarray(Image.open(path).convert("RGBA")).copy()
    crack = (pixels[..., 3] > 200) & (pixels[..., :3].max(2) < 12)
    soft = crack.copy()  # and the darkened edge round it
    for axis in (0, 1):
        for step in (1, -1):
            soft |= np.roll(crack, step, axis)
    soft &= (pixels[..., 3] > 200) & (pixels[..., :3].max(2) < 70)
    for _ in range(40):
        if not soft.any():
            break
        total, count = np.zeros(pixels.shape[:2] + (3,)), np.zeros(pixels.shape[:2])
        stone = (pixels[..., 3] > 200) & ~soft
        for axis in (0, 1):
            for step in (1, -1):
                near = np.roll(stone, step, axis) & soft
                total[near] += np.roll(pixels[..., :3], step, axis)[near]
                count[near] += 1
        ready = count > 0
        pixels[ready, :3] = total[ready] / count[ready][:, None]
        soft &= ~ready
    return Image.fromarray(pixels)


def content(sheets):
    """The part of the canvas any of the pictures draws on, screen px from the origin."""
    boxes = [s.getchannel("A").point(lambda a: 255 if a > 6 else 0).getbbox() for s in sheets]
    scale = sheets[0].width / SIZE[0]
    return (int(min(b[0] for b in boxes) / scale) - ORIGIN[0] - 4,
            int(min(b[1] for b in boxes) / scale) - ORIGIN[1] - 4,
            int(max(b[2] for b in boxes) / scale) - ORIGIN[0] + 4,
            int(max(b[3] for b in boxes) / scale) - ORIGIN[1] + 4)


def cells(bakes, edges):
    """The parts of the canvas with masonry on them, each cropped to it: the columns of the
    side walls' modules, and the front and the rear with their inner works. The empty court and
    the meadow round a stepped outline take no room."""
    left, top, right, bottom = edges
    middle = (NORTH + SOUTH) // 2
    first, last = plan.WEST + 64, -32  # the faces of the rear and of the front (CORNER)
    columns = [(left, first)] + [(x, min(x + plan.MODULE, last))
                                 for x in range(first, last, plan.MODULE)] + [(last, right)]
    boxes = []
    for x0, x1 in columns:
        boxes += [(x0, top, x1, NORTH), (x0, SOUTH, x1, bottom)]
    for x0, x1 in ((left, WEST_IN), (EAST_IN, right)):
        boxes += [(x0, NORTH, x1, middle), (x0, middle, x1, SOUTH)]
    scale = bakes[0].width / SIZE[0]
    out = []
    for box in boxes:
        crop = [round((v + o) * scale) for v, o in zip(box, ORIGIN * 2)]
        inks = [b.crop(crop).getchannel("A").point(lambda a: 255 if a > 6 else 0).getbbox()
                for b in bakes]
        inks = [i for i in inks if i]
        if inks:
            y0 = max(box[1], box[1] + int(min(i[1] for i in inks) / scale) - 3)
            y1 = min(box[3], box[1] + int(max(i[3] for i in inks) / scale) + 4)
            out.append((box[0], y0, box[2], y1))
    return out


def shelves(boxes, density, width):
    """Lays the cells on shelves, the tallest first; returns their places and the height."""
    places, x, y, tall = {}, 0, 0, 0
    for box in sorted(boxes, key=lambda b: b[1] - b[3]):
        w, h = (round((box[k + 2] - box[k]) * density) + 4 for k in (0, 1))
        if x + w > width:
            x, y, tall = 0, y + tall, 0
        places[box] = (x, y)
        x, tall = x + w, max(tall, h)
    return places, y + tall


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


def court(name, number, source, density):
    """Cuts the kit of the court's walls (plan.kit): half pieces of the two runs and the
    towers. A row: x, y, w, h on the sheet (its own px), then where it lies from the foot of
    the piece it belongs to (screen px)."""
    bake = load(source / f"{name}_court.png")
    scale = bake.width / SIZE[0]
    lift, half, lip, end = plan.HEIGHT * .75, plan.PIECE / 2, 14, 5
    flat = 32 * .66  # half the thickness of a wall lying along the screen
    down = half * .66
    x, y = plan.KIT["across"]
    foot = [(x + plan.PIECE * (k + .5), y * .66) for k in range(3)]
    tall = (-flat - lift - lip, flat + end)
    rows = [("across_start", foot[0], (-half - end, tall[0], 0, tall[1])),
            ("across_mid0", foot[1], (-half, tall[0], 0, tall[1])),
            ("across_mid1", foot[1], (0, tall[0], half, tall[1])),
            ("across_end", foot[2], (0, tall[0], half + end, tall[1]))]
    x, y = plan.KIT["along"]
    foot = [(x, (y + plan.PIECE * (k + .5)) * .66) for k in range(3)]
    wide = 32 + end
    rows += [("along_start", foot[0], (-wide, -down - lift - lip, wide, -lift)),
             ("along_mid0", foot[1], (-wide, -down - lift, wide, -lift)),
             ("along_mid1", foot[1], (-wide, -lift, wide, down - lift)),
             ("along_end", foot[2], (-wide, -lift, wide, down + end))]
    for kind in ("great", "small"):
        x, y = plan.KIT[kind]
        rows.append((kind, (x, y * .66), (-68, -230, 68, 44)))
    out, sheet, left = {}, Image.new("RGBA", (1280, 420)), 0
    for key, (fx, fy), (x0, y0, x1, y1) in rows:
        crop = [round((v + o) * scale) for v, o in
                zip((fx + x0, fy + y0, fx + x1, fy + y1), ORIGIN * 2)]
        cut = bake.crop(crop)
        if key in ("great", "small"):
            ink = cut.getbbox()
            cut, crop = cut.crop(ink), [crop[0] + ink[0], crop[1] + ink[1]]
        sheet.paste(cut, (left, 0))
        out[key] = [left, 0, *cut.size, round(crop[0] / scale - ORIGIN[0] - fx, 2),
                    round(crop[1] / scale - ORIGIN[1] - fy, 2)]
        left += cut.width + 4
    assert abs(scale - density) < .01, f"{name}_court is baked at {scale}"
    sheet.save(OUT / f"{number}_court.webp", **PACKED)
    castle = plan.PLANS[name]()
    return dict(court=out, drums=[[round(x - plan.AXIS), round(y - plan.MIDDLE), kind]
                                  for x, y, kind in castle.drums])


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
        size = tuple(round(v * density) for v in SIZE)  # the ruins may be baked smaller
        bakes = [load(source / f"{name}_{sheet}.png") for sheet in SHEETS]
        bakes = [b if b.size == size else b.resize(size, Image.LANCZOS) for b in bakes]
        boxes = cells(bakes, content(bakes))
        width = 2560
        places, height = shelves(boxes, density, width)
        height = (height + 3) // 4 * 4
        print(name, width, height)
        for sheet, bake in zip(SHEETS, bakes):
            out = Image.new("RGBA", (width, height))
            for box, at in places.items():
                crop = [round((v + o) * density) for v, o in zip(box, ORIGIN * 2)]
                out.paste(bake.crop(crop), at)
            out.save(OUT / f"{number}_{sheet}.webp", **PACKED)
        index[number] = dict(
            name=name, towers=tower_boxes(plan.PLANS[name]()),
            cells=[[a[0], a[1], a[2] - a[0], a[3] - a[1], *places[a]] for a in boxes],
            **court(name, number, source, density))
    index_path.write_text(json.dumps(index, indent=1) + "\n")


main()
