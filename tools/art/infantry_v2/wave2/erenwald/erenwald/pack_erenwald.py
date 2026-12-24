"""Pack baked Blender frames without silently trimming art or team semantics."""
import argparse
import csv
import hashlib
import json
from pathlib import Path
from PIL import Image,ImageDraw
import numpy as np

SIZE=(192,144)
VIEWS=("front","side","back")
ROWS=("idle","walk","ready","attack","reload","climb","hit")
SIDE=("idle","walk","ready","attack","reload","hit","death")


def resample(path):
    with Image.open(path) as im:
        return im.convert("RGBA").resize(SIZE,Image.Resampling.LANCZOS)


def rgba_pair(root,view,action,col,alternative=False):
    if action=="reload" or action=="hit" and col==5:
        col=0 if action=="hit" else col
        action="idle"
    id=f"{view}-{action}{'_2' if alternative else ''}-{col}"
    color=resample(root/(id+".png"))
    mask=np.array(resample(root/(id+"_mask.png")))
    alpha=np.array(color.getchannel("A"))
    exists=alpha>0
    if not np.any(exists):
        raise ValueError(f"{id}: empty frame")
    if np.any(exists[:2]) or np.any(exists[-2:]) or np.any(exists[:,:2]) or np.any(exists[:,-2:]):
        raise ValueError(f"{id}: art at edge; fix Blender pose/framing")
    mask[...,2]=0
    mask[...,3]=alpha
    mask[...,0:3][~exists]=0
    # Existing runtime dyes the neutral cloth using luminance and the separate
    # R/G mask. Desaturate true team cloth, never steel, leather or skin.
    color_a=np.array(color)
    rgb=color_a[...,:3].astype(np.float32)/255.
    luma=rgb@np.array([.3,.6,.1],dtype=np.float32)
    dye=np.maximum(mask[...,0],mask[...,1]).astype(np.float32)/255.
    neutral=np.clip(luma*1.09+.033,0,1)
    rgb=rgb*(1.-dye[...,None])+neutral[...,None]*dye[...,None]
    color_a[...,:3]=np.rint(rgb*255).astype(np.uint8)
    color_a[~exists,:3]=0
    return Image.fromarray(color_a),Image.fromarray(mask)


def pack(root,out,role):
    checks=[]
    for view in VIEWS:
        frames={}
        columns=6
        for row,action in enumerate(SIDE if view=="side" else ROWS):
            frames[action]=[rgba_pair(root,view,action,j) for j in range(columns)]
        frames["attack2"]=[rgba_pair(root,view,"attack",j,True) for j in range(columns)]
        names=SIDE if view=="side" else ROWS
        v="" if view=="side" else "_"+view
        for pack_name, actions in (("unit_"+role+v,names),("unit_"+role+v+"_attack2",("attack2",))):
            atlas=Image.new("RGBA",(SIZE[0]*columns,SIZE[1]*len(actions)))
            mask=Image.new("RGBA",atlas.size)
            for row,a in enumerate(actions):
                for i,(frame,mm) in enumerate(frames[a]):
                    atlas.paste(frame,(i*SIZE[0],row*SIZE[1]))
                    mask.paste(mm,(i*SIZE[0],row*SIZE[1]))
            for sheet,suffix in ((atlas,"atlas"),(mask,"mask")):
                dest=out/(pack_name+"_"+suffix+".png")
                sheet.save(dest,optimize=True)
                print(hashlib.sha256(dest.read_bytes()).hexdigest(), dest.name)
        for act in ("walk","climb","attack","hit","attack2"):
            if act in names or act=="attack2":
                if len({f[0].tobytes() for f in frames[act]})!=columns:
                    raise ValueError(f"{role}/{view}/{act}: repeated animation frame")
        k0=np.asarray(frames["idle"][0][1])
        a=k0[...,3]>125
        flags=a & (k0[...,0]>127)
        stat=float(flags.sum()/a.sum())
        if not 0.25 <= stat <= .50:
            print(f"TEAM_CLOTH_REVIEW {role}/{view}: {stat:.2%}")
        checks.append((role,view,stat,len(names)*columns,columns))
    return checks


def sheet(reffolder,frames,out,roles,action="idle",col=0):
    labels=["Existing side","New front","New side","New back","Read at 0.49x"]
    w=[194,294,294,294,140]
    W=sum(w)+55; H=len(roles)*261+37
    out_img=Image.new("RGB",(W,H),"#252923")
    dc=ImageDraw.Draw(out_img)
    for j,title in enumerate(labels):
        dc.text((9+sum(w[:j]),10),title,fill="#eee7d4")
    for ri,role in enumerate(roles):
        row=ri*261+34
        dc.text((9,row),role+" / "+action,fill="#eee7d4")
        for j,view in enumerate(("existing",*VIEWS)):
            x=9+sum(w[:j])
            if view=="existing":
                im=Image.open(reffolder/"army"/f"unit_{role}_atlas.png").convert("RGBA").crop((0,0,*SIZE))
                im=im.resize((288,216),Image.Resampling.NEAREST)
                crop=(0,0,194,216)
            else:
                f=frames/role/(f"{view}-{action}-{col}.png")
                if not f.exists():
                    continue
                im=Image.open(f).convert("RGBA")
                im=im.resize((576,432),Image.Resampling.LANCZOS)
                crop=(48,37,340,395)
                im=im.crop(crop)
                im.thumbnail((284,238))
                if view=="front":
                    small=Image.open(f).convert("RGBA").resize((94,71),Image.Resampling.LANCZOS)
                    sq=Image.new("RGBA",(133,238),"#6e785f")
                    sq.alpha_composite(small,(16,44))
                    gray=Image.new("RGBA",small.size,"#6e785f")
                    gray.alpha_composite(small)
                    sq.paste(gray.convert("L").convert("RGBA"),(16,120))
                    out_img.paste(sq.convert("RGB"),(9+sum(w[:4]),row+18))
                crop=(0,0,284,238)
            cell=Image.new("RGBA",(w[j]-5,238),"#6e785f")
            cell.alpha_composite(im.crop(crop),(0,0))
            out_img.paste(cell.convert("RGB"),(x,row+18))
    out_img.save(out,optimize=True)


if __name__=="__main__":
    p=argparse.ArgumentParser()
    p.add_argument("frames",type=Path)
    p.add_argument("--out",type=Path,required=True)
    p.add_argument("--roles",default="swordsman,spearman,pikeman,rondashier,militia")
    p.add_argument("--sheet-only",action="store_true")
    p.add_argument("--no-sheet",action="store_true")
    p.add_argument("--action",default="idle")
    p.add_argument("--col",type=int,default=0)
    a=p.parse_args()
    a.out.mkdir(parents=True,exist_ok=True)
    roles=a.roles.split(",")
    if not a.no_sheet:
        sheet(Path(__file__).parent/"refs",a.frames,a.out/(a.action+"-review.png"),roles,a.action,a.col)
    if not a.sheet_only:
        all_checks=[]
        for role in roles:
            all_checks+=pack(a.frames/role,a.out,role)
        with open(a.out/"coverage.csv","w",newline="") as f:
            w=csv.writer(f)
            w.writerow(("role","view","masked_cloth_fraction","atlas_frames","variant_frames"))
            w.writerows(all_checks)
