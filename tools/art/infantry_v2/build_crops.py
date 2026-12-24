#!/usr/bin/env python3
"""Compute a shared safe per-cell crop from complete faction atlas pairs."""
import argparse
import json
from pathlib import Path
from PIL import Image
CELL=(192,144)
SUFFIXES=('', '_attack2','_front','_front_attack2','_back','_back_attack2')

def crop_for(prefix:Path):
    # soldiers.gdshader draws a procedural shadow even where body alpha is 0.
    # Its cast ellipse in both mirrored infantry facings is fully contained here.
    # Preserve this region *and* the logical foot, not just the visible sprite.
    l,t,r,b=11,111,118,142
    for tag in SUFFIXES:
        suffix=f'{prefix}{tag}'
        with Image.open(suffix+'_atlas.png') as a, Image.open(suffix+'_mask.png') as m:
            rows=1 if tag.endswith('attack2') else 7
            assert a.mode==m.mode=='RGBA' and a.size==m.size==(192*6,144*rows),suffix
            alpha=a.getchannel('A')
            assert alpha.tobytes()==m.getchannel('A').tobytes(),suffix
            for y in range(rows):
                for x in range(6):
                    box=alpha.crop((x*192,y*144,(x+1)*192,(y+1)*144)).getbbox()
                    assert box is not None and min(box[0],box[1],192-box[2],144-box[3])>=2,(suffix,x,y,box)
                    l,t,r,b=min(l,box[0]),min(t,box[1]),max(r,box[2]),max(b,box[3])
    # Two transparent pixels on each side keep the shader's linear sampling clean.
    l,t,r,b=max(0,l-2),max(0,t-2),min(192,r+2),min(144,b+2)
    return [l,t,r-l,b-t]

def main():
    p=argparse.ArgumentParser(); p.add_argument('directory',type=Path); args=p.parse_args()
    for a in sorted(args.directory.rglob('unit_*_atlas.png')):
        pfx=Path(str(a).removesuffix('_atlas.png'))
        if any(str(pfx).endswith(t) for t in SUFFIXES[1:]): continue
        c=crop_for(pfx)
        Path(str(pfx)+'_crop.json').write_text(json.dumps(c)+'\n')
        print(pfx.name, c, round(c[2]*c[3]/(192*144)*100,1),'%', round(2*6*24*4*c[2]*c[3]/2**20,3),'MiB')
if __name__=='__main__': main()
