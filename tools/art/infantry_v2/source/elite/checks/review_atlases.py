"""Generate old/new boards plus motion strips from already packed output."""
import argparse
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

IMG_PX=(192,144)
ROLES=("halberdier","greatsword")
FACTIONS=("erenwald","sarven")
VIEWS=("front","side","back")
ROWS={"front":(0,1,2,3,5,6),"back":(0,1,2,3,5,6),"side":(0,1,2,3,5,6)}
BEATS=(100,100,50,100,100,50)
INK="#e5e5c9"
RULE="#858b72"
BG="#6e785f"
STONE="#8c8375"
DARK="#2b3028"
CAPTIONS=("Стойка","Шаг","Готовность","Удар","Подъём","Попадание")


def font(sz):
    return ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf",sz)


def paths(base,f,r,v):
    stem=f"unit_{r}" if v=="side" else f"unit_{r}_{v}"
    return (base/"factions"/f/(stem+s+".png") for s in ("_atlas","_mask"))


def colorized(art, mask, team):
    import numpy as np
    body=np.array(art.convert("RGBA"),dtype=np.float32)/255
    wet=np.array(mask.convert("RGBA"),dtype=np.float32)/255
    color=np.array((.22,.39,.66) if team=="erenwald" else (.66,.21,.15),dtype=np.float32)
    trim=np.array((.74,.60,.34) if team=="erenwald" else (.84,.61,.26),dtype=np.float32)
    l=(body[...,:3]@np.array([.3,.6,.1],dtype=np.float32))[...,None]
    shade=np.maximum(.82+(l-.56)*1.6,.18)
    dyed=color*np.minimum(shade,1)+np.array([1,.97,.9])*np.maximum(shade-1,0)*.45
    rgb=body[...,:3]*(1-.88*wet[...,0:1])+dyed*.88*wet[...,0:1]
    body[...,:3]=rgb*(1-wet[...,1:2])+trim*np.minimum(l*1.5,1)*wet[...,1:2]
    return Image.fromarray(np.uint8(np.clip(body*255+.5,0,255)),"RGBA")


def frame(im, row, col):
    x,y=col*192,row*144
    return im.crop((x,y,x+192,y+144))


def clean_crop(im,rect=(17,6,137,138),sz=2):
    im=im.crop(rect)
    return im.resize((round(im.width*sz),round(im.height*sz)),Image.Resampling.LANCZOS)


def main():
    p=argparse.ArgumentParser()
    p.add_argument("packed",type=Path)
    p.add_argument("--out",type=Path,required=True)
    p.add_argument("--root-refs",type=Path,default=Path(__file__).resolve().parents[1]/"refs")
    a=p.parse_args()
    a.out.mkdir(parents=True,exist_ok=True)
    images={}
    for f in FACTIONS:
        for role in ROLES:
            for v in VIEWS:
                art, mask=(Image.open(x) for x in paths(a.packed,f,role,v))
                images[f,role,v]=colorized(art,mask,f)
    sheet=Image.new("RGB",(1490,1844),DARK)
    d=ImageDraw.Draw(sheet)
    d.text((33,26),"BLACK DAY · ПЕХОТА · ПРИЁМКА КАДРОВ",font=font(33),fill=INK)
    d.text((38,73),"Атласы Blender, раскраска приближена к шейдеру. Не захват из игры.",font=font(19),fill=INK)
    for i,(r,f) in enumerate([(r,f) for r in ROLES for f in FACTIONS]):
        y=126+i*416
        d.rounded_rectangle((28,y,1466,y+393),14,fill=BG if i%2==0 else STONE)
        d.text((43,y+14),f"{f.upper()} / {r.upper()}",font=font(22),fill=INK)
        previous=Image.open(a.root_refs/(r+"-atlas.png")).convert("RGBA")
        old=clean_crop(frame(previous,0,0),(13,5,122,136),2)
        sheet.paste(old,(40,y+47),old)
        d.text((79,y+320),"СТАРЫЙ БОК",font=font(15),fill=INK)
        for j,v in enumerate(VIEWS):
            atlas=images[f,r,v]
            im=clean_crop(frame(atlas,0,0),(13,5,122,136),2)
            sheet.paste(im,(289+250*j,y+47),im)
            small=clean_crop(frame(atlas,0,0),(13,5,122,136),.49)
            sheet.paste(small,(365+250*j,y+307),small)
            d.text((365+250*j,y+368),v.upper(),font=font(15),fill=INK)
        for j,rr in enumerate((3,5,6)):
            atlas=images[f,r,"front"]
            im=clean_crop(frame(atlas,rr,0),(26,6,113,138),.81)
            sheet.paste(im,(1182+82*j,y+102),im)
            d.text((1180+82*j,y+211),CAPTIONS[(3,4,5)[j]],font=font(13),fill=INK)
    sheet.save(a.out/"elite-atlas-review.png")
    for pose,row in (("walk",1),("attack",3),("climb",5),("hit",6)):
        clip=[]
        for c in range(6):
            board=Image.new("RGB",(1420,864),DARK)
            d=ImageDraw.Draw(board)
            d.text((36,21),f"BLACK DAY | {pose.upper()} / {c+1}",font=font(29),fill=INK)
            for i,(f,r) in enumerate([(f,r) for r in ROLES for f in FACTIONS]):
                x=23+i*350
                d.rounded_rectangle((x,77,x+340,835),11,fill=BG if i%2==0 else STONE)
                d.text((x+11,91),f"{f} / {r}",font=font(15),fill=INK)
                for j,v in enumerate(VIEWS):
                    if pose=="climb" and v=="side":
                        continue
                    rr=(5 if pose=="hit" else row) if v=="side" else row
                    sp=frame(images[f,r,v],rr,c)
                    large=clean_crop(sp,(11,8,140,135),1.76)
                    board.paste(large,(x+38,124+j*232),large)
                    small=sp.resize((94,71),Image.Resampling.LANCZOS)
                    board.paste(small,(x+238,152+j*232),small)
                    d.text((x+275,217+j*232),v,font=font(14),fill=INK)
            clip.append(board)
        clip[0].save(a.out/f"elite-{pose}.gif",save_all=True,append_images=clip[1:],duration=BEATS,loop=0,
                     disposal=2,optimize=False)


if __name__ == "__main__":
    main()
