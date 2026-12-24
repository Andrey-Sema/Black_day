"""Make 3× arm-count QA panels around fixed pivots, using packed final atlas."""
import argparse
from pathlib import Path
from PIL import Image,ImageDraw
from atlas_review import get_atlas,frame_positions,POSES
from review_union import label

def run(p,out,id):
    out.mkdir(parents=True,exist_ok=True)
    for view in ("front","side","back"):
        atlas,mask=get_atlas(p,id,view)
        alt,amask=get_atlas(p,id,view,1)
        for part,rows in enumerate((("idle","walk","ready","attack"),
              ("attack2","hit","death" if view=="side" else "climb"))):
            sh=Image.new("RGBA",(1599,1356), "#282923")
            d=ImageDraw.Draw(sh)
            label(d,(20,12),f"{id.upper()} / {view.upper()} / COMPLETE 3× MOTION CHECK {part+1}",21)
            for i,st in enumerate(rows):
                y=48+i*320
                label(d,(3,y+4),st,12)
                alternate=st=="attack2"; idx=0 if alternate else POSES[view].index(st)
                for c in range(6):
                    im=frame_positions(alt if alternate else atlas,amask if alternate else mask,c,idx,3)
                    x=53+c*256
                    d.rectangle((x,y,x+251,y+318),fill="#6e785f" if i%2==0 else "#656464")
                    sh.alpha_composite(im.crop((62,51,314,370)),(x,y))
            sh.convert("RGB").save(out/f"{id}-{view}-motion-{part+1}.png",compress_level=6)

if __name__=="__main__":
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("asset_dir",type=Path)
    p.add_argument("out_dir",type=Path)
    p.add_argument("id")
    a=p.parse_args()
    run(a.asset_dir,a.out_dir,a.id)
