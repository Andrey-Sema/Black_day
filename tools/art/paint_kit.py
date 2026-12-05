"""Painted-elevation kit for Black Day buildings (village houses).

The courtyard's approved buildings (assets/art/fortress/citadel) are painted front elevations:
every stone, tile, plank and beam outlined in dark brown, lit from the upper left, with a dark
band under the eaves. This module paints in that language with PIL + numpy so the village
matches them: coordinates are field px from the building's foot (y up is negative), painted
at R px per field px and resampled to OUT px per field px (supersampled edges).

Usage: c = Canvas(left, top, right, bottom, seed); c.stone_wall(...); ...; c.finish().
"""

import math
import random

import numpy as np
from PIL import Image, ImageDraw, ImageEnhance, ImageFilter

R = 8  # paint px per field px
OUT = 4  # output px per field px

INK = (46, 33, 24, 255)
MORTAR = (74, 62, 50, 255)

STONE = [(170, 150, 118), (156, 136, 104), (182, 162, 126), (146, 128, 100), (164, 140, 100)]
STONE_GREY = [(150, 146, 136), (136, 132, 124), (162, 156, 144), (124, 120, 114)]
WOOD = (128, 84, 50)
WOOD_DARK = (96, 62, 38)
WOOD_PALE = (150, 104, 64)
PLASTER = (222, 198, 156)
SLATE = [(74, 82, 104), (64, 72, 92), (84, 92, 112), (70, 76, 96), (90, 96, 112)]
CLAY = [(178, 92, 56), (164, 82, 50), (190, 104, 62), (156, 78, 48), (172, 98, 60)]
SHINGLE = [(118, 92, 66), (106, 82, 58), (128, 100, 70), (98, 78, 58)]
THATCH = (186, 148, 86)
MOSS = [(138, 150, 58), (160, 164, 66), (118, 132, 52), (176, 170, 78)]
IRON = (58, 58, 62)
GLASS = (54, 66, 78)
SHUTTER = [(92, 112, 72), (82, 100, 66)]


def _c(color, a=255):
    if len(color) == 4:
        return tuple(int(v) for v in color)
    return (int(color[0]), int(color[1]), int(color[2]), a)


def vary(rng, color, amount=10):
    d = rng.uniform(-amount, amount)
    return tuple(max(0, min(255, int(v + d + rng.uniform(-3, 3)))) for v in color[:3])


def mix(a, b, t):
    return tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(3))


def noise(w, h, cell, rng):
    gw, gh = max(2, int(w / cell) + 2), max(2, int(h / cell) + 2)
    grid = np.array([[rng.random() for _ in range(gw)] for _ in range(gh)], dtype=np.float32)
    im = Image.fromarray((grid * 255).astype(np.uint8), "L").resize((w, h), Image.BICUBIC)
    return np.asarray(im, dtype=np.float32) / 255.0


def chunk(d, rng, a, b, col, rough=0.0, radius=4, ink=INK, width=2):
    """One painted block (a stone, a slate): a shaded body, its lit face up-left, a highlight
    and an outline. a, b: paint px corners; rough jitters the corners."""
    x0, y0 = a
    x1, y1 = b
    if x1 - x0 < 3 or y1 - y0 < 3:
        return
    j = rough

    def jit():
        return rng.uniform(-j, j)

    r = min(radius, (x1 - x0) / 2, (y1 - y0) / 2)
    pts = [(x0 + r + jit(), y0 + jit()), (x1 - r + jit(), y0 + jit()), (x1 + jit() * 0.5, y0 + r),
           (x1 + jit() * 0.5, y1 - r), (x1 - r + jit(), y1 + jit()), (x0 + r + jit(), y1 + jit()),
           (x0 + jit() * 0.5, y1 - r), (x0 + jit() * 0.5, y0 + r)]
    dark = mix(col, (34, 26, 22), 0.38)
    d.polygon(pts, fill=_c(dark))
    w, h = x1 - x0, y1 - y0
    face = [(x + (-0.06 * w if x > (x0 + x1) / 2 else 0.04 * w),
             y + (-0.14 * h if y > (y0 + y1) / 2 else 0.06 * h)) for x, y in pts]
    d.polygon(face, fill=_c(col))
    hi = mix(col, (255, 244, 214), 0.32)
    d.polygon([(x0 + w * 0.14, y0 + h * 0.16), (x0 + w * 0.55, y0 + h * 0.13),
               (x0 + w * 0.42, y0 + h * 0.3), (x0 + w * 0.12, y0 + h * 0.36)], fill=_c(hi, 150))
    d.line(pts + [pts[0]], fill=_c(ink), width=width, joint="curve")


