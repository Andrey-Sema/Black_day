#!/usr/bin/env python3
"""Original Black Day portrait pilot; reproduce exactly 320 x 400 from the chosen source."""

from pathlib import Path
from PIL import Image

HERE = Path(__file__).resolve().parent
SOURCE = HERE / "bruno.png.source"
ROOT = HERE.parents[2]
TARGET = ROOT / "assets/art/portraits/bruno.png"

def main():
    with Image.open(SOURCE) as source:
        assert source.size == (640, 800) and source.mode == "RGB"
        image = source.resize((320, 400), Image.Resampling.LANCZOS)
    image.save(TARGET, "PNG", optimize=True)
    print(f"{TARGET.name}: {image.size}, {TARGET.stat().st_size} B")

if __name__ == "__main__":
    main()
