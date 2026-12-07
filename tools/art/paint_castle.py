"""Paints the castle towers of the nine campaign acts (assets/art/fortress/castle/).

The keep's ring is a rectangle in the simulation; on screen it read as a box. Every act now
dresses the ring in its own way: towers at the four corners (round drums, square keeps,
octagons, artillery bastions with a sentry turret) and flanking towers along the side and rear
curtains, each with its own stone, roof and top (conical, pyramid, spire, crenellated platform,
timber hoarding). The towers are drawn by the view only: walls, gates and every rule of the
siege stay as they were.

The towers are solids seen through the battle projection (BattleSpace: a ground point (x, y)
at height z lands on screen at (x, 0.66 y - 0.75 z)). Each face is cut from an unrolled strip
of the paint kit's coursed stone or tiles (tools/art/paint_kit.py), warped onto the face and lit
from the west and the front, so the masonry follows the curve of a drum and the tiles run round
a cone. Faces turned from the camera are dropped and the rest are painted back to front.

Writes castle_<act>.png (one atlas row per act: corners NE, NW, SW, SE, flanks N, S, W) and
castles.json (cell rectangles, foot pivots, finial points and the act's placement rules).

    python3 tools/art/paint_castle.py [--only=1,5] [--preview=path.png]
"""

import json
import math
import os
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import paint_kit as K  # noqa: E402
from paint_kit import INK, Canvas, mix, vary  # noqa: E402

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
OUT_DIR = os.path.join(ROOT, "assets", "art", "fortress", "castle")
R = K.R
SCALE = 2  # output px per screen px (as the ramparts atlas)
DEPTH, HEIGHT = 0.66, 0.75
VIEW = np.array([0.0, DEPTH, HEIGHT]) / math.hypot(DEPTH, HEIGHT)
LIGHT = np.array([-0.62, 0.38, 0.69])
LIGHT /= np.linalg.norm(LIGHT)

# Stone of the nine acts (lit tone groups), roughly from warm limestone to dark basalt.
STONES = {
    "limestone": [(176, 156, 122), (160, 140, 108), (186, 166, 130), (150, 132, 104)],
    "grey": [(150, 146, 136), (136, 132, 124), (162, 156, 144), (124, 120, 114)],
    "ochre": [(178, 146, 102), (164, 132, 92), (188, 156, 110), (152, 124, 88)],
    "chalk": [(206, 200, 184), (192, 186, 170), (214, 208, 194), (180, 174, 160)],
    "basalt": [(104, 100, 98), (92, 90, 90), (116, 110, 106), (84, 82, 84)],
    "green": [(132, 136, 116), (120, 124, 106), (144, 146, 124), (110, 114, 100)],
    "brick": [(162, 96, 70), (148, 86, 62), (172, 106, 76), (138, 82, 60)],
    "sand": [(196, 176, 140), (182, 162, 128), (204, 186, 150), (170, 152, 120)],
    "frost": [(170, 172, 176), (156, 158, 164), (182, 184, 188), (146, 148, 154)],
}

# The acts' castles. corner/flank: shape, radius (ground px), body height, top. sides/rear:
# flanking towers on each side curtain and on the rear curtain (between its gates). Since
# 0.26.0 the side curtains carry none: a flanking drum stood on the north and south walks like
# a barrel pasted over the masonry (a playtest); the rear has bastions in every act.
DESIGNS = {
    1: dict(name="Border keep", stone="limestone",
            corner=dict(shape="round", r=48, h=124, top="cone", roof="slate"),
            flank=dict(shape="d", r=30, h=104, top="crenel"), sides=0, rear=2),
    2: dict(name="Imperial square", stone="grey",
            corner=dict(shape="square", r=46, h=132, top="pyramid", roof="slate"),
            flank=dict(shape="square", r=28, h=108, top="crenel"), sides=0, rear=2),
    3: dict(name="Orchard octagons", stone="ochre",
            corner=dict(shape="oct", r=46, h=122, top="cone", roof="clay"),
            flank=dict(shape="d", r=29, h=100, top="cone", roof="clay"), sides=0, rear=1),
    4: dict(name="Chalk drums", stone="chalk",
            corner=dict(shape="round", r=56, h=116, top="machicolate"),
            flank=dict(shape="round", r=30, h=100, top="crenel"), sides=0, rear=2),
    5: dict(name="Black bastions", stone="basalt",
            corner=dict(shape="bastion", r=78, h=86, top="bastion"),
            flank=dict(shape="d", r=32, h=94, top="crenel"), sides=0, rear=1),
    6: dict(name="Tarn hoardings", stone="green",
            corner=dict(shape="round", r=50, h=118, top="hoarding", roof="shingle"),
            flank=dict(shape="square", r=27, h=104, top="hoarding", roof="shingle"),
            sides=0, rear=2),
    7: dict(name="Fen brick", stone="brick",
            corner=dict(shape="square", r=44, h=120, top="hoarding", roof="shingle"),
            flank=dict(shape="d", r=28, h=100, top="crenel"), sides=0, rear=3),
    8: dict(name="Harbour drums", stone="sand",
            corner=dict(shape="round", r=52, h=128, top="beacon"),
            flank=dict(shape="d", r=30, h=104, top="cone", roof="clay"), sides=0, rear=2),
    9: dict(name="Dawn spires", stone="frost",
            corner=dict(shape="oct", r=48, h=142, top="spire", roof="slate"),
            flank=dict(shape="square", r=29, h=114, top="pyramid", roof="slate"),
            sides=0, rear=2),
}

