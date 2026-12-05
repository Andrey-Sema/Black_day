"""Bake a small camp footing atlas from Black Day's original track texture."""
from math import atan2, cos, hypot, sin
from pathlib import Path

from PIL import Image, ImageFilter

ART = Path(__file__).resolve().parents[2] / "assets/art"
CELL = 144, 56
# Brown footprint, door/walking exit, and the supports that touch the ground.
# Coordinates are relative to the same world-space foot used for the sprite.
FOOTINGS = (
    ((-2, 0, 55, 17), (4, 10, 22, 15), (-45, -29, 32, 46)),
    ((-3, 0, 54, 18), (0, 9, 28, 14), (-42, -28, 28, 45)),
    ((-5, 1, 57, 18), (-14, 10, 24, 13), (-42, -24, 22, 45)),
    ((0, 0, 55, 17), (9, 9, 24, 13), (-38, -23, 24, 43)),
)


def falloff(distance: float, inner: float, outer: float = 1.0) -> float:
    t = max(0.0, min(1.0, (outer - distance) / (outer - inner)))
    return t * t * (3 - 2 * t)


def bake() -> None:
    track = Image.open(ART / "terrain/stonewatch/track.png").convert("RGB")
    track = track.resize((336, 336), Image.Resampling.LANCZOS)
    output = Image.new("RGBA", (CELL[0] * len(FOOTINGS), CELL[1]))
    for index, (base, approach, feet) in enumerate(FOOTINGS):
        dirt = Image.new("RGBA", CELL)
        shade = Image.new("RGBA", CELL)
        for py in range(CELL[1]):
            for px in range(CELL[0]):
                x, y = px + 0.5 - CELL[0] / 2, py + 0.5 - CELL[1] / 2
                dx, dy, rx, ry = base
                xx, yy = (x - dx) / rx, (y - dy) / ry
                angle = atan2(yy, xx)
                edge = 1.05 + 0.08 * sin(5 * angle + index) + 0.035 * cos(11 * angle)
                tx, ty, ax, ay = approach
                tread = max(
                    0.55 * falloff(hypot(xx, yy), 0.45, edge),
                    0.63 * falloff(hypot((x - tx) / ax, (y - ty) / ay), 0.33),
                )
                rgb = track.getpixel(((px + index * 77) % 336, (py + index * 49) % 336))
                dirt.putpixel((px, py), (*rgb, round(255 * tread)))
                cast = 0.30 * falloff(hypot((x - 8) / 61, (y + 3) / 13), 0.41)
                under = 0.21 * falloff(hypot(x / 53, (y + 0.5) / 6.3), 0.64)
                contacts = max(
                    0.20 * falloff(hypot((x - foot) / 10, (y - 1) / 4.4), 0.15)
                    for foot in feet
                )
                shade.putpixel((px, py), (31, 27, 19, round(255 * (cast + under + contacts))))
        tile = Image.alpha_composite(dirt, shade.filter(ImageFilter.GaussianBlur(0.85)))
        output.paste(tile, (index * CELL[0], 0))

    output.save(ART / "fortress/camp/expedition_footing.png", optimize=True)


if __name__ == "__main__":
    bake()
