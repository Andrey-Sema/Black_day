"""Build the original 2D siege animation atlases. Run with Python and Pillow."""

import math
from pathlib import Path

from PIL import Image, ImageDraw

ART = Path(__file__).resolve().parents[2] / "assets" / "art"
FRAMES = 8


def build_atlas(size, filename, paint):
    width, height = size
    atlas = Image.new("RGBA", (width * FRAMES, height))
    for index in range(FRAMES):
        frame = Image.new("RGBA", size)
        paint(ImageDraw.Draw(frame), index)
        atlas.paste(frame, (width * index, 0))
    path = ART / filename
    path.parent.mkdir(parents=True, exist_ok=True)
    atlas.save(path, optimize=True)


def muzzle(draw, index):
    if index < 2:
        reach = 46 if index == 0 else 68
        draw.polygon(
            [(18, 70), (35, 58), (37, 46), (48, 57), (20 + reach, 49),
             (55, 66), (26 + reach, 71), (51, 77), (61, 89), (39, 82), (20, 75)],
            fill="#d47428",
        )
        draw.polygon(
            [(20, 72), (42, 62), (33 + reach // 2, 59), (51, 69),
             (28 + reach // 2, 74), (44, 78)],
            fill="#f7b546",
        )
        draw.polygon([(22, 72), (43, 66), (56, 70), (37, 75)], fill="#fff0b5")
        draw.line((48, 48, 56, 41), fill="#eca147", width=2)
        draw.line((59, 83, 68, 88), fill="#d99544", width=2)
        return

    age = index - 2
    opacity = (219, 191, 160, 127, 94, 63)[age]
    lobes = ((29, 71, 11, 7), (45, 67, 17, 11), (54, 54, 14, 13),
             (39, 56, 12, 10), (66, 66, 13, 9))
    lobes = [(x + age * 5, y - age * 4, rx + age * 2, ry + age * 2)
             for x, y, rx, ry in lobes]
    # Draw one continuous cloud, with the lighter planes grouped above its shadow.
    for x, y, rx, ry in lobes:
        draw.ellipse((x - rx, y - ry, x + rx, y + ry), fill=(143, 137, 128, opacity))
    for x, y, rx, ry in lobes:
        draw.ellipse((x - rx + 1, y - ry + 1, x + rx - 2, y + ry - 5),
                     fill=(203, 199, 183, opacity))
    for x, y, rx, ry in lobes[1:4]:
        draw.ellipse((x - rx + 2, y - ry + 2, x + rx - 6, y - 1),
                     fill=(223, 218, 201, opacity))


def flame(draw, index):
    sway = math.sin(math.tau * index / FRAMES)
    for x, bottom, height in ((38, 112, 56), (63, 114, 80), (85, 115, 58)):
        top = x + 13 * sway
        y = bottom - height
        draw.polygon(
            [(x - 16, bottom - 3), (x - 20, bottom - 19), (x - 12, bottom - 40),
             (x - 7, bottom - 32), (top - 8, y + 12), (top, y),
             (top + 3, y + 22), (x + 11, bottom - 37), (x + 17, bottom - 43),
             (x + 15, bottom - 28), (x + 21, bottom - 13), (x + 11, bottom + 1)],
            fill="#a13f28",
        )
        draw.polygon(
            [(x - 13, bottom - 1), (x - 15, bottom - 19), (x - 8, bottom - 30),
             (x - 1, bottom - 27), (top + 1, y + 16), (x + 8, bottom - 29),
             (x + 15, bottom - 26), (x + 14, bottom - 11), (x + 7, bottom + 2)],
            fill="#d96b2e",
        )
        draw.polygon(
            [(x - 7, bottom), (x - 7, bottom - 16), (x + 2, bottom - 30),
             (x + 3, bottom - 19), (x + 8, bottom - 12), (x + 5, bottom + 2)],
            fill="#ffbd54",
        )
    for i in range(5):
        x = 32 + (i * 29) % 62 + 5 * sway
        y = 18 + (i * 33 - index * 5) % 42
        draw.ellipse((x, y, x + 2, y + 3), fill=(247, 165, 73, 220))


if __name__ == "__main__":
    build_atlas((128, 128), "vfx/fx_arquebus_muzzle.png", muzzle)
    build_atlas((128, 128), "vfx/fx_siege_ram_flame.png", flame)
