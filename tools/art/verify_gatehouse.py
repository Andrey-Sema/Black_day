"""Validate the gate atlas and make side-by-side previews in the game projection."""

import argparse
from itertools import combinations
from pathlib import Path

from PIL import Image, ImageChops, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[2]
ART = ROOT / "assets/art"
FORTRESS = ART / "fortress/march"
CELL = (384, 448)
FOOT = 173 * 2
PRECISION = 2
WALK_HEIGHT = 80
DEPTH, HEIGHT = 0.66, 0.75
SHIFT = round(128 * DEPTH * PRECISION)
ROAD_WIDTH = round(50 * DEPTH * PRECISION)
ZOOM = 0.65
PAD = 4
STATES = ("Open / raised", "Shut / raised", "Open / lowered", "Shut / lowered")
DAMAGE = ("Intact", "Damaged", "Critical")


def sprite(atlas, index):
    x, y = index % 4 * CELL[0], index // 4 * CELL[1]
    return atlas.crop((x, y, x + CELL[0], y + CELL[1]))


# The gate's twin towers stand out in front of the wall (tools/art/gate_towers.py): world
# units from the wall's outer face to the towers' outer face, in atlas px.
TOWER_REACH = round((74 - 31.5) * PRECISION)


def check_bounds(wall, gates):
    left, _, right, _ = wall.getchannel("A").getbbox()
    for index, gate in enumerate(gates):
        bounds = gate.getchannel("A").getbbox()
        if bounds is None or bounds[0] < left - PAD or bounds[2] > right + TOWER_REACH + PAD:
            raise ValueError(f"Gate cell {index} extends outside wall bounds {left}–{right}: {bounds}")
        print(f"Gate cell {index:02}: x={bounds[0]}–{bounds[2]}, wall {left}–{right}")


def check_walk_joins(gates):
    x = CELL[0] // 2 + 7 * PRECISION
    for index, gate in enumerate(gates[:12]):
        for offset in (-58, -54, 54, 58):
            y = round(FOOT + (offset * DEPTH - WALK_HEIGHT * HEIGHT) * PRECISION)
            red, green, blue, alpha = gate.getpixel((x, y))
            # The walk is paved with warm limestone (0.20.0), not timber: opaque, grey-buff. The
            # taller merlons (0.23.0) shade the joins of a damaged, sooted gate down to ~85.
            stone = red >= 80 and 0 <= red - green <= 22 and 6 <= green - blue <= 30
            if not (alpha >= 242 and stone):
                raise ValueError(f"Gate cell {index} interrupts the paving join at y={offset}")


def pixels_at_zoom(image):
    size = tuple(round(dimension * ZOOM / PRECISION) for dimension in image.size)
    return image.resize(size, Image.Resampling.LANCZOS)


def check_states(gates):
    # Compare only the opening and grate above the road, before captions or background.
    crop = (CELL[0] // 2 - 9, 161, CELL[0] // 2 + 55, 275)
    for stage in range(3):
        first = stage * 4
        frames = [pixels_at_zoom(gates[first + state].crop(crop).convert("RGB"))
                  for state in range(4)]
        differences = [
            sum(ImageChops.difference(a, b).convert("L").histogram()[24:])
            for a, b in combinations(frames, 2)
        ]
        if min(differences) < 7:
            raise ValueError(f"{DAMAGE[stage]} poses are too similar at {ZOOM}: {differences}")
        print(f"{DAMAGE[stage]} poses at {ZOOM}: at least {min(differences)} changed pixels")


def composite(wall, gate, paving):
    road_y = SHIFT + FOOT
    image = Image.new("RGBA", (CELL[0], CELL[1] + 2 * SHIFT), "#5c6647")
    surface = paving.crop((0, 20, CELL[0], 20 + ROAD_WIDTH))
    image.alpha_composite(surface, (0, road_y - ROAD_WIDTH // 2))
    image.alpha_composite(wall, (0, 0))
    image.alpha_composite(gate, (0, SHIFT))
    image.alpha_composite(wall, (0, 2 * SHIFT))
    return image


def write_preview(wall, gates, paving, output):
    output.mkdir(parents=True, exist_ok=True)
    composite(wall, gates[0], paving).save(output / "gatehouse-composite.png")

    font = ImageFont.load_default(size=13)
    large = ImageFont.load_default(size=15)
    first = pixels_at_zoom(composite(wall, gates[0], paving))
    cell_width = first.width + 24
    cell_height = first.height + 27
    sheet = Image.new("RGB", (4 * cell_width, 3 * cell_height + 27), "#1e2521")
    draw = ImageDraw.Draw(sheet)
    for state, name in enumerate(STATES):
        draw.text((state * cell_width + 12, 7), name, fill="#f3e8d2", font=large)
    for index, gate in enumerate(gates[:12]):
        stage, state = divmod(index, 4)
        x, y = state * cell_width + 12, stage * cell_height + 27
        photo = pixels_at_zoom(composite(wall, gate, paving))
        sheet.paste(photo, (x, y))
        draw.text((x, y + photo.height + 5), DAMAGE[stage], fill="#e7dbc3", font=font)
    sheet.save(output / "gatehouse-states-0.65.png")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    with Image.open(FORTRESS / "ramparts.png") as ramparts:
        wall = sprite(ramparts.convert("RGBA"), 0)
    with Image.open(FORTRESS / "gatehouse.png") as atlas:
        expected = (4 * CELL[0], 4 * CELL[1])
        if atlas.size != expected:
            raise ValueError(f"Expected a {expected} atlas, got {atlas.size}")
        rgba = atlas.convert("RGBA")
        gates = [sprite(rgba, index) for index in range(13)]
    with Image.open(ART / "terrain/march/fortress_paving.png") as paving:
        check_bounds(wall, gates)
        check_walk_joins(gates)
        check_states(gates)
        write_preview(wall, gates, paving.convert("RGBA"), args.output)


if __name__ == "__main__":
    main()