# Ring corners in SiegeRing.corners order and their outward diagonals; flank runs' outward.
CORNERS = [("ne", (1, -1)), ("nw", (-1, -1)), ("sw", (-1, 1)), ("se", (1, 1))]
FLANKS = [("n", (0, -1)), ("s", (0, 1)), ("w", (-1, 0))]


def proj(p):
    return (p[0], p[1] * DEPTH - p[2] * HEIGHT)


# --- shapes -----------------------------------------------------------------------------------


def ring(n, r, phase=0.0):
    return [(r * math.cos(phase + 2 * math.pi * i / n), r * math.sin(phase + 2 * math.pi * i / n))
            for i in range(n)]


def footprint(shape, r, out):
    """A tower's ground outline (counter-clockwise on screen: x east, y south)."""
    ox, oy = out
    if shape == "round":
        return ring(40, r)
    if shape == "oct":
        return ring(8, r / math.cos(math.pi / 8) * 0.96, math.pi / 8)
    if shape == "square":
        return [(-r, -r), (r, -r), (r, r), (-r, r)][::-1][::-1]
    if shape == "d":
        # A semicircle towards the field on a square back set into the curtain.
        ang = math.atan2(oy, ox)
        pts = [(r * math.cos(ang - math.pi / 2 + math.pi * i / 16),
                r * math.sin(ang - math.pi / 2 + math.pi * i / 16)) for i in range(17)]
        bx, by = -ox * r * 0.7, -oy * r * 0.7
        px, py = -oy * r, ox * r
        pts += [(bx + px, by + py), (bx - px, by - py)]
        return pts
    if shape == "bastion":
        # An arrowhead towards the corner's diagonal: two faces meeting at the salient, two
        # short flanks back to the curtains.
        u = np.array(out, dtype=float) / math.hypot(*out)
        v = np.array([-u[1], u[0]])
        local = [(-r * 0.55, -r * 0.62), (r * 0.12, -r * 0.62), (r * 0.95, 0.0),
                 (r * 0.12, r * 0.62), (-r * 0.55, r * 0.62)]
        return [tuple(u * a + v * b) for a, b in local]
    raise ValueError(shape)


def ccw(points):
    a = sum(points[i][0] * points[(i + 1) % len(points)][1]
            - points[(i + 1) % len(points)][0] * points[i][1] for i in range(len(points)))
    return points if a > 0 else points[::-1]


def scaled(points, k, shift=(0.0, 0.0)):
    return [(x * k + shift[0], y * k + shift[1]) for x, y in points]


def grown(points, d):
    """The outline pushed out by d along each vertex's mean normal (a convex-ish outline)."""
    n = len(points)
    out = []
    for i in range(n):
        a, b, c = np.array(points[i - 1]), np.array(points[i]), np.array(points[(i + 1) % n])
        e1, e2 = b - a, c - b
        n1 = np.array([e1[1], -e1[0]]) / (np.linalg.norm(e1) or 1)
        n2 = np.array([e2[1], -e2[0]]) / (np.linalg.norm(e2) or 1)
        m = n1 + n2
        m = m / (np.linalg.norm(m) or 1)
        cos = max(0.35, float(np.dot(m, n1)))
        out.append(tuple(b + m * d / cos))
    return out


# --- the painter ------------------------------------------------------------------------------


