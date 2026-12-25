"""Independent acceptance check of front and back soldier views (read only).

Usage: python3 tools/art/check_soldier_views.py UNIT [UNIT ...] [--sheet=/tmp/sheet.png]
       python3 tools/art/check_soldier_views.py --torso UNIT [UNIT ...]   (before any baking)
Exit code 1 when a hard rule is broken. The sheet shows key frames at 3x for the eye: counting
arms and judging hands is not automated. Rules: .agents/skills/black-day-soldier-views.
"""

import argparse
import sys
from pathlib import Path

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
ARMY = ROOT / "assets/art/units/army"
TORSOS = ROOT / "assets/art/units/painted/views"
CELL_W, CELL_H, COLUMNS, ROWS = 192, 144, 6, 7
IDLE, WALK, READY, STRIKE, RELOAD, CLIMB, HIT = range(ROWS)
FOOT_X, SOLE_Y, EDGE, SOLID = 64, 121, 2, 64
CROWN_SLACK = 2  # px against the side view
SOLE_SLACK = 2  # px: planted feet of the hit
HIT_RISE = 1  # px the head may rise above the stance
HEAD_WIDTH = 12  # px: a row this wide belongs to a helmet or a hood
HIT_SHIFT = 3.0  # px the silhouette must move at the first frame of the hit
TORSO_ASPECT = 0.78  # wider than this, the torso was painted with its arms on
TORSO_HEIGHT = 360
# Sculpted types (ArmySpriteCatalog.TWO_CLOTHS): a second dyed cloth in the blue channel.
TWO_CLOTHS = {
    "swordsman", "archer", "sapper", "militia", "spearman",
    "pikeman", "halberdier", "billman", "rondashier", "pavise",
    "greatsword", "swordmaster", "crossbowman", "arquebusier", "slinger",
    "standard", "drummer", "medic", "drill_captain", "war_captain",
}
# From behind the camera looks down on a plume or a pole that rises over the hat from the side:
# the back view is then measured to the bare helmet, which every sculpted head has at one height.
PLUMED = {"greatsword", "swordmaster", "arquebusier", "standard", "drummer", "drill_captain", "war_captain"}
HELMET_Y = 47
PLUME_SWAY = 5  # px: how much higher a plume may stand when seen from another side
# Two cloths share the figure, and a cloak covers most of a back.
CLOTH_SHARE = {True: 0.75, False: 0.5}
KEY_FRAMES = ((IDLE, 0), (WALK, 2), (READY, 0), (STRIKE, 0), (STRIKE, 2), (CLIMB, 0), (HIT, 0))
GRASS = (110, 120, 95, 255)


def load(path):
    with Image.open(path) as image:
        if image.mode != "RGBA":
            raise ValueError(f"{path.name}: {image.mode}, RGBA is required")
        return np.asarray(image).astype(int)


def cell(sheet, row, column):
    top, left = row * CELL_H, column * CELL_W
    return sheet[top : top + CELL_H, left : left + CELL_W]


def crown(frame):
    """The top of the head: a narrow strip over the feet, clear of weapons at the side."""
    strip = np.where((frame[:105, 58:71, 3] >= SOLID).any(axis=1))[0]
    return int(strip[0]) if strip.size else -1


def head_top(frame):
    """The crown again, but a pole or a blade before the face is too thin to count."""
    wide = (frame[:105, 48:88, 3] >= SOLID).sum(axis=1)
    rows = np.where(wide >= HEAD_WIDTH)[0]
    return int(rows[0]) if rows.size else -1


def head_center(frame):
    """Middle of the head and shoulders, for the shift of a recoil."""
    ys, xs = np.where(frame[:, 40:90, 3] >= SOLID)
    keep = ys < ys.min() + 45
    return np.array([xs[keep].mean(), ys[keep].mean()])


def sole(frame):
    rows = np.where((frame[105:134, 45:84, 3] >= SOLID).any(axis=1))[0]
    return 105 + int(rows[-1]) if rows.size else -1


def side_atlas(unit):
    folder = ARMY / "captains" if unit.startswith("player_") else ARMY
    return folder / f"unit_{unit}_atlas.png"


def check_torso(unit, view):
    path = TORSOS / f"{unit}_{view}.png"
    if not path.is_file():
        return [f"{path.name}: missing"]
    alpha = load(path)[..., 3] >= SOLID
    ys, xs = np.where(alpha)
    wide, tall = int(np.ptp(xs)) + 1, int(np.ptp(ys)) + 1
    found = []
    if abs(alpha.shape[0] - TORSO_HEIGHT) > 2:
        found.append(f"torso picture is {alpha.shape[0]} px high, not {TORSO_HEIGHT}")
    if wide / tall > TORSO_ASPECT:
        found.append(
            f"torso is {wide / tall:.2f} as wide as high (limit {TORSO_ASPECT}): painted with "
            "arms, or cut at the belt without its skirt"
        )
    return found


