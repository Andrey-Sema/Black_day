"""Render audit contact sheets and animated game-scale comparisons from packed finals."""
from __future__ import annotations
import argparse
import hashlib
import json
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageOps
from assemble_union import WIDTH, HEIGHT, VIEW_ROWS, SIDE_ROWS
from review_union import FIELD, STONE, DARK, label, colorize

VIEWS=("front","side","back")
POSES={"front":VIEW_ROWS,"side":SIDE_ROWS,"back":VIEW_ROWS}
AUDIT_ROWS=("idle","walk","ready","attack","climb","hit","death")
CLIPS=("walk","attack","climb","hit")
DURATION={"walk":[100]*6,"attack":[100,100,50,100,100,50],
          "climb":[100]*6,"hit":[100,100,50,100,100,50]}


def get_atlas(folder,id,view,alt=0):
    prefix=f"unit_{id}"+("" if view=="side" else f"_{view}")+("_attack2" if alt else "")
    p=folder/(prefix+"_atlas.png")
    m=folder/(prefix+"_mask.png")
    return Image.open(p).convert("RGBA"),Image.open(m).convert("RGBA")


def frame(im,x,y):
    return im.crop((x*WIDTH,y*HEIGHT,(x+1)*WIDTH,(y+1)*HEIGHT))


def safe(image,mask,id,view,alt):
    b=np.asarray(image)
    m=np.asarray(mask)
    expected=(6*WIDTH,HEIGHT*(1 if alt else 7))
    if image.size!=expected or mask.size!=expected:
        raise ValueError((id,view,image.size,mask.size,expected))
    if np.any(m[...,2]) or not np.array_equal(b[...,3],m[...,3]):
        raise ValueError((id,view,'mask R/G/B/alpha contract'))
    result={}
    rows=("attack",) if alt else POSES[view]
    for n,row in enumerate(rows):
        uniq=set()
        source_masks=[]
        boxes=[]
        for q in range(6):
            sub=frame(image,q,n)
            sm=frame(mask,q,n)
            a=sub.getchannel("A")
            box=a.getbbox()
            if not box or box[0]<2 or box[1]<2 or box[2]>190 or box[3]>142:
                raise ValueError((id,view,row,q,box))
            boxes.append(box)
            uniq.add(hashlib.sha256(sub.tobytes()).hexdigest())
            pix=(np.asarray(sm)[...,:2]>=128).any(axis=2)
            valid=np.asarray(a)>=128
            source_masks.append(round(np.sum(pix & valid)/np.sum(valid),4))
        if row in ("walk","attack","climb","hit","death") and len(uniq)<4:
            raise ValueError((id,view,row,'motion frozen'))
        result[row]={"unique_frames":len(uniq),"terrain_bbox":boxes,"cloth_fraction":source_masks}
    if not alt:
        expected_idle=[frame(image,c,0).tobytes() for c in range(6)]
        expected_idle_mask=[frame(mask,c,0).tobytes() for c in range(6)]
        if [frame(image,c,4).tobytes() for c in range(6)]!=expected_idle or [frame(mask,c,4).tobytes() for c in range(6)]!=expected_idle_mask:
            raise ValueError((id,view,'melee reload does not equal idle'))
    return result


def frame_positions(b,m,c,row,scale):
    return colorize(frame(b,c,row),frame(m,c,row)).resize(
        (round(WIDTH*scale),round(HEIGHT*scale)),Image.Resampling.LANCZOS)


def produce(folder,out,id):
    out.mkdir(parents=True,exist_ok=True)
    data={}
    stats={}
    for view in VIEWS:
        b,m=get_atlas(folder,id,view)
        alt,am=get_atlas(folder,id,view,1)
        stats[view]={"standard":safe(b,m,id,view,0),"alternate":safe(alt,am,id,view,1)}
        data[view]=(b,m,alt,am)
        # Cropped actor-centric 3×: no atlas cropping (crop only audit sheet).
        cell=WIDTH*3
        sh=Image.new("RGBA",(104+6*cell,75+8*(HEIGHT*3+8)),DARK)
        d=ImageDraw.Draw(sh)
        label(d,(23,19),f"{id.upper()} / {view.upper()} / 3× / ALL ATLAS FRAMES",23)
        for row,action in enumerate(POSES[view]+("attack2",)):
            y=65+row*(HEIGHT*3+8)
            label(d,(8,y+150),action,13)
            for i in range(6):
                x=101+i*cell
                d.rectangle((x,y,x+cell-2,y+HEIGHT*3),fill=FIELD if row%2==0 else STONE)
                v=frame_positions(alt if row==7 else b, am if row==7 else m,
                                  i,0 if row==7 else row,3)
                sh.alpha_composite(v,(x,y))
        sh.convert("RGB").save(out/(id+"-"+view+"-3x.png"),compress_level=5)
    for action in CLIPS:
        frames=[]
        for i in range(6):
            img=Image.new("RGBA",(666,178),DARK)
            d=ImageDraw.Draw(img)
            label(d,(14,8),f"{id.upper()} / {action.upper()} / 1.00×  +  0.49×",16)
            for j,view in enumerate(VIEWS):
                if action not in POSES[view]:
                    continue
                b,m,*_=data[view]
                row=POSES[view].index(action)
                x=9+j*220
                d.rectangle((x,31,x+211,175),fill=FIELD)
                im=frame_positions(b,m,i,row,1)
                small=frame_positions(b,m,i,row,.49)
                img.alpha_composite(im,(x,31))
                img.alpha_composite(small,(x+112,98))
            frames.append(img.convert("RGB"))
        frames[0].save(out/(id+"-"+action+".gif"),save_all=True,append_images=frames[1:],
            duration=DURATION[action],loop=0,optimize=True,disposal=2)
    (out/(id+"-atlas-qa.json")).write_text(json.dumps(stats,indent=2)+"\n")


if __name__=="__main__":
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("asset_dir",type=Path)
    p.add_argument("out_dir",type=Path)
    p.add_argument("id")
    arg=p.parse_args()
    produce(arg.asset_dir,arg.out_dir,arg.id)