class Solid:
    """Faces of one tower: each a 3D polygon with a texture strip and its corners in it."""

    def __init__(self, c):
        self.c = c
        self.faces = []

    def add(self, pts3, tex, uv, shade_k=1.0, ink=True):
        self.faces.append((pts3, tex, uv, shade_k, ink))

    def paint(self):
        items = []
        for pts3, tex, uv, k, ink in self.faces:
            p = [np.array(q, dtype=float) for q in pts3]
            nrm = np.cross(p[1] - p[0], p[2] - p[0])
            if np.linalg.norm(nrm) < 1e-6 and len(p) > 3:
                nrm = np.cross(p[2] - p[0], p[3] - p[0])
            nn = np.linalg.norm(nrm)
            if nn < 1e-6:
                continue
            nrm /= nn
            if float(np.dot(nrm, VIEW)) <= 0.004:
                continue
            centre = sum(p) / len(p)
            items.append((float(np.dot(centre, VIEW)), pts3, tex, uv, nrm, k, ink))
        items.sort(key=lambda t: t[0])
        for _, pts3, tex, uv, nrm, k, ink in items:
            lit = max(0.0, float(np.dot(nrm, LIGHT)))
            light = 0.34 + 0.92 * lit ** 0.85
            light += 0.06 * max(0.0, float(nrm[2]))
            self.c_face(pts3, tex, uv, light * k, ink)

    def c_face(self, pts3, tex, uv, light, ink):
        c = self.c
        dst = [c.p(*proj(q)) for q in pts3]
        src = [(u * R, v * R) for u, v in uv]
        for tri in ([0, 1, 2], [0, 2, 3])[: 1 if len(dst) == 3 else 2]:
            warp(c.img, tex, [src[i] for i in tri], [dst[i] for i in tri], light)
        if ink:
            d = ImageDraw.Draw(c.img)
            d.line(dst + [dst[0]], fill=(46, 33, 24, 70), width=2)


def warp(target, tex, src, dst, light):
    xs = [p[0] for p in dst]
    ys = [p[1] for p in dst]
    x0, y0 = int(math.floor(min(xs))) - 2, int(math.floor(min(ys))) - 2
    x1, y1 = int(math.ceil(max(xs))) + 2, int(math.ceil(max(ys))) + 2
    w, h = x1 - x0, y1 - y0
    if w <= 0 or h <= 0:
        return
    # Output pixel (x, y) in the box -> texture pixel: solve the affine from three points.
    a = np.array([[p[0] - x0, p[1] - y0, 1.0] for p in dst])
    try:
        cu = np.linalg.solve(a, np.array([p[0] for p in src]))
        cv = np.linalg.solve(a, np.array([p[1] for p in src]))
    except np.linalg.LinAlgError:
        return
    patch = tex.transform((w, h), Image.AFFINE, tuple(cu) + tuple(cv), Image.BILINEAR)
    arr = np.asarray(patch, dtype=np.float32).copy()
    arr[..., :3] *= light
    patch = Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), "RGBA")
    m = Image.new("L", (w, h), 0)
    q = [(p[0] - x0, p[1] - y0) for p in dst]
    ImageDraw.Draw(m).polygon(q, fill=255, outline=255)
    alpha = np.minimum(np.asarray(patch.getchannel("A")), np.asarray(m))
    patch.putalpha(Image.fromarray(alpha, "L"))
    target.alpha_composite(patch, dest=(x0, y0)) if x0 >= 0 and y0 >= 0 else _clip_paste(
        target, patch, x0, y0)


def _clip_paste(target, patch, x0, y0):
    cx, cy = max(0, -x0), max(0, -y0)
    target.alpha_composite(patch.crop((cx, cy, patch.width, patch.height)),
                           dest=(x0 + cx, y0 + cy))


# --- textures (unrolled strips, in paint px) ---------------------------------------------------


def stone_strip(seed, length, height, palette, course=3.4, rough=False):
    c = Canvas(0, -height, length, 0, seed)
    c.stone_wall(c.rect_pts(0, -height, length, 0), course, (4.0, 8.0), palette, rough)
    return c.img


def roof_strip(seed, length, height, kind):
    c = Canvas(-2, -height - 1, length + 2, 1, seed)
    c.tile_roof(-2, length + 2, -2, length + 2, 0, -height, kind, moss=0.18,
                row=2.4 if kind != "shingle" else 2.0)
    img = c.img.crop((int(2 * R), int(1 * R), int((length + 2) * R), int((height + 1) * R)))
    return img


