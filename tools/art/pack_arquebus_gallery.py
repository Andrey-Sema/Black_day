"""Pack the architectural layers, preserving the game pivots; no people in the PNGs."""

from pathlib import Path
import sys
from PIL import Image

D = Path(__file__).resolve().parent

from bd import qa
import bake_tower_shadows as shadows

dst = D.parents[1] / "assets" / "art" / "fortress" / "grounded"


def layer(i):
    x = 450 * i + 225 - 174
    y = 48  # front depth 25, projected by bd camera
    return Image.open(sys.argv[1]).convert("RGBA").crop((x, y, x + 360, y + 492))


def bake():
    bg = layer(0)
    rail = layer(1)
    full = Image.alpha_composite(bg, rail)
    checks = qa.metrics(full, 57, 3)
    assert checks["stands"] and not checks["cut"]
    upper = rail.getchannel("A").getbbox()
    assert upper[1] < 205 and upper[3] > 226
    for tex in (bg, rail):
        a, b, c, d = tex.getchannel("A").getbbox()
        assert 0 < a < c < 360 and 0 < b < d < 492
    shadow = shadows.build_shadow(full.getchannel("A"), (174, 435), (528, 192), (180, 48))
    bg.save(dst / "arquebus_body.png")
    rail.save(dst / "arquebus_parapet.png")
    shadow.save(dst / "arquebus_shadow.png")
    print(checks)


if __name__ == "__main__":
    bake()
