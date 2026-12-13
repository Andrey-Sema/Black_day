"""Pack the approved Blender sheet and moving layers from Black Day's painted atlases.

    python3 tools/art/pack_fortress_artillery.py /tmp/fortress.png
    python3 tools/art/pack_fortress_artillery.py --check
    python3 tools/art/pack_fortress_artillery.py --icons
    python3 tools/art/pack_fortress_artillery.py --check-icons
    python3 tools/art/pack_fortress_artillery.py --preview=/tmp/towers.png

Pixel coordinates here are in the exported textures, except MOUNT_RISE (world px).
"""
import json
import math
import sys
from pathlib import Path

from PIL import Image, ImageChops, ImageDraw, ImageOps

from bake_tower_shadows import ART, build_shadow

MOUNT_RISE = {"cannon": 99, "mortar": 75, "catapult": 88}
CATAPULT_LOADED = math.degrees(2.64)  # TowerWeaponArt.REST_ANGLE; Pillow rotates counterclockwise.
FOOT = (216, 420)
SHADOW_FOOT = (216, 108)
MOUNT = (180, 135)
BASE = (432, 480)
SHADOW = (576, 288)
UPPER = (360, 180)
SCALE = 3


def region(image, outline):
    """Separate an existing painted fitting from the old parapet, retaining its alpha."""
    mask = Image.new("L", image.size)
    ImageDraw.Draw(mask).polygon(outline, fill=255)
    result = image.copy()
    result.putalpha(ImageChops.multiply(mask, image.getchannel("A")))
    box = result.getbbox()
    return result.crop(box), box


def fittings():
    atlas = Image.open(ART / "towers.png").convert("RGBA")
    gun, _ = region(atlas.crop((360, 0, 720, 492)), [
        (205, 139), (210, 134), (215, 134), (220, 127), (235, 125), (242, 127),
        (264, 128), (278, 130), (318, 131), (324, 128), (336, 129), (336, 153),
        (324, 152), (319, 148), (291, 148), (288, 140), (273, 140), (265, 140),
        (259, 140), (243, 140), (243, 151), (239, 155), (239, 165), (230, 168), (225, 157), (219, 156),
        (221, 146), (214, 142), (207, 142)])
    bronze = Image.open(ART.parent / "engines/bombard.png").convert("RGBA")
    mortar, _ = region(ImageOps.mirror(bronze), [
        (13, 132), (323, 58), (417, 114), (406, 258), (340, 250), (207, 242),
        (181, 267), (176, 279), (96, 275), (90, 255), (66, 240), (40, 239), (37, 207)])
    # The axle belongs to the frame. The lever is still the game's independent LEVER.
    stand, box = region(Image.open(ART / "catapult_tower.png").convert("RGBA"), [
        (71, 31), (185, 29), (226, 4), (313, 3), (339, 62), (371, 127), (344, 125),
        (329, 132), (300, 132), (277, 108), (260, 126), (240, 125), (238, 122),
        (219, 133), (214, 128), (189, 121), (154, 119), (141, 117), (83, 114),
        (74, 100)])
    axle = ((270 - box[0]) / stand.width, (34 - box[1]) / stand.height)
    return {
        "cannon": (gun, 53, (.23, .98), (0, -1.8), 4),
        "mortar": (mortar, 33, (.28, .96), (0, -4.45), 31),
        "catapult": (stand, 53, axle, (.5, -18.25), 0),
    }


def stamp(canvas, sprite, width, at, pivot, angle):
    height = round(width * sprite.height / sprite.width)
    sprite = sprite.resize((width, height), Image.Resampling.LANCZOS)
    dx = width * (pivot[0] - .5)
    dy = height * (pivot[1] - .5)
    if angle:
        sprite = sprite.rotate(angle, resample=Image.Resampling.BICUBIC, expand=True)
        radians = math.radians(angle)
        c, s = math.cos(radians), math.sin(radians)
        dx, dy = dx * c + dy * s, -dx * s + dy * c
    pos = (round(at[0] - dx - sprite.width * .5), round(at[1] - dy - sprite.height * .5))
    canvas.alpha_composite(sprite, pos)


