#!/usr/bin/env python3
"""Bake the two commissioned P6 mission mood vignettes from saved original paintings."""

import argparse
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
ASSETS = ROOT / "assets/art/strategy"
STEMS = ("assault", "last_stand")


def bake(stem):
    path = f"ui_mission_scene_{stem}"
    source = HERE / f"{path}.png.source"
    with Image.open(source) as raw:
        assert raw.mode == "RGB" and raw.size == (1152, 576)
        art = raw.resize((768, 384), Image.Resampling.LANCZOS)
    out = ASSETS / f"{path}.webp"
    art.save(out, "WEBP", quality=89, method=6, exact=True)
    assert out.stat().st_size <= 200000, f"Vignette budget exceeded: {out}"
    print(f"{path}.webp: {art.size}, {out.stat().st_size} B")
    return art


def proof(art, output):
    # This is a resource-size readability check, NOT a captured game menu.
    sheet = Image.new("RGB", (632, 482), "#261e18")
    draw = ImageDraw.Draw(sheet)
    font = ImageFont.load_default(size=14)
    for index, (stem, image) in enumerate(zip(STEMS, art)):
        for j, dimensions in enumerate(((300,150), (220,110))):
            y = index * 230 + 26
            x = 16 if j == 0 else 344
            sheet.paste(image.resize(dimensions, Image.Resampling.LANCZOS), (x,y))
            draw.text((x, y+dimensions[1]+7), f"{stem} · {dimensions[0]}x{dimensions[1]}", font=font, fill="#ebcf9c")
        draw.text((16,index*230+6), f"Black Day · {stem}",font=font,fill="#ebcf9c")
    draw.text((16,464),"Resource preview, not captured game UI",font=font,fill="#ad9d82")
    sheet.save(output, "JPEG", quality=92, subsampling=0)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--proof", type=Path)
    args = parser.parse_args()
    art = [bake(stem) for stem in STEMS]
    if args.proof:
        proof(art, args.proof)


if __name__ == "__main__":
    main()
