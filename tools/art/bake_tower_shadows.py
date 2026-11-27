"""Project grounded tower elevations onto the battlefield and bake their penumbra."""

from pathlib import Path

from PIL import Image, ImageChops, ImageDraw, ImageFilter

ART = Path(__file__).resolve().parents[2] / "assets/art/fortress/grounded"
CELL = (360, 492)
FOOT = (174, 435)
SHADOW_CELL = (528, 192)
SHADOW_FOOT = (180, 48)


def projected(alpha, art_foot, shadow_cell, shadow_foot):
    # Affine map from elevation pixels to the ground plane. Light falls from upper left.
    xx, xy, yx, yy = .84, -.49, .025, -.19
    determinant = xx * yy - xy * yx
    a, b, d, e = (yy / determinant, -xy / determinant, -yx / determinant, xx / determinant)
    x, y = shadow_foot
    shadow = alpha.transform(
        shadow_cell,
        Image.Transform.AFFINE,
        (a, b, art_foot[0] - a * x - b * y, d, e, art_foot[1] - d * x - e * y),
        Image.Resampling.BICUBIC,
    )
    return shadow.filter(ImageFilter.GaussianBlur(5.7))


def footprint(alpha, art_foot, shadow_cell, shadow_foot):
    foot_x, foot_y = art_foot
    sole = alpha.crop((0, foot_y - 40, alpha.width, foot_y - 16)).getbbox()
    left, right = sole[0] - foot_x, sole[2] - foot_x
    out = Image.new("L", shadow_cell)
    x, y = shadow_foot
    ImageDraw.Draw(out).ellipse((x + left - 4, y - 17, x + right + 8, y + 20), fill=157)
    return out.filter(ImageFilter.GaussianBlur(7.0))


def build_shadow(alpha, art_foot, shadow_cell, shadow_foot):
    cast = projected(alpha, art_foot, shadow_cell, shadow_foot)
    cast = cast.point(lambda value: round(value * .42))
    contact = footprint(alpha, art_foot, shadow_cell, shadow_foot)
    shadow = Image.new("RGBA", shadow_cell, "white")
    shadow.putalpha(ImageChops.lighter(cast, contact))
    return shadow


def bake():
    towers = Image.open(ART / "towers.png").convert("RGBA")
    atlas = Image.new("RGBA", (SHADOW_CELL[0] * 4, SHADOW_CELL[1] * 2))
    for i in range(8):
        col, row = i % 4, i // 4
        x, y = col * CELL[0], row * CELL[1]
        alpha = towers.crop((x, y, x + CELL[0], y + CELL[1])).getchannel("A")
        shadow = build_shadow(alpha, FOOT, SHADOW_CELL, SHADOW_FOOT)
        atlas.paste(shadow, (col * SHADOW_CELL[0], row * SHADOW_CELL[1]))
    atlas.save(ART / "tower_shadows.png", optimize=True)
    keep = Image.open(ART / "keep.png").getchannel("A")
    shadow = build_shadow(keep, (keep.width // 2, keep.height - 12), (1008, 264), (312, 66))
    shadow.save(ART / "keep_shadow.png", optimize=True)


if __name__ == "__main__":
    bake()