class Canvas:
    def __init__(self, left, top, right, bottom, seed=1, tall=1.0):
        # tall stretches the elevation upwards (walls, doors, roofs) as the courtyard's
        # buildings stand; round things (wheels, log ends) keep their shape.
        self.tall = tall
        self.x0, self.y0 = left, top * tall
        self.w = int(round((right - left) * R))
        self.h = int(round((bottom - top) * tall * R))
        self.img = Image.new("RGBA", (self.w, self.h), (0, 0, 0, 0))
        self.ground = Image.new("RGBA", (self.w, self.h), (0, 0, 0, 0))
        self.rng = random.Random(seed)
        self.anchors = {}
        # A burnt-out variant: roofs fall in, windows go black, soot over everything.
        self.burnt = False
        self.fire = None

    # --- coordinates and layers -------------------------------------------------------------
    def p(self, x, y):
        return ((x - self.x0) * R, (y * self.tall - self.y0) * R)

    def pts(self, points):
        return [self.p(x, y) for x, y in points]

    def layer(self):
        return Image.new("RGBA", (self.w, self.h), (0, 0, 0, 0))

    def mask(self, points):
        m = Image.new("L", (self.w, self.h), 0)
        ImageDraw.Draw(m).polygon(self.pts(points), fill=255)
        return m

    def rect_pts(self, x0, y0, x1, y1):
        return [(x0, y0), (x1, y0), (x1, y1), (x0, y1)]

    def put(self, lay, clip=None, target=None):
        if clip is not None:
            a = np.asarray(lay.getchannel("A"), dtype=np.float32)
            m = np.asarray(clip, dtype=np.float32) / 255.0
            lay.putalpha(Image.fromarray((a * m).astype(np.uint8), "L"))
        (target or self.img).alpha_composite(lay)

    def grain(self, lay, amount=0.12, cell=1.2, fine=0.06):
        """Multiplies a layer's colour by blotchy and fine noise (stone, plaster, wood)."""
        arr = np.asarray(lay, dtype=np.float32).copy()
        n = noise(self.w, self.h, cell * R, self.rng) - 0.5
        f = np.random.default_rng(self.rng.randrange(1 << 30)).random((self.h, self.w)) - 0.5
        k = 1.0 + amount * n * 2.0 + fine * f
        arr[..., :3] *= k[..., None]
        return Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), "RGBA")

    def shade(self, lay, top=1.08, bottom=0.86, y0=None, y1=None):
        """A vertical light ramp over a layer (lighter high up, darker near the ground)."""
        arr = np.asarray(lay, dtype=np.float32).copy()
        ya = 0 if y0 is None else self.p(0, y0)[1]
        yb = self.h if y1 is None else self.p(0, y1)[1]
        ys = np.clip((np.arange(self.h) - ya) / max(1.0, yb - ya), 0, 1)
        k = top + (bottom - top) * ys
        arr[..., :3] *= k[:, None, None]
        return Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), "RGBA")

    # --- basic strokes ---------------------------------------------------------------------
    def poly(self, points, fill, ink=INK, width=2.4, lay=None):
        own = lay is None
        lay = lay or self.layer()
        d = ImageDraw.Draw(lay)
        q = self.pts(points)
        d.polygon(q, fill=_c(fill))
        if ink is not None:
            d.line(q + [q[0]], fill=_c(ink), width=int(round(width)), joint="curve")
        if own:
            self.put(lay)
        return lay

    def rect(self, x0, y0, x1, y1, fill, ink=INK, width=2.4, lay=None, radius=0.0):
        own = lay is None
        lay = lay or self.layer()
        d = ImageDraw.Draw(lay)
        a, b = self.p(x0, y0), self.p(x1, y1)
        box = [min(a[0], b[0]), min(a[1], b[1]), max(a[0], b[0]), max(a[1], b[1])]
        if radius > 0:
            d.rounded_rectangle(box, radius * R, fill=_c(fill), outline=_c(ink) if ink else None,
                                width=int(round(width)))
        else:
            d.rectangle(box, fill=_c(fill), outline=_c(ink) if ink else None,
                        width=int(round(width)))
        if own:
            self.put(lay)
        return lay

    def line(self, points, color, width=1.0, lay=None):
        own = lay is None
        lay = lay or self.layer()
        ImageDraw.Draw(lay).line(self.pts(points), fill=_c(color), width=max(1, int(round(width * R))),
                                 joint="curve")
        if own:
            self.put(lay)
        return lay

    def ellipse(self, cx, cy, rx, ry, fill, ink=INK, width=2.4, lay=None):
        own = lay is None
        ry /= self.tall
        lay = lay or self.layer()
        a, b = self.p(cx - rx, cy - ry), self.p(cx + rx, cy + ry)
        ImageDraw.Draw(lay).ellipse([a, b], fill=_c(fill) if fill else None,
                                    outline=_c(ink) if ink else None, width=int(round(width)))
        if own:
            self.put(lay)
        return lay

    # --- materials ---------------------------------------------------------------------------
    def stone_wall(self, points, course=3.2, length=(4.0, 7.5), palette=STONE, rough=False,
                   quoins=None):
        """Coursed stone inside [points]: every stone its own tone, lit edge and outline."""
        m = self.mask(points)
        xs = [p[0] for p in points]
        ys = [p[1] for p in points]
        lay = self.layer()
        d = ImageDraw.Draw(lay)
        d.polygon(self.pts(points), fill=_c(MORTAR))
        y = max(ys)
        row = 0
        while y > min(ys) - course:
            h = course * (self.rng.uniform(0.8, 1.25) if rough else 1.0)
            x = min(xs) - self.rng.uniform(0, length[1]) * (row % 2)
            while x < max(xs):
                w = self.rng.uniform(*length)
                col = vary(self.rng, self.rng.choice(palette), 16)
                g = 0.12
                a, b = self.p(x + g, y - h + g), self.p(x + w - g, y - g)
                chunk(d, self.rng, a, b, col, R * (0.45 if rough else 0.22),
                      R * (1.0 if rough else 0.55), INK, 3)
                x += w
            y -= h
            row += 1
        lay = self.grain(lay, 0.08, 0.9, 0.12)
        self.put(lay, m)
        self.outline(points)
        if quoins:
            for qx in quoins:
                self.quoins(qx, min(ys), max(ys), course * 1.15)

    def quoins(self, x, top, bottom, course):
        """Big dressed corner stones alternating long and short."""
        y = bottom
        i = 0
        while y > top + 0.5:
            h = min(course, y - top)
            w = 5.0 if i % 2 == 0 else 3.4
            col = vary(self.rng, (178, 160, 128), 8)
            self.rect(x - w / 2, y - h + 0.2, x + w / 2, y - 0.2, col, radius=0.5)
            self.line([(x - w / 2 + 0.5, y - h + 0.7), (x + w / 2 - 0.5, y - h + 0.7)],
                      mix(col, (255, 245, 220), 0.4), 0.3)
            y -= h
            i += 1

    def outline(self, points, width=3.0):
        lay = self.layer()
        q = self.pts(points)
        ImageDraw.Draw(lay).line(q + [q[0]], fill=_c(INK), width=int(width), joint="curve")
        self.put(lay)

    def plaster(self, points, color=PLASTER, stones=0.0):
        m = self.mask(points)
        lay = self.layer()
        ImageDraw.Draw(lay).polygon(self.pts(points), fill=_c(color))
        lay = self.grain(lay, 0.10, 1.6, 0.09)
        ys = [p[1] for p in points]
        lay = self.shade(lay, 1.04, 0.9, min(ys), max(ys))
        d = ImageDraw.Draw(lay)
        xs = [p[0] for p in points]
        # Worn patches where the plaster has fallen and the stone shows.
        for _ in range(int(stones)):
            cx = self.rng.uniform(min(xs) + 3, max(xs) - 3)
            cy = self.rng.uniform(min(ys) + 3, max(ys) - 2)
            for k in range(self.rng.randint(2, 4)):
                sx, sy = cx + self.rng.uniform(-2.5, 2.5), cy + self.rng.uniform(-1.6, 1.6)
                a, b = self.p(sx - 1.3, sy - 0.8), self.p(sx + 1.3, sy + 0.8)
                d.rounded_rectangle([a, b], 4, fill=_c(vary(self.rng, (176, 158, 128), 10)),
                                    outline=_c(INK, 200), width=2)
        # Grime rising from the ground.
        arr = np.asarray(lay, dtype=np.float32).copy()
        yb = self.p(0, max(ys))[1]
        ramp = np.clip(1.0 - (yb - np.arange(self.h)) / (R * 5.0), 0, 1) * 0.16
        arr[..., :3] *= (1.0 - ramp)[:, None, None]
        lay = Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), "RGBA")
        self.put(lay, m)
        self.outline(points)

    def beam(self, a, b, thick=1.8, color=WOOD):
        """A squared timber from a to b with grain and a lit upper edge."""
        (x0, y0), (x1, y1) = a, b
        dx, dy = x1 - x0, y1 - y0
        ln = math.hypot(dx, dy) or 1.0
        nx, ny = -dy / ln * thick / 2, dx / ln * thick / 2
        quad = [(x0 + nx, y0 + ny), (x1 + nx, y1 + ny), (x1 - nx, y1 - ny), (x0 - nx, y0 - ny)]
        col = vary(self.rng, color, 8)
        lay = self.poly(quad, col, width=2.2, lay=self.layer())
        d = ImageDraw.Draw(lay)
        # Grain: thin dark strokes along the timber.
        for _ in range(int(ln / 2.2) + 2):
            t0 = self.rng.uniform(0, 0.8)
            t1 = min(1.0, t0 + self.rng.uniform(0.15, 0.45))
            off = self.rng.uniform(-0.32, 0.32)
            p0 = (x0 + dx * t0 + nx * 2 * off, y0 + dy * t0 + ny * 2 * off)
            p1 = (x0 + dx * t1 + nx * 2 * off, y0 + dy * t1 + ny * 2 * off)
            d.line([self.p(*p0), self.p(*p1)], fill=_c(mix(col, (40, 26, 16), 0.45), 170),
                   width=1)
        hi = mix(col, (255, 230, 190), 0.3)
        side = 1 if ny < 0 else -1
        e0 = (x0 + nx * 0.6 * side, y0 + ny * 0.6 * side)
        e1 = (x1 + nx * 0.6 * side, y1 + ny * 0.6 * side)
        d.line([self.p(*e0), self.p(*e1)], fill=_c(hi, 200), width=2)
        self.put(lay)

    def post(self, x, top, bottom, thick=2.0, color=WOOD):
        self.beam((x, bottom), (x, top), thick, color)

    def planks(self, points, vertical=True, width=2.6, color=WOOD, gaps=True):
        m = self.mask(points)
        xs = [p[0] for p in points]
        ys = [p[1] for p in points]
        lay = self.layer()
        d = ImageDraw.Draw(lay)
        if vertical:
            x = min(xs)
            while x < max(xs):
                w = width * self.rng.uniform(0.85, 1.15)
                col = vary(self.rng, color, 9)
                a, b = self.p(x, min(ys) - 1), self.p(x + w, max(ys) + 1)
                d.rectangle([a, b], fill=_c(col), outline=_c(INK) if gaps else None, width=2)
                for _ in range(4):
                    gx = self.rng.uniform(a[0] + 3, b[0] - 3)
                    y0 = self.rng.uniform(a[1], b[1])
                    d.line([(gx, y0), (gx + self.rng.uniform(-2, 2), y0 + self.rng.uniform(15, 60))],
                           fill=_c(mix(col, (40, 26, 16), 0.4), 150), width=1)
                d.line([(a[0] + 2, a[1]), (a[0] + 2, b[1])], fill=_c(mix(col, (255, 230, 190), 0.2)),
                       width=2)
                x += w
        else:
            y = min(ys)
            while y < max(ys):
                h = width * self.rng.uniform(0.85, 1.15)
                col = vary(self.rng, color, 9)
                a, b = self.p(min(xs) - 1, y), self.p(max(xs) + 1, y + h)
                d.rectangle([a, b], fill=_c(col), outline=_c(INK) if gaps else None, width=2)
                for _ in range(6):
                    gy = self.rng.uniform(a[1] + 3, b[1] - 3)
                    x0 = self.rng.uniform(a[0], b[0])
                    d.line([(x0, gy), (x0 + self.rng.uniform(15, 60), gy + self.rng.uniform(-1, 1))],
                           fill=_c(mix(col, (40, 26, 16), 0.4), 150), width=1)
                d.line([(a[0], a[1] + 2), (b[0], a[1] + 2)], fill=_c(mix(col, (255, 230, 190), 0.25)),
                       width=2)
                y += h
        lay = self.grain(lay, 0.06, 1.5, 0.05)
        self.put(lay, m)
        self.outline(points, 2.6)

    # --- roofs -------------------------------------------------------------------------------
    def tile_roof(self, eave_l, eave_r, ridge_l, ridge_r, eave_y, ridge_y, kind="slate",
                  moss=0.25, row=2.7, tile=None):
        """A tiled roof slope seen from the front: a trapezoid of overlapping rows."""
        if self.burnt:
            self.burnt = False
            self.tile_roof(eave_l, eave_r, ridge_l, ridge_r, eave_y, ridge_y, kind, 0.0, row, tile)
            self.burnt = True
            self.fallen_in(eave_l, eave_r, ridge_l, ridge_r, eave_y, ridge_y)
            return
        palette = {"slate": SLATE, "clay": CLAY, "shingle": SHINGLE}[kind]
        tile = tile or {"slate": 3.8, "clay": 3.2, "shingle": 2.8}[kind]
        outline = [(ridge_l, ridge_y), (ridge_r, ridge_y), (eave_r, eave_y), (eave_l, eave_y)]
        m = self.mask(outline)
        lay = self.layer()
        d = ImageDraw.Draw(lay)
        d.polygon(self.pts(outline), fill=_c(mix(palette[0], (20, 16, 14), 0.5)))
        rows = max(2, int(round((eave_y - ridge_y) / row)))
        rh = (eave_y - ridge_y) / rows
        mossy = noise(self.w, self.h, 7 * R, self.rng)
        # Upper rows overlap the ones below: paint from the eave up.
        for r in range(rows - 1, -1, -1):
            y1 = ridge_y + (r + 1) * rh
            y0 = y1 - rh * 1.35
            t = (r + 1) / rows
            left = ridge_l + (eave_l - ridge_l) * t - 2
            right = ridge_r + (eave_r - ridge_r) * t + 2
            x = left - self.rng.uniform(0, tile) * (r % 2 == 1)
            while x < right:
                w = tile * self.rng.uniform(0.75, 1.25)
                col = vary(self.rng, self.rng.choice(palette), 14)
                a, b = self.p(x + 0.1, y0), self.p(x + w - 0.1, y1)
                # Shadow the tile throws on the row below.
                d.rectangle([a[0], b[1] - 2, b[0], b[1] + R * 0.6], fill=(20, 16, 14, 110))
                if kind == "clay":
                    chunk(d, self.rng, a, b, col, R * 0.1, R * 0.6, INK, 2)
                    cx = (a[0] + b[0]) / 2
                    d.line([(cx - 2, a[1] + 6), (cx - 2, b[1] - 6)],
                           fill=_c(mix(col, (255, 236, 200), 0.3), 120), width=3)
                else:
                    chunk(d, self.rng, a, (b[0], b[1] + self.rng.uniform(-2, 3)), col,
                          R * 0.25, R * 0.35, INK, 2)
                x += w
        lay = self.grain(lay, 0.10, 1.4, 0.08)
        self.put(lay, m)
        if moss > 0:
            self.moss(outline, mossy, moss)
        self.outline(outline)
        # Dark eave edge.
        self.line([(eave_l, eave_y), (eave_r, eave_y)], INK, 0.45)

    def moss(self, outline, field, amount):
        m = np.asarray(self.mask(outline), dtype=np.float32) / 255.0
        lay = self.layer()
        d = ImageDraw.Draw(lay)
        xs = [p[0] for p in outline]
        ys = [p[1] for p in outline]
        n = int((max(xs) - min(xs)) * (max(ys) - min(ys)) * amount * 0.6)
        for _ in range(n):
            x = self.rng.uniform(min(xs), max(xs))
            y = self.rng.uniform(min(ys), max(ys))
            px, py = self.p(x, y)
            ix, iy = int(min(self.w - 1, max(0, px))), int(min(self.h - 1, max(0, py)))
            if m[iy, ix] < 0.5 or field[iy, ix] < 1.0 - amount * 1.6:
                continue
            r = self.rng.uniform(0.25, 0.7) * R
            col = self.rng.choice(MOSS)
            d.ellipse([px - r, py - r * 0.7, px + r, py + r * 0.7], fill=_c(col, 230))
            d.ellipse([px - r * 0.4, py - r * 0.6, px + r * 0.3, py - r * 0.1],
                      fill=_c(mix(col, (240, 230, 140), 0.4), 220))
        self.put(lay, Image.fromarray((m * 255).astype(np.uint8), "L"))

    def thatch_roof(self, eave_l, eave_r, ridge_l, ridge_r, eave_y, ridge_y, color=THATCH,
                    moss=0.12):
        """Layered straw: courses with ragged lips, a thick rounded eave and a bound ridge."""
        if self.burnt:
            self.burnt = False
            self.thatch_roof(eave_l, eave_r, ridge_l, ridge_r, eave_y, ridge_y,
                             mix(color, (60, 50, 40), 0.55), 0.0)
            self.burnt = True
            self.fallen_in(eave_l, eave_r, ridge_l, ridge_r, eave_y, ridge_y, 0.8)
            return
        outline = [(ridge_l, ridge_y), (ridge_r, ridge_y), (eave_r + 1, eave_y),
                   (eave_l - 1, eave_y)]
        m = self.mask(outline)
        lay = self.layer()
        d = ImageDraw.Draw(lay)
        d.polygon(self.pts(outline), fill=_c(mix(color, (60, 44, 26), 0.25)))
        height = eave_y - ridge_y
        courses = max(3, int(height / 4.2))
        ch = height / courses
        for k in range(courses):
            y0 = ridge_y + k * ch
            y1 = y0 + ch * 1.25
            t = (k + 1) / courses
            left = ridge_l + (eave_l - ridge_l) * t - 1
            right = ridge_r + (eave_r - ridge_r) * t + 1
            base = vary(self.rng, color, 6)
            n = int((right - left) * 7)
            for _ in range(n):
                x = self.rng.uniform(left, right)
                yb = y1 + self.rng.uniform(-0.6, 0.5)
                ln = self.rng.uniform(ch * 0.6, ch * 1.2)
                lean = (x - (left + right) / 2) / max(1.0, right - left) * 0.8
                col = vary(self.rng, base, 22)
                d.line([self.p(x - lean * ln, yb - ln), self.p(x, yb)], fill=_c(col), width=2)
            # The course's ragged lip throws a shadow on the straw below.
            pts = []
            x = left
            while x <= right:
                pts.append(self.p(x, y1 + self.rng.uniform(-0.25, 0.35)))
                x += 0.8
            d.line(pts, fill=_c(mix(color, (40, 28, 16), 0.6), 200), width=3)
        lay = self.grain(lay, 0.10, 2.0, 0.06)
        lay = self.shade(lay, 1.1, 0.92, ridge_y, eave_y)
        self.put(lay, m)
        if moss > 0:
            self.moss(outline, noise(self.w, self.h, 9 * R, self.rng), moss)
        # Thick rounded eave and the bound ridge roll.
        self._straw_band(eave_l - 1.5, eave_r + 1.5, eave_y - 1.8, eave_y + 1.0, color, True)
        self._straw_band(ridge_l - 1.0, ridge_r + 1.0, ridge_y - 2.0, ridge_y + 1.2,
                         mix(color, (120, 90, 50), 0.25), False)
        for i in range(int((ridge_r - ridge_l) / 5)):
            x = ridge_l + 2.5 + i * 5 + self.rng.uniform(-0.4, 0.4)
            self.line([(x - 1.2, ridge_y - 1.6), (x + 1.2, ridge_y + 0.9)],
                      mix(color, (60, 40, 22), 0.6), 0.35)
            self.line([(x + 1.2, ridge_y - 1.6), (x - 1.2, ridge_y + 0.9)],
                      mix(color, (60, 40, 22), 0.6), 0.35)
        self.outline(outline)

    def fallen_in(self, eave_l, eave_r, ridge_l, ridge_r, eave_y, ridge_y, reach=0.65):
        """Burns a ragged hole through a roof: the charred rafters stand over the dark inside,
        embers glow along the broken edge. The first hole is where the fire is drawn."""
        h = eave_y - ridge_y
        cx = (ridge_l + ridge_r) / 2 + self.rng.uniform(-4, 4)
        half = (ridge_r - ridge_l) / 2 * reach + 4
        cy = ridge_y + h * 0.3
        bottom = ridge_y + h * self.rng.uniform(0.55, 0.72)
        # A ragged hole: round its middle, torn at the edge, open along the ridge.
        pts = []
        steps = 26
        for k in range(steps + 1):
            a = math.pi * k / steps
            rx = half * self.rng.uniform(0.75, 1.0)
            ry = (bottom - cy) * self.rng.uniform(0.7, 1.05)
            pts.append((cx - math.cos(a) * rx, cy + math.sin(a) * ry))
        pts = [(cx + half * 0.9, ridge_y - 0.8)] + pts[::-1] + [(cx - half * 0.9, ridge_y - 0.8)]
        pts = [(x, max(ridge_y - 0.8, y)) for x, y in pts]
        self.poly(pts, (30, 22, 18), ink=(20, 14, 10), width=3)
        # Charred edge and embers along it.
        lay = self.layer()
        d = ImageDraw.Draw(lay)
        q = self.pts(pts)
        d.line(q, fill=(16, 12, 10, 230), width=int(R * 1.1), joint="curve")
        for x, y in pts[2:-2]:
            if self.rng.random() < 0.45:
                px, py = self.p(x, y)
                r = self.rng.uniform(0.3, 0.6) * R
                d.ellipse([px - r, py - r, px + r, py + r], fill=(240, 120, 40, 210))
        self.put(lay.filter(ImageFilter.GaussianBlur(1.5)))
        # Rafters left standing, and the ridge beam.
        x = cx - half + 2.5
        while x < cx + half - 1:
            if self.rng.random() < 0.7:
                drop = self.rng.uniform(0.6, 1.1) * (bottom - ridge_y + 2)
                lean = (x - cx) / half * 2.5
                self.beam((x, ridge_y), (x + lean + self.rng.uniform(-0.8, 0.8), ridge_y + drop),
                          1.2, (50, 34, 24))
            x += self.rng.uniform(3.2, 4.6)
        self.beam((cx - half - 1, ridge_y + 0.2), (cx + half + 1, ridge_y + 0.6), 1.6, (58, 40, 28))
        if self.fire is None:
            self.fire = (round(cx, 1), round(ridge_y + h * 0.35, 1))

    def plume(self, cx, y, w):
        """A smoke stain licking up the wall from an opening that burned."""
        lay = self.layer()
        d = ImageDraw.Draw(lay)
        for k in range(6):
            t = k / 5
            px, py = self.p(cx + self.rng.uniform(-0.6, 0.6), y - t * w * 1.4)
            r = (w * 0.55 + t * w * 0.3) * R
            d.ellipse([px - r, py - r * 0.7, px + r, py + r * 0.7], fill=(18, 14, 12, int(120 * (1 - t))))
        self.put(lay.filter(ImageFilter.GaussianBlur(R * 1.2)))

    def soot(self):
        """Blackens the painted body: smoke stains rising, soot in blotches."""
        arr = np.asarray(self.img, dtype=np.float32).copy()
        n = noise(self.w, self.h, 4 * R, self.rng)
        ys = np.linspace(0.0, 1.0, self.h)[:, None]
        k = 0.2 + 0.34 * n + 0.12 * ys
        arr[..., :3] *= np.clip(k, 0.16, 0.7)[..., None]
        arr[..., 0] *= 1.04
        self.img = Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), "RGBA")

    def _straw_band(self, x0, x1, y0, y1, color, eave):
        lay = self.layer()
        d = ImageDraw.Draw(lay)
        a, b = self.p(x0, y0), self.p(x1, y1)
        d.rounded_rectangle([a, b], (b[1] - a[1]) / 2, fill=_c(color), outline=_c(INK), width=3)
        for _ in range(int((x1 - x0) * 9)):
            x = self.rng.uniform(x0 + 0.6, x1 - 0.6)
            yb = y1 - 0.3 + (self.rng.uniform(0, 0.5) if eave else 0)
            ln = self.rng.uniform(1.0, (y1 - y0) * 0.9)
            col = vary(self.rng, color, 24)
            d.line([self.p(x + self.rng.uniform(-0.3, 0.3), yb - ln), self.p(x, yb)],
                   fill=_c(col), width=2)
        lay = self.shade(lay, 1.15, 0.78, y0, y1)
        self.put(lay)

    def gable(self, x0, x1, base_y, apex_y, fill="plaster"):
        """A front gable triangle (plaster with a king post, or boards)."""
        tri = [(x0, base_y), ((x0 + x1) / 2, apex_y), (x1, base_y)]
        if fill == "boards":
            self.planks(tri, True, 2.4, WOOD_PALE)
        elif fill == "stone":
            self.stone_wall(tri, 2.8, (3.5, 6.0), STONE_GREY, True)
        else:
            self.plaster(tri)
            mid = (x0 + x1) / 2
            self.post(mid, apex_y + 1.5, base_y, 1.6, WOOD_DARK)
            self.beam((mid, base_y - 1.0), (x0 + (mid - x0) * 0.35, base_y - (base_y - apex_y) * 0.32),
                      1.3, WOOD_DARK)
            self.beam((mid, base_y - 1.0), (x1 - (x1 - mid) * 0.35, base_y - (base_y - apex_y) * 0.32),
                      1.3, WOOD_DARK)

    def barge(self, x0, x1, base_y, apex_y, kind="slate"):
        """Verge boards / tile edges framing a front gable roof."""
        mid = (x0 + x1) / 2
        col = {"slate": SLATE[0], "clay": CLAY[0], "shingle": SHINGLE[0]}.get(kind, WOOD_DARK)
        for sx in (x0, x1):
            self.beam((sx - (1.5 if sx < mid else -1.5), base_y + 0.6), (mid, apex_y - 1.4), 2.4, col)

    def eave_shadow(self, x0, x1, y, depth=2.6, strength=110):
        """The dark band the roof throws on the wall under the eave."""
        lay = self.layer()
        d = ImageDraw.Draw(lay)
        a = self.p(x0, y)
        steps = int(depth * R)
        for i in range(steps):
            alpha = int(strength * (1 - i / steps) ** 1.4)
            d.line([(a[0], a[1] + i), (self.p(x1, y)[0], a[1] + i)], fill=(30, 20, 14, alpha))
        self.put(lay)

    # --- openings ------------------------------------------------------------------------------
    def window(self, cx, cy, w=6.0, h=6.0, shutters=True, box=False, lit=False, frame=WOOD,
               arch=False, sill_stone=False):
        x0, x1, y0, y1 = cx - w / 2, cx + w / 2, cy - h / 2, cy + h / 2
        if self.burnt:
            shutters = self.rng.random() < 0.3
        if shutters:
            sc = self.rng.choice(SHUTTER)
            for sx in (x0 - w * 0.5 - 0.4, x1 + 0.4):
                self.rect(sx, y0 - 0.2, sx + w * 0.5, y1 + 0.2, sc, radius=0.3)
                for k in range(1, 3):
                    xx = sx + w * 0.5 * k / 3
                    self.line([(xx, y0 + 0.4), (xx, y1 - 0.4)], mix(sc, (30, 30, 20), 0.4), 0.22)
                self.line([(sx + 0.3, y0 + h * 0.3), (sx + w * 0.5 - 0.3, y0 + h * 0.3)],
                          mix(sc, (30, 30, 20), 0.5), 0.3)
                self.line([(sx + 0.3, y1 - h * 0.3), (sx + w * 0.5 - 0.3, y1 - h * 0.3)],
                          mix(sc, (30, 30, 20), 0.5), 0.3)
        self.rect(x0 - 0.9, y0 - 0.9, x1 + 0.9, y1 + 0.9, frame, radius=0.2)
        if self.burnt:
            lit = False
        glass = (236, 170, 84) if lit else GLASS
        if self.burnt:
            glass = (24, 18, 16)
            box = False
            self.plume(cx, y0, w)
        self.rect(x0, y0, x1, y1, glass, width=2)
        lay = self.layer()
        d = ImageDraw.Draw(lay)
        lead = (210, 150, 80, 230) if lit else (150, 160, 166, 200)
        if self.burnt:
            lead = (0, 0, 0, 0)
        step = 1.5
        k = -h
        while k < w + h:
            d.line([self.p(x0 + k, y0), self.p(x0 + k + h, y1)], fill=lead, width=1)
            d.line([self.p(x0 + k + h, y0), self.p(x0 + k, y1)], fill=lead, width=1)
            k += step
        if not lit:
            d.polygon([self.p(x0, y0), self.p(x0 + w * 0.5, y0), self.p(x0, y0 + h * 0.6)],
                      fill=(200, 215, 225, 50))
        self.put(lay, self.mask(self.rect_pts(x0, y0, x1, y1)))
        self.line([(cx, y0), (cx, y1)], frame, 0.6)
        self.line([(x0, cy), (x1, cy)], frame, 0.45)
        self.rect(x0, y0, x1, y1, (0, 0, 0, 0), width=2)
        sill = (176, 160, 130) if sill_stone else WOOD_PALE
        self.rect(x0 - 1.6, y1 + 0.6, x1 + 1.6, y1 + 1.7, sill, radius=0.2)
        self.rect(x0 - 1.4, y0 - 2.0, x1 + 1.4, y0 - 0.8, WOOD_DARK if not sill_stone else (166, 150, 120),
                  radius=0.2)
        if box:
            self.flower_box(cx, y1 + 1.7, w + 1.5)

    def flower_box(self, cx, y, w):
        self.rect(cx - w / 2, y, cx + w / 2, y + 1.7, WOOD_DARK, radius=0.2)
        lay = self.layer()
        d = ImageDraw.Draw(lay)
        for _ in range(int(w * 4)):
            x = self.rng.uniform(cx - w / 2 + 0.3, cx + w / 2 - 0.3)
            yy = y - self.rng.uniform(-0.2, 1.4)
            r = self.rng.uniform(0.35, 0.65) * R
            px, py = self.p(x, yy)
            d.ellipse([px - r, py - r, px + r, py + r], fill=_c(self.rng.choice(MOSS)),
                      outline=_c(INK, 120))
        for _ in range(int(w * 1.6)):
            x = self.rng.uniform(cx - w / 2 + 0.5, cx + w / 2 - 0.5)
            yy = y - self.rng.uniform(0.6, 1.8)
            px, py = self.p(x, yy)
            r = 0.4 * R
            col = self.rng.choice([(236, 190, 60), (220, 120, 60), (230, 220, 200), (200, 80, 90)])
            d.ellipse([px - r, py - r, px + r, py + r], fill=_c(col), outline=_c(INK, 160))
        self.put(lay)

    def door(self, cx, bottom, w=6.5, h=10.0, arch=False, color=WOOD, frame="wood", open_=False):
        x0, x1, y0 = cx - w / 2, cx + w / 2, bottom - h
        if frame == "stone":
            for sx in (x0 - 1.8, x1):
                y = bottom
                i = 0
                while y > y0 + 0.2:
                    hh = 2.4
                    ww = 1.8 if i % 2 == 0 else 1.4
                    xx = sx if sx < cx else sx
                    self.rect(xx, y - hh, xx + ww, y, vary(self.rng, (176, 158, 126), 8), radius=0.3)
                    y -= hh
                    i += 1
            self.rect(x0 - 2.2, y0 - 2.2, x1 + 2.2, y0, (172, 154, 122), radius=0.3)
        else:
            self.post(x0 - 0.8, y0 - 1.5, bottom, 1.6, WOOD_DARK)
            self.post(x1 + 0.8, y0 - 1.5, bottom, 1.6, WOOD_DARK)
            self.beam((x0 - 2.2, y0 - 0.8), (x1 + 2.2, y0 - 0.8), 1.7, WOOD_DARK)
        if open_:
            self.rect(x0, y0, x1, bottom, (34, 24, 18))
            self.ellipse(cx, bottom - 1.4, w * 0.3, 0.6, (90, 64, 36), None)
            return
        shape = self.rect_pts(x0, y0, x1, bottom)
        self.planks(shape, True, w / 3.0, color)
        for yy in (y0 + h * 0.22, bottom - h * 0.22):
            self.rect(x0 + 0.2, yy - 0.35, x0 + w * 0.7, yy + 0.35, IRON, width=1.5)
            self.ellipse(x0 + w * 0.7, yy, 0.45, 0.45, IRON, width=1.5)
        self.ellipse(x1 - 1.4, bottom - h * 0.5, 0.75, 0.75, None, IRON, 2.4)
        self.rect(x0 - 1.0, bottom - 0.2, x1 + 1.0, bottom + 0.8, (168, 152, 124), radius=0.2)

    def chimney(self, cx, base, top, w=5.0, palette=STONE):
        w = max(w, 6.0)
        x0, x1 = cx - w / 2, cx + w / 2
        self.stone_wall(self.rect_pts(x0, top, x1, base), 2.2, (3.4, 4.8), palette)
        self.rect(x0 - 0.8, top - 1.4, x1 + 0.8, top, vary(self.rng, (170, 152, 122), 6), radius=0.3)
        self.rect(cx - w * 0.28, top - 1.4, cx + w * 0.28, top - 0.6, (40, 30, 26), width=1.5)
        # Soot on the cap.
        self.ellipse(cx, top - 1.3, w * 0.35, 0.4, (40, 34, 30, 140), None)
        return (cx, top - 1.4)

    # --- props -------------------------------------------------------------------------------
    def barrel(self, cx, bottom, r=2.6, h=5.2, color=WOOD_PALE):
        x0, x1 = cx - r, cx + r
        lay = self.layer()
        d = ImageDraw.Draw(lay)
        body = [self.p(x0 + 0.3, bottom - h), self.p(x1 - 0.3, bottom - h), self.p(x1, bottom - h / 2),
                self.p(x1 - 0.3, bottom), self.p(x0 + 0.3, bottom), self.p(x0, bottom - h / 2)]
        d.polygon(body, fill=_c(color))
        for k in range(1, 5):
            x = x0 + 2 * r * k / 5
            d.line([self.p(x, bottom - h + 0.2), self.p(x, bottom - 0.2)],
                   fill=_c(mix(color, (40, 26, 16), 0.45)), width=2)
        d.line(body + [body[0]], fill=_c(INK), width=3)
        self.put(self.shade(lay, 1.1, 0.8, bottom - h, bottom))
        for yy in (bottom - h * 0.8, bottom - h * 0.2):
            self.line([(x0 + 0.1, yy), (x1 - 0.1, yy)], IRON, 0.45)
        self.ellipse(cx, bottom - h, r - 0.3, 0.55, mix(color, (40, 26, 16), 0.3), INK, 2)

    def logs(self, x0, x1, bottom, rows=3, r=0.95):
        """A stack of split firewood seen end-on."""
        y = bottom - r
        for row in range(rows):
            x = x0 + r + (row % 2) * r * 0.9
            while x < x1 - r * 0.6:
                col = vary(self.rng, (196, 156, 100), 14)
                self.ellipse(x, y, r, r * 0.92, (110, 74, 44), width=2)
                self.ellipse(x, y, r * 0.72, r * 0.66, col, None)
                self.ellipse(x - r * 0.1, y - r * 0.1, r * 0.28, r * 0.24,
                             mix(col, (120, 80, 40), 0.4), None)
                x += r * 1.85
            y -= r * 1.7
        self.rect(x0 - 0.3, bottom - 0.2, x1 + 0.3, bottom + 0.6, WOOD_DARK, width=1.5)

    def sack(self, cx, bottom, w=3.2, h=3.4, color=(206, 184, 140)):
        pts = [(cx - w / 2, bottom), (cx - w / 2 - 0.3, bottom - h * 0.55), (cx - w * 0.3, bottom - h),
               (cx, bottom - h - 0.5), (cx + w * 0.3, bottom - h), (cx + w / 2 + 0.3, bottom - h * 0.55),
               (cx + w / 2, bottom)]
        lay = self.poly(pts, vary(self.rng, color, 8), lay=self.layer())
        self.put(self.shade(self.grain(lay, 0.06, 0.8), 1.1, 0.8, bottom - h, bottom))
        self.line([(cx - w * 0.25, bottom - h * 0.8), (cx + w * 0.25, bottom - h * 0.8)], INK, 0.25)

    def basket(self, cx, bottom, w=3.0, h=2.2, fill=None):
        pts = [(cx - w / 2, bottom - h), (cx + w / 2, bottom - h), (cx + w * 0.38, bottom),
               (cx - w * 0.38, bottom)]
        lay = self.poly(pts, (164, 120, 66), lay=self.layer())
        d = ImageDraw.Draw(lay)
        for k in range(1, 4):
            yy = bottom - h * k / 4
            d.line([self.p(cx - w / 2 + 0.2, yy), self.p(cx + w / 2 - 0.2, yy)],
                   fill=_c((110, 76, 40)), width=2)
        self.put(lay)
        if fill:
            for _ in range(5):
                self.ellipse(cx + self.rng.uniform(-w * 0.32, w * 0.32), bottom - h - 0.2,
                             0.65, 0.55, vary(self.rng, fill, 14), width=1.6)

    def hay(self, x0, x1, bottom, top, color=(206, 176, 92)):
        pts = [(x0, bottom), (x0 + 0.6, top + 1.2), ((x0 + x1) / 2, top), (x1 - 0.6, top + 1.2),
               (x1, bottom)]
        lay = self.poly(pts, color, lay=self.layer())
        d = ImageDraw.Draw(lay)
        for _ in range(int((x1 - x0) * (bottom - top) * 2)):
            x = self.rng.uniform(x0 + 0.4, x1 - 0.4)
            y = self.rng.uniform(top + 0.6, bottom - 0.2)
            col = vary(self.rng, color, 26)
            d.line([self.p(x, y), self.p(x + self.rng.uniform(-0.8, 0.8), y - self.rng.uniform(0.6, 1.4))],
                   fill=_c(col), width=2)
        self.put(self.shade(lay, 1.1, 0.8, top, bottom), self.mask(pts))
        self.outline(pts, 2.4)

    def vine(self, x, bottom, top, spread=3.0):
        """A climbing plant up a wall corner: a twisting stem and leaf clusters."""
        stem = []
        y = bottom
        while y > top:
            stem.append((x + math.sin(y * 0.7) * 0.6, y))
            y -= 0.8
        self.line(stem, (84, 70, 40), 0.35)
        lay = self.layer()
        d = ImageDraw.Draw(lay)
        for sx, sy in stem[::2]:
            for _ in range(3):
                lx = sx + self.rng.uniform(-spread, spread) * (1 - (bottom - sy) / max(1, bottom - top) * 0.4)
                ly = sy + self.rng.uniform(-1.0, 1.0)
                r = self.rng.uniform(0.5, 0.9) * R
                px, py = self.p(lx, ly)
                col = self.rng.choice(MOSS)
                d.ellipse([px - r, py - r * 0.8, px + r, py + r * 0.8], fill=_c(col),
                          outline=_c(INK, 150), width=1)
                d.ellipse([px - r * 0.5, py - r * 0.6, px + r * 0.2, py - r * 0.1],
                          fill=_c(mix(col, (240, 236, 150), 0.45)))
        self.put(lay)

    def bush(self, cx, bottom, w=6.0, h=4.0, flowers=0):
        lay = self.layer()
        d = ImageDraw.Draw(lay)
        for _ in range(int(w * h * 1.4)):
            x = cx + self.rng.uniform(-w / 2, w / 2)
            y = bottom - self.rng.uniform(0, h) * (1 - abs(x - cx) / w)
            r = self.rng.uniform(0.6, 1.1) * R
            px, py = self.p(x, y)
            col = mix(self.rng.choice([(92, 112, 50), (110, 128, 56), (80, 100, 44)]), (0, 0, 0),
                      0.25 * (y - bottom + h) / h)
            d.ellipse([px - r, py - r * 0.8, px + r, py + r * 0.8], fill=_c(col), outline=_c(INK, 140),
                      width=1)
        for _ in range(flowers):
            x = cx + self.rng.uniform(-w / 2 + 0.6, w / 2 - 0.6)
            y = bottom - self.rng.uniform(0.5, h * 0.8)
            px, py = self.p(x, y)
            col = self.rng.choice([(236, 200, 70), (230, 230, 210), (210, 110, 140)])
            d.ellipse([px - 3, py - 3, px + 3, py + 3], fill=_c(col))
        self.put(lay)

    def anvil(self, cx, bottom, k=1.4):
        """An anvil on its stump: horn to the west, heel to the east."""
        self.rect(cx - 2.2 * k, bottom - 3.4 * k, cx + 2.2 * k, bottom, (124, 86, 52), radius=0.6)
        for j in range(3):
            x = cx - 1.4 * k + j * 1.4 * k
            self.line([(x, bottom - 3.0 * k), (x + 0.2, bottom - 0.4)], (90, 60, 36), 0.18)
        self.ellipse(cx, bottom - 3.4 * k, 2.2 * k, 0.7 * k, (170, 126, 80))
        top = bottom - 3.6 * k
        self.poly([(cx - 1.0 * k, top + 0.2), (cx + 1.0 * k, top + 0.2), (cx + 1.3 * k, top - 1.0 * k),
                   (cx + 2.6 * k, top - 1.3 * k), (cx + 2.6 * k, top - 2.5 * k),
                   (cx - 2.0 * k, top - 2.5 * k), (cx - 4.4 * k, top - 2.2 * k),
                   (cx - 2.4 * k, top - 1.4 * k), (cx - 1.3 * k, top - 1.0 * k)], (70, 72, 80))
        self.line([(cx - 3.8 * k, top - 2.25 * k), (cx + 2.4 * k, top - 2.25 * k)], (170, 174, 182), 0.3)
        self.line([(cx + 1.6 * k, top - 1.4 * k), (cx + 2.4 * k, top - 1.4 * k)], (40, 40, 44), 0.25)

    def glow(self, cx, cy, r, color=(255, 150, 60), alpha=120):
        """Warm light spilling round a fire (soft, additive-looking)."""
        lay = self.layer()
        px, py = self.p(cx, cy)
        ImageDraw.Draw(lay).ellipse([px - r * R, py - r * R * 0.8, px + r * R, py + r * R * 0.8],
                                    fill=_c(color, alpha))
        self.put(lay.filter(ImageFilter.GaussianBlur(r * R * 0.45)))

    def tools_rack(self, x, top, n=3):
        for k in range(n):
            xx = x + k * 1.4
            self.line([(xx, top), (xx, top + 4.5 + (k % 2))], IRON, 0.35)
            self.ellipse(xx, top + 4.8 + (k % 2), 0.5, 0.6, None, IRON, 2)
        self.line([(x - 0.8, top), (x + n * 1.4 - 0.6, top)], WOOD_DARK, 0.5)

    def sign(self, x, y, w=5.0, h=3.6, emblem="tankard"):
        """A hanging sign on a bracket."""
        self.beam((x - 1.0, y), (x + w + 1.0, y), 0.9, WOOD_DARK)
        self.beam((x - 1.0, y + 2.4), (x + 2.0, y), 0.6, WOOD_DARK)
        self.line([(x + 0.6, y), (x + 0.6, y + 1.2)], IRON, 0.25)
        self.line([(x + w - 0.6, y), (x + w - 0.6, y + 1.2)], IRON, 0.25)
        self.rect(x, y + 1.2, x + w, y + 1.2 + h, (150, 104, 60), radius=0.3)
        cx, cy = x + w / 2, y + 1.2 + h / 2
        if emblem == "tankard":
            self.rect(cx - 1.0, cy - 1.1, cx + 0.8, cy + 1.2, (214, 190, 120), width=1.5)
            self.ellipse(cx + 1.1, cy, 0.6, 0.7, None, (214, 190, 120), 3)
            self.ellipse(cx - 0.1, cy - 1.2, 1.1, 0.45, (240, 236, 220), None)
        elif emblem == "loaf":
            self.ellipse(cx, cy + 0.2, 1.7, 1.0, (210, 150, 70), width=1.5)
            for k in (-0.8, 0, 0.8):
                self.line([(cx + k - 0.3, cy - 0.3), (cx + k + 0.3, cy + 0.6)], (120, 76, 34), 0.2)
        elif emblem == "pot":
            self.poly([(cx - 0.8, cy - 1.2), (cx + 0.8, cy - 1.2), (cx + 1.4, cy), (cx + 0.9, cy + 1.3),
                       (cx - 0.9, cy + 1.3), (cx - 1.4, cy)], (190, 104, 60), width=1.5)
        elif emblem == "cloth":
            for k, col in enumerate([(170, 50, 46), (60, 80, 150), (214, 176, 60)]):
                self.rect(cx - 1.6 + k * 1.1, cy - 1.2, cx - 0.7 + k * 1.1, cy + 1.2, col, width=1.2)
        elif emblem == "saw":
            self.poly([(cx - 1.8, cy - 0.4), (cx + 1.8, cy - 0.4), (cx + 1.8, cy + 0.4), (cx - 1.8, cy + 0.8)],
                      (170, 170, 176), width=1.5)
            self.rect(cx + 1.6, cy - 0.8, cx + 2.2, cy + 0.6, WOOD_DARK, width=1.2)

    def bench(self, x0, x1, bottom):
        self.rect(x0, bottom - 2.2, x1, bottom - 1.6, WOOD_PALE, width=1.8)
        for x in (x0 + 0.6, x1 - 1.0):
            self.rect(x, bottom - 1.6, x + 0.5, bottom, WOOD_DARK, width=1.5)

    def washing(self, x0, x1, top, bottom):
        self.post(x0, top - 0.6, bottom, 0.8, WOOD_DARK)
        self.post(x1, top - 0.6, bottom, 0.8, WOOD_DARK)
        mid = (x0 + x1) / 2
        self.line([(x0, top), (mid, top + 0.7), (x1, top)], (200, 190, 170), 0.15)
        span = x1 - x0
        for k, col in enumerate([(234, 228, 210), (180, 90, 70), (200, 196, 176)]):
            cx = x0 + span * (0.22 + 0.28 * k)
            sag = top + 0.7 * (1 - abs(cx - mid) / (span / 2))
            self.rect(cx - 1.2, sag, cx + 1.2, sag + 3.4 - k * 0.5, col, width=1.6)

    def lantern(self, x, y, lit=True):
        self.line([(x, y - 1.2), (x, y)], IRON, 0.2)
        self.rect(x - 0.7, y, x + 0.7, y + 1.6, (250, 200, 110) if lit else (80, 80, 80), width=1.5)
        self.rect(x - 0.9, y - 0.2, x + 0.9, y + 0.2, IRON, width=1)

    def wheel(self, cx, cy, r=3.0):
        self.ellipse(cx, cy, r, r, None, WOOD_DARK, int(0.7 * R))
        self.ellipse(cx, cy, r, r, None, INK, 2)
        for k in range(6):
            a = k * math.pi / 3
            self.line([(cx, cy), (cx + math.cos(a) * r, cy + math.sin(a) * r)], WOOD, 0.35)
        self.ellipse(cx, cy, 0.6, 0.6, IRON, width=1.5)

    def pot(self, cx, bottom, h=2.4, color=(184, 110, 70)):
        w = h * 0.8
        self.poly([(cx - w * 0.35, bottom - h), (cx + w * 0.35, bottom - h), (cx + w * 0.6, bottom - h * 0.45),
                   (cx + w * 0.35, bottom), (cx - w * 0.35, bottom), (cx - w * 0.6, bottom - h * 0.45)],
                  vary(self.rng, color, 12), width=1.8)
        self.line([(cx - w * 0.3, bottom - h * 0.8), (cx - w * 0.45, bottom - h * 0.4)],
                  mix(color, (255, 230, 200), 0.4), 0.2)

    def worn_ground(self, x0, x1, y0, y1, color=(112, 96, 70), alpha=110):
        """A soft packed-earth patch in front of a door or a workplace (on the ground layer)."""
        lay = self.layer()
        d = ImageDraw.Draw(lay)
        cx, cy = (x0 + x1) / 2, (y0 + y1) / 2
        for _ in range(60):
            x = self.rng.uniform(x0, x1)
            y = self.rng.uniform(y0, y1)
            fall = 1 - min(1, math.hypot((x - cx) / ((x1 - x0) / 2), (y - cy) / ((y1 - y0) / 2)))
            r = self.rng.uniform(1.0, 2.6) * R
            px, py = self.p(x, y)
            d.ellipse([px - r, py - r * 0.6, px + r, py + r * 0.6],
                      fill=_c(vary(self.rng, color, 10), int(alpha * (0.4 + 0.6 * fall))))
        lay = lay.filter(ImageFilter.GaussianBlur(R * 0.6))
        for _ in range(int((x1 - x0) * 0.8)):
            x, y = self.rng.uniform(x0, x1), self.rng.uniform(y0, y1)
            px, py = self.p(x, y)
            r = self.rng.uniform(0.2, 0.45) * R
            ImageDraw.Draw(lay).ellipse([px - r, py - r * 0.7, px + r, py + r * 0.7],
                                        fill=_c(vary(self.rng, (150, 140, 120), 14), 200))
        self.put(lay, target=self.ground)

    # --- finishing -----------------------------------------------------------------------------
    def finish(self, base_y=0.0, reach=0.38, lift=0.30):
        """Composites ground, cast shadow and building; returns (image at OUT px, body box).

        The cast shadow is the building's silhouette laid on the ground towards the back right
        (light from the west and the front), blurred; the box is the body's opaque bounds in
        field px from the foot."""
        if self.burnt:
            self.soot()
        self.img = grade(self.img)
        body = self.img
        a = np.asarray(body.getchannel("A"), dtype=np.float32) / 255.0
        by = self.p(0, base_y)[1]
        sh = np.zeros_like(a)
        ys, xs = np.nonzero(a > 0.5)
        if len(ys):
            hgt = np.maximum(0.0, by - ys)
            nx = (xs + hgt * reach).astype(int)
            ny = (by - hgt * lift).astype(int)
            ok = (nx >= 0) & (nx < self.w) & (ny >= 0) & (ny < self.h)
            sh[ny[ok], nx[ok]] = 1.0
        shim = Image.fromarray((sh * 255).astype(np.uint8), "L").filter(ImageFilter.MaxFilter(5))
        shim = shim.filter(ImageFilter.GaussianBlur(R * 1.2))
        shadow = Image.new("RGBA", body.size, (26, 22, 18, 0))
        shadow.putalpha(shimp(shim, 0.42))
        # Contact shadow along the base.
        contact = self.layer()
        d = ImageDraw.Draw(contact)
        cols = np.nonzero(a.max(axis=0) > 0.5)[0]
        if len(cols):
            d.rectangle([cols.min() + R, by - R * 0.6, cols.max() - R, by + R * 0.9], fill=(24, 18, 14, 120))
        contact = contact.filter(ImageFilter.GaussianBlur(R * 0.7))
        # The silhouette's own dark outline, as round the courtyard buildings.
        solid = Image.fromarray(((a > 0.4) * 255).astype(np.uint8), "L")
        ring = np.asarray(solid.filter(ImageFilter.MaxFilter(5)), dtype=np.float32) / 255.0
        ring = np.clip(ring - a, 0, 1)
        rim = Image.new("RGBA", body.size, RIM)
        rim.putalpha(Image.fromarray((ring * RIM[3]).astype(np.uint8), "L"))
        body = body.copy()
        body.alpha_composite(rim)
        out = Image.new("RGBA", body.size, (0, 0, 0, 0))
        out.alpha_composite(self.ground)
        out.alpha_composite(shadow)
        out.alpha_composite(contact)
        out.alpha_composite(body)
        small = out.resize((self.w * OUT // R, self.h * OUT // R), Image.LANCZOS)
        rows = np.nonzero(a.max(axis=1) > 0.72)[0]
        box = None
        if len(cols) and len(rows):
            box = [cols.min() / R + self.x0, rows.min() / R + self.y0,
                   (cols.max() - cols.min()) / R, (rows.max() - rows.min()) / R]
        return small, box


# Field grade: the houses stand in the meadow, not on a poster. Measured against the battle
# frame (meadow mean sat ~0.55, lum ~0.45, std ~0.05; the keep sat ~0.39, std ~0.14), the
# painted houses read as stickers at sat ~0.50 and blacks near 0.05. The grade keeps hue
# (slate stays blue-grey, clay stays red) but takes the colour down, lifts the darkest ink
# into warm brown, softens the plaster's white and lets a little of the meadow's olive light
# bounce into every surface, so roofs and walls sit in the same air as the ground.
GRADE_COLOR = 0.68  # saturation kept
GRADE_FLOOR = 0.085  # darkest value after the grade (0..1)
GRADE_CEIL = 0.86  # brightest value after the grade
GRADE_AIR = (122, 116, 76)  # meadow bounce light
GRADE_AIR_SHARE = 0.10
RIM = (54, 42, 32, 170)  # silhouette outline: warm and part transparent, not a black cut-out


def grade(img):
    """Tones a painted RGBA elevation into the battle frame (see GRADE_*)."""
    alpha = img.getchannel("A")
    rgb = ImageEnhance.Color(img.convert("RGB")).enhance(GRADE_COLOR)
    arr = np.asarray(rgb, dtype=np.float32) / 255.0
    arr = GRADE_FLOOR + arr * (GRADE_CEIL - GRADE_FLOOR)
    air = np.array(GRADE_AIR, dtype=np.float32) / 255.0
    arr = arr * (1.0 - GRADE_AIR_SHARE) + air * GRADE_AIR_SHARE
    out = Image.fromarray(np.clip(arr * 255.0 + 0.5, 0, 255).astype(np.uint8), "RGB").convert("RGBA")
    out.putalpha(alpha)
    return out


def shimp(mask, strength):
    arr = np.asarray(mask, dtype=np.float32) * strength
    return Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), "L")
