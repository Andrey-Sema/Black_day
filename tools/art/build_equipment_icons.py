"""Paint the officers' equipment icons of the market, the forge and the commanders' menu.

Every part of a piece is a flat shape given a height (its blurred mask), lit from the upper
left and set down with a dark outline, so the icons read as one set at 40-64 px. One row a
form, one column a tier: iron and hide, steel and brass, gilt steel with a stone.

Usage: python3 tools/art/build_equipment_icons.py [--preview=PATH]
Writes assets/art/ui/equipment/equipment.png (CaptainEquipmentIcons reads the same order).
"""
import math
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "assets/art/ui/equipment/equipment.png"
CELL = 96
SS = 4
FORMS = ["sword", "sabre", "rapier", "spear", "mace", "axe", "jack", "mail", "plate", "ring",
         "pendant", "greaves", "boots", "cloak"]
METAL = [(128, 126, 122), (168, 176, 186), (196, 204, 214)]
TRIM = [(120, 92, 58), (190, 146, 66), (232, 184, 72)]
HIDE = [(124, 88, 56), (104, 66, 42), (88, 46, 40)]
CLOTH = [(112, 104, 84), (62, 86, 116), (134, 36, 44)]
GEM = [None, (70, 128, 168), (206, 44, 58)]
LIGHT = np.array((-.5, -.62, .75)) / np.linalg.norm((-.5, -.62, .75))


