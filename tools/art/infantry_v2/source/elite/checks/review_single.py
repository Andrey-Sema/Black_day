"""Calibrated 0.49x and 3x before/after board for one accepted-for-testing atlas."""
from argparse import ArgumentParser
from pathlib import Path

from PIL import Image,ImageDraw,ImageFont,ImageOps

from review_atlases import colorized, frame, paths

INK="#eee9d1"
BG="#6e785f"
UNDER="#53604e"
STONE="#8b8273"
DARK="#252b24"


def font(size, bold=False):
    return ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans"+("-Bold" if bold else "")+".ttf",size)


def put(scene,im,x,y,size,gray=False):
    rect=(14,10,132,136)
    tile=im.crop(rect).resize((round((rect[2]-rect[0])*size),round((rect[3]-rect[1])*size)),
                              Image.Resampling.LANCZOS)
    if gray:
        a=tile.getchannel("A")
        tile=ImageOps.grayscale(tile).convert("RGBA")
        tile.putalpha(a)
    scene.paste(tile,(round(x-tile.width/2),y),tile)


def make(root,refs,f,r,out):
    atlases={}
    for view in ("front","side","back"):
        im,m=(Image.open(x) for x in paths(root,f,r,view))
        atlases[view]=colorized(im,m,f)
    initial=colorized(Image.open(refs/f"{r}-atlas.png"),Image.open(refs/f"{r}-mask.png"),f)
    board=Image.new("RGB",(1660,1508),DARK)
    d=ImageDraw.Draw(board)
    title={"halberdier":"АЛЕБАРДЩИК","greatsword":"ДВУРУЧНИК"}.get(r,r.upper())
    d.text((44,28),f"BLACK DAY / {title}",font=font(40,True),fill=INK)
    d.text((48,87),f"{f.upper()} · текущая и новая графика · просмотр атласов Blender",font=font(22),fill=INK)
    for i,(view,atlas) in enumerate([("был: вид сбоку",initial)]+[(v,atlases[v]) for v in ("side","front","back")]):
        x=47+395*i
        d.rounded_rectangle((x,140,x+375,681),radius=14,fill=BG)
        d.text((x+20,155),view.upper(),font=font(19,True),fill=INK)
        put(board,frame(atlas,0,0),x+187,186,3)
        d.line((x+14,574,x+360,574),fill=INK)
        put(board,frame(atlas,0,0),x+97,599,.49)
        put(board,frame(atlas,0,0),x+274,599,.49,True)
        d.text((x+23,593),"0,49×",font=font(15),fill=INK)
        d.text((x+213,593),"ч/б",font=font(15),fill=INK)
    d.text((48,713),"ПОЗЫ  /  НОВЫЙ СПРАЙТ РЯДОМ С КАМНЕМ И ТРАВОЙ",font=font(27,True),fill=INK)
    pose=(("ПЕРВЫЙ УДАР",3),("ПОДЪЁМ",5),("ПОПАДАНИЕ",6))
    for i,(label,row) in enumerate(pose):
        y=784+220*i
        d.rounded_rectangle((45,y,1619,y+202),radius=12,fill=STONE if i%2==0 else UNDER)
        d.text((65,y+19),label,font=font(20,True),fill=INK)
        for k,(v,sub) in enumerate((("front","анфас"),("back","спина"))):
            atlas=atlases[v]
            for j,col in enumerate((0,2,5)):
                p=frame(atlas,row,col)
                put(board,p,475+(k*3+j)*191,y+18,1.34)
                d.text((446+(k*3+j)*191,y+179),f"{sub} · {col+1}",font=font(13),fill=INK)
    d.text((47,1469),"Сопоставимый размер кадра и опора. Это технический лист, не игровой захват.",font=font(18),fill=INK)
    board.save(out)


if __name__=="__main__":
    p=ArgumentParser()
    p.add_argument("packed",type=Path)
    p.add_argument("refs",type=Path)
    p.add_argument("faction")
    p.add_argument("role")
    p.add_argument("--out",required=True,type=Path)
    a=p.parse_args()
    make(a.packed,a.refs,a.faction,a.role,a.out)
