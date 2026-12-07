"""The keep's upgrade ranks (0.26.0): the castle upgrades (CampaignState "castle", rank 1 and 2)
used to leave the keep's picture unchanged. This paints the dress of each rank over the keep
(assets/art/fortress/grounded/keep.png) in its own light (from the upper left):

  keep_2.png  rank 1: two long crimson banners with the crown under the keep's corbels and the
              standard on a pole over the top battlement;
  keep_3.png  rank 2: as rank 1, with pennants on both turrets' roofs, banners on the turret
              faces and a gilded crowned shield over the gate.

Both are taller than keep.png by HEADROOM px (the poles): the game anchors the keep at its
bottom edge, so the building itself stays where it was.

Usage: python3 tools/art/paint_keep_ranks.py
"""

import math

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ROOT = "assets/art/fortress/grounded/"
HEADROOM = 110
SS = 3  # supersampling

CRIMSON = (132, 26, 30)
CRIMSON_DARK = (78, 14, 18)
GOLD = (214, 172, 64)
GOLD_DARK = (138, 100, 34)
POLE = (70, 52, 36)
IRON = (40, 38, 36)


class Painter:
    def __init__(self, size: tuple[int, int]) -> None:
        self.size = size
        self.image = Image.new("RGBA", (size[0] * SS, size[1] * SS), (0, 0, 0, 0))
        self.draw = ImageDraw.Draw(self.image)

    def _p(self, points):
        return [(x * SS, y * SS) for x, y in points]

    def polygon(self, points, fill) -> None:
        self.draw.polygon(self._p(points), fill=fill)

    def line(self, points, fill, width: float) -> None:
        self.draw.line(self._p(points), fill=fill, width=max(1, round(width * SS)))

    def ellipse(self, box, fill) -> None:
        x0, y0, x1, y1 = box
        self.draw.ellipse((x0 * SS, y0 * SS, x1 * SS, y1 * SS), fill=fill)

    def finish(self) -> Image.Image:
        return self.image.resize(self.size, Image.Resampling.LANCZOS)


def _shade(color, k: float):
    return tuple(max(0, min(255, round(c * k))) for c in color) + (255,)


def crown(p: Painter, cx: float, cy: float, w: float) -> None:
    """A small gold crown centred on (cx, cy), w wide."""
    h = w * 0.62
    base = cy + h * 0.5
    top = cy - h * 0.5
    points = [
        (cx - w / 2, base),
        (cx - w / 2, top + h * 0.25),
        (cx - w / 4, top + h * 0.6),
        (cx, top),
        (cx + w / 4, top + h * 0.6),
        (cx + w / 2, top + h * 0.25),
        (cx + w / 2, base),
    ]
    p.polygon(points, GOLD_DARK + (255,))
    inner = [(x + (cx - x) * 0.12, y + (cy - y) * 0.12 + 0.6) for x, y in points]
    p.polygon(inner, GOLD + (255,))
    for x in (cx - w / 2, cx, cx + w / 2):
        p.ellipse((x - w * 0.09, top + (0 if x == cx else h * 0.25) - w * 0.09,
                   x + w * 0.09, top + (0 if x == cx else h * 0.25) + w * 0.09), GOLD + (255,))
    p.line([(cx - w / 2, base - h * 0.12), (cx + w / 2, base - h * 0.12)], GOLD_DARK + (255,), w * 0.06)


def banner(p: Painter, cx: float, top: float, w: float, length: float, emblem: bool = True) -> None:
    """A hanging banner: a rod, cloth with vertical folds lit from the left, a gold border and
    a swallowtail end."""
    tail = w * 0.32
    left, right = cx - w / 2, cx + w / 2
    bottom = top + length
    strips = 14
    for i in range(strips):
        x0 = left + w * i / strips
        x1 = left + w * (i + 1) / strips
        fold = math.sin((i + 0.5) / strips * math.pi * 3.0 - 0.6)
        k = 0.86 + 0.2 * fold - 0.12 * (i / strips)
        u = (i + 0.5) / strips
        end = bottom - tail * (1.0 - abs(u - 0.5) * 2.0)  # the notch in the middle
        p.polygon([(x0, top), (x1, top), (x1, end), (x0, end)], _shade(CRIMSON, k))
    edge = w * 0.08
    p.line([(left + edge / 2, top), (left + edge / 2, bottom)], GOLD_DARK + (255,), edge)
    p.line([(right - edge / 2, top), (right - edge / 2, bottom)], GOLD_DARK + (255,), edge)
    p.line([(left, bottom), (cx, bottom - tail)], GOLD_DARK + (255,), edge)
    p.line([(cx, bottom - tail), (right, bottom)], GOLD_DARK + (255,), edge)
    p.line([(left, top + w * 0.22), (right, top + w * 0.22)], GOLD + (255,), edge * 0.8)
    if emblem:
        crown(p, cx, top + length * 0.42, w * 0.62)
    # The rod and its finials.
    p.line([(left - w * 0.14, top), (right + w * 0.14, top)], POLE + (255,), w * 0.12)
    for x in (left - w * 0.14, right + w * 0.14):
        p.ellipse((x - w * 0.08, top - w * 0.08, x + w * 0.08, top + w * 0.08), GOLD + (255,))


