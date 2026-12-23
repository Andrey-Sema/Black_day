"""Bake the six approved stage-one infantry *idle* views. Never writes runtime atlases.

Run with Pillow: python3 tools/art/bake_soldier_views.py [--check].
Parts and their front-to-back draw order live beside the painted torsos in views/.
The same palette transform is used for source atlas frames and the new poses.
"""

import argparse
import io
import json
import re
from pathlib import Path

from PIL import Image, ImageDraw

import build_army as rig

ROOT = Path(__file__).resolve().parents[2]
VIEWS = ROOT / "assets/art/units/painted/views"
DOCS = ROOT / "docs/art/soldier_views"
UNITS = ("swordsman", "archer", "pikeman")
SIZE = (rig.WIDTH, rig.HEIGHT)
BG = "#6e785f"


def require(ok, message):
    if not ok:
        raise ValueError(message)


def rgba(path):
    with Image.open(path) as image:
        require(image.mode == "RGBA", f"Missing straight RGBA in {path}")
        return image.copy()


def flatten(image):
    return image.get_flattened_data() if hasattr(image, "get_flattened_data") else image.getdata()


def player_colors():
    text = (ROOT / "src/view/art/heraldry.gd").read_text(encoding="utf-8")
    def first(name):
        match = re.search(rf'^const {name}:.*?Color\("([0-9a-fA-F]{{6}})"\)', text, re.M)
        require(match, f"Missing default player swatch {name}")
        return bytes.fromhex(match.group(1))
    return first("CLOTH"), first("TRIM")


def colorize(body, mask, colors):
    """Neutral daylight and no ground shadow; soldiers.gdshader: dyed() and trim."""
    require(mask.getchannel("A").tobytes() == body.getchannel("A").tobytes(), "Mask alpha mismatch")
    require(mask.getchannel("B").getextrema() == (0, 0), "Non-zero blue in cloth mask")
    cloth, trim = colors
    pixels = []
    for (r, g, b, a), (red, green, _, _) in zip(flatten(body), flatten(mask)):
        if not a:
            pixels.append((0, 0, 0, 0))
            continue
        luma = (0.3 * r + 0.6 * g + 0.1 * b) / 255
        shade = min(1.0, 1.5 * luma)
        value = max(0.18, 0.82 + (luma - 0.56) * 1.6)
        wr, wg = 0.88 * red / 255, green / 255
        channels = []
        for c, swatch, trim_c, highlight in zip((r, g, b), cloth, trim, (255, 247.35, 229.5)):
            dye = swatch * min(value, 1.0) + highlight * max(0, value - 1.0) * 0.45
            base = c * (1 - wr) + dye * wr
            channels.append(min(255, max(0, round(base * (1 - wg) + trim_c * shade * wg))))
        pixels.append((*channels, a))
    out = Image.new("RGBA", body.size)
    out.putdata(pixels)
    return out


