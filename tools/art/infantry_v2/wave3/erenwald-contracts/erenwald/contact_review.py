"""Prepare all six frame columns for explicit near/far visual review."""
from pathlib import Path
import argparse
from PIL import Image,ImageDraw
from motion_erenwald import team_colored
from pack_erenwald import rgba_pair,SIZE


def review(root,dest,view,size):
    rows=["idle","walk","ready","attack","attack2","reload","hit","death" if view=="side" else "climb"]
    x0,y0=74,24
    cell_w,cell_h=(118,80) if size<1 else (194,146)
    out=Image.new("RGB",(x0+cell_w*6,y0+cell_h*len(rows)),"#262924")
    d=ImageDraw.Draw(out)
    d.text((5,5),f"{root.name} | {view} | {size:g} ×",fill="#f3e8d1")
    for i,a in enumerate(rows):
        y=y0+i*cell_h
        d.text((4,y+5),a,fill="#f3e8d1")
        for col in range(6):
            frame,mask=rgba_pair(root,view,"attack" if a=="attack2" else a,col,a=="attack2")
            b=team_colored(frame,mask)
            s=(round(SIZE[0]*size),round(SIZE[1]*size))
            b=b.resize(s,Image.Resampling.LANCZOS)
            bg=Image.new("RGBA",(cell_w-2,cell_h-2),"#6e785f")
            bg.alpha_composite(b,((cell_w-s[0])//2,(cell_h-s[1])//2))
            x=x0+col*cell_w
            out.paste(bg.convert("RGB"),(x,y))
    out.save(dest,optimize=True)


if __name__=="__main__":
    cli=argparse.ArgumentParser()
    cli.add_argument("root",type=Path)
    cli.add_argument("--out",type=Path,required=True)
    a=cli.parse_args(); a.out.mkdir(parents=True,exist_ok=True)
    for v in ("front","side","back"):
        for size in (1,.49):
            review(a.root,a.out/(v+"-"+str(size)+"-poses.png"),v,size)
