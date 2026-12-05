"""Build the player's additional ruin poses from licensed Black Day camp sprites.

Keeps the pixels, shading and grain of the in-game kit. The intact sprites, the
barracks ruins and the workshop ruins are loaded directly, without a second bake.
Requires Pillow; run from any directory. No external art inputs.
"""
from pathlib import Path

from PIL import Image, ImageChops, ImageDraw, ImageFilter

CAMP = Path(__file__).resolve().parents[2] / "assets/art/fortress/camp"
SIZE = (320, 154)


def source(name):
    return Image.open(CAMP / f"{name}.png").convert("RGBA")


def place(canvas, layer, center, bottom, *, size=None, angle=0):
    layer = layer.crop(layer.getchannel("A").getbbox())
    if size:
        layer = layer.resize(size, Image.Resampling.LANCZOS)
    if angle:
        layer = layer.rotate(angle, Image.Resampling.BICUBIC, expand=True)
    layer = layer.crop(layer.getchannel("A").getbbox())
    canvas.alpha_composite(layer, (round(center - layer.width / 2), bottom - layer.height))


def cut(layer, points):
    mask = Image.new("L", layer.size)
    ImageDraw.Draw(mask).polygon(points, fill=255)
    mask = mask.filter(ImageFilter.GaussianBlur(0.65))
    layer = layer.copy()
    layer.putalpha(ImageChops.multiply(layer.getchannel("A"), mask))
    return layer


def unbleached_canvas(layer):
    """Restore the neutral linen hue only on red cloth, without discarding dirty folds."""
    dest = layer.copy()
    dest.putdata([
        (
            min(255, round(r * (1 - dye) + (r * .93 + 24) * dye)),
            min(255, round(g * (1 - dye) + (r * .83 + 18) * dye)),
            min(255, round(b * (1 - dye) + (r * .69 + 14) * dye)),
            a,
        )
        for r, g, b, a in (layer.get_flattened_data() if hasattr(layer, "get_flattened_data") else layer.getdata())
        for dye in [min(1., max(0., (r - g - 17) / 20.)) *
                    min(1., max(0., (g - 1.22 * b + 6) / 10.)) *
                    min(1., max(0., (r - 44) / 34.))]
    ])
    return dest


def infirmary():
    result = Image.new("RGBA", SIZE)
    place(result, unbleached_canvas(source("barons_ruined")), 158, 143, size=(290, 52))
    cot = cut(source("works_infirmary"), [
        (70, 180), (93, 159), (130, 157), (158, 167), (169, 185), (153, 218),
        (83, 223), (70, 213),
    ])
    place(result, cot, 80, 147, size=(86, 42), angle=-13)
    return result


def warehouse():
    result = Image.new("RGBA", SIZE)
    low_wreck = cut(source("workshop_ruins"), [
        (0, 59), (52, 57), (87, 46), (114, 56), (138, 70), (190, 87),
        (221, 81), (260, 62), (299, 71), (320, 88), (320, 149), (0, 149),
    ])
    place(result, low_wreck, 157, 145, size=(303, 65))
    chest = cut(source("works_warehouse"), [
        (125, 96), (196, 91), (205, 96), (205, 174), (195, 181),
        (127, 181), (121, 171), (122, 105),
    ])
    place(result, chest, 195, 144, size=(86, 69), angle=16)
    return result


if __name__ == "__main__":
    infirmary().save(CAMP / "expedition_infirmary_ruined.png", optimize=True)
    warehouse().save(CAMP / "expedition_warehouse_ruined.png", optimize=True)