def check_view(unit, view):
    base = ARMY / "views" / f"unit_{unit}_{view}"
    paths = [base.with_name(f"{base.name}_{kind}.png") for kind in ("atlas", "mask")]
    missing = [p.name for p in paths if not p.is_file()]
    if missing:
        return [f"missing: {', '.join(missing)}"]
    atlas, mask = (load(p) for p in paths)
    size = (ROWS * CELL_H, COLUMNS * CELL_W)
    if atlas.shape[:2] != size or mask.shape[:2] != size:
        return [f"atlas {atlas.shape[:2]}, mask {mask.shape[:2]}: {size} is required"]
    found = []
    if (atlas[..., 3] != mask[..., 3]).any():
        found.append("mask alpha differs from the atlas")
    if mask[..., 2].any() and unit not in TWO_CLOTHS:
        found.append("mask has blue")
    for row in range(ROWS):
        for column in range(COLUMNS):
            ys, xs = np.where(cell(atlas, row, column)[..., 3] > 0)
            if not ys.size:
                found.append(f"row {row} frame {column}: empty")
            elif (
                min(ys.min(), xs.min()) < EDGE
                or ys.max() >= CELL_H - EDGE
                or xs.max() >= CELL_W - EDGE
            ):
                found.append(f"row {row} frame {column}: touches the edge of its cell")
    if any(problem.endswith("empty") for problem in found):
        return found
    for row in (WALK, STRIKE, CLIMB, HIT):
        frames = {cell(atlas, row, c).tobytes() for c in range(COLUMNS)}
        if len(frames) < COLUMNS:
            found.append(f"row {row}: only {len(frames)} different frames")
    return found + check_stance(unit, view, atlas, mask) + check_hit(unit, atlas)


def check_stance(unit, view, atlas, mask):
    found = []
    stance = cell(atlas, IDLE, 0)
    side = side_atlas(unit)
    if side.is_file():
        own = crown(cell(load(side), IDLE, 0))
        if unit in PLUMED:
            own = min(max(own, crown(stance)), HELMET_Y) if crown(stance) > own else max(own - PLUME_SWAY, crown(stance))
        if abs(crown(stance) - own) > CROWN_SLACK:
            found.append(f"head at {crown(stance)}, the side view has it at {own}")
    else:
        found.append(f"no side view {side.name}")
    soles = {sole(cell(atlas, IDLE, c)) for c in range(COLUMNS)}
    if soles != {SOLE_Y}:
        found.append(f"soles of the stance at {sorted(soles)}, not {SOLE_Y}")
    solid = stance[..., 3] >= 128
    # Red is the main cloth, blue the second one: either tells the side.
    cloth = cell(mask, IDLE, 0)[..., [0, 2]].max(-1)[solid].mean() / 255
    most = CLOTH_SHARE[unit in TWO_CLOTHS]
    if not 0.25 <= cloth <= most:
        found.append(f"team cloth covers {cloth:.0%} of the stance, 25-{most:.0%} is required")
    return found


def check_hit(unit, atlas):
    found = []
    stance = cell(atlas, IDLE, 0)
    frames = [cell(atlas, HIT, c) for c in range(COLUMNS)]
    # A pole may cross the crown and a small hood is narrow: a jump lifts both measures.
    rise = min(at(stance) - min(at(frame) for frame in frames) for at in (crown, head_top))
    # A plume that lay on the helmet stands up when the head bows.
    if rise > HIT_RISE + (2 if unit in PLUMED else 0):
        found.append(f"the hit lifts the head by {rise} px: he must sink, not jump")
    shift = float(np.linalg.norm(head_center(frames[0]) - head_center(stance)))
    if shift < HIT_SHIFT:
        found.append(f"the hit moves him by {shift:.1f} px, {HIT_SHIFT} at least to be seen")
    soles = [sole(frame) for frame in frames]
    if max(abs(at - SOLE_Y) for at in soles) > SOLE_SLACK:
        found.append(f"soles of the hit at {soles}")
    rest = float(np.linalg.norm(head_center(frames[-1]) - head_center(stance)))
    if rest > 1.5:
        found.append(f"the last frame of the hit is {rest:.1f} px away from the stance")
    return found


def zoom_sheet(units, path):
    box, zoom = (4, 14, 134, 144), 3
    step = (box[2] - box[0]) * zoom
    names = [(unit, view) for unit in units for view in ("front", "back")]
    board = Image.new("RGBA", (step * len(KEY_FRAMES), step * len(names)), GRASS)
    for line, (unit, view) in enumerate(names):
        source = ARMY / "views" / f"unit_{unit}_{view}_atlas.png"
        if not source.is_file():
            continue
        with Image.open(source) as atlas:
            for at, (row, column) in enumerate(KEY_FRAMES):
                left, top = column * CELL_W, row * CELL_H
                area = (left + box[0], top + box[1], left + box[2], top + box[3])
                frame = atlas.crop(area).resize((step, step), Image.Resampling.LANCZOS)
                board.paste(frame, (at * step, line * step), frame)
    board.save(path)
    print(f"3x sheet: {path} (stance, walk, ready, strike 0 and 2, climb, hit)")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("units", nargs="+")
    parser.add_argument("--torso", action="store_true", help="only the painted torsos")
    parser.add_argument("--sheet", type=Path)
    args = parser.parse_args()
    broken = 0
    for unit in args.units:
        for view in ("front", "back"):
            # A sculpted soldier has no painted torso under him.
            found = [] if unit in TWO_CLOTHS else check_torso(unit, view)
            if not args.torso:
                found += check_view(unit, view)
            broken += len(found)
            print(f"{'FAIL' if found else 'ok  '} {unit} {view}")
            for problem in found:
                print(f"       {problem}")
    if args.sheet:
        zoom_sheet(args.units, args.sheet)
    print(f"{broken} problems. Arms and hands are for the eye: count them on the 3x sheet.")
    return 1 if broken else 0


if __name__ == "__main__":
    sys.exit(main())
