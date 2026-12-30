"""Check native registration and make fixed-scale atlas sheets (not screenshots)."""
from __future__ import annotations

import argparse
import json
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

from paint_damage import KEEP, bounds, px, repack, transverse_restore, unpack

VIEWS = {
    "east": (-49, 79, 128, 618),
    "west": (-1754, 211, -1470, 733),
    "north": (-1074, -475, -460, -128),
    "south": (-1074, 1084, -460, 1490),
}
STAGES = ("even", "odd", "all")


def image(path):
    return Image.open(path).convert("RGBA")


def plane(surface, box, world_rect, zoom):
    cut = surface.crop(tuple(px(v-b) for v,b in zip(world_rect,box[:2]*2)))
    width, height = cut.size
    cut = cut.resize((round(width*zoom/1.5),round(height*zoom/1.5)), Image.Resampling.LANCZOS)
    field = Image.new("RGB", cut.size, "#6e785f")
    field.paste(cut, (0,0), cut)
    return field


def review(keeps, before, art, report):
    index = json.loads((keeps/"keeps.json").read_text())
    report.mkdir(parents=True,exist_ok=True)
    for castle in (6,7):
        cells = index[str(castle)]["cells"]
        box = bounds(cells)
        intact = image(keeps/f"{castle}_intact.webp")
        registration = unpack(intact,cells,box)
        assert intact.tobytes() == repack(registration,registration,intact,cells,box).tobytes()
        assembled = [("Intact",registration)]
        # Source atlas region interiors alone are allowed to change.
        owned = np.zeros((intact.height,intact.width),dtype=bool)
        for _x,_y,w,h,u,v in cells:
            owned[v:v+px(h),u:u+px(w)] = True
        for stage in STAGES:
            prev = image(before/f"{castle}_{stage}.webp")
            next_img = image(art/f"{castle}_{stage}.webp")
            assert prev.size == next_img.size == intact.size
            changed = np.any(np.asarray(next_img) != np.asarray(prev),axis=2)
            assert np.any(changed) and not np.any(changed & ~owned)
            assert transverse_restore(next_img,prev,cells,stage).tobytes() == next_img.tobytes()
            removed = np.count_nonzero((np.asarray(intact)[...,3]>225) &
                                       (np.asarray(next_img)[...,3]<32))
            assert removed > 50000
            print(f"{castle} {stage}: exact layout, N/S and corners byte-preserved; "
                  f"{removed} native opaque pixels opened vs intact")
            assembled.extend(((f"{stage.upper()} - before",unpack(prev,cells,box)),
                              (f"{stage.upper()} - candidate",unpack(next_img,cells,box))))
        for side,rect in VIEWS.items():
            for zoom in (.65,1.05):
                tiles = [plane(im,box,rect,zoom) for _,im in assembled]
                tw,th = tiles[0].size
                # Three discrete comparison pairs plus the shared intact tile.
                if side in ("east","west"):
                    cols=7
                else:
                    cols=2
                board = Image.new("RGB",(cols*(tw+6)+6,
                                  (len(tiles)+cols-1)//cols*(th+26)+26),"#252a23")
                ink = ImageDraw.Draw(board)
                ink.text((6,5),f"{castle} {side.upper()} / {zoom:.2f}x / ATLAS COMPOSITE",
                         fill="#e3dac5")
                for i,((label,_),frame) in enumerate(zip(assembled,tiles)):
                    left,top = 6+i%cols*(tw+6),24+i//cols*(th+26)
                    ink.text((left,top),label,fill="#e3dac5")
                    board.paste(frame,(left,top+15))
                board.save(report/f"{castle}-{side}-{zoom:.2f}.jpg",quality=93)


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--keeps",type=Path,default=KEEP)
    ap.add_argument("--before",type=Path,required=True)
    ap.add_argument("--after",type=Path,required=True)
    ap.add_argument("--report",type=Path,required=True)
    ns=ap.parse_args()
    review(ns.keeps,ns.before,ns.after,ns.report)


if __name__ == "__main__":
    main()
