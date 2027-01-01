#!/usr/bin/env python3
"""Bake the original Reinhard chapter painting, with opt-in off-game registration proof."""

import argparse
import json
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parents[3]
LOGICAL = (1045, 550)
# Exact 8:5 supersampling relative to the display coordinate grid, below source detail.
OUTPUT = (1672, 880)
MASTER = Path(__file__).with_name("map_reinhard_master.png.source")
TEXTURE = ROOT / "assets/art/strategy/map_reinhard.webp"


def read_nodes():
    """Find the five actual gameplay points; never place gameplay from painting pixels."""
    chapter = json.loads((ROOT / "data/strategy.json").read_text(encoding="utf-8"))
    points = {node["id"]: tuple(node["at"]) for node in chapter["nodes"]}
    return points, [(r["a"], r["b"]) for r in chapter["roads"]]


def register_proof(art, target):
    """Mark chapter coordinates at nominal scale. This overlay is not exported into the game."""
    preview = art.resize(LOGICAL, Image.Resampling.LANCZOS)
    draw = ImageDraw.Draw(preview)
    points, roads = read_nodes()
    for a, b in roads:
        ends = [points[a], points[b]]
        draw.line(ends, fill="#3f342c", width=4)
        draw.line(ends, fill="#cfae76", width=1)
    for point in points.values():
        x, y = point
        draw.ellipse((x - 7, y - 7, x + 7, y + 7), fill="#41372c", outline="#ffdc96", width=2)
        draw.ellipse((x - 2, y - 2, x + 2, y + 2), fill="#ffecbf")
    preview.save(target, "JPEG", quality=88, subsampling=0, optimize=True)


def mill_crossing(painting):
    """Register the hand-painted timber crossing with the southern authored road.

    The localized art edit uses a native 480 x 256 crop at (830, 492).
    Its inverse affine aligns the deck centre with the quarry--mill road.
    Only the landing, piles, shallows and willow overlap are feathered in.
    """
    with Image.open(MASTER.with_name("map_reinhard_millpass.png.source")) as source:
        patch = source.convert("RGB").transform(
            (480, 256), Image.Transform.AFFINE, (1, 0, -13, -0.08, 1, 21.94),
            resample=Image.Resampling.BICUBIC,
        )
    matte = Image.new("L", patch.size)
    contour = [
        (52, 79), (83, 76), (115, 89), (158, 106), (198, 121),
        (242, 134), (261, 146), (264, 163), (248, 183), (211, 188),
        (171, 177), (126, 151), (91, 142), (74, 124), (47, 106),
    ]
    ImageDraw.Draw(matte).polygon(contour, fill=255)
    matte = matte.filter(ImageFilter.GaussianBlur(5))
    painting.paste(patch, (830, 492), matte)
    return painting


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--proof", metavar="OUTPUT.jpg", type=Path)
    args = parser.parse_args()
    # No random source, runtime noise, labels, borders or GPU shaders.
    with Image.open(MASTER) as source:
        scale_x, scale_y = (out / src for out, src in zip(OUTPUT, source.size))
        if max(scale_x, scale_y) > 1.5 or abs(scale_x / scale_y - 1) > 0.03:
            raise ValueError("Painting and chapter board framing no longer agree")
        art = mill_crossing(source.convert("RGB")).resize(OUTPUT, Image.Resampling.LANCZOS)
    art.save(TEXTURE, "WEBP", quality=89, method=6, exact=True)
    if args.proof:
        register_proof(art, args.proof)
    print(f"{TEXTURE.relative_to(ROOT)}: {art.width} x {art.height}, {TEXTURE.stat().st_size} B")


if __name__ == "__main__":
    main()