def plank_strip(seed, length, height):
    c = Canvas(0, -height, length, 0, seed)
    c.planks(c.rect_pts(0, -height, length, 0), vertical=True, width=2.4, color=K.WOOD_DARK)
    return c.img


def flat_strip(color, length, height, seed=1):
    c = Canvas(0, -height, length, 0, seed)
    lay = c.layer()
    ImageDraw.Draw(lay).rectangle([0, 0, c.w, c.h], fill=K._c(color))
    return c.grain(lay, 0.12, 1.2, 0.1)


# --- building blocks --------------------------------------------------------------------------


def perimeter(points):
    s = [0.0]
    for i in range(len(points)):
        a, b = points[i], points[(i + 1) % len(points)]
        s.append(s[-1] + math.hypot(b[0] - a[0], b[1] - a[1]))
    return s


def walls(solid, outline, z0, z1, tex, k=1.0, top_outline=None, ink=False, vscale=1.0):
    """Side faces from z0 to z1; [top_outline] makes a batter (a wider foot narrowing up)."""
    top_outline = top_outline or outline
    s = perimeter(outline)
    hh = (z1 - z0) * HEIGHT * vscale
    for i in range(len(outline)):
        j = (i + 1) % len(outline)
        a, b = outline[i], outline[j]
        ta, tb = top_outline[i], top_outline[j]
        u0, u1 = s[i] % (tex.width / R - 1), None
        u1 = u0 + (s[i + 1] - s[i])
        if u1 > tex.width / R:
            u0, u1 = 0.0, s[i + 1] - s[i]
        solid.add([(a[0], a[1], z0), (b[0], b[1], z0), (tb[0], tb[1], z1), (ta[0], ta[1], z1)],
                  tex, [(u0, tex.height / R), (u1, tex.height / R), (u1, tex.height / R - hh),
                        (u0, tex.height / R - hh)], k, ink)


def cap(solid, outline, z, tex, k=1.0):
    """A flat top: a fan of triangles over the outline (stone flags or a wooden floor)."""
    cx = sum(p[0] for p in outline) / len(outline)
    cy = sum(p[1] for p in outline) / len(outline)
    span = max(max(abs(p[0] - cx), abs(p[1] - cy)) for p in outline)
    w, h = tex.width / R, tex.height / R
    for i in range(len(outline)):
        a, b = outline[i], outline[(i + 1) % len(outline)]
        uv = [((p[0] - cx + span) / (2 * span) * (w - 1), (p[1] - cy + span) / (2 * span) * (h - 1))
              for p in ((cx, cy), a, b)]
        solid.add([(cx, cy, z), (a[0], a[1], z), (b[0], b[1], z)], tex, uv, k, False)


def cone(solid, outline, z, apex, tex, k=1.0):
    s = perimeter(outline)
    cx = sum(p[0] for p in outline) / len(outline)
    cy = sum(p[1] for p in outline) / len(outline)
    w, h = tex.width / R, tex.height / R
    for i in range(len(outline)):
        a, b = outline[i], outline[(i + 1) % len(outline)]
        u0 = (s[i] / s[-1]) * (w - 2)
        u1 = (s[i + 1] / s[-1]) * (w - 2)
        solid.add([(a[0], a[1], z), (b[0], b[1], z), (cx, cy, z + apex)], tex,
                  [(u0, h - 0.2), (u1, h - 0.2), ((u0 + u1) / 2, 0.3)], k, False)


def merlons(solid, outline, z, tex, height=10.0, width=6.0, depth=4.0):
    """Merlons along the outline's edge, with crenels between them."""
    s = perimeter(outline)
    total = s[-1]
    n = max(4, int(total / (width * 2.0)))
    step = total / n
    for m in range(n):
        at = m * step
        i = max(k for k in range(len(outline)) if s[k] <= at + 1e-6)
        i = min(i, len(outline) - 1)
        a, b = np.array(outline[i]), np.array(outline[(i + 1) % len(outline)])
        e = b - a
        el = np.linalg.norm(e) or 1.0
        t = (at - s[i]) / el
        p = a + e * t
        tang = e / el
        nrm = np.array([tang[1], -tang[0]])
        # Outline is counter-clockwise on screen with y south: the outward normal is (ty, -tx)
        # for a clockwise world; check against the centroid instead of trusting the winding.
        cen = np.array([sum(q[0] for q in outline), sum(q[1] for q in outline)]) / len(outline)
        if np.dot(p - cen, nrm) < 0:
            nrm = -nrm
        half = width / 2.0
        q = [p - tang * half, p + tang * half, p + tang * half - nrm * depth,
             p - tang * half - nrm * depth]
        box = [tuple(x) for x in q]
        walls(solid, ccw_world(box), z, z + height, tex, 1.0, ink=True)
        cap(solid, box, z + height, tex, 1.12)


