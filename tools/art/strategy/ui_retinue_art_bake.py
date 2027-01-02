#!/usr/bin/env python3
"""Bake compact, optional strategic retinue illustrations from original paintings."""

import argparse
import hashlib
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

SIZES = {"muster": (640, 160), "training": (640, 320)}
ROOT = Path(__file__).resolve().parents[3]


def sha(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main() -> None:
    cli = argparse.ArgumentParser()
    cli.add_argument("--sources", type=Path, default=Path(__file__).resolve().parent)
    cli.add_argument("--output", type=Path, default=ROOT / "assets/art/strategy")
    cli.add_argument("--preview", type=Path)
    args = cli.parse_args()
    args.output.mkdir(parents=True, exist_ok=True)
    board = Image.new("RGB", (1072, 746), "#1d1c16") if args.preview else None
    if board:
        draw = ImageDraw.Draw(board)
        font = ImageFont.truetype("DejaVuSans-Bold.ttf", 17)
        caption = ImageFont.truetype("DejaVuSans.ttf", 15)
    for name, size in SIZES.items():
        origin = args.sources / f"ui_retinue_{name}.png.source"
        with Image.open(origin) as source:
            assert source.mode == "RGB" and source.size == size
            target = args.output / f"ui_retinue_{name}.webp"
            source.save(target, quality=84, method=6, exact=True)
        size_bytes = target.stat().st_size
        assert size_bytes <= 150 * 1024
        with Image.open(target) as image:
            assert image.size == size and image.mode == "RGB" and image.format == "WEBP"
            if board:
                y = 12 if name == "muster" else 274
                draw.text((12, y), f"{name.upper()}   {size[0]}×{size[1]}", font=font, fill="#edd2a1")
                board.paste(image, (12, y + 28))
                # sizes planned for desktop only; intentionally not extra mobile rows
                small = (160, 40) if name == "muster" else (216, 108)
                draw.text((684, y), f"Intended UI size   {small[0]}×{small[1]} px",
                          font=font, fill="#edd2a1")
                board.paste(image.resize(small, Image.Resampling.LANCZOS), (684, y + 28))
                if name == "muster":
                    draw.text((684, y + 100), "Prepare retinue · existing header", font=caption,
                              fill="#c9bfab")
                    board.paste(image.resize((224, 56), Image.Resampling.LANCZOS),
                                (684, y + 125))
                else:
                    draw.text((684, y + 150), "Training-only · beside briefing", font=caption,
                              fill="#c9bfab")
                draw.text((684, y + 198), "Narrow screen: hidden", font=caption,
                          fill="#c9bfab")
        print(f"{name}: {size_bytes} B; source SHA256 {sha(origin)}; WebP SHA256 {sha(target)}")
    if board and args.preview:
        draw.text((12, 710), "Offline art proof; illustrations in intended pixel sizes, not a Godot screenshot.",
                  font=caption, fill="#c9bfab")
        args.preview.parent.mkdir(parents=True, exist_ok=True)
        board.save(args.preview, quality=95, optimize=True)


if __name__ == "__main__":
    main()
