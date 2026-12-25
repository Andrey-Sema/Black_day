"""Packs every sheet of the countryside kit (assets/art/environment/*.png, kit.json) into one
texture, assets/art/environment/atlas.png, and records each sheet's corner in kit.json under
"atlas" (EnvironmentKit draws every sheet from it). One texture lets Godot batch the
countryside's stamps, which are drawn in depth order across sheets: with a texture per sheet
every change of sheet cost a draw call (1500-2100 a frame on a whole locality).

    python3 tools/art/pack_environment_atlas.py [--check]

Run it after any bake of the sheets (bake_environment.py, bake_woods.py, bake_wilds.py,
bake_buildings.py, bake_homesteads.py, bake_yard.py, bake_beasts.py). --check only verifies that atlas.png matches the sheets (exit code 1 if not).
The sheets' cells touch inside a sheet already; between sheets PAD px of clear space keep the
mipmaps of one sheet from bleeding into its neighbour.
"""
import json
import sys
from pathlib import Path

from PIL import Image, ImageChops

OUT = Path(__file__).resolve().parents[2] / "assets/art/environment"
SHEETS = ["trees", "small", "fences", "buildings", "landmarks", "details", "props", "village",
          "yard", "animals", "wilds"]
WIDTH = 4096
PAD = 16


def layout(sizes):
    """Skyline packing (tallest first, each sheet where its top lands highest) into WIDTH:
    {name: (x, y)} and the height. Shelves left too much empty: the atlas has to stay within
    4096 px for Android."""
    order = sorted(sizes, key=lambda n: (-sizes[n][1], -sizes[n][0], n))
    skyline = [(0, 0, WIDTH)]  # (x, y, width) segments, left to right
    spots = {}
    for name in order:
        w, h = sizes[name][0] + PAD, sizes[name][1] + PAD
        best = None
        for i, (x, _, _) in enumerate(skyline):
            if x + w > WIDTH:
                break
            top, span, j = 0, 0, i
            while span < w:
                top = max(top, skyline[j][1])
                span += skyline[j][2]
                j += 1
            if best is None or (top, x) < (best[0], best[1]):
                best = (top, x)
        y, x = best
        spots[name] = (x, y)
        new = [(sx, sy, sw) for sx, sy, sw in skyline if sx + sw <= x]
        new.append((x, y + h, w))
        for sx, sy, sw in skyline:
            end = sx + sw
            if end > x + w:
                start = max(sx, x + w)
                new.append((start, sy, end - start))
        skyline = sorted(new)
    height = max(spots[n][1] + sizes[n][1] for n in spots)
    return spots, height


def main():
    images = {name: Image.open(OUT / f"{name}.png").convert("RGBA") for name in SHEETS}
    spots, height = layout({name: im.size for name, im in images.items()})
    atlas = Image.new("RGBA", (WIDTH, (height + 3) // 4 * 4), (0, 0, 0, 0))
    for name, im in images.items():
        atlas.paste(im, spots[name])
    if "--check" in sys.argv:
        current = Image.open(OUT / "atlas.png").convert("RGBA")
        same = current.size == atlas.size and ImageChops.difference(current, atlas).getbbox() is None
        print("atlas.png matches its sheets" if same else "atlas.png is stale: run the pack")
        sys.exit(0 if same else 1)
    atlas.save(OUT / "atlas.png", optimize=True)
    kit_path = OUT / "kit.json"
    kit = json.loads(kit_path.read_text())
    kit["atlas"] = {"size": list(atlas.size),
                    "blocks": {name: list(spots[name]) for name in SHEETS}}
    kit_path.write_text(json.dumps(kit, indent=1, sort_keys=True) + "\n")
    print("atlas.png", atlas.size)


main()
