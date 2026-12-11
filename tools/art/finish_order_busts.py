"""Finish the holy orders' Blender busts (bake_order_busts.py) as painted busts.

Crops each render to the figure, scales it to the 360 px of every painted bust and grades it
as bd.look grades the Blender buildings (contrast round the figure's median, a little more
saturation), so the modelled busts sit among the painted ones.

    blender -b -P tools/art/bake_order_busts.py
    python3 tools/art/finish_order_busts.py [raw folder]
    python3 tools/art/build_army.py faith_sword badh_rodakh patriarch
"""
import sys
from pathlib import Path

import numpy as np
from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parent))
from bd import look  # noqa: E402

PAINTED = Path(__file__).resolve().parents[2] / "assets/art/units/painted"
ORDERS = ("faith_sword", "badh_rodakh", "patriarch")
HEIGHT = 360


def finish(raw, out):
    art = Image.open(raw).convert("RGBA")
    art = art.crop(art.getbbox())
    width = round(art.width * HEIGHT / art.height)
    art = art.resize((width, HEIGHT), Image.Resampling.LANCZOS)
    graded = look.grade(np.asarray(art, dtype=np.float32) / 255, contrast=1.25, saturation=1.1)
    Image.fromarray(np.round(graded * 255).astype(np.uint8), "RGBA").save(out, optimize=True)


def main():
    folder = Path(sys.argv[1]) if len(sys.argv) > 1 else Path("/tmp/order_busts")
    for order in ORDERS:
        finish(folder / f"{order}_raw.png", PAINTED / f"{order}.png")
        print(order, flush=True)


if __name__ == "__main__":
    main()