class Canvas:
    def __init__(self):
        n = CELL * SS
        self.n = n
        self.rgb = np.zeros((n, n, 3), float)
        self.a = np.zeros((n, n), float)

    def mask(self, draw_on):
        image = Image.new("L", (self.n, self.n), 0)
        draw_on(ImageDraw.Draw(image))
        return image

    def part(self, image, color, round_=2.2, shine=.5, grain=0.0, outline=1.1):
        """Lay one part: outline, then the lit body."""
        mask = np.asarray(image, float) / 255
        if outline:
            grown = image.filter(ImageFilter.GaussianBlur(outline * SS * .6))
            edge = np.clip(np.asarray(grown, float) / 255 * 4, 0, 1)
            self._over(np.array((26, 20, 16), float), edge * .95)
        deep = np.asarray(image.filter(ImageFilter.GaussianBlur(round_ * SS)), float) / 255
        gy, gx = np.gradient(deep * round_ * SS * 1.5)
        normal = np.dstack((-gx, -gy, np.ones_like(gx)))
        normal /= np.linalg.norm(normal, axis=2, keepdims=True)
        lit = np.clip((normal * LIGHT).sum(2), 0, 1)
        body = np.array(color, float)[None, None] * (.34 + .88 * lit)[..., None]
        body += 255 * shine * (np.clip(lit, .86, 1) - .86)[..., None] / .14 * .55
        if grain:
            rng = np.random.default_rng(7)
            noise = Image.fromarray((rng.random((self.n // 6, self.n // 6)) * 255).astype("uint8"))
            noise = np.asarray(noise.resize((self.n, self.n), Image.BICUBIC), float) / 255 - .5
            body *= (1 + noise * grain)[..., None]
        self._over(body, mask)

    def _over(self, color, alpha):
        a = alpha[..., None]
        total = a + self.a[..., None] * (1 - a)
        self.rgb = np.where(total > 0,
                            (color * a + self.rgb * self.a[..., None] * (1 - a))
                            / np.maximum(total, 1e-6), 0)
        self.a = total[..., 0]

    def poly(self, points, color, **kw):
        pts = [(x * SS, y * SS) for x, y in points]
        self.part(self.mask(lambda d: d.polygon(pts, fill=255)), color, **kw)

    def oval(self, x, y, rx, ry, color, **kw):
        box = [(x - rx) * SS, (y - ry) * SS, (x + rx) * SS, (y + ry) * SS]
        self.part(self.mask(lambda d: d.ellipse(box, fill=255)), color, **kw)

    def line(self, points, width, color, **kw):
        pts = [(x * SS, y * SS) for x, y in points]

        def draw(d):
            d.line(pts, fill=255, width=int(width * SS), joint="curve")
            r = width * SS / 2
            for x, y in (pts[0], pts[-1]):
                d.ellipse([x - r, y - r, x + r, y + r], fill=255)
        self.part(self.mask(draw), color, **kw)

    def ringed(self, x, y, rx, ry, thick, color, **kw):
        def draw(d):
            d.ellipse([(x - rx) * SS, (y - ry) * SS, (x + rx) * SS, (y + ry) * SS], fill=255)
            ix, iy = rx - thick, ry - thick
            d.ellipse([(x - ix) * SS, (y - iy) * SS, (x + ix) * SS, (y + iy) * SS], fill=0)
        self.part(self.mask(draw), color, **kw)

    def image(self):
        data = np.dstack((np.clip(self.rgb, 0, 255), np.clip(self.a, 0, 1) * 255))
        image = Image.fromarray(data.astype("uint8"), "RGBA")
        image = image.resize((CELL, CELL), Image.LANCZOS)
        shadow = image.getchannel("A").filter(ImageFilter.GaussianBlur(2.5))
        under = Image.new("RGBA", image.size, (0, 0, 0, 0))
        dark = Image.new("RGBA", image.size, (8, 6, 4, 255))
        under.paste(dark, (2, 3), shadow.point(lambda v: int(v * .5)))
        return Image.alpha_composite(under, image)


def along(points, a=(20, 78), b=(78, 18)):
    """Points given as (share along a..b, px aside) laid on the diagonal of a weapon."""
    dx, dy = b[0] - a[0], b[1] - a[1]
    size = math.hypot(dx, dy)
    ux, uy = dx / size, dy / size
    return [(a[0] + dx * t - uy * s, a[1] + dy * t + ux * s) for t, s in points]


def hilt(c, t, guard=13, grip=.2):
    c.line(along([(.02, 0), (grip, 0)]), 5, HIDE[t], shine=.1)
    c.line(along([(grip, -guard), (grip, guard)]), 5.5, TRIM[t], shine=.7)
    c.oval(*along([(0, 0)])[0], 5, 5, TRIM[t], shine=.8)
    if GEM[t]:
        c.oval(*along([(0, 0)])[0], 2.6, 2.6, GEM[t], shine=1, outline=.4)


def sword(c, t):
    c.poly(along([(.2, -5.5), (.86, -4.5), (1.02, 0), (.86, 4.5), (.2, 5.5)]), METAL[t], shine=.8)
    c.line(along([(.24, 0), (.74, 0)]), 1.6, tuple(v * .62 for v in METAL[t]), outline=0, shine=0)
    hilt(c, t)


def sabre(c, t):
    edge = [(.2 + .82 * k / 12, -13 * math.sin(math.pi * k / 13) - 4) for k in range(13)]
    back = [(.2 + .82 * k / 12, -13 * math.sin(math.pi * k / 13) + 5 * (1 - k / 12))
            for k in range(12, -1, -1)]
    c.poly(along(edge + back), METAL[t], shine=.8)
    hilt(c, t, 9)
    c.line(along([(.2, 9), (.1, 11), (.01, 4)]), 2.6, TRIM[t], shine=.7)


def rapier(c, t):
    c.poly(along([(.2, -2.4), (1.06, 0), (.2, 2.4)]), METAL[t], shine=.9)
    hilt(c, t, 11)
    x, y = along([(.2, 0)])[0]
    c.ringed(x, y, 10, 10, 2.6, TRIM[t], shine=.8)
    c.line(along([(.02, 0), (.2, 0)]), 4, HIDE[t], shine=.1)


def spear(c, t):
    c.line(along([(-.08, 0), (.8, 0)]), 4.4, HIDE[t], shine=.15)
    c.poly(along([(.7, -3), (.8, -9), (1.08, 0), (.8, 9), (.7, 3)]), METAL[t], shine=.8)
    c.line(along([(.66, 0), (.72, 0)]), 7, TRIM[t], shine=.7)
    if t:
        c.poly(along([(.62, 2), (.46, 20), (.4, 12), (.34, 17), (.54, 1)]), CLOTH[t], shine=.1)


def mace(c, t):
    c.line(along([(-.02, 0), (.7, 0)]), 5, HIDE[t], shine=.15)
    c.line(along([(-.02, 0), (.14, 0)]), 7, TRIM[t], shine=.6)
    for side in (-1, 1):
        c.poly(along([(.6, side * 3), (.68, side * 15), (.86, side * 15), (.96, side * 3)]),
               METAL[t], shine=.7)
    c.poly(along([(.58, -6), (.98, -6), (1.06, 0), (.98, 6), (.58, 6)]), METAL[t], shine=.8)
    if GEM[t]:
        c.oval(*along([(.78, 0)])[0], 4, 4, GEM[t], shine=1)


def axe(c, t):
    c.line(along([(-.06, 0), (1.02, 0)]), 4.8, HIDE[t], shine=.15)
    c.poly(along([(.68, -2), (.58, -24), (.78, -29), (1.0, -23), (.9, -2)]), METAL[t], shine=.8)
    c.poly(along([(.74, 2), (.76, 15), (.86, 2)]), METAL[t], shine=.7)
    c.line(along([(.66, 0), (.92, 0)]), 7, TRIM[t], shine=.7)


TORSO = [(30, 18), (40, 24), (56, 24), (66, 18), (80, 28), (76, 44), (68, 42), (69, 80), (27, 80),
         (28, 42), (20, 44), (16, 28)]


def jack(c, t):
    c.poly(TORSO, CLOTH[t] if t else HIDE[0], shine=.1, grain=.3, round_=4)
    dark = tuple(v * .5 for v in (CLOTH[t] if t else HIDE[0]))
    for x in (36, 44, 52, 60):
        c.line([(x, 32), (x, 74)], 1.2, dark, outline=0, shine=0)
    c.line([(28, 58), (68, 58)], 6, HIDE[2], shine=.2)
    c.oval(48, 58, 5, 5, TRIM[t], shine=.8)


def mail(c, t):
    c.poly(TORSO, METAL[0], shine=.1, round_=4)
    c.rgb = c.rgb.copy()
    for row, y in enumerate(range(27, 80, 4)):
        for x in range(20 + (row % 2) * 2, 78, 4):
            if c.a[y * SS, x * SS] > .9 and (28 < x < 68 or y < 42):
                c.ringed(x, y, 2.2, 2.0, .8, METAL[min(t + 1, 2)], outline=0, shine=.3, round_=.6)
    c.line([(28, 58), (68, 58)], 6, HIDE[t], shine=.2)
    c.oval(48, 58, 5, 5, TRIM[t], shine=.8)
    c.line([(32, 20), (48, 28), (64, 20)], 4, TRIM[t], shine=.6)


def plate(c, t):
    c.poly([(26, 56), (70, 56), (76, 82), (20, 82)], METAL[t], shine=.5)
    for x in (34, 48, 62):
        c.line([(x, 60), (x + (x - 48) * .15, 80)], 1.6, tuple(v * .5 for v in METAL[t]), outline=0)
    c.poly([(32, 20), (42, 26), (54, 26), (64, 20), (70, 34), (68, 56), (48, 62), (28, 56),
            (26, 34)], METAL[t], shine=.9, round_=5)
    c.line([(48, 28), (48, 58)], 1.8, tuple(v * .6 for v in METAL[t]), outline=0)
    for x in (22, 74):
        c.oval(x, 30, 11, 10, METAL[t], shine=.9, round_=4)
        c.ringed(x, 30, 11, 10, 2.2, TRIM[t], shine=.7, outline=.4)
    c.line([(29, 56), (48, 62), (67, 56)], 3.4, TRIM[t], shine=.7)
    if GEM[t]:
        c.oval(48, 40, 4.6, 5.6, GEM[t], shine=1)


def ring(c, t):
    c.ringed(48, 56, 25, 25, 7.5, TRIM[t] if t else METAL[0], shine=.9, round_=2.6)
    c.poly([(36, 32), (60, 32), (56, 40), (40, 40)], TRIM[t], shine=.7)
    if t == 0:
        c.oval(48, 28, 9, 8, METAL[0], shine=.6)
    else:
        c.poly([(48, 12), (61, 21), (57, 33), (39, 33), (35, 21)], GEM[t], shine=1, round_=3)
        c.poly([(48, 16), (55, 22), (41, 22)], tuple(min(255, v + 80) for v in GEM[t]), outline=0)


def pendant(c, t):
    c.line([(20, 12), (26, 34), (48, 54), (70, 34), (76, 12)], 3, TRIM[t] if t else HIDE[0],
           shine=.6)
    c.oval(48, 64, 17, 18, TRIM[t] if t else METAL[0], shine=.8, round_=3)
    c.oval(48, 64, 11, 12, GEM[t] or HIDE[0], shine=1, round_=3)
    c.oval(48, 46, 4, 4, TRIM[t], shine=.8)


def greaves(c, t):
    for x in (31, 63):
        c.poly([(x - 11, 26), (x + 11, 26), (x + 9, 62), (x + 6, 84), (x - 6, 84), (x - 9, 62)],
               METAL[t] if t else HIDE[0], shine=.8, round_=4)
        c.oval(x, 22, 11, 10, METAL[t], shine=.9, round_=4)
        for y in (44, 66):
            c.line([(x - 9, y), (x + 9, y)], 3.2, HIDE[t] if t < 2 else TRIM[2], shine=.4)
        if GEM[t]:
            c.oval(x, 22, 3.6, 3.6, GEM[t], shine=1)


def boots(c, t):
    for x, y in ((8, -4), (32, 6)):
        c.poly([(x + 10, 18 + y), (x + 30, 18 + y), (x + 29, 56 + y), (x + 46, 66 + y),
                (x + 49, 76 + y), (x + 9, 76 + y)], HIDE[t], shine=.25, grain=.25, round_=4)
        c.line([(x + 9, 78 + y), (x + 49, 78 + y)], 4, (46, 34, 26), shine=.1)
        c.line([(x + 10, 21 + y), (x + 30, 21 + y)], 5, TRIM[t] if t else HIDE[1], shine=.5)
        c.line([(x + 10, 54 + y), (x + 29, 54 + y)], 3.6, METAL[t], shine=.7)


def cloak(c, t):
    c.poly([(36, 18), (60, 18), (74, 34), (84, 82), (70, 78), (58, 85), (46, 79), (32, 85),
            (22, 78), (12, 82), (22, 34)], CLOTH[t], shine=.08, grain=.15, round_=5)
    for a, b in (((40, 34), (32, 80)), ((50, 34), (47, 76)), ((60, 34), (68, 76))):
        c.line([a, b], 2, tuple(v * .5 for v in CLOTH[t]), outline=0, shine=0)
    c.line([(34, 20), (48, 32), (62, 20)], 7, HIDE[0] if t == 0 else (206, 200, 188), shine=.2)
    c.oval(48, 31, 5.6, 5.6, TRIM[t], shine=.9)
    if GEM[t]:
        c.oval(48, 31, 2.8, 2.8, GEM[t], shine=1, outline=.3)


def main():
    sheet = Image.new("RGBA", (CELL * 3, CELL * len(FORMS)), (0, 0, 0, 0))
    for row, form in enumerate(FORMS):
        for tier in range(3):
            canvas = Canvas()
            globals()[form](canvas, tier)
            sheet.paste(canvas.image(), (tier * CELL, row * CELL))
    OUT.parent.mkdir(parents=True, exist_ok=True)
    sheet.save(OUT, optimize=True)
    for arg in sys.argv[1:]:
        if arg.startswith("--preview="):
            wide = Image.new("RGB", (CELL * len(FORMS), CELL * 3), (44, 40, 34))
            for row in range(len(FORMS)):
                for tier in range(3):
                    box = (tier * CELL, row * CELL, (tier + 1) * CELL, (row + 1) * CELL)
                    cell = sheet.crop(box)
                    wide.paste(cell, (row * CELL, tier * CELL), cell)
            wide.save(arg.split("=", 1)[1])


if __name__ == "__main__":
    main()