def ccw_world(points):
    """Orders a little polygon so its side faces point outward (as the tower outlines)."""
    cx = sum(p[0] for p in points) / len(points)
    cy = sum(p[1] for p in points) / len(points)
    return sorted(points, key=lambda p: math.atan2(p[1] - cy, p[0] - cx))


def slits(c, outline, z0, z1, rows, every=3, dark=(30, 24, 22)):
    """Arrow loops on the faces turned to the camera."""
    cx = sum(p[0] for p in outline) / len(outline)
    cy = sum(p[1] for p in outline) / len(outline)
    n = len(outline)
    for i in range(0, n, every):
        a, b = np.array(outline[i]), np.array(outline[(i + 1) % n])
        m = (a + b) / 2
        out = m - np.array([cx, cy])
        if out[1] < 0.35 * np.linalg.norm(out):
            continue
        for r in range(rows):
            z = z0 + (z1 - z0) * (r + 0.5) / rows + (i % 2) * 6
            x, y = proj((m[0] * 1.01, m[1] * 1.01, z))
            shade = 0.55 + 0.45 * max(0.0, -out[0] / (np.linalg.norm(out) or 1))
            c.rect(x - 0.7, y - 4.2, x + 0.7, y + 4.2, dark, ink=None)
            c.rect(x - 1.5, y - 1.0, x + 1.5, y + 0.0, dark, ink=None)
            c.line([(x - 1.0, y - 4.6), (x - 1.0, y + 4.4)],
                   mix((200, 186, 160), (90, 80, 70), 1 - shade), 0.25)


