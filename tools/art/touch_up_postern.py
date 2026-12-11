"""Touch-up of the baked postern atlas (assets/art/fortress/march/ring_north_postern.png).

The bake (tools/art/bake_gatehouse.py --north-postern) leaves the vault above the open door
transparent (the ground showed through the arch) and a pitch-black shadow line under the
walkway that no other wall module has. Since 0.26.0 the door stands in both side walls of every
castle and is open all day, so both are visible: this fills the arch with the passage's shade
and lightens the line to the module's own corbel shade. Idempotent.

Usage: python3 tools/art/touch_up_postern.py [path]
"""

import sys

import numpy as np
from PIL import Image

PATH = "assets/art/fortress/march/ring_north_postern.png"
CELLS = (128, 512)  # left edge of each 128 px cell: closed, open
SHADOW_ROWS = range(277, 281)
ARCH = (284, 306)  # rows of the arch's crown
VAULT = np.array([44.0, 39.0, 32.0])


def touch_up(path: str) -> None:
    image = np.array(Image.open(path).convert("RGBA")).astype(np.float64)
    for left in CELLS:
        cols = slice(left + 2, left + 126)
        above = image[SHADOW_ROWS.start - 1, cols, :3]
        below = image[SHADOW_ROWS.stop + 2, cols, :3]
        for row in SHADOW_ROWS:
            share = (row - SHADOW_ROWS.start + 1) / (len(SHADOW_ROWS) + 1)
            shade = (above * (1.0 - share) + below * share) * 0.62
            image[row, cols, :3] = np.minimum(np.maximum(image[row, cols, :3], shade), 255.0)
        inner = slice(left + 20, left + 108)
        crown = image[ARCH[0] : ARCH[1], inner]
        alpha = crown[:, :, 3:4] / 255.0
        crown[:, :, :3] = crown[:, :, :3] * alpha + VAULT * (1.0 - alpha)
        crown[:, :, 3] = 255.0
    Image.fromarray(image.round().clip(0, 255).astype(np.uint8)).save(path)


if __name__ == "__main__":
    touch_up(sys.argv[1] if len(sys.argv) > 1 else PATH)
