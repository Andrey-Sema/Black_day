#!/usr/bin/env python3
"""Bake the original powder cargo layer with the unchanged Black Day cart chassis."""

import argparse
import hashlib
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont, ImageOps

ROOT = Path(__file__).resolve().parents[3]
SIZE = (582, 226)
BASE = ROOT / "assets/art/fortress/citadel/supply_cart.png"
OUTPUT = ROOT / "assets/art/fortress/citadel/supply_cart_powder.png"
SOURCE = Path(__file__).with_name("supply_cart_powder.png.source")
# Match the original board's upper edge and the left boundary of the cart itself.
# No clipping is applied to the original wheels/shafts or their transparent openings.
BOARD_TOP = 59
LEFT_EDGE = [(59, 174), (112, 174), (130, 171), (140, 180), (150, 190), (225, 190)]


def load_rgba(path: Path) -> Image.Image:
    with Image.open(path) as im:
        return im.convert("RGBA")


def crop_group(master: Image.Image, bounds: tuple[int, int, int, int]) -> Image.Image:
    im = master.crop(bounds)
    pixels = np.array(im)
    # Drop only sub-1% alpha speckle from the generative matte; retain AA.
    pixels[pixels[:, :, 3] <= 2] = 0
    im = Image.fromarray(pixels, "RGBA")
    return im.crop(im.getchannel("A").getbbox())


def normalize(master: Image.Image) -> Image.Image:
    """Fit separate painted objects to the old prop volumes, not a new cart."""
    if master.size != (1774, 887):
        raise ValueError(f"Unexpected original master size {master.size}")
    layer = Image.new("RGBA", SIZE, (0, 0, 0, 0))
    # Left cluster rests on the exact same ground baseline, y=224.
    left = crop_group(master, (0, 0, 880, 887))
    left = ImageOps.contain(left, (166, 174), Image.Resampling.LANCZOS)
    layer.alpha_composite(left, (10, 225 - left.height))
    # The raised tops of the two other barrels sit behind the old rail at y=59.
    # Crop behind-board pixels, so no cargo leaks through wheel spokes.
    top = crop_group(master, (880, 0, 1774, 887))
    top = ImageOps.contain(top, (224, 210), Image.Resampling.LANCZOS)
    top = top.crop((0, 0, top.width, min(top.height, BOARD_TOP - 2)))
    layer.alpha_composite(top, (204, 2))
    return layer


def chassis_mask() -> np.ndarray:
    """Binary mask in original source coordinates; never blur exported cart edges."""
    mask = np.zeros((SIZE[1], SIZE[0]), dtype=bool)
    rows, edges = np.array(LEFT_EDGE).T
    for y in range(BOARD_TOP, SIZE[1]):
        x = int(round(np.interp(y, rows, edges)))
        mask[y, x:] = True
    # Original raised left and right sideboard stakes above the front rail.
    mask[56:BOARD_TOP, 174:203] = True
    mask[43:BOARD_TOP, 432:] = True
    return mask


def bake(base: Image.Image, layer: Image.Image) -> Image.Image:
    if base.size != SIZE or layer.size != SIZE:
        raise ValueError("Cart coordinates changed")
    a = np.array(layer)
    original = np.array(base)
    mask = chassis_mask()
    a[mask] = original[mask]
    out = Image.fromarray(a, "RGBA")
    if not np.array_equal(np.array(out)[mask], original[mask]):
        raise RuntimeError("Chassis bytes changed")
    if not np.array_equal(np.array(out)[150:, 191:], original[150:, 191:]):
        raise RuntimeError("Wheel baseline/openings changed")
    return out


def proof(before: Image.Image, after: Image.Image, path: Path) -> None:
    """Honest technical scale comparison (not an in-game screenshot)."""
    canvas = Image.new("RGB", (790, 380), "#20251f")
    draw = ImageDraw.Draw(canvas)
    font = ImageFont.truetype("DejaVuSans.ttf", 13)
    title = ImageFont.truetype("DejaVuSans-Bold.ttf", 17)
    draw.text((15, 10), "BLACK DAY / EVACUATION CARGO", font=title, fill="#e6c995")
    draw.text((15, 34), "Painted prop comparison; exact 82px and 53px display widths below.", font=font, fill="#bcb5a1")
    for x, sprite, name in [(12, before, "OLD — generic supply cart"), (400, after, "NEW — powder cargo")]:
        draw.rounded_rectangle((x, 62, x+377, 368), radius=7, fill="#222621", outline="#75654a")
        draw.text((x+9, 69), name, fill="#e6c995", font=title)
        gray = ImageOps.grayscale(sprite.convert("RGB")).convert("RGBA")
        gray.putalpha(sprite.getchannel("A"))
        for i, (width, variant, ground, label) in enumerate([
            (340, sprite, "#6e785f", "340px — inspected artwork"),
            (82, sprite, "#6e785f", "82px colour"),
            (53, sprite, "#6e785f", "53px colour"),
            (82, gray, "#777777", "82px gray"),
            (53, gray, "#777777", "53px gray"),
        ]):
            if i == 0:
                px, py = x+9, 95
                bw, bh = 350, 144
            else:
                px, py = x+9 + ((i-1)%2)*180, 244+((i-1)//2)*61
                bw, bh = 169, 58
            draw.rectangle((px, py, px+bw, py+bh), fill=ground)
            h = round(variant.height * width / variant.width)
            tile = variant.resize((width, h), Image.Resampling.LANCZOS)
            canvas.paste(tile, (px+(bw-width)//2, py+2), tile)
            draw.text((px+4, py+bh-16), label, font=font, fill="#f0eacf", stroke_width=1, stroke_fill="#333830")
    path.parent.mkdir(parents=True, exist_ok=True)
    canvas.save(path, optimize=True)


def main() -> None:
    cli = argparse.ArgumentParser()
    cli.add_argument("--base", type=Path, default=BASE)
    cli.add_argument("--source", type=Path, default=SOURCE)
    cli.add_argument("--master", type=Path)
    cli.add_argument("--output", type=Path, default=OUTPUT)
    cli.add_argument("--preview", type=Path)
    args = cli.parse_args()
    before = load_rgba(args.base)
    if args.master:
        layer = normalize(load_rgba(args.master))
        args.source.parent.mkdir(parents=True, exist_ok=True)
        layer.save(args.source, "PNG", optimize=True)
    else:
        layer = load_rgba(args.source)
    after = bake(before, layer)
    args.output.parent.mkdir(parents=True, exist_ok=True)
    after.save(args.output, "PNG", optimize=True)
    if args.preview:
        proof(before, after, args.preview)
    print("SHA256 base", hashlib.sha256(args.base.read_bytes()).hexdigest())
    print("SHA256 cargo layer", hashlib.sha256(args.source.read_bytes()).hexdigest())
    print("SHA256 output", hashlib.sha256(args.output.read_bytes()).hexdigest())
    print("PNG", args.output.stat().st_size, "size", after.size, "format", after.mode,
          "opacity bounds", after.getchannel("A").getbbox())
    print("Chassis bytes preserved", int(chassis_mask().sum()), "pixels incl alpha; wheel/shaft exact")


if __name__ == "__main__":
    main()
