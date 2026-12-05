"""Painted torsos for the enemy captains, derived from the army's painted busts.

The fifteen captain atlases (three kinds, five faction looks: army_designs.py) had no painted
torso, so build_army.py drew them from flat shapes: the only flat figures in the army. Each
captain now wears the painted bust that fits its design (the helmet, armour and race it
asks for), recoloured so it does not read as the trooper it came from: blackened, burnished or gilded
steel, an orc's skin turned to clay or moss, ochre leather. The team colour (the busts'
blue, see build_army.cloth_layer) is never touched. The badge on the back (pennant, trophy,
banner) and the captain's stature still come from build_army.py.

    python3 tools/art/derive_captains.py
    python3 tools/art/build_army.py drill_captain war_captain shield_captain ... (all fifteen)
"""
import colorsys
from pathlib import Path

from PIL import Image

PAINTED = Path(__file__).resolve().parents[2] / "assets/art/units/painted"

# captain: (donor bust, recolours applied in order)
CAPTAINS = {
    "drill_captain": ("captain", ("burnish",)),
    "drill_captain_empire": ("imperial_guard", ("gild",)),
    "drill_captain_horde": ("orc_raider", ()),
    "drill_captain_undead": ("bone_guard", ("pale",)),
    "drill_captain_beasts": ("troll", ()),
    "war_captain": ("marshal", ("blacken",)),
    "war_captain_empire": ("swordmaster", ("burnish",)),
    "war_captain_horde": ("orc_raider", ("clay", "blacken")),
    "war_captain_undead": ("wight", ("blacken",)),
    "war_captain_beasts": ("hill_giant", ("stone",)),
    "shield_captain": ("rondashier", ("ochre",)),
    "shield_captain_empire": ("imperial_marshal", ()),
    "shield_captain_horde": ("orc_raider", ("moss",)),
    "shield_captain_undead": ("grave_lord", ("pale",)),
    "shield_captain_beasts": ("tunneler", ("ochre",)),
}


def team_weight(r, g, b):
    """The share of team colour in a pixel, as build_army.cloth_layer reads it."""
    return min(1., max(0., (b - r * 1.17 - 9.) / 29.))


def recolour(h, s, v, op):
    """One recolour on a pixel in HSV (0..1). Metal: low saturation; skin and leather: warm."""
    hue = h * 360
    metal = s < .22
    green = 55 <= hue <= 150 and s > .18
    warm = (hue < 50 or hue > 330) and s > .18
    if op == "blacken" and metal:
        v *= .6
    elif op == "burnish" and metal:
        v = min(1., v * 1.12)
        s = s * .6
    elif op == "gild" and metal and v > .35:
        h, s = 42 / 360, max(s, .38)
    elif op == "pale" and (metal or warm):
        s *= .55
        v = min(1., v * 1.08)
    elif op == "ochre" and warm:
        h, s = 36 / 360, min(1., s * 1.1)
    elif op == "stone":
        s *= .6
    elif op == "clay" and green:
        h, s = 18 / 360, s * .85
    elif op == "moss" and green:
        h, s, v = 92 / 360, s * .9, v * .78
    return h, s, v


def derive(donor, ops):
    art = Image.open(PAINTED / f"{donor}.png").convert("RGBA")
    out = []
    for r, g, b, a in art.get_flattened_data():
        if a == 0 or not ops:
            out.append((r, g, b, a))
            continue
        keep = team_weight(r, g, b)
        h, s, v = colorsys.rgb_to_hsv(r / 255, g / 255, b / 255)
        for op in ops:
            h, s, v = recolour(h, s, v, op)
        nr, ng, nb = colorsys.hsv_to_rgb(h, min(1., s), min(1., v))
        out.append(tuple(round(o * (1 - keep) + c * keep) for o, c in
                         zip((nr * 255, ng * 255, nb * 255), (r, g, b))) + (a,))
    art.putdata(out)
    return art


def main():
    for captain, (donor, ops) in CAPTAINS.items():
        derive(donor, ops).save(PAINTED / f"{captain}.png", optimize=True)
        print(captain, "<-", donor, ", ".join(ops) or "as painted")


if __name__ == "__main__":
    main()
