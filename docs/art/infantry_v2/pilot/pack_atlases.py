#!/usr/bin/env python3
"""Pack Stage 1 exact canonical 192x144 cells into non-runtime pilot atlases.
Only four full rows (idle/walk/ready/attack) and first hit are present.
Empty cells are intentionally transparent. Side hit row 5, diagonal/front & back hit row 6.
No runtime asset is overwritten. Keep masks exactly paired.
"""
import argparse, hashlib, json
from pathlib import Path
import numpy as np
from PIL import Image

ROLES = ("swordsman", "archer", "sapper")
VIEWS = ("side", "front", "back")
ACTIONS = ("idle", "walk", "ready", "attack")
W,H = 192,144

def main():
    a=argparse.ArgumentParser(__doc__)
    a.add_argument("--canonical",type=Path,required=True)
    a.add_argument("--out",type=Path,required=True)
    opt=a.parse_args()
    opt.out.mkdir(parents=True,exist_ok=True)
    info=[]
    for kind in ROLES:
        for view in VIEWS:
            color=np.zeros((7*H,6*W,4),dtype=np.uint8)
            mask=np.zeros_like(color)
            rows=[(p,j) for j,p in enumerate(ACTIONS)]+[("hit",5 if view=="side" else 6)]
            for action, row in rows:
                for i in range(1 if action=="hit" else 6):
                    stem=f"{view}-{action}-{i}"
                    c=np.array(Image.open(opt.canonical/kind/(stem+".png")).convert("RGBA"))
                    m=np.array(Image.open(opt.canonical/kind/(stem+"_mask.png")).convert("RGBA"))
                    assert c.shape==(H,W,4) and m.shape==c.shape,stem
                    assert np.array_equal(c[:,:,3],m[:,:,3]),stem
                    assert not m[:,:,2].any(),stem
                    z=c[:,:,3]>0
                    assert z.any(),stem
                    assert not z[:2].any() and not z[-2:].any() and not z[:,:2].any() and not z[:,-2:].any(),stem
                    color[row*H:(row+1)*H,i*W:(i+1)*W]=c
                    mask[row*H:(row+1)*H,i*W:(i+1)*W]=m
                    info.append({"role":kind,"view":view,"action":action,"frame":i,
                                 "color_sha256":hashlib.sha256(c.tobytes()).hexdigest(),
                                 "mask_sha256":hashlib.sha256(m.tobytes()).hexdigest()})
            prefix=opt.out/f"{kind}-{view}"
            for lab,data in (("atlas",color),("mask",mask)):
                p=Path(str(prefix)+f"_{lab}.png")
                Image.fromarray(data).save(p)
                assert np.array_equal(np.array(Image.open(p).convert("RGBA")),data)
    assert len(info)==225
    (opt.out/"cells.json").write_text(json.dumps(info,indent=2)+"\n")
    print("225 exact paired cells; 18 docs-only 7x6 PNG; blank unrequested rows/cells.")
if __name__=="__main__":
    main()
