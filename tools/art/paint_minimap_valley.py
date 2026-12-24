#!/usr/bin/env python3
"""Paints the valley picture of the minimap (assets/art/terrain/march/valley.png).

The battlefield itself is painted by stonewatch_ground.gdshader; the minimap shows this small
picture of the same meadow with the same winding main road (road_line in the shader,
CountryGround.road_y) and the two lanes that leave it.

    python3 tools/art/paint_minimap_valley.py
"""
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

OUT = Path(__file__).resolve().parents[2] / "assets/art/terrain/march/valley.png"
SIZE = (1024, 512)
# The picture spans the field and this much more; the gate stands at GATE of it (minimap.gd).
FIELD = np.array([4096.0 + 380.0, 1098.0 + 300.0])
GATE = np.array([0.275, 0.5])


def noise(rng: np.random.Generator, cells: tuple[int, int]) -> np.ndarray:
    small = Image.fromarray((rng.random(cells[::-1]) * 255).astype(np.uint8))
    return np.asarray(small.resize(SIZE, Image.Resampling.BICUBIC), np.float32) / 255.0


def road(local: np.ndarray) -> np.ndarray:
    def ease(low: float, high: float) -> np.ndarray:
        t = np.clip((local - low) / (high - low), 0, 1)
        return t * t * (3 - 2 * t)

    winding = 44 * np.sin(local * 0.0019 - 0.6) + 13 * np.sin(local * 0.0058 + 1.1)
    return 32 * ease(22, 387) + winding * ease(300, 1200) + 7 * (local < 0)


def to_picture(points: np.ndarray) -> list[tuple[float, float]]:
    share = points / FIELD + GATE
    return [(float(x * SIZE[0]), float(y * SIZE[1])) for x, y in share]


def main() -> None:
    rng = np.random.default_rng(7)
    drift = 0.5 * noise(rng, (9, 6)) + 0.3 * noise(rng, (22, 13)) + 0.2 * noise(rng, (70, 40))
    drift = np.clip((drift - 0.3) / 0.4, 0, 1)[..., None]
    lush, dry = np.array([92, 111, 48.0]), np.array([128, 124, 64.0])
    meadow = lush + (dry - lush) * drift
    meadow *= 0.94 + 0.12 * noise(rng, (300, 160))[..., None]
    picture = Image.fromarray(np.clip(meadow, 0, 255).astype(np.uint8))
    tracks = Image.new("L", SIZE, 0)
    pen = ImageDraw.Draw(tracks)
    x = np.linspace(-1300, 3300, 240)
    pen.line(to_picture(np.stack([x, road(x)], -1)), fill=230, width=8)
    for fork, side in ((1980.0, -1.0), (1760.0, 1.0)):
        s = np.linspace(0, 1, 60)
        start = float(road(np.array([fork]))[0])
        y = start + (side * 700 - start) * s
        lane = fork + 560 * (s * s * (3 - 2 * s) * 0.5 + s * 0.5) + 70 * side * np.sin(s * np.pi)
        pen.line(to_picture(np.stack([lane, y], -1)), fill=170, width=5)
    tracks = tracks.filter(ImageFilter.GaussianBlur(1.6))
    picture.paste(Image.new("RGB", SIZE, (163, 139, 96)), mask=tracks)
    picture.save(OUT, optimize=True)
    print(OUT)


if __name__ == "__main__":
    main()