def windows(c, outline, z, every=4, lit=False):
    cx = sum(p[0] for p in outline) / len(outline)
    cy = sum(p[1] for p in outline) / len(outline)
    n = len(outline)
    for i in range(every // 2, n, every):
        a, b = np.array(outline[i]), np.array(outline[(i + 1) % n])
        m = (a + b) / 2
        out = m - np.array([cx, cy])
        if out[1] < 0.5 * np.linalg.norm(out):
            continue
        x, y = proj((m[0] * 1.01, m[1] * 1.01, z))
        c.rect(x - 2.2, y - 4.5, x + 2.2, y + 2.5, (34, 30, 30) if not lit else (226, 160, 80),
               ink=INK, width=2.0, radius=1.6)
        c.line([(x - 2.6, y + 2.8), (x + 2.6, y + 2.8)], (196, 180, 150), 0.45)


# --- the towers -------------------------------------------------------------------------------


def tower(seed, spec, stone, out, corner):
    shape, r, h, top = spec["shape"], spec["r"], spec["h"], spec["top"]
    roof = spec.get("roof", "slate")
    rng_seed = seed * 31 + 7
    span = r * 2.2
    c = Canvas(-span - 8, -(h + 150) * HEIGHT - 20, span + 8, r * DEPTH * 1.6 + 14, rng_seed)
    solid = Solid(c)
    base = footprint(shape, r, out)
    pal = STONES[stone]
    long_side = perimeter(base)[-1] + 20
    body_tex = stone_strip(rng_seed, long_side * 1.3, (h + 20) * HEIGHT + 8, pal)
    plinth_tex = stone_strip(rng_seed + 1, long_side * 1.6, 26, [vary(c.rng, p, 0) for p in pal],
                             4.2, rough=True)
    flags = flat_strip(mix(pal[0], (120, 110, 96), 0.4), 2 * r + 20, 2 * r + 20, rng_seed + 2)
    flags = stone_strip(rng_seed + 2, 2 * r + 20, 2 * r * DEPTH + 20, [mix(p, (98, 90, 80), 0.35)
                                                                       for p in pal], 4.6)
    # A battered plinth (the talus that sheds stones on attackers) and the body above it.
    foot = grown(base, 5.0 if shape != "bastion" else 7.0)
    plinth_top = 18.0 if shape != "bastion" else 26.0
    walls(solid, foot, 0, plinth_top, plinth_tex, 0.92, top_outline=base, ink=False)
    body_top = h
    walls(solid, base, plinth_top, body_top, body_tex, 1.0)
    finial = (0.0, h + 10)
    deck = base
    if top in ("crenel", "machicolate", "bastion", "beacon"):
        if top in ("machicolate", "beacon"):
            # A corbelled parapet stands out over the face: a dark band of slots below it.
            gallery = grown(base, 4.5)
            corbel = flat_strip((78, 66, 54), long_side * 1.6, 10, rng_seed + 3)
            walls(solid, gallery, body_top - 7, body_top - 1, corbel, 1.0)
            walls(solid, gallery, body_top - 1, body_top + 8, body_tex, 1.04)
            deck = gallery
            body_top += 8
        cap(solid, deck, body_top, flags, 1.05)
        inner = grown(deck, -4.0)
        merlons(solid, deck, body_top, body_tex, 9.0, 6.5 if top != "bastion" else 8.0, 3.6)
        finial = (0.0, body_top + 20)
        solid.paint()
        solid.faces = []
        if top == "bastion":
            # A sentry turret on the salient, roofed in slate.
            tip = np.array(base[2])
            u = tip / (np.linalg.norm(tip) or 1)
            turret = [(x + tip[0] - u[0] * 9, y + tip[1] - u[1] * 9) for x, y in ring(18, 9.5)]
            tt = stone_strip(rng_seed + 5, 80, 40, pal, 2.6)
            walls(solid, turret, body_top - 4, body_top + 22, tt, 1.0)
            roof_tex = roof_strip(rng_seed + 6, 80, 24, "slate")
            cone(solid, grown(turret, 2.0), body_top + 22, 22, roof_tex)
            # A gun at the embrasure of each face, a small stack of shot on the platform.
            solid.paint()
            solid.faces = []
            for side in (-1, 1):
                gx, gy = tip[0] * 0.35 + u[1] * side * 22, tip[1] * 0.35 - u[0] * side * 22
                x, y = proj((gx, gy, body_top))
                c.rect(x - 5, y - 4, x + 5, y + 1, (60, 58, 58), width=1.6, radius=1.4)
                c.ellipse(x - 4, y + 1.5, 2.2, 2.2, (92, 70, 48), width=1.4)
                c.ellipse(x + 4, y + 1.5, 2.2, 2.2, (92, 70, 48), width=1.4)
            finial = (float(tip[0] - u[0] * 9), body_top + 46)
        if top == "beacon":
            # A beacon cage on the platform: iron basket, fire, the glow on the stone.
            x, y = proj((0, 0, body_top))
            c.rect(x - 7, y - 16, x + 7, y - 2, (58, 54, 52), width=2.0)
            for k in range(4):
                c.line([(x - 6 + k * 4, y - 16), (x - 6 + k * 4, y - 2)], (40, 38, 36), 0.4)
            c.glow(x, y - 16, 22, (255, 150, 60), 110)
            c.poly([(x - 6, y - 15), (x - 2, y - 28), (x + 1, y - 19), (x + 4, y - 30),
                    (x + 6, y - 15)], (246, 168, 70), width=1.6)
            c.poly([(x - 3, y - 15), (x, y - 23), (x + 3, y - 15)], (255, 226, 140), ink=None)
            finial = (12.0, body_top + 26)
    elif top in ("cone", "pyramid", "spire", "hoarding"):
        z = body_top
        if top == "hoarding":
            # A timber gallery overhanging the wall head, under a shingle roof.
            gallery = grown(base, 5.0)
            wood = plank_strip(rng_seed + 4, long_side * 1.7, 24)
            beams = flat_strip((70, 48, 32), long_side * 1.7, 8, rng_seed + 9)
            walls(solid, gallery, z - 4, z, beams, 0.9)
            walls(solid, gallery, z, z + 20, wood, 1.0)
            z += 20
            eave = grown(gallery, 3.0)
        else:
            merlon_base = base
            if top in ("cone", "spire"):
                eave = grown(base, 5.0)
            else:
                eave = grown(base, 4.0)
            _ = merlon_base
        apex = {"cone": 0.85, "pyramid": 0.72, "spire": 1.9, "hoarding": 0.8}[top] * r * 1.4
        if shape == "bastion":
            apex *= 0.6
        roof_len = perimeter(eave)[-1] + 4
        roof_tex = roof_strip(rng_seed + 6, roof_len, apex * HEIGHT + 8, roof)
        solid.paint()
        solid.faces = []
        cone(solid, eave, z, apex, roof_tex)
        solid.paint()
        solid.faces = []
        # An iron finial with a ball; the flag flies from its tip (drawn by the game).
        tipx, tipy = proj((0, 0, z + apex))
        c.line([(tipx, tipy + 2), (tipx, tipy - 10)], (52, 48, 46), 0.7)
        c.ellipse(tipx, tipy - 4, 1.4, 1.4, (150, 120, 70), width=1.2)
        finial = (0.0, z + apex + 13)
        if top == "spire":
            # Dormers (lucarnes) on the spire's foot.
            for side in (-1, 0, 1):
                dx = side * r * 0.55
                x, y = proj((dx, r * 0.62, z + 12))
                c.poly([(x - 3, y + 3), (x - 3, y - 2), (x, y - 6), (x + 3, y - 2), (x + 3, y + 3)],
                       mix(pal[0], (220, 214, 200), 0.3), width=1.6)
                c.rect(x - 1.3, y - 1.5, x + 1.3, y + 3, (34, 30, 32), ink=None)
    solid.paint()
    # Openings on the faces turned to the camera.
    if shape != "bastion":
        slits(c, base, plinth_top + 6, h - 14, 2 if h > 110 else 1, 3 if len(base) > 10 else 1)
        if corner and h > 115:
            windows(c, base, h - 22, 6 if len(base) > 10 else 2)
    else:
        slits(c, base, plinth_top + 10, body_top - 12, 1, 1)
    img, _box = c.finish(0.0, 0.32, 0.22)
    return img, c, finial


def render(act):
    d = DESIGNS[act]
    cells = []
    for name, out in CORNERS:
        img, c, finial = tower(act * 10 + len(cells), d["corner"], d["stone"], out, True)
        cells.append((name, img, c, finial))
    for name, out in FLANKS:
        img, c, finial = tower(act * 10 + len(cells), d["flank"], d["stone"], out, False)
        cells.append((name, img, c, finial))
    return cells


# The ring's own masonry (assets/art/fortress/march): mean luminance and spread of its stone.
# The towers were painted darker and harder than the walls they stand on and stood out of the
# picture; grade() pulls them most of the way to the walls' light and contrast and softens
# their finest detail to the walls' level, keeping each act's own stone and roofs (0.26.0).
WALL_LUMA = 118.0
WALL_SPREAD = 23.0
# The walls' colour per unit of luminance (warm, yellowish stone): towers painted cooler
# read as stuck on the ring; GRADE_HUE of the way toward it keeps each act's stone its own.
WALL_HUE = (1.102, 0.987, 0.800)
GRADE_HUE = 0.5
GRADE_LIGHT = 0.45
GRADE_SOFTEN = 0.55


def grade(sheet):
    rgba = np.asarray(sheet).astype(np.float64)
    alpha = rgba[..., 3:4] / 255.0
    solid = rgba[..., 3] > 128
    if not solid.any():
        return sheet
    luma = rgba[..., :3] @ np.array([0.299, 0.587, 0.114])
    mean = luma[solid].mean()
    spread = max(1.0, luma[solid].std())
    keep = min(1.0, max(0.7, 0.5 + 0.5 * WALL_SPREAD / spread))
    target = mean + GRADE_LIGHT * (WALL_LUMA - mean)
    rgb = (rgba[..., :3] - mean) * keep + target
    hue = rgba[..., :3][solid].mean(axis=0) / mean
    rgb = rgb * (1.0 + GRADE_HUE * (np.array(WALL_HUE) / hue - 1.0))
    out = np.concatenate([np.clip(rgb, 0, 255), rgba[..., 3:4]], axis=2)
    # Soften on premultiplied colour so the transparent edges do not bleed dark fringes.
    pre = np.concatenate([out[..., :3] * alpha, out[..., 3:4]], axis=2)
    blurred = np.asarray(
        Image.fromarray(pre.round().astype(np.uint8), "RGBA").filter(
            ImageFilter.GaussianBlur(GRADE_SOFTEN)
        )
    ).astype(np.float64)
    soft_alpha = np.maximum(blurred[..., 3:4], 1.0) / 255.0
    soft = np.clip(blurred[..., :3] / soft_alpha, 0, 255)
    # The baked cast shadow (thin, dark) keeps its own ink: only the body is graded.
    body = np.clip((rgba[..., 3:4] - 150.0) / 100.0, 0.0, 1.0)
    soft = soft * body + rgba[..., :3] * (1.0 - body)
    result = np.concatenate([soft, rgba[..., 3:4]], axis=2)  # the silhouette stays crisp
    result[..., :3] = np.where(rgba[..., 3:4] > 0, result[..., :3], 0)
    return Image.fromarray(result.round().astype(np.uint8), "RGBA")


def pack(act, cells):
    """One atlas row; every cell keeps its foot (the tower's centre on the ground)."""
    trimmed = []
    for name, img, c, finial in cells:
        small = img.resize((img.width * SCALE // K.OUT, img.height * SCALE // K.OUT), Image.LANCZOS)
        bbox = small.getchannel("A").point(lambda a: 255 if a > 6 else 0).getbbox()
        part = small.crop(bbox)
        # Foot: field point (0, 0) in canvas px, then in the trimmed cell (output px).
        fx = (0 - c.x0) * SCALE - bbox[0]
        fy = (0 - c.y0) * SCALE - bbox[1]
        fin = proj((finial[0], 0, finial[1]))
        trimmed.append((name, part, fx, fy, fin))
    width = sum(p.width for _, p, *_ in trimmed) + 4 * len(trimmed)
    height = max(p.height for _, p, *_ in trimmed)
    sheet = Image.new("RGBA", (width, height), (0, 0, 0, 0))
    meta = {}
    x = 0
    for name, part, fx, fy, fin in trimmed:
        sheet.alpha_composite(part, (x, 0))
        meta[name] = {
            "rect": [x, 0, part.width, part.height],
            "foot": [round(fx, 1), round(fy, 1)],
            "finial": [round(fin[0], 1), round(fin[1], 1)],
        }
        x += part.width + 4
    return sheet, meta


def main():
    only = list(DESIGNS)
    preview = None
    for arg in sys.argv[1:]:
        if arg.startswith("--only="):
            only = [int(s) for s in arg[7:].split(",")]
        elif arg.startswith("--preview="):
            preview = arg[10:]
    os.makedirs(OUT_DIR, exist_ok=True)
    index_path = os.path.join(OUT_DIR, "castles.json")
    index = {}
    if os.path.exists(index_path):
        index = json.load(open(index_path))
    sheets = []
    for act in only:
        sheet, meta = pack(act, render(act))
        sheet = grade(sheet)
        d = DESIGNS[act]
        # front: how far a corner tower's body reaches south of its foot (field px), where
        # the curtain running down the screen comes out of it (SiegeView._corner_joints).
        spec = d["corner"]
        for name, out in CORNERS:
            base = footprint(spec["shape"], spec["r"], out)
            meta[name]["front"] = round(max(y for _, y in base), 1)
        index[str(act)] = {
            "name": d["name"],
            "atlas": "castle_%d.png" % act,
            "sides": d["sides"],
            "rear": d["rear"],
            # A corner tower stands on the corner itself, the curtains running into it (pushed
            # out along the diagonal it hung off the ring like a sticker: playtest 0.26.0).
            "corner_reach": round(d["corner"]["r"] * (0.06 if d["corner"]["shape"] != "bastion"
                                                      else 0.18), 1),
            "flank_reach": round(d["flank"]["r"] * 0.62, 1),
            "cells": meta,
        }
        sheets.append(sheet)
        if not preview:
            sheet.save(os.path.join(OUT_DIR, "castle_%d.png" % act), optimize=True)
        print("act", act, sheet.size)
    if preview:
        w = max(s.width for s in sheets)
        h = sum(s.height for s in sheets)
        board = Image.new("RGBA", (w, h), (92, 110, 60, 255))
        y = 0
        for s in sheets:
            board.alpha_composite(s, (0, y))
            y += s.height
        board.save(preview)
    else:
        doc = ("Castle dressing per act (tools/art/paint_castle.py): cells ne, nw, sw, se are the "
               "ring's corner towers, n, s, w the flanking towers of the north, south and rear "
               "curtains. foot is the tower's ground centre in the cell (px, 2 px per screen px), "
               "finial the flag's foot from it in screen px; sides and rear count the flanking "
               "towers per curtain; corner_reach and flank_reach push the towers out of the "
               "wall line (field px).")
        out = {"_doc": doc}
        out.update({k: index[k] for k in sorted((k for k in index if k.isdigit()), key=int)})
        with open(index_path, "w") as f:
            json.dump(out, f, indent="\t")
            f.write("\n")


if __name__ == "__main__":
    main()
