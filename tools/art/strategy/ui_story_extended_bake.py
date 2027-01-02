#!/usr/bin/env python3
"""Bake four original Black Day journey vignettes with a reproducible WebP export."""

import argparse
import hashlib
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont, ImageOps

SIZE = (768, 384)
NAMES = ("mills", "dawn", "letter", "reinhard")
ROOT = Path(__file__).resolve().parents[3]


def hash_file(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main() -> None:
    cli = argparse.ArgumentParser()
    cli.add_argument("--sources", type=Path, default=Path(__file__).resolve().parent)
    cli.add_argument("--output", type=Path, default=ROOT / "assets/art/strategy")
    cli.add_argument("--preview", type=Path)
    args = cli.parse_args()
    args.output.mkdir(parents=True, exist_ok=True)
    panel = Image.new("RGB", (1192, 425 * len(NAMES) + 20), "#1b1b17")
    draw = ImageDraw.Draw(panel)
    font = ImageFont.truetype("DejaVuSans-Bold.ttf", 16)
    for index, name in enumerate(NAMES):
        master_file = args.sources / f"ui_story_{name}.png.source"
        with Image.open(master_file) as image:
            master = ImageOps.exif_transpose(image).convert("RGB")
        assert master.size == SIZE, f"wrong source size for {name}"
        target = args.output / f"ui_story_{name}.webp"
        master.save(target, quality=84, method=6, exact=True)
        assert len(target.read_bytes()) <= 250 * 1024, f"oversized texture {name}"
        with Image.open(target) as readback:
            assert readback.size == SIZE and readback.mode == "RGB" and readback.format == "WEBP"
            assert "A" not in readback.getbands()
            y = index * 425 + 14
            draw.text((12, y), f"{name.upper()}     768×384", font=font, fill="#edd2a1")
            draw.text((808, y), "360×180 (full image)", font=font, fill="#edd2a1")
            panel.paste(readback, (12, y + 25))
            panel.paste(readback.resize((360, 180), Image.Resampling.LANCZOS), (808, y + 25))
            draw.text((808, y + 220), "360×72 (legacy cropped ribbon)", font=font, fill="#edd2a1")
            panel.paste(ImageOps.fit(readback, (360, 72), Image.Resampling.LANCZOS), (808, y + 246))
        print(f"{name}: {target.stat().st_size} B; source SHA256 {hash_file(master_file)}; "
              f"webp SHA256 {hash_file(target)}")
    if args.preview:
        args.preview.parent.mkdir(parents=True, exist_ok=True)
        panel.save(args.preview, quality=95, optimize=True)


if __name__ == "__main__":
    main()