def bake(path):
    atlas = Image.open(path).convert("RGBA")
    if atlas.size != (1386, 1656):
        raise ValueError("Expected a 3 by 3 Blender sheet at 3x")
    sources = fittings()
    for i, (name, front) in enumerate((("cannon", 35), ("mortar", 41), ("catapult", 25))):
        # The reference elevation camera projects ground depth by .28. Align the
        # pavement, not the centre of each drum, to the current tower footprint.
        x = 462 * i + 15
        y = round(462 + front * .28 * SCALE - FOOT[1])
        base = atlas.crop((x, y, x + BASE[0], y + BASE[1]))
        base.save(ART / f"{name}_base.png", optimize=True)
        shadow = build_shadow(base.getchannel("A"), FOOT, SHADOW, SHADOW_FOOT)
        shadow.save(ART / f"{name}_shadow.png", optimize=True)
        sprite, width, pivot, offset, angle = sources[name]
        right = Image.new("RGBA", UPPER)
        at = (MOUNT[0] + offset[0] * SCALE, MOUNT[1] + offset[1] * SCALE)
        stamp(right, sprite, width * SCALE, at, pivot, angle)
        for row, side in enumerate(("right", "left"), start=1):
            x = 462 * i + 51
            y = 552 * row + 317
            assembly = atlas.crop((x, y, x + UPPER[0], y + UPPER[1]))
            # The original painted profile faces the other way; the new 3D support
            # keeps the sun on the left. Nothing below this layer follows the bearing.
            assembly.alpha_composite(right if row == 1 else ImageOps.mirror(right))
            assembly.save(ART / f"{name}_weapon_{side}.png", optimize=True)


def layers(name):
    return [Image.open(ART / f"{name}_{part}.png").convert("RGBA")
            for part in ("base", "shadow", "weapon_left", "weapon_right")]


def check():
    meta = json.loads(Path(__file__).with_name("fortress_artillery.json").read_text())
    assert meta["texels_per_field_px"] == SCALE
    for item, size, pivot in (("base", BASE, FOOT), ("shadow", SHADOW, SHADOW_FOOT),
                              ("weapon", UPPER, MOUNT)):
        assert tuple(meta[item]["size"]) == size and tuple(meta[item]["anchor"]) == pivot
        assert meta[item]["anchor_uv"] == [p / s for p, s in zip(pivot, size)]
    for name, rise in MOUNT_RISE.items():
        base, shadow, left, right = layers(name)
        entry = meta["profiles"][name]
        point = "axle" if name == "catapult" else "exit"
        assert entry["base_mount"] == [FOOT[0], FOOT[1] - rise * SCALE]
        assert entry["base_mount_uv"] == [v / d for v, d in zip(entry["base_mount"], BASE)]
        assert entry["mount_rise"] == rise
        assert entry["base"] == f"{name}_base.png" and entry["shadow"] == f"{name}_shadow.png"
        for side, image in (("left", left), ("right", right)):
            assert entry[side]["weapon"] == f"{name}_weapon_{side}.png"
            pos = entry[side][point]
            uv = entry[side][point + "_uv"]
            assert all(abs(a / b - c) < 1e-8 for a, b, c in zip(pos, UPPER, uv))
            assert image.getpixel(tuple(map(round, pos)))[3] > 127
        assert entry["left"][point][0] + entry["right"][point][0] == UPPER[0]
        assert entry["left"][point][1] == entry["right"][point][1]
        for pic, size in zip((base, shadow, left, right), (BASE, SHADOW, UPPER, UPPER)):
            x0, y0, x1, y1 = pic.getchannel("A").getbbox()
            assert pic.size == size and 1 < x0 < x1 < size[0] - 1 and 1 < y0 < y1 < size[1] - 1
        # The painted top reverses; lower 3D supports keep their own shading.
        assert left.crop((0, 0, 360, 110)).tobytes() == ImageOps.mirror(right).crop(
            (0, 0, 360, 110)).tobytes()
        assert shadow.getpixel(SHADOW_FOOT)[3] > 100
        assert abs(base.getbbox()[3] - FOOT[1]) < 18
        support = base.getchannel("A")
        for fitting in (left, right):
            layer = Image.new("L", BASE)
            x = FOOT[0] - MOUNT[0]
            y = FOOT[1] - rise * SCALE - MOUNT[1]
            layer.paste(fitting.getchannel("A"), (x, y))
            assert ImageChops.multiply(support, layer).getbbox()
            assert layer.crop((0, FOOT[1] - 58 * SCALE, BASE[0], BASE[1])).getbbox() is None
        if name == "catapult":
            for sign, fitting in ((1, right), (-1, left)):
                assert fitting.getpixel((180 + sign * 2, 80))[3] == 255
        # Reserve space above the independent lever even at peak recoil. At the
        # foot, switching bearing must be pixel-identical, including the shadow.
        for angle in ((CATAPULT_LOADED, 67.03, 77.92) if name == "catapult" else (0,)):
            front, reverse = (view(name, sign, angle) for sign in (1, -1))
            for pic in (front, reverse):
                x0, y0, x1, y1 = pic.getbbox()
                assert x0 > 0 and y0 > 0 and x1 < pic.width and y1 < pic.height
            feet = (0, 338, 600, 630)
            assert front.crop(feet).tobytes() == reverse.crop(feet).tobytes()
        print(name, "base:", base.getbbox(), "upper:", right.getbbox())


