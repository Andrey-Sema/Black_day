"""Actual packed role review: all motion cells, plus contact/idle close and game scale."""
import argparse,sys,json
from pathlib import Path
from PIL import Image,ImageDraw
P=Path(__file__).resolve().parent
sys.path.insert(0,str(P.parent))
from atlas_review import get_atlas,frame_positions,POSES
from review_specialists_exact import scene,label

def inspect(root,out,role):
    dst=Image.new("RGBA",(1105,690),"#252921")
    d=ImageDraw.Draw(dst)
    label(d,(12,8),f"{role.upper()} / EXACT SARVEN UNION / 1.0× + 0.49×",19)
    for i,v in enumerate(("front","side","back")):
        data=get_atlas(root,role,v)+get_atlas(root,role,v,1)
        for j,s in enumerate(("idle","ready","attack","attack2","hit","climb")):
            if s=="climb" and v=="side": continue
            x=j*184;y=48+i*211
            d.rectangle((x+1,y+19,x+180,y+161),fill="#6e785f" if j%2==0 else "#686763")
            m=scene(data,v,s)
            dst.alpha_composite(m.crop((0,0,180,144)),(x+1,y+19))
            d.rectangle((x+3,y+163,x+97,y+210),fill="#6e785f")
            low=scene(data,v,s,.49)
            dst.alpha_composite(low.crop((0,11,94,71)),(x+3,y+151))
            label(d,(x+3,y+1),f"{v}/{s}",12)
        # Cropped 1x review every actual frame; no clipping of atlas itself
        # is implied by shortening background in the visual review sheet.
        strip=Image.new("RGBA",(786,845),"#252921")
        a,m,aa,am=data
        for n,st in enumerate((*POSES[v],"attack2")):
            for k in range(6):
                x=48+123*k;y=n*104+9
                cell=frame_positions(aa if st=="attack2" else a,am if st=="attack2" else m,
                                     k,0 if st=="attack2" else n,1)
                strip.alpha_composite(cell.crop((13,20,134,124)),(x,y))
        strip.convert("RGB").save(out/f"{role}-{v}-allframes.png",compress_level=7)
    dst.convert("RGB").save(out/f"{role}-exact-actions.png",compress_level=7)

if __name__=="__main__":
    a=argparse.ArgumentParser();a.add_argument("pack",type=Path);a.add_argument("out",type=Path);a.add_argument("role")
    q=a.parse_args(); inspect(q.pack,q.out,q.role)