def flag(p: Painter, x: float, foot: float, height: float, w: float, pennant: bool) -> None:
    """A pole from (x, foot) up by height, with a flag (or a long pennant) blowing east."""
    top = foot - height
    p.line([(x, foot), (x, top)], POLE + (255,), max(2.0, w * 0.07))
    p.ellipse((x - w * 0.07, top - w * 0.1, x + w * 0.07, top + w * 0.04), GOLD + (255,))
    cloth_h = w * (0.34 if pennant else 0.62)
    reach = w * (1.5 if pennant else 1.0)
    steps = 18
    for i in range(steps):
        a = i / steps
        b = (i + 1) / steps
        wave_a = math.sin(a * math.pi * 2.2) * w * 0.05
        wave_b = math.sin(b * math.pi * 2.2) * w * 0.05
        narrow_a = (1.0 - a * 0.85) if pennant else 1.0
        narrow_b = (1.0 - b * 0.85) if pennant else 1.0
        y0 = top + w * 0.04
        k = 0.9 + 0.22 * math.cos(a * math.pi * 2.2)
        p.polygon(
            [
                (x + reach * a, y0 + wave_a),
                (x + reach * b, y0 + wave_b),
                (x + reach * b, y0 + wave_b + cloth_h * narrow_b),
                (x + reach * a, y0 + wave_a + cloth_h * narrow_a),
            ],
            _shade(CRIMSON, k),
        )
    if not pennant:
        crown(p, x + reach * 0.5, top + w * 0.04 + cloth_h * 0.5, w * 0.36)


def shield(p: Painter, cx: float, cy: float, w: float) -> None:
    h = w * 1.18
    outline = [
        (cx - w / 2, cy - h / 2),
        (cx + w / 2, cy - h / 2),
        (cx + w / 2, cy),
        (cx, cy + h / 2),
        (cx - w / 2, cy),
    ]
    p.polygon(outline, GOLD_DARK + (255,))
    inner = [(x + (cx - x) * 0.14, y + (cy - y) * 0.14) for x, y in outline]
    p.polygon(inner, CRIMSON + (255,))
    p.polygon(
        [inner[0], ((inner[0][0] + inner[1][0]) / 2, inner[0][1]), (cx, cy + h * 0.42), inner[4]],
        _shade(CRIMSON, 1.12),
    )
    crown(p, cx, cy - h * 0.06, w * 0.56)


def dress(rank: int) -> Image.Image:
    keep = Image.open(ROOT + "keep.png").convert("RGBA")
    size = (keep.width, keep.height + HEADROOM)
    p = Painter(size)
    y = HEADROOM  # keep.png's row 0
    banner(p, 285, y + 176, 30, 112)
    banner(p, 406, y + 176, 30, 112)
    flag(p, 345, y + 4, 104, 74, pennant=False)
    if rank >= 2:
        flag(p, 100, y + 140, 70, 52, pennant=True)
        flag(p, 590, y + 140, 70, 52, pennant=True)
        banner(p, 100, y + 249, 24, 36, emblem=False)
        banner(p, 590, y + 249, 24, 36, emblem=False)
        shield(p, 345, y + 386, 32)
    overlay = p.finish()
    # Each piece casts a soft shadow down and to the right onto the masonry behind it.
    alpha = np.array(overlay)[:, :, 3].astype(np.float64)
    shadow = Image.fromarray((alpha * 0.45).astype(np.uint8)).filter(ImageFilter.GaussianBlur(2.2))
    shadow = shadow.transform(size, Image.Transform.AFFINE, (1, 0, -4, 0, 1, -3))
    out = Image.new("RGBA", size, (0, 0, 0, 0))
    out.paste(keep, (0, HEADROOM))
    keep_alpha = np.array(out)[:, :, 3]
    ink = np.zeros((size[1], size[0], 4), dtype=np.uint8)
    ink[:, :, 0:3] = (20, 14, 10)
    ink[:, :, 3] = np.minimum(np.array(shadow), keep_alpha)  # only on the building
    out.alpha_composite(Image.fromarray(ink))
    out.alpha_composite(overlay)
    return out


if __name__ == "__main__":
    for rank in (1, 2):
        dress(rank).save(ROOT + "keep_%d.png" % (rank + 1))
