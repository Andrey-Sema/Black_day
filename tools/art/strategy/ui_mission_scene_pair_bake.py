#!/usr/bin/env python3
"""Game-ready northern bandit and southern escort mission vignettes, from original art."""

import argparse
import hashlib
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont, ImageOps

SIZE = (768, 384)
NAMES = ("bandits", "escort")
TOOL_DIR = Path(__file__).resolve().parent
ROOT = TOOL_DIR.parents[2]


def source_for(root: Path, name: str) -> Path:
    raw = root / f"ui_mission_scene_{name}_source.png"
    return raw if raw.is_file() else root / f"ui_mission_scene_{name}.png.source"


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--sources", type=Path, default=TOOL_DIR)
    parser.add_argument("--output", type=Path, default=ROOT / "assets/art/strategy")
    parser.add_argument("--preview", type=Path)
    args = parser.parse_args()
    args.output.mkdir(parents=True, exist_ok=True)
    thumbs = []
    for name in NAMES:
        source = source_for(args.sources, name)
        with Image.open(source) as raw:
            image = ImageOps.exif_transpose(raw).convert("RGB")
        baked = ImageOps.fit(image, SIZE, Image.Resampling.LANCZOS)
        out = args.output / f"ui_mission_scene_{name}.webp"
        baked.save(out, quality=84, method=6, exact=True)
        data = out.read_bytes()
        assert len(data) <= 200 * 1024
        with Image.open(out) as check:
            assert check.format == "WEBP" and check.size == SIZE and check.mode == "RGB"
            # Secondary crop is the likely wide detail-panel shape, not a screenshot.
            strip = ImageOps.fit(check, (460, 150), Image.Resampling.LANCZOS)
        thumbs.append((name, baked, strip))
        print(
            f"{name:7} {image.width}×{image.height} → 768×384, {len(data)} B, "
            f"source {hashlib.sha256(source.read_bytes()).hexdigest()}, "
            f"webp {hashlib.sha256(data).hexdigest()}"
        )
    if args.preview:
        board = Image.new("RGB", (1264, 858), "#1c1a16")
        draw = ImageDraw.Draw(board)
        font = ImageFont.truetype("DejaVuSans-Bold.ttf", 16)
        for i, (name, full, strip) in enumerate(thumbs):
            y = 8 + i * 420
            draw.text((8, y), f"{name.upper()} · 768×384", fill="#e9cc9c", font=font)
            draw.text((792, y), "460×150 · illustrative center-crop", fill="#e9cc9c", font=font)
            board.paste(full, (8, y + 23))
            board.paste(strip, (792, y + 23))
        board.save(args.preview, optimize=True)


if __name__ == "__main__":
    main()
