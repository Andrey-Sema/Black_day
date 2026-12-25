#!/usr/bin/env python3
"""Pilot-only comparison sheets: original game atlas vs exact Blender pilot at equal logical scale.
No runtime import. Team-CLOTH and TRIM use same basic dye arithmetic as soldiers.gdshader,
without scene lighting, rimlighting, shadow/veiling, so these are atlas comparisons, not game captures.
"""
import argparse, json
from pathlib import Path
import numpy as np
from PIL import Image, ImageDraw

ROLES = ("swordsman", "archer", "sapper")
VIEWS = ("side", "front", "back")
CELL = (192,144)
BG = "#6e785f"
CLOTH = np.array([0x42,0x65,0xb2], dtype=float) / 255
TRIM = np.array([0xe9,0xe1,0xc6], dtype=float) / 255


def dye(color, mask):
    c = np.array(color.convert("RGBA"),dtype=float)/255
    m = np.array(mask.convert("RGBA"),dtype=float)/255
    rgb = c[:,:,:3]
    luma = rgb @ np.array([.3,.6,.1])
    value = np.maximum(.82+(luma-.56)*1.6,.18)
    soft = CLOTH*np.minimum(value,1)[...,None]+np.array([1,.97,.9])*np.maximum(value-1,0)[...,None]*.45
    w=m[:,:,0,None]*.88
    painted=rgb*(1-w)+soft*w
    w=m[:,:,1,None]
    painted=painted*(1-w)+TRIM*np.clip(luma*1.5,0,1)[...,None]*w
    c[:,:,:3]=np.clip(painted,0,1)
    return Image.fromarray(np.rint(c*255).astype(np.uint8))


def first(path, row=0, col=0):
    return Image.open(path).convert("RGBA").crop((col*192,row*144,(col+1)*192,(row+1)*144))


def tile(img, scale):
    size=(round(192*scale),round(144*scale))
    return img.resize(size,Image.Resampling.NEAREST if scale>=1 else Image.Resampling.LANCZOS)


def main():
    p=argparse.ArgumentParser()
    p.add_argument("--manifest",type=Path,required=True)
    p.add_argument("--out",type=Path,required=True)
    opt=p.parse_args()
    opt.out.mkdir(parents=True,exist_ok=True)
    data=json.loads(opt.manifest.read_text())
    base=opt.manifest.parent
    for scale,suffix in [(3,"3x"),(.49,"049")]:
        w,h=(round(192*scale),round(144*scale))
        l=128; top=70; gutter=5
        sheet=Image.new("RGB",(l+4*w,top+9*(h+gutter)),(35,42,34));d=ImageDraw.Draw(sheet)
        d.text((8,7),"BLACK DAY   /   PILOT 1   /   EXACT ATLAS PAIRS",fill="white")
        d.text((8,24),"Original game art | new Blender pilot. Same scale and support; dye-only CPU preview.",fill="#dddcc9")
        for i,t in enumerate(("OLD / NEUTRAL","NEW / NEUTRAL","OLD / TEAM","NEW / TEAM")):d.text((l+w*i+4,top-15),t,fill="white")
        for idx,e in enumerate(data):
            y=top+idx*(h+gutter)
            d.text((8,y+12),e["kind"]+"\n"+e["view"],fill="white")
            old=first(base/e["old_color"])
            oldmask=first(base/e["old_mask"])
            new=first(base/e["new_color"])
            newmask=first(base/e["new_mask"])
            for j,img in enumerate((old,new,dye(old,oldmask),dye(new,newmask))):
                a=tile(img,scale)
                cell=Image.new("RGB",(w,h),BG);cell.paste(a,(0,0),a)
                sheet.paste(cell,(l+w*j,y))
        sheet.save(opt.out/f"before-after-{suffix}.png",optimize=True)

if __name__=="__main__":
    main()
