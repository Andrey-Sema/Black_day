"""Leaves one tower in front of every gate on the side curtains (0.26.0).

The gates' twin towers (tools/art/gate_towers.py, baked by bake_gatehouse.py) stand either side
of the road. The keep's curtains run down the screen, so the camera sees a gate edge-on and the
far tower rose straight out of the near one's roof: two turrets stacked one on the other, which
read as a glitch. This erases the far tower where it shows above the near one (its body, parapet
and roof; the near tower's own roof and finial stay), in every cell of the four gate atlases. The
gate's far pennon goes with it (MarchFortress.gate_pennons). Idempotent.

Usage: python3 tools/art/single_gate_tower.py
"""

import numpy as np
from PIL import Image

ROOT = "assets/art/fortress/march/"
# Atlas: the towers stand west of the passage on the rear curtain, east of it on the front.
ATLASES = {
    "ring_rear_gatehouse_64.png": False,
    "ring_rear_gatehouse.png": False,
    "ring_front_gatehouse_64.png": True,
    "gatehouse.png": True,
}
CELL = (384, 448)
CELLS = 12  # the breach (cell 12) has no towers
# In a rear cell (px): the near tower's columns, the top of its parapet, and its roof's apex and
# half-width at the parapet (the roof and finial rise above the parapet line).
LEFT, RIGHT = 36, 141
HALO = 64
PARAPET = 184
APEX = (87.0, 145.0)
EAVES = (201.0, 39.0)  # y of the roof's foot, half-width there


def _keeps(x: float, y: float, rgb: np.ndarray) -> bool:
    if y >= PARAPET + 12:
        return True
    if y >= PARAPET:
        # The crenels: black where the far tower's shaft showed through a roofless near one.
        return int(rgb[0]) + int(rgb[1]) + int(rgb[2]) >= 30
    reach = (y - APEX[1]) / (EAVES[0] - APEX[1]) * EAVES[1]
    if y < APEX[1] - 1 or abs(x - APEX[0]) > max(reach, 2.5):
        return False
    red, green, blue = (float(v) for v in rgb)
    if red + green + blue < 165.0:  # dark: the iron finial only, not the far tower's shadows
        return abs(x - APEX[0]) <= 3.0
    return blue >= red - 10.0  # the slate roof; the far tower's stone is warmer


def clean(path: str, mirrored: bool) -> int:
    image = np.array(Image.open(path).convert("RGBA"))
    erased = 0
    for cell in range(CELLS):
        ox = (cell % 4) * CELL[0]
        oy = (cell // 4) * CELL[1]
        for y in range(PARAPET + 12):
            for x in range(LEFT, RIGHT + 1):
                cx = CELL[0] - 1 - x if mirrored else x
                pixel = image[oy + y, ox + cx]
                if pixel[3] == 0:
                    continue
                if not _keeps(float(x), float(y), pixel[:3]):
                    image[oy + y, ox + cx] = (0, 0, 0, 0)
                    erased += 1
        # The far spire's faint antialiased edge spills a column or two past the band.
        for y in range(int(APEX[1]) - 1):
            for x in range(RIGHT + 1, RIGHT + 3):
                cx = CELL[0] - 1 - x if mirrored else x
                if 0 < image[oy + y, ox + cx][3] < HALO:
                    image[oy + y, ox + cx] = (0, 0, 0, 0)
                    erased += 1
    Image.fromarray(image).save(path, optimize=True)
    return erased


if __name__ == "__main__":
    for name, mirrored in ATLASES.items():
        print(name, clean(ROOT + name, mirrored))