def pose(unit, view, colors):
    name = f"{unit}_{view}"
    manifest = json.loads((VIEWS / "parts" / f"{name}.json").read_text(encoding="utf-8"))
    layers = manifest["layers"]
    ids = [piece["id"] for piece in layers]
    require(len(set(ids)) == len(ids), f"{name}: duplicate layer id")
    for token in ("torso", "arm", "leg", "weapon"):
        require(any(token in ident for ident in ids), f"{name}: missing {token} layer")
    color = Image.new("RGBA", SIZE)
    mask = Image.new("RGBA", SIZE)
    legs = Image.new("RGBA", SIZE)
    points = {}
    for entry in layers:
        ident = entry["id"]
        path = (VIEWS / entry["path"]).resolve()
        require(path.is_relative_to(VIEWS.resolve()), f"Non-local layer: {path}")
        x, y, w, h = entry["box"]
        require(0 <= x and 0 <= y and w > 0 and h > 0 and x + w <= SIZE[0] and y + h <= SIZE[1],
                f"{name}: {ident} placed outside frame")
        art = rgba(path)
        if ident == "torso":
            require(path == VIEWS / f"{name}.png" and art.height == 360, f"{name}: torso contract")
        require(art.getchannel("A").getbbox() is not None, f"Empty {ident}")
        neutral, material = rig.cloth_split(art)
        neutral = neutral.resize((w, h), Image.Resampling.LANCZOS)
        material = material.resize((w, h), Image.Resampling.LANCZOS)
        material.putalpha(neutral.getchannel("A"))
        layer = Image.new("RGBA", SIZE)
        layer.alpha_composite(neutral, (x, y))
        color.alpha_composite(layer)
        mask.alpha_composite(material, (x, y))
        if "leg" in ident:
            legs.alpha_composite(layer)
        if ident in ("torso", "weapon"):
            bounds = layer.getchannel("A").point(lambda a: 255 if a >= 64 else 0).getbbox()
            points[ident] = bounds
    require(color.getchannel("A").getbbox() is not None, f"{name}: empty frame")
    x0, y0, x1, y1 = color.getchannel("A").getbbox()
    require(x0 >= 2 and y0 >= 2 and x1 <= SIZE[0]-2 and y1 <= SIZE[1]-2,
            f"{name}: cut-off artwork")
    mask.putalpha(color.getchannel("A"))
    ac = color.getchannel("A")
    solid = [r for r, a in zip(mask.getchannel("R").tobytes(), ac.tobytes()) if a >= 128]
    fraction = sum(solid) / (255 * len(solid))
    strong = sum(v >= 128 for v in solid) / len(solid)
    require(0.25 <= fraction <= 0.50 and 0.25 <= strong <= 0.50,
            f"{name}: team cloth weighted={fraction:.1%} solid={strong:.1%}")
    crown = points["torso"][1]
    require(abs(crown - (47 if unit == "archer" else 45)) <= 2, f"{name}: crown at {crown}")
    # Exclude weapons from support measurement. With alpha AA, only solid pixels locate the soles.
    support = legs.getchannel("A").point(lambda a: 255 if a >= 64 else 0)
    sole = support.getbbox()[3] - 1
    require(sole == rig.FOOT[1], f"{name}: sole y={sole}")
    for half in ((0,sole-1,rig.FOOT[0],sole+1),(rig.FOOT[0]+1,sole-1,SIZE[0],sole+1)):
        require(support.crop(half).getbbox(), f"{name}: foot missing next to the anchor")
    if unit == "pikeman":
        require(points["weapon"][1] <= crown-10, f"{name}: pike not held upright")
    if unit == "swordsman":
        require(points["weapon"][1] < crown + 13, f"{name}: sword not raised")
    print(f"{name}: crown={crown}, sole={sole}, weapon_top={points['weapon'][1]}, "
          f"team={fraction:.1%} (solid threshold={strong:.1%})")
    return colorize(color, mask, colors)


def side(unit, colors):
    prefix = ROOT / f"assets/art/units/army/unit_{unit}"
    bounds = (0, 0, SIZE[0], SIZE[1])
    art = rgba(f"{prefix}_atlas.png").crop(bounds)
    mask = rgba(f"{prefix}_mask.png").crop(bounds)
    return colorize(art, mask, colors)


# Compact original grid lettering keeps sheets byte-identical without system fonts or locale.
GLYPHS = {
 "А":"0e11111f111111","Б":"1f10101e11111e","В":"1e11111e11111e","Г":"1f101010101010",
 "Д":"0e0a0a0a0a1f11","Е":"1f10101e10101f","Ж":"1515150e151515","И":"11111315191111",
 "З":"0e11010601110e","Й":"0a001113151911","К":"11121418141211","Л":"0f090909090911","М":"111b1515111111",
 "Н":"1111111f111111","О":"0e11111111110e","П":"1f111111111111","Р":"1e11111e101010",
 "С":"0f10101010100f","Т":"1f040404040404","У":"1111110f01011e","Ф":"040e1515150e04",
 "Х":"11110a040a1111","Ц":"1212121212121f","Ч":"1111110f010101","Ш":"1515151515151f",
 "Щ":"1515151515151f","Ы":"1111111d15151d","Ь":"1010101e11111e","Э":"1e01010f01011e",
 "Ю":"1619191d191916","Я":"0f11110f050911","Ё":"0a1f101e10101f",
 "B":"1e11111e11111e","L":"1010101010101f","A":"0e11111f111111","C":"0f10101010100f",
 "K":"11121418141211","D":"1e11111111111e","Y":"11110a04040404",
 "0":"0e11131519110e","1":"040c040404040e","2":"0e11010204081f","4":"02060a121f0202",
 "9":"0e11110f01020c","×":"0000110a040a11",":":"00040000040000",",":"00000000040408",
 "/":"01010204081010"," ":"00000000000000",".":"00000000000004",
}


