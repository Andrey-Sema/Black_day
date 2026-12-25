"""Team-tinted, baseline and grayscale views at inspection and game scales."""
from pathlib import Path
import sys
from PIL import Image, ImageDraw, ImageFont, ImageOps
import numpy as np

DARK="#25271f"; STONE="#646364"; FIELD="#6e785f"; INK="#ece1c7"
UNITS=("militia","swordsman","spearman","pikeman","rondashier")
VIEWS=("front","side","back")
CAPTION=("MILITIA","SWORDSMAN","SPEARMAN","PIKEMAN","RONDASHIER")
ROWS=("idle","ready","attack","climb","hit")
FONT="/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf"


def label(dr,xy,title,size=14):
    dr.text(xy,title,fill=INK,font=ImageFont.truetype(FONT,size))


def colorize(image,mask):
    raw=np.asarray(image); weights=np.asarray(mask)
    px=raw[...,:3].astype(np.float64)
    luma=(.3*px[...,0]+.6*px[...,1]+.1*px[...,2])[...,None]/255.
    shade=np.minimum(1.,1.5*luma)
    value=np.maximum(.18,.82+(luma-.56)*1.6)
    cloth,trim=(150,59,62),(185,146,88)
    wr=.88*weights[...,0,None]/255.
    wg=weights[...,1,None]/255.
    dye=np.asarray(cloth)*np.minimum(value,1)+np.array([255,247.35,229.5])*np.maximum(0,value-1)*.45
    base=px*(1-wr)+dye*wr
    out=np.empty_like(raw)
    out[...,:3]=np.clip(np.rint(base*(1-wg)+np.asarray(trim)*shade*wg),0,255).astype("uint8")
    out[...,3]=raw[...,3]
    out[raw[...,3]==0]=0
    return Image.fromarray(out)


def sprite(base,role,view,state="idle",col=0,alt=0):
    p=base/role/f"{view}_{state}_{col}_{alt}.png"
    m=p.with_name(p.stem+"_mask.png")
    if not (p.exists() and m.exists()):
        return None
    im=Image.open(p).convert("RGBA")
    return colorize(im,Image.open(m).convert("RGBA"))


def rescale(im,sc):
    return im.resize((round(192*sc),round(144*sc)),Image.Resampling.LANCZOS)


def lineup(base,out):
    sh=Image.new("RGBA",(1132,1216),DARK)
    d=ImageDraw.Draw(sh)
    label(d,(22,17),"SARVEN UNION  /  CLOSE ZOOM + GAME SCALE",24)
    for i,v in enumerate(VIEWS):
        label(d,(184+i*214,67),v.upper(),13)
    for j,v in enumerate(VIEWS):
        label(d,(828+j*93,67),v.upper(),11)
    for i,(role,title) in enumerate(zip(UNITS,CAPTION)):
        y=99+i*220
        label(d,(19,y+12),title,13)
        for j,v in enumerate(VIEWS):
            im=sprite(base,role,v)
            if im is None:
                continue
            x=180+j*213
            d.rectangle((x,y,x+201,y+205),fill=FIELD)
            framed=rescale(im,1.44).crop((5,0,205,206))
            sh.alpha_composite(framed,(x,y))
            x=821+j*93
            d.rectangle((x,y+22,x+85,y+101),fill=FIELD)
            sh.alpha_composite(rescale(im,.49).crop((3,0,88,71)),(x,y+24))
            d.rectangle((x,y+121,x+85,y+200),fill=STONE)
            gray=ImageOps.grayscale(im)
            g=Image.merge("RGBA",(gray,gray,gray,im.getchannel("A")))
            sh.alpha_composite(rescale(g,.49).crop((3,0,88,71)),(x,y+123))
    sh.convert("RGB").save(out,compress_level=8)


def actions(base,role,out):
    sh=Image.new("RGBA",(1064,663),DARK); d=ImageDraw.Draw(sh)
    label(d,(24,15),role.upper()+" / KEY POSES AT CLOSE ZOOM",22)
    for j,state in enumerate(ROWS):
        label(d,(115+187*j,54),state.upper(),13)
    for i,v in enumerate(VIEWS):
        y=82+i*186
        label(d,(18,y+45),v.upper(),12)
        for j,state in enumerate(ROWS):
            im=sprite(base,role,v,state)
            if im is None:
                continue
            x=104+187*j
            d.rectangle((x,y,x+175,y+176),fill=FIELD if i%2==0 else STONE)
            framed=rescale(im,1.225).crop((5,0,181,176))
            sh.alpha_composite(framed,(x,y))
    sh.convert("RGB").save(out,compress_level=8)


if __name__=="__main__":
    p=Path(__file__).resolve().parent
    base=Path(sys.argv[1]) if len(sys.argv)>1 else p/"out"
    dest=p/"preview";dest.mkdir(exist_ok=True)
    lineup(base,dest/"union-lineup.png")
    for role in UNITS:
        if (base/role).exists():actions(base,role,dest/f"{role}-poses.png")