def view(name, sign, angle=CATAPULT_LOADED, with_shadow=True):
    base, shadow, left, right = layers(name)
    canvas = Image.new("RGBA", (600, 630))
    x, y = 225, 505
    if with_shadow:
        ink = Image.new("RGBA", SHADOW, (31, 41, 31))
        ink.putalpha(shadow.getchannel("A"))
        canvas.alpha_composite(ink, (x - SHADOW_FOOT[0], y - SHADOW_FOOT[1]))
    canvas.alpha_composite(base, (x - FOOT[0], y - FOOT[1]))
    top = y - MOUNT_RISE[name] * SCALE
    canvas.alpha_composite(right if sign > 0 else left, (x - MOUNT[0], top - MOUNT[1]))
    if name == "catapult":
        lever = Image.open(ART / "catapult_lever.png").convert("RGBA")
        if sign < 0:
            lever = ImageOps.mirror(lever)
        stamp(canvas, lever, 66 * SCALE, (x + sign * 1.5, top - 54.75),
              (.163 if sign > 0 else .837, .4944), sign * angle)
        if angle == CATAPULT_LOADED:
            # The catalog shows the same loaded ammunition visible in play.
            radians = math.radians(angle)
            dx = 66 * SCALE * (.9357 - .163)
            dy = 66 * SCALE * lever.height / lever.width * (.2135 - .4944)
            cup = (
                x + sign * (1.5 + dx * math.cos(radians) + dy * math.sin(radians)),
                top - 54.75 - dx * math.sin(radians) + dy * math.cos(radians),
            )
            stone = Image.open(ART.parents[1] / "vfx/projectiles/stone.png").convert("RGBA")
            stamp(canvas, stone, 15 * SCALE, cup, (.5, .5), 180 if sign < 0 else 0)
    return canvas


def icons(verify=False):
    """Cards share the current body, right-facing weapon, and catapult resting pose."""
    for name in MOUNT_RISE:
        pic = view(name, 1, with_shadow=False)
        pic = pic.crop(pic.getchannel("A").getbbox())
        pic.thumbnail((144, 144), Image.Resampling.LANCZOS)
        path = ART / f"{name}_icon.png"
        if verify:
            saved = Image.open(path).convert("RGBA")
            assert saved.size == pic.size and saved.tobytes() == pic.tobytes(), name
        else:
            pic.save(path, optimize=True)


def preview(path):
    terrain = Image.open(ART.parents[1] / "terrain/march/valley.png")
    tile = terrain.crop((1120, 300, 1510, 550)).resize((1350, 520)).convert("RGBA")
    result = Image.new("RGBA", (1350, 1040))
    for row, sign in enumerate((1, -1)):
        sheet = tile.copy()
        for col, name in enumerate(MOUNT_RISE):
            sheet.alpha_composite(view(name, sign), (450 * col, -68))
        result.paste(sheet, (0, 520 * row))
    result.save(path)


if __name__ == "__main__":
    arg = sys.argv[1]
    if arg.startswith("--preview="):
        preview(Path(arg.split("=", 1)[1]))
    elif arg == "--icons":
        icons()
    elif arg == "--check-icons":
        icons(verify=True)
    elif arg != "--check":
        bake(Path(arg))
        icons()
    check()
