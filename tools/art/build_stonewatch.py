"""Bake the Stonewatch limestone detail into the existing structural silhouettes."""

from pathlib import Path
from PIL import Image, ImageOps

ART = Path(__file__).resolve().parents[2] / "assets/art"
SOURCE = ART / "fortress"
DEST = SOURCE / "stonewatch"
STONE = ART / "terrain/stonewatch/limestone.png"
FAMILIES = ("bld_wall_segment_", "bld_gate_", "bld_tower_", "bld_wall_endcap_right")


def relief(asset: Image.Image, stone: Image.Image) -> Image.Image:
    width, height = asset.size
    grain = ImageOps.grayscale(stone).resize((width, width), Image.Resampling.LANCZOS)
    texels = grain.load()
    source = asset.load()
    result = Image.new("RGBA", asset.size)
    target = result.load()
    for y in range(height):
        for x in range(width):
            red, green, blue, alpha = source[x, y]
            if alpha == 0:
                continue
            # The cutout's mortar and hand-painted edges anchor the additional weathering.
            # Warm wood, painted flags and cool slate retain their original material.
            if 65 <= green <= 183 and abs(red - green) <= 9 and abs(blue - green) <= 22:
                grain_value = texels[x, y % width]
                brightness = (grain_value - 132) * (0.5 if green < 105 else 0.83)
                warmth = max(0.0, (green - 89) / 42.0)
                target[x, y] = (
                    clamp(red + brightness + 8 * warmth),
                    clamp(green + brightness + 3 * warmth),
                    clamp(blue + brightness - 4 * warmth),
                    alpha,
                )
            else:
                target[x, y] = (red, green, blue, alpha)
    return result


def clamp(value):
    return round(max(0, min(255, value)))


def main():
    DEST.mkdir(exist_ok=True)
    stone = Image.open(STONE)
    for family in FAMILIES:
        for path in sorted(SOURCE.glob(f"{family}*.png")):
            if path.stem in ("bld_gate_portcullis", "bld_tower_flag"):
                continue
            asset = Image.open(path).convert("RGBA")
            relief(asset, stone).save(DEST / path.name, optimize=True)


if __name__ == "__main__":
    main()
