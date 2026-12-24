"""Silent evidence clips using the packaged frames and battle row timings."""
from pathlib import Path
import argparse
import numpy as np
from PIL import Image, ImageDraw

from pack_erenwald import rgba_pair, SIZE

ROLES = ("swordsman","spearman","pikeman","rondashier","militia")
VIEWS = ("front","side","back")


def team_colored(im,mask):
    arr=np.asarray(im).copy()
    rgb=arr[...,0:3].astype(np.float32)/255.
    luma=rgb@[.3,.6,.1]
    x=np.asarray(mask)[...,0:2].astype(np.float32)/255.
    v=np.maximum(.18,.82+(luma-.56)*1.6)
    shade=np.minimum(1.,luma*1.5)
    cloth=np.array([.259,.396,.698])
    trim=np.array([.913,.882,.776])
    r=.88*x[...,0]
    g=x[...,1]
    lin=rgb*(1-r[...,None])+cloth*v[...,None]*r[...,None]
    out=lin*(1-g[...,None])+trim*shade[...,None]*g[...,None]
    arr[...,0:3]=np.rint(np.clip(out,0,1)*255).astype(np.uint8)
    return Image.fromarray(arr)


def clip(folders,dest,act,size=1):
    views=VIEWS if act!="climb" else ("front","back")
    W=166*len(views);H=158*len(folders)+26
    rgb=[]
    rows=list(folders)
    for i in range(6):
        sheet=Image.new("RGB",(W,H),"#252923")
        d=ImageDraw.Draw(sheet)
        for j,v in enumerate(views):
            d.text((166*j+30,8),v,fill="#f5e7c8")
        for k,root in enumerate(rows):
            for j,v in enumerate(views):
                c,m=rgba_pair(root,v,act,i)
                body=team_colored(c,m)
                if size!=1:
                    body=body.resize((round(SIZE[0]*size),round(SIZE[1]*size)),Image.Resampling.LANCZOS)
                cell=Image.new("RGBA",(162,142),"#6e785f" if k%2==0 else "#777267")
                xy=(-4,0) if size==1 else (35,30)
                cell.alpha_composite(body,xy)
                sheet.paste(cell.convert("RGB"),(j*166,24+k*158))
            d.text((8,168+k*158),root.name,fill="#f5e7c8")
        rgb.append(sheet)
    timing=[100]*6 if act in ("walk","climb") else [80,80,80,80,90,90]
    rgb[0].save(dest,save_all=True,append_images=rgb[1:],duration=timing,loop=0,optimize=True,disposal=2)


if __name__=="__main__":
    p=argparse.ArgumentParser()
    p.add_argument("frames",type=Path)
    p.add_argument("--out",type=Path,required=True)
    p.add_argument("--roles",default=",".join(ROLES))
    a=p.parse_args()
    a.out.mkdir(parents=True,exist_ok=True)
    for act in ("walk","attack","hit","climb"):
        for size in (1,.49):
            clip([a.frames/r for r in a.roles.split(",")],
                 a.out/(act+("-game-049" if size<1 else "-full")+".gif"),act,size)
