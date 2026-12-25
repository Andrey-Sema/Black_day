"""Check package shape, exact alpha, cloth area, timelines and unchanged idle/reload."""
import argparse
from PIL import Image
from pathlib import Path
import hashlib
import json
import numpy as np

EXPECTED_ROLES=("swordsman","spearman","pikeman","rondashier","militia")
WIDTH,HEIGHT=192,144


def load(path):
    with Image.open(path) as im:
        if im.mode!="RGBA":
            raise ValueError(f"{path} is not straight RGBA")
        return np.array(im)


def validate(folder, roles):
    results={}
    for role in roles:
        role_checks={}
        for view in ("","_front","_back"):
            z="side" if not view else view[1:]
            check={}
            kind=folder/f"unit_{role}{view}"
            for suffix,rows in (("",7),("_attack2",1)):
                base=f"{kind}{suffix}"
                a,b=load(base+"_atlas.png"),load(base+"_mask.png")
                if a.shape!=(HEIGHT*rows,WIDTH*6,4) or a.shape!=b.shape:
                    raise ValueError(f"{base} wrong dimensions: {a.shape} vs {b.shape}")
                if not np.array_equal(a[:,:,3],b[:,:,3]) or b[:,:,2].any():
                    raise ValueError(f"{base} wrong mask alpha or blue")
                if b[b[:,:,3]==0,:3].any():
                    raise ValueError(f"{base} non-zero mask semantics outside transparent pixels")
                at=a.reshape(rows,HEIGHT,6,WIDTH,4).transpose(0,2,1,3,4)
                mask=b.reshape(rows,HEIGHT,6,WIDTH,4).transpose(0,2,1,3,4)
                margins=[]
                for row in range(rows):
                    for col in range(6):
                        opaque=np.argwhere(at[row,col,:,:,3]>0)
                        if not len(opaque):
                            raise ValueError(f"{base} empty frame {row}/{col}")
                        t,l=opaque.min(axis=0); bb,r=opaque.max(axis=0)
                        margins.append(min(t,l,HEIGHT-1-bb,WIDTH-1-r))
                if min(margins)<2:
                    raise ValueError(f"{base} frame edge margin below 2px")
                check["gutter_attack2" if suffix else "gutter"]=int(min(margins))
                if suffix:
                    if np.array_equal(at[0,0],primary0):
                        raise ValueError(f"{base} copies base attack at contact")
                    if len({at[0,c].tobytes() for c in range(6)})<6:
                        raise ValueError(f"{base} second attack repeats a cell")
                else:
                    primary0=at[3,0]
                    for action in (1,3,5,6):
                        if len({at[action,c].tobytes() for c in range(6)})<6:
                            kind_rows=("idle","walk","ready","attack","reload","hit","death") if z=="side" else (
                                "idle","walk","ready","attack","reload","climb","hit")
                            raise ValueError(f"{base} {kind_rows[action]} repeats a frame")
                    hit_row=5 if z=="side" else 6
                    if not np.array_equal(at[4],at[0]) or not np.array_equal(mask[4],mask[0]):
                        raise ValueError(f"{base} melee reload differs from idle")
                    if not np.array_equal(at[hit_row,5],at[0,0]) or not np.array_equal(mask[hit_row,5],mask[0,0]):
                        raise ValueError(f"{base} hit does not return to exact neutral")
                    solid=mask[0,0,:,:,3]>=128
                    coverage=float(((mask[0,0,:,:,0]>127)&solid).sum()/solid.sum())
                    if not .25 <= coverage <= .50:
                        raise ValueError(f"{base} cloth fraction {coverage:.1%} outside approved band")
                    check["cloth_fraction"]=round(coverage,5)
                    check["atlas_frames"]=rows*6
                    check["attack2_frames"]=6
            role_checks[z]=check
        results[role]=role_checks
    return results


def main():
    p=argparse.ArgumentParser()
    p.add_argument("folder",type=Path)
    p.add_argument("--roles",default=",".join(EXPECTED_ROLES))
    p.add_argument("--out",type=Path)
    a=p.parse_args()
    results=validate(a.folder,a.roles.split(","))
    packet={"roles":results,"sha256":{
        f.name:hashlib.sha256(f.read_bytes()).hexdigest()
        for f in sorted(a.folder.glob("unit_*.png"))}}
    txt=json.dumps(packet,ensure_ascii=False,indent=2)
    if a.out:
        a.out.write_text(txt+"\n")
    print(txt)

if __name__=="__main__":
    main()
