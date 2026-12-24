"""Assemble raw Blender samples into RGBA sprite/semantic atlas pairs."""
from collections import defaultdict
from pathlib import Path
import argparse
import hashlib
import json

import numpy as np
from PIL import Image

VIEWS=("front","back","side")
ROWS=("idle","walk","ready","attack","reload","climb","hit")
SIDE_ROWS=("idle","walk","ready","attack","reload","hit","death")
CELL = (192,144)
SOLID = 128


def downsample(p):
    with Image.open(p) as im:
        im=im.convert("RGBA")
        return im.resize(CELL,Image.Resampling.LANCZOS)


def return_cell(folder, name, col):
    beauty = downsample(folder/f"{name}_{col}.png")
    picker = downsample(folder/f"{name}_{col}_mask.png")
    beauty8=np.array(beauty)
    mat8=np.array(picker)
    alpha=beauty8[...,3]
    arb=alpha>0
    # Mask beauty uses physically resolved object visibility; discard AA where
    # beauty has no coverage. Channel mixing cannot leak through the silhouette.
    mat8[...,2] = 0
    mat8[...,3] = alpha
    mat8[~arb,:] = 0
    non_color = np.maximum(mat8[...,0],mat8[...,1]).astype(np.float32)/255
    source = beauty8[...,:3].astype(np.float32)
    brightness = source @ np.array([.30,.60,.10],dtype=np.float32)
    neutral=np.repeat(brightness[...,None],3,axis=2)
    mixed=source*(1-non_color[...,None])+neutral*non_color[...,None]
    beauty8[...,:3] = np.floor(mixed+.5).astype(np.uint8)
    beauty8[~arb,:] = 0
    return Image.fromarray(beauty8,"RGBA"),Image.fromarray(mat8,"RGBA")


def check_cell(data, stage, source, stats):
    art,mask=data
    a=np.asarray(art)
    m=np.asarray(mask)
    rect=art.getchannel("A").getbbox()
    if not rect or rect[0]<2 or rect[1]<2 or rect[2]>190 or rect[3]>142:
        raise ValueError(f"{source} {stage}: margin, empty, or camera clip {rect}")
    if np.any(m[...,2]) or not np.array_equal(a[...,3],m[...,3]):
        raise ValueError(f"{source} {stage}: mask B or alpha invalid")
    if stage=="idle":
        solid=a[...,3]>=SOLID
        feet=np.where(solid[105:136,45:84].any(axis=1))[0]+105
        stats["idle_feet"].append(int(feet[-1]) if len(feet) else None)
        stats["team_area"].append(round(float(np.mean(m[...,0][solid]))/255,5))
    if stage=="hit":
        solid=a[...,3]>=SOLID
        feet=np.where(solid[105:136,45:84].any(axis=1))[0]+105
        stats["hit_feet"].append(int(feet[-1]) if len(feet) else None)


def bake_variant(path:Path, out:Path):
    faction,role=path.name.split("-",1)
    tag=f"{faction}_{role}"
    summary={}
    out=out/"factions"/faction
    out.mkdir(parents=True,exist_ok=True)
    for view in VIEWS:
        folder=path/view
        prefix=f"unit_{role}_{view}"
        if view=="side":
            prefix=f"unit_{role}"
        stats=defaultdict(list)
        atlases=[Image.new("RGBA",(CELL[0]*6,CELL[1]*7)) for _ in range(2)]
        seen={}
        rows=SIDE_ROWS if view=="side" else ROWS
        for i,row in enumerate(rows):
            seen[row]=set()
            for col in range(6):
                exact_rest = row=="hit" and col==5
                ready_hold = row=="ready"  # The held guard has one geometric pose.
                b=return_cell(folder,"idle" if (row=="reload" or exact_rest) else row,0 if exact_rest or ready_hold else col)
                check_cell(b,row,folder.name,stats)
                for img,slot in zip(atlases,b):
                    img.paste(slot,(col*CELL[0],i*CELL[1]))
                seen[row].add(b[0].tobytes())
        for row in ("walk","attack","hit") + (() if view=="side" else ("climb",)):
            if len(seen[row])!=6:
                raise ValueError(f"{tag} {view} {row}: only {len(seen[row])} distinct frames")
        alt=[Image.new("RGBA",(CELL[0]*6,CELL[1])) for _ in range(2)]
        for col in range(6):
            b=return_cell(folder,"attack-second",col)
            check_cell(b,"attack2",folder.name,stats)
            for img,slot in zip(alt,b):
                img.paste(slot,(col*CELL[0],0))
        paths=[]
        for suffix,im in zip(("_atlas","_mask","_attack2_atlas","_attack2_mask"),atlases+alt):
            dest=out/(prefix+suffix+".png")
            im.save(dest,compress_level=9,optimize=False)
            paths.append(dict(file=dest.name,sha256=hashlib.sha256(dest.read_bytes()).hexdigest()))
        stats["files"]=paths
        stats["dimensions"]=[CELL[0]*6,CELL[1]*7]
        stats["poses"] = {k:len(v) for k,v in seen.items()}
        summary[view]=stats
    (out/f"{tag}.json").write_text(json.dumps(summary,indent=2,sort_keys=True)+"\n")
    return summary


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("source",type=Path,nargs="+")
    p.add_argument("--out",type=Path,required=True)
    a=p.parse_args()
    a.out.mkdir(parents=True,exist_ok=True)
    for v in a.source:
        results=bake_variant(v,a.out)
        for view,st in results.items():
            print(f"{v.name} {view} feet {st['idle_feet']} hit {st['hit_feet']}; team "
                  f"{min(st['team_area']):.1%}–{max(st['team_area']):.1%} of solid alpha")


if __name__ == "__main__":
    main()
