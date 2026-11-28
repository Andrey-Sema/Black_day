"""Paint the tileable limestone set used by the rampart approach and courtyard."""
import random
from pathlib import Path

from PIL import Image, ImageChops, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "assets/art/terrain/march/fortress_paving.png"
SIZE = (768, 384)
PALETTE = [(145, 131, 105), (160, 145, 117), (135, 123, 101), (153, 138, 108),
           (155, 146, 126), (143, 140, 113), (141, 127, 108), (167, 152, 123)]


def shade(color, by):
    return tuple(max(0, min(255, channel + by)) for channel in color)


def paint_stone(draw, randomizer, box, tint):
    x, y, w, h = box
    chips = [randomizer.uniform(2.1, min(w, h) * .29) for _ in range(8)]
    outline = [(x + chips[0], y), (x + w - chips[1], y + randomizer.uniform(-.4, 1.8)),
               (x + w, y + chips[2]), (x + w - .6, y + h - chips[3]),
               (x + w - chips[4], y + h), (x + chips[5], y + h - .65),
               (x, y + h - chips[6]), (x + .6, y + chips[7])]
    marks = []
    for _ in range(13):
        a, b = x + randomizer.uniform(4, w - 3), y + randomizer.uniform(3.7, h - 3.0)
        scale = randomizer.uniform(.8, 3.2)
        marks.append((a, b, scale, shade(tint, randomizer.randrange(-18, 13))))
    for dx in (-SIZE[0], 0, SIZE[0]):
        for dy in (-SIZE[1], 0, SIZE[1]):
            ring = [(a + dx, b + dy) for a, b in outline]
            draw.polygon([(a + .95, b + 1.8) for a, b in ring], fill=(87, 76, 60))
            draw.polygon(ring, fill=shade(tint, -10))
            draw.polygon([(a * .90 + (x + w / 2 + dx) * .10,
                           b * .84 + (y + h / 2 + dy) * .16) for a, b in ring],
                         fill=tint)
            draw.line([ring[7], ring[0], ring[1], ring[2]], shade(tint, 18), width=2)
            draw.line([ring[6], ring[5], ring[4], ring[3]], shade(tint, -19), width=2)
            for a, b, scale, color in marks:
                draw.line((a + dx, b + dy, a + dx + scale * 1.5, b + dy + scale * .4),
                          color, width=2)


def main():
    rng = random.Random(931)
    image = Image.new("RGB", SIZE, (110, 98, 74))
    draw = ImageDraw.Draw(image)
    last = 0
    for row in range(15):
        baseline = round(SIZE[1] * (row + 1) / 15) if row == 14 else (row + 1) * 25 + rng.randint(-4, 5)
        start = rng.randint(0, 52)
        cuts = [start]
        while cuts[-1] < SIZE[0] + start - 80:
            cuts.append(cuts[-1] + rng.randint(27, 72))
        cuts.append(SIZE[0] + start)
        for left, right in zip(cuts, cuts[1:]):
            line = last + rng.uniform(-.5, 1.5)
            if rng.random() > .055:
                paint_stone(draw, rng, (left + 1.35, line, right - left - 2.85,
                                         baseline - last - rng.uniform(2.1, 3.5)),
                            rng.choice(PALETTE))
        last = baseline
    grain = Image.frombytes("L", SIZE, bytes(rng.randrange(116, 142) for _ in range(SIZE[0] * SIZE[1])))
    grain = grain.filter(ImageFilter.GaussianBlur(.34))
    image = ImageChops.add(image, Image.merge("RGB", (grain, grain, grain)), offset=-129)
    image.save(OUT, optimize=True)


if __name__ == "__main__":
    main()
