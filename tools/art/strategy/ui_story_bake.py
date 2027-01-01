#!/usr/bin/env python3
"""Bake game-ready wide vignette images from original Black Day paintings."""

import argparse
import hashlib
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont, ImageOps

SIZE = (768, 384)
NAMES = ("fork", "river", "quarry")
ROOT = Path(__file__).resolve().parents[3]


def main() -> None:
    cli = argparse.ArgumentParser()
    cli.add_argument("--sources", type=Path, default=Path(__file__).resolve().parent)
    cli.add_argument("--output", type=Path, default=ROOT / "assets/art/strategy")
    cli.add_argument("--scene", choices=NAMES, nargs="+")
    cli.add_argument("--preview", type=Path)
    args = cli.parse_args()
    args.output.mkdir(parents=True, exist_ok=True)
    sources = {}
    for name in NAMES:
        raw = args.sources / f"ui_story_{name}_source.png"
        normalized = args.sources / f"ui_story_{name}.png.source"
        if raw.is_file() or normalized.is_file():
            sources[name] = raw if raw.is_file() else normalized
    names = args.scene or list(sources)
    if not names or any(name not in sources for name in names):
        cli.error("missing illustration source")
    thumbs = []
    for name in names:
        source = sources[name]
        with Image.open(source) as image:
            master = ImageOps.exif_transpose(image).convert("RGB")
        # The approved masters are 2:1. Fit preserves the central motif on other regenerations.
        baked = ImageOps.fit(master, SIZE, Image.Resampling.LANCZOS)
        target = args.output / f"ui_story_{name}.webp"
        baked.save(target, quality=84, method=6, exact=True)
        raw = target.read_bytes()
        assert len(raw) <= 250 * 1024, f"oversized vignette {target}"
        with Image.open(target) as readback:
            assert readback.size == SIZE and readback.mode == "RGB" and readback.format == "WEBP"
            narrow = readback.resize((360, 180), Image.Resampling.LANCZOS)
        thumbs.append((name, baked, narrow))
        sha = hashlib.sha256(source.read_bytes()).hexdigest()
        print(f"{name:7} {master.width}x{master.height} → {SIZE[0]}x{SIZE[1]}, "
              f"{len(raw):6} B, source SHA256 {sha}, webp SHA256 {hashlib.sha256(raw).hexdigest()}")
    if args.preview:
        font = ImageFont.truetype("DejaVuSans-Bold.ttf", 16)
        board = Image.new("RGB", (1168, 421 * len(thumbs) + 16), "#1b1b17")
        draw = ImageDraw.Draw(board)
        for i, (name, full, narrow) in enumerate(thumbs):
            y = i * 421 + 10
            draw.text((12, y), f"{name.upper()}  ·  768×384", font=font, fill="#edd2a1")
            draw.text((793, y), "360×180 · reading scale", font=font, fill="#edd2a1")
            board.paste(full, (12, y + 24))
            board.paste(narrow, (793, y + 24))
        board.save(args.preview, optimize=True)


if __name__ == "__main__":
    main()
