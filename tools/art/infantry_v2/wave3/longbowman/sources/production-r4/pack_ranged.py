"""Downsample and validate Blender sprite atlases; create labeled review boards."""
from __future__ import annotations
import argparse
from hashlib import sha256
import json
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont, ImageOps

FRAME=(192,144)
N=6
VROWS=("idle","walk","ready","attack","reload","climb","hit")
SROWS=("idle","walk","ready","attack","reload","hit","death")
TEAM={"erenwald":("4265b2","e9e1c6"),"sarven":("ad3a32","e8be63")}
NAMES=("archer","crossbowman","pavise")
VIEWS=("front","side","back")
MASK_THRESHOLD=200
BACKGROUND="#6e785f"


def png_digest(img):
    return sha256(img.tobytes()).hexdigest()


def png(path):
    with Image.open(path) as source:
        return source.convert("RGBA")


def sample(beauty,semantic):
    body=png(beauty).resize(FRAME,Image.Resampling.LANCZOS)
    mask_in=png(semantic)
    red,green,_,mska=mask_in.split()
    # Blender emits straight-alpha color on partially covered pixels. Filter the
    # premultiplied weights, then divide by mask coverage. Beauty alpha is copied exact.
    alpha=np.asarray(body)[:,:,3]
    ma=np.asarray(mska,np.float32)/255
    out=np.zeros((*alpha.shape,4),dtype=np.uint8)
    a=mska.resize(FRAME,Image.Resampling.BOX)
    af=np.asarray(a,np.float32)
    for idx,chan in enumerate((red,green)):
        v=np.asarray(chan,np.float32)*ma
        f=Image.fromarray(v,mode="F").resize(FRAME,Image.Resampling.BOX)
        p=np.asarray(f,np.float32)
        q=np.clip(255*p/np.maximum(af,1),0,255).round().astype(np.uint8)
        out[:,:,idx]=np.where(alpha>0,q,0)
    out[:,:,3]=alpha
    mask=Image.fromarray(out,mode="RGBA")
    return body,mask


def validate(art,mask,label):
    ar,ma=np.asarray(art),np.asarray(mask)
    if art.size != FRAME or mask.size!=FRAME:
        raise ValueError(f"{label}: wrong frame size")
    if not np.array_equal(ar[:,:,3],ma[:,:,3]):
        raise ValueError(f"{label}: mask alpha mismatch")
    if np.any(ma[:,:,2]):
        raise ValueError(f"{label}: non-zero mask blue")
    bbox=art.getbbox()
    if bbox is None:
        raise ValueError(f"{label}: empty frame")
    if bbox[0]<2 or bbox[1]<2 or bbox[2]>FRAME[0]-2 or bbox[3]>FRAME[1]-2:
        raise ValueError(f"{label}: margin below 2 px ({bbox})")
    opaque=ar[:,:,3]>=MASK_THRESHOLD
    coverage=opaque & ((ma[:,:,0]>128)|(ma[:,:,1]>128))
    return {
        "bbox":bbox,
        "team_opaque_share":round(float(coverage.sum()/opaque.sum()),4),
        "team_r":round(float(ma[:,:,0][ar[:,:,3]>=128].mean()/255),4),
        "atlas_pixels":int(opaque.sum()),
        "sha256":png_digest(art),
        "mask_sha256":png_digest(mask),
    }


def tint(art,mask,faction):
    def color(s):
        return np.array([int(s[i:i+2],16)/255 for i in (0,2,4)],np.float32)
    data=np.asarray(art,np.float32)/255
    mask=np.asarray(mask,np.float32)/255
    luma=(data[:,:,:3]*[.3,.6,.1]).sum(axis=2)
    value=np.maximum(.82+(luma-.56)*1.6,.18)[:,:,None]
    tone=color(TEAM[faction][0])*np.minimum(value,1) + np.array([1.,.97,.9])*.45*np.maximum(value-1,0)
    weight=mask[:,:,:1]*.88
    x=(1-weight)*data[:,:,:3]+weight*tone
    trim=mask[:,:,1:2]
    x=x*(1-trim)+trim*color(TEAM[faction][1])*np.minimum(1.,1.5*luma[:,:,None])
    out=(np.clip(np.concatenate((x,data[:,:,3:]),axis=2),0,1)*255).round().astype(np.uint8)
    return Image.fromarray(out,mode="RGBA")


