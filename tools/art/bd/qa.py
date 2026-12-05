"""Checks a baked sheet before anyone looks at it, and lays out the comparison to look at.

    python3 tools/art/bd/qa.py SHEET.png --cell=600x520 --foot=136 [--ref=a.png,b.png]
                               [--out=OUT.jpg]

Per cell: the bounding box of the solid picture, whether it reaches the cell's edge (cut off),
whether something stands on the foot row (the sprite's ground point), the mean saturation
(the meadow is ~0.45; painted citadel buildings were graded to <= 0.48), value spread p10..p90
(a flat render has < 0.35) and fine noise at the game's size (1 px per world px), which reads
as glitter on the battlefield when it is high. Style is judged by eye on --out: every cell
and the references at the bake's size and at game size, on the meadow colour.
"""
import argparse
import sys

import numpy as np
from PIL import Image

MEADOW = (108, 118, 72)
LUMA = np.array([.2126, .7152, .0722], dtype=np.float32)


def metrics(cell, foot, density):
    a = np.asarray(cell.convert("RGBA"), dtype=np.float32) / 255.0
    solid = a[..., 3] > .9
    report = {}
    if not solid.any():
        return {"empty": True}
    ys, xs = np.nonzero(solid)
    h, w = solid.shape
    report["box"] = (int(xs.min()), int(ys.min()), int(xs.max()), int(ys.max()))
    report["cut"] = bool(xs.min() == 0 or ys.min() == 0 or xs.max() == w - 1
                         or ys.max() == h - 1)
    row = h - foot
    report["stands"] = bool(solid[max(0, row - 3 * density):min(h, row + density)].any())
    rgb = a[..., :3][solid]
    mx, mn = rgb.max(1), rgb.min(1)
    report["saturation"] = round(float(np.mean((mx - mn) / np.maximum(mx, 1e-6))), 3)
    lum = rgb @ LUMA
    report["spread"] = round(float(np.percentile(lum, 90) - np.percentile(lum, 10)), 3)
    small = cell.resize((max(1, w // density), max(1, h // density)), Image.LANCZOS)
    s = np.asarray(small.convert("RGBA"), dtype=np.float32) / 255.0
    sl = s[..., :3] @ LUMA
    inner = (s[..., 3] > .95)
    inner[1:-1, 1:-1] &= (s[:-2, 1:-1, 3] > .95) & (s[2:, 1:-1, 3] > .95)
    lap = np.abs(4 * sl[1:-1, 1:-1] - sl[:-2, 1:-1] - sl[2:, 1:-1] - sl[1:-1, :-2] - sl[1:-1, 2:])
    report["noise"] = round(float(lap[inner[1:-1, 1:-1]].mean()) if inner.any() else 0.0, 3)
    return report


def check(sheet, cell_w, cell_h, foot, density=4):
    """Prints the metrics per cell; returns False when a cell is cut off or does not stand."""
    ok = True
    for y in range(0, sheet.height, cell_h):
        for x in range(0, sheet.width, cell_w):
            m = metrics(sheet.crop((x, y, x + cell_w, y + cell_h)), foot, density)
            if m.get("empty"):
                continue
            flag = "" if not m["cut"] and m["stands"] else "  <-- " + \
                ("cut off " if m["cut"] else "") + ("floats" if not m["stands"] else "")
            ok = ok and not flag
            print(f"cell {x // cell_w},{y // cell_h}: sat {m['saturation']:.2f}  "
                  f"spread {m['spread']:.2f}  noise {m['noise']:.3f}{flag}")
    return ok


def _solid(img):
    box = img.getchannel("A").point(lambda v: 255 if v > 128 else 0).getbbox()
    return img.crop(box) if box else img


def compare(cells, refs, out, density=4, ref_density=4.4):
    """One strip at bake size over one at game size (1 px per world px, shown doubled)."""
    rows = []
    for scale in (1.0, None):
        items = []
        for img in cells:
            img = _solid(img)
            f = 1.0 if scale else 1.0 / density
            items.append(img.resize((max(1, round(img.width * f)), max(1, round(img.height * f))),
                                    Image.LANCZOS))
        for img in refs:
            img = _solid(img)
            f = density / ref_density if scale else 1.0 / ref_density
            items.append(img.resize((max(1, round(img.width * f)), max(1, round(img.height * f))),
                                    Image.LANCZOS))
        height = max(i.height for i in items) + 12
        strip = Image.new("RGBA", (sum(i.width + 12 for i in items) + 12, height), (*MEADOW, 255))
        x = 12
        for i in items:
            strip.alpha_composite(i, (x, height - 6 - i.height))
            x += i.width + 12
        if not scale:
            strip = strip.resize((strip.width * 2, strip.height * 2), Image.NEAREST)
        rows.append(strip)
    width = max(r.width for r in rows)
    sheet = Image.new("RGB", (width, sum(r.height for r in rows)), MEADOW)
    y = 0
    for r in rows:
        sheet.paste(r.convert("RGB"), (0, y))
        y += r.height
    sheet.save(out, quality=90)


def main(argv):
    p = argparse.ArgumentParser()
    p.add_argument("sheet")
    p.add_argument("--cell", required=True)
    p.add_argument("--foot", type=int, required=True, help="foot row from the cell bottom, px")
    p.add_argument("--density", type=int, default=4)
    p.add_argument("--ref", default="")
    p.add_argument("--out")
    args = p.parse_args(argv)
    cw, ch = (int(v) for v in args.cell.split("x"))
    img = Image.open(args.sheet).convert("RGBA")
    ok = check(img, cw, ch, args.foot, args.density)
    if args.out:
        cells = [img.crop((x, y, x + cw, y + ch)) for y in range(0, img.height, ch)
                 for x in range(0, img.width, cw)]
        cells = [c for c in cells if c.getchannel("A").getbbox()]
        refs = [Image.open(r).convert("RGBA") for r in args.ref.split(",") if r]
        compare(cells, refs, args.out, args.density)
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
