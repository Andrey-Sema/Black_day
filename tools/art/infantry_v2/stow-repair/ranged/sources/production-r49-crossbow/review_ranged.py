"""Review plot and motion proof at game scale plus 3× anatomy closeups."""
from __future__ import annotations
import argparse
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont, ImageOps
from pack_ranged import png, tint, TEAM, NAMES, VROWS, SROWS
GREEN="#6e785f"
STONE="#918a75"
DARK="#211f1a"
INK="#e7dfc9"
COLS=("side","front","back")


def crop(im, size):
    ratio=im.width/192.
    im=im.crop(tuple(round(x*ratio) for x in (19,11,130,135)))
    return im.resize(size,Image.Resampling.LANCZOS)


def text(draw,at,s,font,size=16):
    draw.text(at,s,fill=INK,font=ImageFont.truetype(font,size))


def roster_sheet(source,out,font):
    w,h=1408,664
    b=Image.new("RGB",(w,h),DARK)
    f=ImageDraw.Draw(b)
    text(f,(16,10),"BLACK DAY  /  RANGED INFANTRY V2",font,26)
    text(f,(16,49),"Blender preview · production camera · faction dye and monochrome",font,14)
    for i,kind in enumerate(NAMES):
        y=80+192*i
        text(f,(16,y+8),kind.upper(),font,18)
        for j,fac in enumerate(TEAM):
            x=158+622*j
            text(f,(x+7,y+9),fac.upper(),font,16)
            for q,v in enumerate(COLS):
                a=x+205*q
                f.rectangle((a,y+34,a+200,y+181),fill=GREEN if q==0 else STONE)
                folder=source/f"{fac}_{kind}"/v
                m=png(folder/"idle_0_mask.png")
                unit=tint(png(folder/"idle_0.png"),m,fac)
                hero=crop(unit,(101,112))
                ready=unit.resize((94,71),Image.Resampling.LANCZOS)
                gray=ImageOps.grayscale(ready)
                ghost=Image.merge("RGBA",(gray,gray,gray,ready.getchannel("A")))
                b.paste(hero,(a+2,y+40),hero)
                b.paste(ready,(a+90,y+30),ready)
                b.paste(ghost,(a+90,y+92),ghost)
                text(f,(a+14,y+157),v,font,13)
    b.save(out,optimize=True)


def loop_frames(folder,kind,actions,font):
    # Proof montage, not a recording of Godot. Exact event-frame order out of atlas.
    roster=tuple(TEAM)
    # Always expect both sides in a final review. Load the twelve exported atlases once.
    imgs={}
    for f in roster:
        for v in COLS:
            pre=folder/f/f"unit_{kind}" if v=="side" else folder/f/f"unit_{kind}_{v}"
            imgs[(f,v)]=(
                png(pre.with_name(pre.name+"_atlas.png")),
                png(pre.with_name(pre.name+"_mask.png")))
    seq=[]
    for a in actions:
        for c in range(6):
            canvas=Image.new("RGB",(998,420),GREEN)
            d=ImageDraw.Draw(canvas)
            d.rectangle((0,0,998,60),fill=DARK)
            text(d,(12,8),f"{kind.upper()} / {a.upper()} · FRAME {c}",font,22)
            text(d,(476,11),"Render proof · 2× crop + 0.49× full sprite",font)
            for j,f in enumerate(roster):
                y=62+176*j
                text(d,(11,y+4),f.upper(),font,14)
                for i,v in enumerate(COLS):
                    x=126+287*i
                    row=(SROWS if v=="side" else VROWS).index("walk" if a=="climb" and v=="side" else a)
                    rect=(192*c,144*row,192*(c+1),144*(row+1))
                    body,mask=imgs[(f,v)]
                    unit=tint(body.crop(rect),mask.crop(rect),f)
                    big=crop(unit,(145,159))
                    tile=unit.resize((94,71),Image.Resampling.LANCZOS)
                    canvas.paste(big,(x,y+11),big)
                    canvas.paste(tile,(x+146,y+53),tile)
                    text(d,(x+194,y+124),v,font,13)
            seq.append(canvas)
    return seq


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("source",type=Path)
    p.add_argument("out",type=Path)
    p.add_argument("--sheet",action="store_true")
    p.add_argument("--kind",choices=NAMES)
    p.add_argument("--font",default="/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf")
    args=p.parse_args()
    args.out.mkdir(parents=True,exist_ok=True)
    if args.sheet:
        roster_sheet(args.source,args.out/"ranged_lineup.png",args.font)
        return
    for k in ([args.kind] if args.kind else NAMES):
        seq=loop_frames(args.source/"factions",k,("walk","ready","attack","reload","hit","climb"),args.font)
        seq[0].save(args.out/f"{k}_actions.gif",save_all=True,append_images=seq[1:],duration=100,
                    loop=0,optimize=False,disposal=2)


if __name__=="__main__":
    main()
