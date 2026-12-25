"""Build final officer strip from actual atlas RGBA/masks, not raw pilot frames."""
from __future__ import annotations

import argparse
from pathlib import Path
import sys

from PIL import Image, ImageDraw, ImageOps

P = Path(__file__).resolve().parent
sys.path.insert(0, str(P.parent))
from atlas_review import POSES, frame_positions, get_atlas
from review_union import DARK, FIELD, STONE, label

ROLES = ("shield_captain", "routier", "saboteur")
VIEWS = ("front", "side", "back")
ACTIONS = ("idle", "ready", "attack", "attack2", "hit", "climb")
TOP = ("SHIELD CAPTAIN / PAVISE", "ROUTIER / FALCHION", "SABOTEUR / HATCHET")

def gray(image):
    lum = ImageOps.grayscale(image)
    return Image.merge("RGBA", (lum, lum, lum, image.getchannel("A")))

def scene(data, view, state, scale=1):
    a, m, aa, am = data
    if state == "climb" and view == "side":
        return None
    alt = state == "attack2"
    y = 0 if alt else POSES[view].index(state)
    return frame_positions(aa if alt else a, am if alt else m, 0, y, scale)

def make(pack, out):
    out.mkdir(exist_ok=True, parents=True)
    main = Image.new("RGBA", (1030, 1008), DARK)
    d = ImageDraw.Draw(main)
    label(d, (20, 16), "SARVEN UNION / EXACT PACKED SPECIALIST ATLASES", 23)
    label(d, (164, 55), "1.4x / front · side · back", 13)
    label(d, (725, 55), "0.49x / team + grayscale", 13)
    for i, (role, name) in enumerate(zip(ROLES, TOP)):
        y = 95 + i * 302
        label(d, (20, y - 8), name, 15)
        shots = Image.new("RGBA", (1075, 693), DARK)
        dd = ImageDraw.Draw(shots)
        label(dd, (18, 14), f"{name} / exact frame 0, 1.0x + 0.49x", 18)
        for vi, view in enumerate(VIEWS):
            atlas = get_atlas(pack, role, view) + get_atlas(pack, role, view, 1)
            hi = scene(atlas, view, "idle", 1.4)
            lo = scene(atlas, view, "idle", .49)
            p = (158 + vi * 177, y + 12)
            d.rectangle((p[0], p[1], p[0] + 170, p[1] + 220), fill=FIELD)
            main.alpha_composite(hi.crop((19, 0, 190, hi.height)), (p[0], p[1] + 5))
            label(d, (p[0]+2, p[1]+224), view, 12)
            q = 712 + vi * 102
            d.rectangle((q, y + 22, q + 97, y + 102), fill=FIELD)
            d.rectangle((q, y + 117, q + 97, y + 197), fill=STONE)
            main.alpha_composite(lo, (q+1, y+25))
            main.alpha_composite(gray(lo), (q+1, y+120))
            r = 53 + 203 * vi
            r1 = 681 + 124 * vi
            label(dd, (r+11, 43), view, 12)
            label(dd, (r1+2, 43), view, 12)
            for ai, act in enumerate(ACTIONS):
                offset = 66 + 102 * ai
                if vi == 0:
                    label(dd, (4, offset+6), act, 11)
                sp = scene(atlas, view, act)
                if sp is None:
                    continue
                bg = FIELD if ai % 2 == 0 else STONE
                dd.rectangle((r, offset,r+194,offset+92), fill=bg)
                dd.rectangle((r1, offset,r1+104,offset+92), fill=bg)
                shots.alpha_composite(sp.crop((0,28,192,123)),(r,offset))
                small = scene(atlas, view, act, .49)
                shots.alpha_composite(small, (r1+4, offset+12))
        shots.convert("RGB").save(out / f"{role}-exact-actions.png", compress_level=7)
    main.convert("RGB").save(out / "specialists-lineup-exact.png", compress_level=7)

if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("pack", type=Path)
    p.add_argument("out", type=Path)
    a = p.parse_args()
    make(a.pack, a.out)
