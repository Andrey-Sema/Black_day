"""Compare both faction versions from the actual packed colors and masks."""
from pathlib import Path
from argparse import ArgumentParser

from PIL import Image,ImageDraw,ImageFont

from review_atlases import paths, colorized, frame, BEATS
from review_single import put

FACTIONS=("erenwald","sarven")
VIEWS=("side","front","back")
INK="#eee9d1"
DARK="#222820"
GRASS="#6e785f"
STONE="#817b71"
RU={"side":"БОК","front":"АНФАС","back":"СПИНА"}

def font(sz):
    return ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf",sz)

def make(base,role,out):
    images={}
    for f in FACTIONS:
        for v in VIEWS:
            art,mask=(Image.open(x) for x in paths(base,f,role,v))
            images[f,v]=colorized(art,mask,f)
    board=Image.new("RGB",(1910,999),DARK)
    d=ImageDraw.Draw(board)
    title={"halberdier":"АЛЕБАРДЩИК","greatsword":"ДВУРУЧНИК"}.get(role,role.upper())
    d.text((46,25),f"BLACK DAY  /  {title}  /  ЭРЕНВАЛЬД И УНИЯ",font=font(39),fill=INK)
    d.text((50,87),"Один скелет и свет, разный крой и вооружение. Слева и справа: реальный атлас, не кадр игры.",
           font=font(20),fill=INK)
    for ix,v in enumerate(VIEWS):
        x=26+628*ix
        d.rounded_rectangle((x,136,x+605,932),15,fill=GRASS if ix%2==0 else STONE)
        d.text((x+24,152),f"{RU[v]}  /  3×",font=font(19),fill=INK)
        for j,f in enumerate(FACTIONS):
            ix0=x+157+j*297
            d.text((ix0-80,187),("ЭРЕНВАЛЬД","САРВЕНСКАЯ УНИЯ")[j],font=font(17),fill=INK)
            put(board,frame(images[f,v],0,0),ix0,231,3)
            d.text((ix0-60,635),"0,49×  /  ЦВЕТ",font=font(14),fill=INK)
            put(board,frame(images[f,v],0,0),ix0,657,.49)
            d.text((ix0-60,733),"0,49×  /  Ч/Б",font=font(14),fill=INK)
            put(board,frame(images[f,v],0,0),ix0,754,.49,True)
            put(board,frame(images[f,v],3,0),ix0-49,855,.49)
            put(board,frame(images[f,v],5 if v=="side" else 6,0),ix0+49,855,.49)
    d.text((48,957),"Внизу: удар слева, попадание справа. Оружие визуально отделено от кисти и закреплено на спине при подъёме.",
           font=font(17),fill=INK)
    out.mkdir(parents=True,exist_ok=True)
    board.save(out/f"{role}-paired.png")
    for pose in ("walk","attack","climb","hit"):
        frames=[]
        for c in range(6):
            canv=Image.new("RGB",(1170,650),DARK)
            dx=ImageDraw.Draw(canv)
            dx.text((31,16),f"BLACK DAY / {title} / {pose.upper()} / {c+1}",font=font(24),fill=INK)
            for j,f in enumerate(FACTIONS):
                for k,v in enumerate(VIEWS):
                    x=16+575*j+188*k
                    dx.rounded_rectangle((x,68,x+179,631),9,fill=GRASS if j==0 else STONE)
                    dx.text((x+13,91),f"{'E' if j==0 else 'S'} · {RU[v]}",font=font(14),fill=INK)
                    if pose=="climb" and v=="side":
                        continue
                    row={"walk":1,"attack":3,"climb":5,"hit":5 if v=="side" else 6}[pose]
                    p=frame(images[f,v],row,c)
                    put(canv,p,x+89,169,1.52)
                    put(canv,p,x+89,429,.49)
                    put(canv,p,x+89,514,.49,True)
            frames.append(canv)
        frames[0].save(out/f"{role}-{pose}.gif",save_all=True,append_images=frames[1:],
                       duration=BEATS,loop=0,disposal=2,optimize=False)

if __name__=="__main__":
    p=ArgumentParser()
    p.add_argument("packed",type=Path)
    p.add_argument("role")
    p.add_argument("--out",type=Path,required=True)
    a=p.parse_args();make(a.packed,a.role,a.out)