def preview(out,render_root,kind,reference_root=None):
    cols=("side","front","back")
    poses=("idle_0","ready_0","attack_0","reload_3","hit_0","climb_1")
    font_path="/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf"
    big=ImageFont.truetype(font_path,21)
    sm=ImageFont.truetype(font_path,15)
    rows=[]
    for faction in ("erenwald","sarven"):
        for pose in poses:
            if all((render_root/f"{faction}_{kind}"/d/f"{pose}.png").is_file() for d in cols):
                rows.append((faction,pose))
    if not rows:
        raise ValueError(f"No three-view previews found for {kind}")
    board=Image.new("RGB",(1310,55+222*len(rows)),"#222922")
    d=ImageDraw.Draw(board)
    d.text((15,10),f"{kind.upper()}  | Ranged infantry · {len(rows)} reviewed poses",font=big,fill="#efe6cc")
    d.text((694,12),"3/4 side   •   front   •   back  |  3× inspection / 0.49× game scale",font=sm,fill="#ddd8bd")
    for j,(faction,pose) in enumerate(rows):
        y=51+j*222
        d.text((14,y+8),f"{faction.upper()}\n{pose.replace('_',' / ')}",font=sm,fill="#efe6cc",spacing=9)
        for k,view in enumerate(cols):
            x=150+382*k
            p=render_root/f"{faction}_{kind}"/view
            rgb=png(p/f"{pose}.png")
            raw_mask=p/f"{pose}_mask.png"
            rendered=tint(rgb,png(raw_mask),faction) if raw_mask.exists() else rgb
            px=rgb.width//192
            cropped=rendered.crop((26*px,26*px,117*px,136*px))
            large=cropped.resize((182,220),Image.Resampling.LANCZOS)
            tiny=rendered.resize((94,71),Image.Resampling.LANCZOS)
            gray=ImageOps.grayscale(tiny)
            gray=Image.merge("RGBA",(gray,gray,gray,tiny.getchannel("A")))
            d.rectangle((x,y,x+366,y+218),fill=BACKGROUND)
            board.paste(large,(x+9,y),large)
            board.paste(tiny,(x+184,y+55),tiny)
            board.paste(gray,(x+267,y+55),gray)
            d.text((x+206,y+144),view.upper(),font=sm,fill="#efebdb")
    board.save(out,optimize=True)


def pack_one(folder,destination,faction,kind,view):
    role=folder/f"{faction}_{kind}"/view
    rows=SROWS if view=="side" else VROWS
    dest=destination/"factions"/faction
    dest.mkdir(parents=True,exist_ok=True)
    report={}
    for extra in (False,True):
        actions=("attack2",) if extra else rows
        prefix=f"unit_{kind}" + (f"_{view}" if view != "side" else "")
        prefix += "_attack2" if extra else ""
        art=Image.new("RGBA",(FRAME[0]*N,FRAME[1]*len(actions)))
        mask=Image.new("RGBA",art.size)
        for row,action in enumerate(actions):
            keys=set()
            for j in range(N):
                stem=f"{action}_{j}"
                # Pavise is a melee sword+shield appearance. Its fourth
                # row is byte-identical to stance, never a mock ranged action.
                source=f"idle_{j}" if kind=="pavise" and action=="reload" else stem
                rgba,semantic=sample(role/f"{source}.png",role/f"{source}_mask.png")
                qa=validate(rgba,semantic,f"{faction}/{kind}/{view}/{stem}")
                report[stem]=qa
                keys.add(qa["sha256"])
                xy=(j*FRAME[0],row*FRAME[1])
                art.paste(rgba,xy)
                mask.paste(semantic,xy)
            if action in ("walk","attack","attack2","climb","hit") and len(keys) < N:
                raise ValueError(f"{prefix} {action}: duplicate frames ({len(keys)}/{N})")
        for suffix,img in (("atlas",art),("mask",mask)):
            img.save(dest/f"{prefix}_{suffix}.png",optimize=True)
    return report


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("render_root",type=Path)
    p.add_argument("out",type=Path)
    p.add_argument("--kind",choices=NAMES)
    p.add_argument("--faction",choices=TEAM)
    p.add_argument("--board",action="store_true")
    ns=p.parse_args()
    ns.out.mkdir(parents=True,exist_ok=True)
    report={}
    for k in ([ns.kind] if ns.kind else NAMES):
        if ns.board:
            preview(ns.out/f"{k}-review.png",ns.render_root,k)
            continue
        for f in ([ns.faction] if ns.faction else TEAM):
            for v in VIEWS:
                report[f"{f}/{k}/{v}"]=pack_one(ns.render_root,ns.out,f,k,v)
    if report:
        fname=(ns.faction or "all")+"_"+(ns.kind or "all")+"_sprite_qa.json"
        (ns.out/fname).write_text(json.dumps(report,indent=2)+"\n")


if __name__=="__main__":
    main()
