"""Paints the village houses (assets/art/environment/village.png + kit.json "village").

Front elevations in the courtyard buildings' painted language (tools/art/paint_kit.py), one per
trade: thatched and stone cottages, the farmhouse with its byre, the smithy's open forge, the
bakery's oven, the granary on staddle stones, the tithe barn, the post mill, the alehouse, the
carpenter's shed, the dyer's tenters, the potter's kiln. Every house gives its moving parts
(chimney smoke, forge glow, mill axle) as anchors in field px from its foot.

    python3 tools/art/paint_village.py [--only=smithy,bakery] [--preview=path.png]
"""

import json
import math
import os
import sys

from PIL import Image

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import paint_kit as K  # noqa: E402
from paint_kit import (  # noqa: E402
    STONE, STONE_GREY, WOOD, WOOD_DARK, WOOD_PALE, Canvas, mix,
)

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
OUT_DIR = os.path.join(ROOT, "assets", "art", "environment")


def timber_frame(c, x0, x1, bottom, top, posts, braces=True, rail=None):
    """Plaster panels between posts, a sill beam, a wall plate and corner braces."""
    c.plaster(c.rect_pts(x0, top, x1, bottom), stones=c.rng.randint(1, 2))
    c.beam((x0 - 0.6, bottom - 0.6), (x1 + 0.6, bottom - 0.6), 1.9, WOOD_DARK)
    c.beam((x0 - 1.0, top + 0.8), (x1 + 1.0, top + 0.8), 2.1, WOOD)
    for x in posts:
        c.post(x, top + 0.8, bottom - 0.6, 2.0)
    if rail is not None:
        for a, b in zip(posts, posts[1:]):
            c.beam((a, rail), (b, rail), 1.5)
    if braces:
        span = (posts[1] - posts[0]) * 0.55 if len(posts) > 1 else 6
        c.beam((posts[0] + 0.6, top + 1.4 + span * 0.8), (posts[0] + span, top + 1.4), 1.4)
        c.beam((posts[-1] - 0.6, top + 1.4 + span * 0.8), (posts[-1] - span, top + 1.4), 1.4)


def plinth(c, x0, x1, bottom, h=2.4, palette=STONE_GREY):
    c.stone_wall(c.rect_pts(x0, bottom - h, x1, bottom), h / 1.0, (3.0, 5.0), palette)


# --- the houses ------------------------------------------------------------------------------


def cottage_thatch(c):
    """A thatched cottage: plaster and timber, a flower box, a vine up the corner, a bench."""
    W = 30
    top = -24
    plinth(c, -W, W, 0)
    timber_frame(c, -W, W, -2.4, top, [-W + 1, -W + 20, W - 16, W - 1], rail=-13.5)
    c.window(4.5, -13.0, 6.5, 6.0, box=True)
    c.window(-21.0, -13.0, 5.0, 5.5, shutters=False)
    c.door(-12.0, -0.2, 6.5, 12.5)
    c.eave_shadow(-W, W, top + 1.6)
    c.thatch_roof(-W - 3, W + 3, -W + 10, W - 10, top + 2.0, top - 19)
    smoke = c.chimney(W - 14, top - 8, top - 26, 5.2)
    c.vine(-W + 0.6, -0.5, top + 2, 2.6)
    c.bench(10.5, 17.5, 0.8)
    c.barrel(24.5, 0.6)
    c.basket(18.5, 1.2, fill=(150, 170, 70))
    c.worn_ground(-20, -4, -1, 6)
    return {"smoke": smoke}


def cottage_stone(c):
    W = 28
    top = -23
    c.stone_wall(c.rect_pts(-W, top, W, 0), 3.0, (3.8, 7.0), STONE, rough=True, quoins=[-W + 2.2, W - 2.2])
    c.door(-8.0, -0.2, 6.5, 12.0, frame="stone")
    c.window(9.0, -12.5, 6.0, 6.0, sill_stone=True)
    c.window(-20.0, -14.0, 4.5, 5.0, shutters=False, sill_stone=True)
    c.eave_shadow(-W, W, top + 1.0)
    # A front gable roof of slate: the gable faces the street.
    c.tile_roof(-W - 3, W + 3, -W + 6, W - 6, top + 1.5, top - 16, "slate", moss=0.18)
    smoke = c.chimney(-W + 9, top - 6, top - 24, 5.0, STONE_GREY)
    c.logs(W - 1, W + 9, 0.4, 4, 1.0)
    c.rect(W - 1.4, -9.0, W + 9.6, -7.6, WOOD_DARK)
    c.bush(-W - 2, 0.8, 7, 5, 4)
    c.worn_ground(-16, 0, -1, 6)
    return {"smoke": smoke}


