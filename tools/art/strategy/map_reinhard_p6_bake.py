#!/usr/bin/env python3
"""Re-bake the second road-map painting without modifying the first one."""

import argparse
import json
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter, ImageFont

from map_reinhard_bake import MASTER, LOGICAL, OUTPUT, ROOT, mill_crossing

HERE = Path(__file__).resolve().parent
TEXTURE = ROOT / "assets/art/strategy/map_reinhard_p6.webp"

# Each tiny inserted crop shares the sampling and perspective of the P5 master.
PATCHES = {
    "north_track": (
        (1238, 262),
        ((130, 49), (158, 47), (181, 58), (183, 81), (176, 92),
         (157, 96), (134, 86), (128, 68)),
    ),
    "north_ridge": (
        (810, 260),
        ((116, 62), (143, 61), (164, 67), (177, 85), (176, 104),
         (156, 113), (131, 104), (116, 97)),
    ),
    "west_road": (
        (300, 366),
        ((76, 74), (104, 74), (126, 84), (141, 92), (134, 117),
         (115, 123), (96, 130), (76, 133), (65, 108)),
    ),
}
NEW_POINTS = {
    "north_track": (814, 215),
    "north_ridge": (560, 240),
    "south_track": (815, 340),
    "south_bank": (546, 351),
    "west_road": (280, 280),
}


def read_nodes():
    chapter = json.loads((ROOT / "data/strategy_expanded.json").read_text(encoding="utf-8"))
    points = {n["id"]: tuple(n["at"]) for n in chapter["nodes"]}
    return points, [(road["a"], road["b"]) for road in chapter["roads"]]


def compose():
    with Image.open(MASTER) as source:
        before = mill_crossing(source.convert("RGB"))
    art = before.copy()
    for key, (origin, contour) in PATCHES.items():
        with Image.open(HERE / f"map_reinhard_p6_{key}.png.source") as source:
            patch = source.convert("RGB")
        assert patch.size == (208, 176)
        matte = Image.new("L", patch.size)
        ImageDraw.Draw(matte).polygon(contour, fill=255)
        art.paste(patch, origin, matte.filter(ImageFilter.GaussianBlur(4)))
    return before, art


def proof(art, output):
    """Overlay the actual graph (not a duplicated or invented gameplay network)."""
    points, roads = read_nodes()
    assert all(points.get(k) == v for k, v in NEW_POINTS.items()), "Chapter graph is not P6"
    preview = art.resize(LOGICAL, Image.Resampling.LANCZOS)
    draw = ImageDraw.Draw(preview)
    font = ImageFont.load_default(size=12)
    for a, b in roads:
        ends = (points[a], points[b])
        draw.line(ends, fill="#2e201a", width=4)
        draw.line(ends, fill="#eac28d", width=1)
    for key, (x, y) in points.items():
        newest = key in NEW_POINTS
        draw.ellipse((x-9,y-9,x+9,y+9), fill="#223a32" if newest else "#392e25",
                     outline="#ebcf94", width=2)
        if newest:
            draw.text((x,y+13), key, anchor="mt", font=font, fill="#fff6d7",
                      stroke_width=2, stroke_fill="#24231b")
    preview.save(output, "JPEG", quality=91, subsampling=0)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--proof", type=Path)
    args = parser.parse_args()
    _, art = compose()
    runtime = art.resize(OUTPUT, Image.Resampling.LANCZOS)
    runtime.save(TEXTURE, "WEBP", quality=89, method=6, exact=True)
    if args.proof:
        proof(art, args.proof)
    print(f"{TEXTURE.relative_to(ROOT)}: {runtime.size[0]} x {runtime.size[1]}, {TEXTURE.stat().st_size} B")


if __name__ == "__main__":
    main()