def glyph_text(draw, pos, value, color, zoom=1, middle=False):
    x, y = pos
    if middle:
        x -= (len(value)*6 - 1)*zoom//2
    for ch in value:
        for row, bits in enumerate(bytes.fromhex(GLYPHS[ch])):
            for col in range(5):
                if bits & (1 << (4-col)):
                    xx, yy = x+col*zoom, y+row*zoom
                    draw.rectangle((xx,yy,xx+zoom-1,yy+zoom-1),fill=color)
        x += 6*zoom


def sheet(views):
    image = Image.new("RGB", (572,638), BG)
    draw = ImageDraw.Draw(image)
    text = lambda pos, value, zoom=1, middle=False: glyph_text(draw,pos,value,"#faf0d9",zoom,middle)
    draw.rectangle((0,0,571,45),fill="#263127")
    text((18,15),"BLACK DAY",2)
    text((161,18),"ПЕХОТА / ПРОБА РАКУРСОВ")
    text((483,18),"ЭТАП 01")
    xx = (193,349,491)
    labels = ("МЕЧНИК","ЛУЧНИК","ПИКИНЁР")
    def section(y, title, scale, feet):
        draw.rectangle((0,y,571,y+25),fill="#485442")
        text((18,y+9),title)
        for center,title in zip(xx,("СБОКУ","СПЕРЕДИ","СО СПИНЫ")):
            text((center,y+9),title,middle=True)
        for idx,(unit,foot) in enumerate(zip(UNITS,feet)):
            text((18,foot-round(36*scale)),labels[idx])
            for key,center in zip(("side","front","back"),xx):
                art = views[(unit,key)]
                if scale != 1:
                    art = art.resize(tuple(round(n*scale) for n in SIZE),Image.Resampling.LANCZOS)
                image.paste(art,(center-round(rig.FOOT[0]*scale),foot-round(rig.FOOT[1]*scale)),art)
            if idx<2:
                draw.line((18,foot+11,552,foot+11),fill="#929a82")
    section(46,"КАДР 1:1",1,(171,277,383))
    section(402,"В ИГРЕ 0,49×",.49,(478,540,602))
    draw.line((18,615,552,615),fill="#929a82")
    text((18,624),"СЛЕВА КАДР ИЗ АТЛАСА. ОКРАСКА КОМАНДЫ ОДНА ДЛЯ ВСЕХ ВИДОВ.")
    return image


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check",action="store_true",help="Compare with the checked-in PNGs; do not write")
    args = parser.parse_args()
    views, outputs, colors = {}, {}, player_colors()
    for unit in UNITS:
        views[unit,"side"] = side(unit,colors)
        for direction in ("front","back"):
            art = pose(unit,direction,colors)
            views[unit,direction] = art
            outputs[f"{unit}_{direction}.png"] = art
    outputs["stage1.png"] = sheet(views)
    for filename,image in outputs.items():
        dest = DOCS / filename
        encoded = io.BytesIO()
        image.save(encoded,format="PNG",optimize=True)
        blob = encoded.getvalue()
        if args.check:
            require(dest.is_file() and dest.read_bytes()==blob, f"{dest}: differs from the deterministic bake")
        else:
            dest.parent.mkdir(parents=True,exist_ok=True)
            dest.write_bytes(blob)


if __name__ == "__main__":
    main()