def smithy(c):
    W = 40
    top = -26
    # The shop: stone, an open forge bay under its own lean-to on the left.
    c.stone_wall(c.rect_pts(-6, top, W, 0), 3.0, (4.0, 7.0), STONE, quoins=[W - 2.2])
    c.door(10.0, -0.2, 7.0, 13.0, frame="stone")
    c.window(27.0, -13.5, 6.5, 6.0, shutters=False, sill_stone=True)
    c.eave_shadow(-6, W, top + 1.0)
    # Forge bay: back wall, hearth with arch and fire, hood, posts and braces.
    c.stone_wall(c.rect_pts(-W, -22, -6, 0), 2.6, (3.2, 5.5), STONE_GREY)
    hx = -24
    c.stone_wall(c.rect_pts(hx - 9, -11, hx + 9, -1), 2.2, (3.0, 4.5), STONE_GREY)
    c.poly([(hx - 6, -1.5), (hx - 6, -6), (hx - 4.2, -8.6), (hx, -9.6), (hx + 4.2, -8.6), (hx + 6, -6),
            (hx + 6, -1.5)], (60, 26, 12))
    c.poly([(hx - 4.5, -1.5), (hx - 4.5, -5.6), (hx, -7.6), (hx + 4.5, -5.6), (hx + 4.5, -1.5)],
           (236, 120, 40), ink=None)
    c.poly([(hx - 3.0, -1.5), (hx - 2.0, -4.8), (hx - 0.6, -3.4), (hx + 0.4, -6.4), (hx + 1.6, -3.6),
            (hx + 3.0, -1.5)], (255, 214, 120), ink=None)
    for k in range(9):
        c.ellipse(hx - 4 + k, -1.8, 0.8, 0.6, (60, 40, 34), width=1.2)
    c.glow(hx, -4.0, 9.0, (255, 140, 50), 90)
    # Arch voussoirs over the hearth.
    for k in range(9):
        a = math.pi * (k + 0.5) / 9
        x = hx - math.cos(a) * 7.0
        y = -6.0 - math.sin(a) * 4.0
        c.rect(x - 1.1, y - 1.0, x + 1.1, y + 1.0, K.vary(c.rng, (176, 156, 124), 8), radius=0.3)
    c.poly([(hx - 10, -11), (hx + 10, -11), (hx + 7, -16), (hx - 7, -16)], (96, 90, 86))
    c.stone_wall([(hx - 9.4, -11.2), (hx + 9.4, -11.2), (hx + 6.6, -15.8), (hx - 6.6, -15.8)], 1.8,
                 (2.6, 4.0), STONE_GREY)
    c.tools_rack(-36.5, -17.0, 3)
    c.tools_rack(-12.5, -17.0, 2)
    c.post(-W + 1, -22, 0, 2.2)
    c.post(-7.5, -22, 0, 2.2)
    c.beam((-W + 1, -14), (-W + 7, -21), 1.5)
    c.beam((-7.5, -14), (-13.5, -21), 1.5)
    c.eave_shadow(-W, -6, -22.5, 3.4, 140)
    c.tile_roof(-W - 3, -4, -W + 1, -6, -22, -31, "slate", moss=0.1)
    c.tile_roof(-6, W + 3, -6, W - 8, top + 1.5, top - 15, "slate", moss=0.15)
    smoke = c.chimney(-24, -16, -44, 7.0, STONE)
    c.anvil(-15.0, 5.0)
    c.barrel(-3.0, 3.0, 2.8, 5.4, WOOD)
    c.rect(-35, 0.6, -29, 3.4, WOOD_DARK)
    for k in range(9):
        c.ellipse(-34.2 + (k % 5) * 1.25, 0.6 - (k // 5) * 0.9, 0.75, 0.6, (46, 46, 52), width=1.2)
    c.worn_ground(-34, -2, -1, 8, (96, 84, 70), 170)
    c.worn_ground(4, 16, -1, 5)
    return {"smoke": smoke, "glow": (hx, -4.0)}


def bakery(c):
    W = 30
    top = -24
    plinth(c, -W, W, 0)
    timber_frame(c, -W, W, -2.4, top, [-W + 1, -6, W - 1], rail=-14.0)
    c.door(-18.0, -0.2, 6.5, 12.5)
    c.window(6.0, -12.5, 8.0, 6.0, shutters=True, box=False)
    # Loaves on the shutter board.
    c.rect(1.0, -8.6, 11.0, -7.6, WOOD_PALE)
    for k in range(4):
        c.ellipse(2.6 + k * 2.3, -9.3, 1.0, 0.7, (206, 146, 72), width=1.4)
    c.sign(-W + 4, -21.0, 5.0, 3.4, "loaf")
    c.eave_shadow(-W, W, top + 1.6)
    c.tile_roof(-W - 3, W + 3, -W + 9, W - 9, top + 2.0, top - 17, "clay", moss=0.12)
    # The oven: a brick dome built against the east gable with its own little roof.
    ox = W + 9
    c.stone_wall(c.rect_pts(ox - 10, -9, ox + 10, 0), 2.0, (3.0, 4.6), STONE)
    c.poly([(ox - 9, -9), (ox - 7, -13.5), (ox, -15.5), (ox + 7, -13.5), (ox + 9, -9)], (170, 86, 56))
    for row in range(3):
        for k in range(8 - row * 2):
            a = math.pi * (k + 0.5) / (8 - row * 2)
            x = ox - math.cos(a) * (8 - row * 2.6)
            y = -9.4 - math.sin(a) * (5.2 - row * 1.6)
            c.rect(x - 1.0, y - 0.6, x + 1.0, y + 0.6, K.vary(c.rng, (186, 96, 60), 12), radius=0.2)
    c.poly([(ox - 3.2, -1), (ox - 3.2, -4.4), (ox, -6.2), (ox + 3.2, -4.4), (ox + 3.2, -1)], (40, 20, 12))
    c.poly([(ox - 2.2, -1), (ox - 2.2, -3.8), (ox, -5.0), (ox + 2.2, -3.8), (ox + 2.2, -1)],
           (240, 140, 50), ink=None)
    c.logs(ox - 9, ox + 9, 2.8, 2, 0.9)
    c.post(ox - 11, -16.5, 0, 1.6)
    c.post(ox + 11, -16.5, 0, 1.6)
    c.tile_roof(ox - 13, ox + 13, ox - 10, ox + 10, -16, -21, "clay", moss=0.05, row=2.6, tile=3.6)
    smoke = c.chimney(-6, top - 6, top - 24, 5.0)
    oven = c.chimney(ox + 5, -19.5, -26, 3.6)
    c.sack(16.0, 1.6)
    c.sack(19.0, 1.4, 3.0, 3.0)
    c.bench(-8, -1, 1.0)
    c.worn_ground(-24, 0, -1, 6)
    c.worn_ground(ox - 10, ox + 8, 0, 6, (110, 92, 70))
    return {"smoke": smoke, "chimney": oven, "glow": (ox, -3.0)}


def farmhouse(c):
    """A long house: the family's end plastered and timbered, the byre end boarded with its
    wide door, one long thatch over both; a cart wheel, hay and a trough by the byre."""
    W = 50
    top = -24
    plinth(c, -W, 6, 0)
    timber_frame(c, -W, 6, -2.4, top, [-W + 1, -W + 18, -10, 5], rail=-13.5)
    c.window(-41.0, -12.5, 5.5, 5.5, box=True)
    c.window(-2.0, -12.5, 5.5, 5.5)
    c.door(-34.0 + 12.5, -0.2, 6.5, 12.5)
    c.planks(c.rect_pts(6, top, W, 0), True, 2.6, WOOD)
    c.beam((6, top + 0.8), (W + 1, top + 0.8), 2.0, WOOD_DARK)
    c.post(6.5, top + 0.8, 0, 2.2, WOOD_DARK)
    c.post(W - 0.5, top + 0.8, 0, 2.2, WOOD_DARK)
    # The byre door, half open on the dark inside, and a hay loft hatch.
    c.rect(18, -15, 34, 0, (36, 26, 18))
    c.hay(20, 30, 0.2, -5.5)
    c.planks(c.rect_pts(31, -15, 38, 0), True, 2.3, WOOD_PALE)
    c.beam((17, -15.6), (39, -15.6), 1.6, WOOD_DARK)
    c.beam((31.4, -1.0), (37.6, -14.0), 0.9, WOOD_DARK)
    c.rect(41, -21.5, 47, -17.0, (36, 26, 18))
    c.hay(41.4, 46.6, -17.0, -19.8)
    c.eave_shadow(-W, W, top + 1.6)
    c.thatch_roof(-W - 3, W + 3, -W + 11, W - 11, top + 2.0, top - 18)
    smoke = c.chimney(-24, top - 8, top - 25, 5.4)
    c.wheel(13.5, -3.2, 3.4)
    c.hay(-W - 6, -W + 0.5, 1.0, -4.0)
    c.rect(36, 0.8, 46, 3.0, WOOD_DARK)
    c.rect(36.6, 0.8, 45.4, 1.5, (70, 90, 96), None)
    c.basket(-28, 2.0, fill=(214, 190, 120))
    c.worn_ground(-30, -14, -1, 6)
    c.worn_ground(16, 46, -1, 8, (122, 100, 70), 170)
    return {"smoke": smoke}


def granary(c):
    """A boarded granary raised on mushroom staddle stones, with its steps and a shingle roof."""
    W = 22
    floor = -6.5
    for x in (-W + 3, -6, 6, W - 3):
        c.poly([(x - 1.2, 0), (x - 0.7, -4.2), (x + 0.7, -4.2), (x + 1.2, 0)], (160, 150, 132))
        c.ellipse(x, -4.6, 2.6, 0.9, (176, 166, 146))
    c.beam((-W, floor + 0.6), (W, floor + 0.6), 1.8, WOOD_DARK)
    c.planks(c.rect_pts(-W + 0.5, -27, W - 0.5, floor), False, 2.2, WOOD_PALE)
    for x in (-W + 1, 0, W - 1):
        c.post(x, -27, floor, 1.8, WOOD_DARK)
    c.beam((-W + 1.5, floor - 1), (-W + 9, -26), 1.3, WOOD_DARK)
    c.beam((W - 1.5, floor - 1), (W - 9, -26), 1.3, WOOD_DARK)
    c.rect(4, -21, 12, floor - 0.2, (40, 28, 20))
    c.planks(c.rect_pts(4.3, -20.7, 8.0, floor - 0.4), True, 1.85, WOOD)
    c.sack(10.0, floor - 0.4, 2.6, 2.8)
    for k in range(4):
        y = floor + 1.2 + k * 1.6
        c.rect(5 + k * 1.2, y - 0.5, 11 + k * 1.2, y + 0.4, WOOD_PALE, width=1.6)
    c.eave_shadow(-W, W, -26.2)
    c.tile_roof(-W - 3, W + 3, -W + 5, W - 5, -26, -40, "shingle", moss=0.2)
    c.sack(-14, 2.4)
    c.sack(-10.5, 2.2, 3.0, 3.0)
    c.worn_ground(2, 18, 0, 8)
    return {}


def great_barn(c):
    """The tithe barn: a tall boarded hall on a stone footing with great doors open on the hay,
    a gabled porch and a steep shingle roof with a pitch hole."""
    W = 62
    top = -32
    plinth(c, -W, W, 0, 3.2)
    c.planks(c.rect_pts(-W, top, W, -3.2), True, 2.8, WOOD)
    for x in (-W + 1, -W + 30, W - 30, W - 1):
        c.post(x, top + 1, -3.2, 2.4, WOOD_DARK)
    c.beam((-W - 0.5, top + 1.0), (W + 0.5, top + 1.0), 2.2, WOOD_DARK)
    for x0, x1 in ((-W + 1, -W + 30), (W - 30, W - 1)):
        c.beam((x0 + 1, -4), (x0 + 9, top + 2), 1.5, WOOD_DARK)
        c.beam((x1 - 1, -4), (x1 - 9, top + 2), 1.5, WOOD_DARK)
    # The porch: a gabled front with the great doors open on the threshing floor.
    c.stone_wall(c.rect_pts(-15, -3.2, 15, 0), 2.0, (3.0, 5.0), STONE_GREY)
    c.rect(-11, -26, 11, -3.2, (34, 24, 16))
    c.hay(-10, 2, -3.2, -12)
    c.hay(-9, -1, -12, -17)
    c.wheel(6.0, -7.4, 3.6)
    c.planks(c.rect_pts(-19, -26, -11, -3.2), True, 2.6, WOOD_PALE)
    c.planks(c.rect_pts(11, -26, 19, -3.2), True, 2.6, WOOD_PALE)
    c.beam((-12, -26.6), (12, -26.6), 1.8, WOOD_DARK)
    c.eave_shadow(-W, W, top + 1.6, 3.4, 130)
    c.tile_roof(-W - 3, W + 3, -W + 14, W - 14, top + 2.0, top - 26, "shingle", moss=0.25)
    c.gable(-17, 17, top + 1.5, top - 14, "boards")
    c.barge(-17, 17, top + 1.5, top - 14, "shingle")
    c.rect(-3, top - 7, 3, top - 2, (34, 24, 16))
    c.hay(-30, -18, 1.0, -6.0)
    c.hay(20, 36, 1.0, -5.0)
    c.sack(40, 1.8)
    c.sack(43.4, 1.6, 3.0, 3.0)
    c.worn_ground(-16, 16, -1, 9, (128, 108, 76), 170)
    return {}


def post_mill(c):
    """A post mill: the boarded buck turns on its trestle and quarter bars; the sails are drawn
    by the game round the axle. A ladder and the tail pole reach the ground."""
    # Trestle: crosstrees on stone piers, quarter bars and the central post.
    for x in (-13, 13):
        c.rect(x - 2.4, -2.5, x + 2.4, 0, (160, 150, 132), radius=0.3)
    c.beam((-15, -3.2), (15, -3.2), 1.8, WOOD_DARK)
    c.beam((-12, -3.6), (-1.2, -22), 1.6, WOOD_DARK)
    c.beam((12, -3.6), (1.2, -22), 1.6, WOOD_DARK)
    c.post(0, -26, -3.6, 3.2, WOOD_DARK)
    # Buck.
    x0, x1, y0, y1 = -11, 11, -64, -24
    c.planks(c.rect_pts(x0, y0, x1, y1), False, 2.2, WOOD_PALE)
    c.post(x0 + 0.6, y0, y1, 1.6, WOOD_DARK)
    c.post(x1 - 0.6, y0, y1, 1.6, WOOD_DARK)
    c.beam((x0, -44), (x1, -44), 1.4, WOOD_DARK)
    c.window(4.0, -36.0, 3.6, 3.6, shutters=False)
    c.door(-4.0, -24.2, 4.6, 8.0)
    c.tile_roof(x0 - 2, x1 + 2, x0 + 4, x1 - 4, y0 + 1, y0 - 9, "shingle", moss=0.1, row=2.2)
    # The windshaft's boss on the front.
    axle = (0.0, -52.0)
    c.ellipse(axle[0], axle[1], 3.2, 3.2, (110, 76, 46), width=3)
    c.ellipse(axle[0], axle[1], 1.4, 1.4, IRON_C, width=2)
    # Ladder and tail pole.
    c.beam((-4, -24.4), (-9, 0.4), 0.8, WOOD_DARK)
    c.beam((4, -24.4), (-1, 0.4), 0.8, WOOD_DARK)
    for k in range(1, 9):
        t = k / 9
        c.line([(-4 - 5 * t, -24.4 + 24.8 * t), (4 - 5 * t, -24.4 + 24.8 * t)], WOOD, 0.45)
    c.beam((10, -27), (24, 0.4), 1.4, WOOD_DARK)
    c.sack(-16, 1.6)
    c.sack(-19.2, 1.4, 3.0, 3.0)
    c.worn_ground(-20, 20, -1, 7)
    return {"axle": axle}


def tavern(c):
    """The alehouse: stone below, a jettied timbered upper floor with lit windows, a slate roof
    with a dormer, the tankard sign, a table and barrels by the door."""
    W = 36
    mid = -18
    top = -36
    c.stone_wall(c.rect_pts(-W, mid, W, 0), 3.0, (4.0, 7.0), STONE, quoins=[-W + 2.2, W - 2.2])
    c.door(-8.0, -0.2, 7.0, 13.5, frame="stone")
    c.window(-24.0, -10.0, 7.0, 6.0, shutters=False, lit=True, sill_stone=True)
    c.window(14.0, -10.0, 9.0, 6.0, shutters=False, lit=True, sill_stone=True)
    # Jetty: joist ends under the upper floor.
    c.eave_shadow(-W, W, mid, 2.4, 140)
    timber_frame(c, -W - 2, W + 2, mid - 0.4, top, [-W - 1, -W + 16, -2, 14, W + 1], rail=-27.5)
    for x in range(-W, W + 1, 4):
        c.rect(x - 0.7, mid - 0.3, x + 0.7, mid + 1.0, WOOD_DARK, width=1.5)
    c.window(-26.0, -27.5, 5.5, 5.5, box=True)
    c.window(6.0, -27.5, 5.5, 5.5, box=True, lit=True)
    c.window(24.0, -27.5, 5.5, 5.5, box=True)
    c.eave_shadow(-W - 2, W + 2, top + 1.6)
    c.tile_roof(-W - 5, W + 5, -W + 8, W - 8, top + 2.0, top - 17, "slate", moss=0.2)
    # Dormer.
    c.plaster(c.rect_pts(-6, top - 9, 4, top + 1))
    c.window(-1.0, top - 4.0, 4.0, 4.0, shutters=False, lit=True)
    c.tile_roof(-8, 6, -1, -1, top - 8, top - 14, "slate", moss=0.1, row=2.0)
    smoke = c.chimney(W - 12, top - 8, top - 24, 5.6)
    c.sign(-W + 1, -24.5, 6.0, 4.0, "tankard")
    c.lantern(-0.8, -15.6)
    c.barrel(24, 1.0)
    c.barrel(29.6, 1.2, 2.4, 4.8)
    c.rect(2, 0.8, 14, 2.0, WOOD_PALE)
    for x in (3, 12.5):
        c.rect(x, 2.0, x + 0.7, 4.2, WOOD_DARK, width=1.5)
    c.ellipse(6, 0.3, 0.8, 0.6, (214, 190, 120), width=1.4)
    c.bench(-1, 6, 4.6)
    c.worn_ground(-16, 16, -1, 8)
    return {"smoke": smoke}


def carpentry(c):
    """The carpenter's: a cottage end and an open shed of posts and braces full of stacked
    boards, a sawhorse with a log, shavings on the ground."""
    W = 44
    top = -24
    plinth(c, -W, -8, 0)
    timber_frame(c, -W, -8, -2.4, top, [-W + 1, -26, -9], rail=-13.5)
    c.door(-26.0 + 9.0, -0.2, 6.2, 12.5)
    c.window(-36.0, -12.5, 5.5, 5.5, box=True)
    c.eave_shadow(-W, -8, top + 1.6)
    # The shed: dark inside, boards on racks, posts and braces.
    c.rect(-8, -22, W, 0, (52, 38, 26))
    for k in range(5):
        y = -4.0 - k * 3.4
        c.beam((-5, y), (W - 4, y), 1.2, WOOD_PALE)
    for k in range(6):
        c.rect(-4 + k * 7.6, -18, 3.2 + k * 7.6, -15.6, (196, 150, 96), width=1.6)
    for x in (-7.5, 18, W - 1):
        c.post(x, -22, 0, 2.2)
    c.beam((-7, -14), (-1, -21), 1.4)
    c.beam((W - 1.5, -14), (W - 7.5, -21), 1.4)
    c.eave_shadow(-8, W, -22.4, 3.0, 140)
    c.tile_roof(-W - 3, -6, -W + 7, -8, top + 2.0, top - 16, "shingle", moss=0.2)
    c.tile_roof(-9, W + 3, -9, W - 3, -22, -30, "shingle", moss=0.15, row=2.4)
    smoke = c.chimney(-34, top - 7, top - 22, 5.0)
    # Sawhorse with a log, a stack of planks, a log pile.
    for x in (19, 26):
        c.beam((x - 1.6, 4.6), (x + 1.6, -0.6), 0.6, WOOD_DARK)
        c.beam((x + 1.6, 4.6), (x - 1.6, -0.6), 0.6, WOOD_DARK)
    c.beam((14, -0.8), (31, -1.6), 2.4, (150, 110, 70))
    c.ellipse(31, -1.6, 1.2, 1.2, (210, 170, 110), width=2)
    c.rect(-4, 2.0, 10, 3.0, (196, 150, 96), width=1.6)
    c.rect(-3.4, 0.9, 9.4, 2.0, (186, 140, 88), width=1.6)
    c.logs(34, 46, 2.4, 3, 1.2)
    c.worn_ground(-24, 34, -1, 8, (170, 140, 96), 140)
    return {"smoke": smoke}


def dyer(c):
    """The dyer's: a stone and timber house with blue-stained walls by the vats, a tenter frame
    hung with red, blue and yellow cloth, and the steaming vats."""
    W = 28
    top = -24
    x0 = -W - 22
    c.stone_wall(c.rect_pts(x0, -8, x0 + 2 * W, 0), 2.6, (3.6, 6.0), STONE_GREY)
    timber_frame(c, x0, x0 + 2 * W, -8, top, [x0 + 1, x0 + 22, x0 + 2 * W - 1], braces=True)
    c.door(-30.0, -0.2, 6.2, 12.0, frame="stone")
    c.window(-12.0, -15.0, 6.0, 5.5, box=True)
    c.eave_shadow(x0, x0 + 2 * W, top + 1.6)
    c.tile_roof(x0 - 3, x0 + 2 * W + 3, x0 + 8, x0 + 2 * W - 8, top + 2.0, top - 16, "clay", moss=0.2)
    smoke = c.chimney(x0 + 12, top - 6, top - 22, 5.0)
    # Tenter frame with hanging cloth.
    fx0, fx1 = 12, 50
    for x in (fx0, (fx0 + fx1) / 2, fx1):
        c.post(x, -21, 1.0, 1.4, WOOD_DARK)
    c.beam((fx0 - 1, -20.4), (fx1 + 1, -20.4), 1.2, WOOD_DARK)
    for k, col in enumerate([(140, 64, 52), (66, 82, 120), (186, 156, 84), (112, 66, 90)]):
        cx0 = fx0 + 1 + k * 9.2
        lay = c.layer()
        pts = [(cx0, -19.8), (cx0 + 8.4, -19.8), (cx0 + 8.6, -6 + k % 2), (cx0 + 4.2, -5.0 + k % 2),
               (cx0 - 0.2, -6 + k % 2)]
        c.poly(pts, col, lay=lay)
        lay = c.shade(c.grain(lay, 0.06, 1.0), 1.15, 0.8, -20, -5)
        c.put(lay)
        for j in range(3):
            xx = cx0 + 1.5 + j * 2.6
            c.line([(xx, -19.4), (xx + 0.3, -6.5)], mix(col, (20, 10, 10), 0.35), 0.25)
    # Vats.
    for cx, col in ((-4, (52, 74, 140)), (4, (160, 44, 42))):
        c.barrel(cx, 3.0, 3.4, 4.0, WOOD)
        c.ellipse(cx, -1.0, 2.8, 0.6, col)
    c.post(-10, -6, 3.0, 0.8, WOOD_DARK)
    c.line([(-12, -6), (8, -7.2)], WOOD_PALE, 0.4)
    c.worn_ground(-36, 8, -1, 8, (110, 110, 120), 150)
    return {"smoke": smoke}


def potter(c):
    """The potter's: a cottage, a beehive kiln with its fire hole, shelves of drying pots."""
    W = 26
    top = -23
    x0 = -W - 18
    plinth(c, x0, x0 + 2 * W, 0)
    timber_frame(c, x0, x0 + 2 * W, -2.4, top, [x0 + 1, x0 + 18, x0 + 2 * W - 1], rail=-13.5)
    c.door(-35.0, -0.2, 6.2, 12.0)
    c.window(-18.5, -12.5, 5.0, 5.5, shutters=False)
    c.eave_shadow(x0, x0 + 2 * W, top + 1.6)
    c.thatch_roof(x0 - 3, x0 + 2 * W + 3, x0 + 9, x0 + 2 * W - 9, top + 2.0, top - 16)
    smoke = c.chimney(x0 + 8, top - 6, top - 20, 4.6)
    # Shelf of drying pots under a little pent roof.
    c.post(-11, -16, 0, 1.4, WOOD_DARK)
    c.post(4, -16, 0, 1.4, WOOD_DARK)
    for y in (-5.0, -10.5):
        c.rect(-11.5, y, 4.5, y + 0.9, WOOD_PALE, width=1.6)
        for k in range(6):
            c.pot(-9.6 + k * 2.7, y, 2.6 - (k % 2) * 0.5, (196, 140, 96))
    c.tile_roof(-14, 7, -12, 5, -15.6, -19.4, "shingle", moss=0.0, row=1.9, tile=2.6)
    # The kiln: a stone beehive with a fire hole and a smoke vent.
    kx = 22
    c.stone_wall([(kx - 11, 0), (kx - 10.5, -8), (kx - 7, -15), (kx, -18.5), (kx + 7, -15),
                  (kx + 10.5, -8), (kx + 11, 0)], 2.2, (3.0, 4.4), STONE, rough=True)
    c.poly([(kx - 2.6, 0), (kx - 2.6, -3.6), (kx, -5.2), (kx + 2.6, -3.6), (kx + 2.6, 0)], (40, 20, 12))
    c.poly([(kx - 1.6, 0), (kx - 1.6, -2.8), (kx, -3.8), (kx + 1.6, -2.8), (kx + 1.6, 0)],
           (240, 140, 50), ink=None)
    c.glow(kx, -1.6, 5.0, (255, 140, 50), 80)
    c.rect(kx - 2, -21, kx + 2, -18, (150, 136, 112), radius=0.3)
    c.logs(kx - 10, kx - 4, 1.4, 2, 0.8)
    for k in range(4):
        c.pot(4 + k * 2.4, 2.4, 2.2, (190, 110, 70))
    c.worn_ground(-34, 30, -1, 8, (150, 110, 80), 140)
    return {"smoke": smoke, "chimney": (kx, -21.0), "glow": (kx, -1.6)}


def chapel(c):
    """The village chapel: a stone nave with buttresses and lancet windows, the west front with
    its bell-cote facing the street, a slate roof, a few grave crosses in the yard."""
    W = 30
    top = -30
    c.stone_wall(c.rect_pts(-W, top, W, 0), 3.0, (4.0, 7.0), STONE_GREY, quoins=[-W + 2.2, W - 2.2])
    for x in (-W + 12, W - 12):
        c.stone_wall([(x - 2.6, 0), (x - 2.6, -16), (x - 1.2, -22), (x + 1.2, -22), (x + 2.6, -16),
                      (x + 2.6, 0)], 2.6, (2.6, 4.2), STONE_GREY)
    for x in (-W + 5.5, W - 5.5):
        c.poly([(x - 2.2, -6), (x - 2.2, -17), (x, -20), (x + 2.2, -17), (x + 2.2, -6)], (172, 160, 140))
        c.poly([(x - 1.4, -7), (x - 1.4, -16.4), (x, -18.6), (x + 1.4, -16.4), (x + 1.4, -7)],
               (236, 170, 84) if not c.burnt else (24, 18, 16), width=2)
        c.line([(x, -18.4), (x, -7.2)], (120, 90, 60), 0.3)
    c.eave_shadow(-W, W, top + 1.0)
    c.tile_roof(-W - 3, W + 3, -W + 10, W - 10, top + 1.5, top - 18, "slate", moss=0.25)
    # West front: a gable over the door, a round window and the bell-cote on top.
    c.stone_wall([(-12, 0), (-12, top), (0, top - 17), (12, top), (12, 0)], 2.8, (3.4, 6.0), STONE,
                 quoins=[-10.6, 10.6])
    c.poly([(-5.2, 0), (-5.2, -11), (-3.6, -14.6), (0, -16.2), (3.6, -14.6), (5.2, -11), (5.2, 0)],
           (176, 160, 130))
    c.poly([(-4.0, 0), (-4.0, -10.6), (0, -14.4), (4.0, -10.6), (4.0, 0)], (34, 24, 16))
    c.planks([(-3.8, -0.2), (-3.8, -10.4), (0, -14.0), (3.8, -10.4), (3.8, -0.2)], True, 1.9)
    c.ellipse(1.8, -6.0, 0.5, 0.5, None, K.IRON, 2)
    c.ellipse(0, -22.0, 3.0, 3.0, (176, 160, 130), width=3)
    c.ellipse(0, -22.0, 2.0, 2.0, (236, 170, 84) if not c.burnt else (24, 18, 16), width=2)
    c.line([(-2, -22), (2, -22)], (120, 90, 60), 0.3)
    c.line([(0, -24), (0, -20)], (120, 90, 60), 0.3)
    c.beam((-13.5, top + 1.5), (0, top - 17.8), 2.0, (176, 160, 130))
    c.beam((13.5, top + 1.5), (0, top - 17.8), 2.0, (176, 160, 130))
    c.stone_wall(c.rect_pts(-3.6, top - 27, 3.6, top - 15), 2.2, (2.6, 3.6), STONE)
    c.rect(-2.2, top - 25, 2.2, top - 19, (34, 24, 16))
    c.ellipse(0, top - 20.4, 1.4, 1.6, (176, 140, 60), width=2)
    c.poly([(-4.6, top - 26.6), (4.6, top - 26.6), (0, top - 31)], (84, 92, 112))
    c.line([(0, top - 31), (0, top - 34)], K.IRON, 0.35)
    c.line([(-1.2, top - 33), (1.2, top - 33)], K.IRON, 0.35)
    c.rect(-7, -0.2, 7, 1.2, (168, 152, 124), radius=0.2)
    for x in (18, 23.5, 29):
        c.rect(x - 0.5, 0.2, x + 0.5, 4.6, (150, 146, 136), width=1.6)
        c.rect(x - 1.8, 1.2, x + 1.8, 2.0, (150, 146, 136), width=1.6)
    c.bush(-W - 1, 1.2, 6, 4, 3)
    c.worn_ground(-8, 8, 0, 8)
    return {}


IRON_C = K.IRON

HOUSES = {
    "cottage_thatch": (cottage_thatch, (-44, -80, 60, 14)),
    "cottage_stone": (cottage_stone, (-44, -64, 60, 14)),
    "farmhouse": (farmhouse, (-62, -72, 76, 14)),
    "smithy": (smithy, (-50, -80, 70, 14)),
    "bakery": (bakery, (-40, -66, 72, 14)),
    "granary": (granary, (-30, -46, 50, 14)),
    "great_barn": (great_barn, (-70, -84, 100, 14)),
    "post_mill": (post_mill, (-26, -78, 52, 14)),
    "tavern": (tavern, (-48, -80, 70, 14)),
    "carpentry": (carpentry, (-52, -70, 70, 14)),
    "dyer": (dyer, (-58, -68, 74, 14)),
    "potter": (potter, (-52, -66, 64, 14)),
    "chapel": (chapel, (-40, -76, 60, 14)),
}
## Street houses a raid can burn: each has a burnt-out twin with the same seed.
BURNT = ["cottage_thatch", "cottage_stone", "farmhouse", "smithy", "bakery", "tavern",
         "carpentry", "dyer", "potter"]


def paint(name, seed):
    """One house cropped to its picture: (image, body box, anchors, foot in the image, field px).
    A "_burnt" name paints its house's burnt-out twin: the fire anchor sits in the roof's hole."""
    burnt = name.endswith("_burnt")
    fn, (l, t, r, b) = HOUSES[name.removesuffix("_burnt")]
    c = Canvas(l, t, r, b, seed, TALL)
    c.burnt = burnt
    anchors = fn(c)
    if burnt:
        anchors = {"fire": c.fire}
    anchors = {k: (v[0], round(v[1] * TALL, 2)) for k, v in anchors.items()}
    img, box = c.finish()
    x0, y0, x1, y1 = img.getchannel("A").point(lambda v: 255 if v > 3 else 0).getbbox()
    img = img.crop((x0, y0, x1, y1))
    foot = (-l - x0 / K.OUT, -c.y0 - y0 / K.OUT)
    return img, box, anchors, foot


## The elevations stand this much taller than drawn (the courtyard's houses are nearly as
## tall as they are wide).
TALL = 1.28
PAD = 8
ATLAS_W = 2048


def pack(shots):
    """Shelf-packs the houses, tallest first; returns the atlas and each house's rect."""
    order = sorted(range(len(shots)), key=lambda i: -shots[i][1].height)
    rects = [None] * len(shots)
    x = y = PAD
    shelf = 0
    for i in order:
        im = shots[i][1]
        if x + im.width + PAD > ATLAS_W:
            x = PAD
            y += shelf + PAD
            shelf = 0
        rects[i] = (x, y, im.width, im.height)
        x += im.width + PAD
        shelf = max(shelf, im.height)
    atlas = Image.new("RGBA", (ATLAS_W, y + shelf + PAD), (0, 0, 0, 0))
    for (name, im, *_), (rx, ry, _, _) in zip(shots, rects):
        atlas.alpha_composite(im, (rx, ry))
    return atlas, rects


def _round(v):
    return round(float(v), 2)


def main():
    only = None
    preview = None
    for arg in sys.argv[1:]:
        if arg.startswith("--only="):
            only = arg.split("=", 1)[1].split(",")
        if arg.startswith("--preview="):
            preview = arg.split("=", 1)[1]
    names = list(HOUSES) + [n + "_burnt" for n in BURNT]
    names = [n for n in names if only is None or n in only]
    seeds = {n: 101 + i * 17 for i, n in enumerate(HOUSES)}
    shots = []
    for name in names:
        shots.append((name,) + paint(name, seeds[name.removesuffix("_burnt")]))
    if preview:
        z = 3.0 * 1.3 / K.OUT
        imgs = [s[1].resize((int(s[1].width * z), int(s[1].height * z)), Image.LANCZOS) for s in shots]
        per = 3
        rows = [imgs[i:i + per] for i in range(0, len(imgs), per)]
        width = max(sum(i.width + 20 for i in r) + 20 for r in rows)
        height = sum(max(i.height for i in r) + 20 for r in rows) + 20
        sheet = Image.new("RGBA", (width, height), (120, 128, 100, 255))
        y = 20
        for r in rows:
            x = 20
            for im in r:
                sheet.alpha_composite(im, (x, y))
                x += im.width + 20
            y += max(i.height for i in r) + 20
        sheet.convert("RGB").save(preview)
        return
    if only is not None:
        raise SystemExit("--only needs --preview: the sheet is written whole")
    atlas, rects = pack(shots)
    atlas.save(os.path.join(OUT_DIR, "village.png"))
    kit_path = os.path.join(OUT_DIR, "kit.json")
    with open(kit_path) as f:
        kit = json.load(f)
    kit["village"] = {
        "scale": K.OUT,
        "props": [s[0] for s in shots],
        "rects": [list(r) for r in rects],
        "feet": [[_round(s[4][0]), _round(s[4][1])] for s in shots],
        "anchors": [{k: [_round(v[0]), _round(v[1])] for k, v in s[3].items()} for s in shots],
        "boxes": [[_round(v) for v in s[2]] for s in shots],
    }
    with open(kit_path, "w") as f:
        json.dump(kit, f, indent=1, sort_keys=True)
        f.write("\n")
    print("village.png", atlas.size, "houses", len(shots))


if __name__ == "__main__":
    main()
