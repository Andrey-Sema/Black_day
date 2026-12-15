"""Bake the small caster decks from the existing weathered stone tower."""
from PIL import Image, ImageDraw
from bake_tower_shadows import ART, CELL, FOOT, SHADOW_CELL, SHADOW_FOOT, build_shadow


def bake():
    donor = Image.open(ART / "cannon_base.png").convert("RGBA")
    # Keep the original stone, deck and parapet; remove the flag above the rampart.
    donor.paste((0, 0, 0, 0), (0, 0, donor.width, 76))
    donor.paste((0, 0, 0, 0), (139, 76, 147, 86))
    donor = donor.crop((35, 0, 397, 480))
    elevations = Image.new("RGBA", (CELL[0] * 3, CELL[1]))
    shadows = Image.new("RGBA", (SHADOW_CELL[0] * 3, SHADOW_CELL[1]))
    for index, (trim, metal) in enumerate((
        ((116, 94, 121), (147, 122, 88)),
        ((105, 126, 137), (148, 159, 159)),
        ((138, 91, 72), (135, 106, 79)),
    )):
        body = donor.copy()
        cloth_box = (168, 234, 199, 302)
        cloth = body.crop(cloth_box)
        pixels = cloth.load()
        for y in range(cloth.height):
            for x in range(cloth.width):
                r, g, b, alpha = pixels[x, y]
                if alpha and b > r * 1.16 and b > g * 1.07:
                    value = (r * .3 + g * .6 + b * .1) / 86
                    pixels[x, y] = (*[min(255, round(t * value)) for t in trim], alpha)
        body.paste(cloth, cloth_box)
        # A worn symbol cut on each plinth; the parapet otherwise uses the same masonry.
        draw = ImageDraw.Draw(body)
        if index == 0:
            draw.ellipse((170, 102, 190, 113), outline=metal, width=2)
            draw.line((175, 112, 184, 103), fill=metal, width=2)
        elif index == 1:
            draw.line((180, 100, 180, 115), fill=metal, width=2)
            draw.line((172, 104, 188, 112), fill=metal, width=2)
            draw.line((172, 112, 188, 104), fill=metal, width=2)
        else:
            draw.arc((170, 98, 190, 114), 0, 180, fill=metal, width=2)
            draw.line((174, 110, 186, 110), fill=metal, width=2)
        # The cell's feet match the original elevation atlas.
        fitted = body.resize((340, 465), Image.Resampling.LANCZOS)
        cell = Image.new("RGBA", CELL)
        cell.alpha_composite(fitted, (4, 15))
        elevations.alpha_composite(cell, (index * CELL[0], 0))
        shadow = build_shadow(cell.getchannel("A"), FOOT, SHADOW_CELL, SHADOW_FOOT)
        shadows.alpha_composite(shadow, (index * SHADOW_CELL[0], 0))
    elevations.save(ART / "elemental_tower_decks.png", optimize=True)
    shadows.save(ART / "elemental_tower_shadows.png", optimize=True)


if __name__ == "__main__":
    bake()
