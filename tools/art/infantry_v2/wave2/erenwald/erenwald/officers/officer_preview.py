"""Compose render-stage (not in-game) close and actual 0.49× lineups."""
import argparse
from pathlib import Path
from PIL import Image,ImageDraw
import sys

HERE=Path(__file__).resolve().parent
sys.path.insert(0,str(HERE.parent))
from pack_erenwald import rgba_pair
from motion_erenwald import team_colored
ROLES=("swordmaster","drill_captain","war_captain")
VIEWS=("front","side","back")
MARKERS=(("idle",0,False),("ready",0,False),("attack",0,False),
         ("attack",0,True),("walk",2,False),("hit",0,False),("climb",2,False))


def view_tile(frame,mask,w,h,scale,gray=False,dye=True):
    im=team_colored(frame,mask) if dye else frame
    im=im.resize((round(192*scale),round(144*scale)), Image.Resampling.LANCZOS)
    cell=Image.new("RGBA",(w,h),"#6e785f")
    if gray:
        a=im.getchannel("A")
        im=im.convert("L").convert("RGBA")
        im.putalpha(a)
        cell=Image.new("RGBA",(w,h),"#737373")
    cell.alpha_composite(im,(round(w*(.54 if scale>=1 else .44)-64*scale),round(h*(.93 if scale>=1 else .87)-121*scale)))
    return cell.convert("RGB")


def contact(src,dest,roles):
    w,h=352,350
    big=Image.new("RGB",(len(VIEWS)*w+3*112+6,len(roles)*(h+24)+4),"#22271e")
    d=ImageDraw.Draw(big)
    for yi,role in enumerate(roles):
        y=yi*(h+24)+4
        for xi,view in enumerate(VIEWS):
            fr,ma=rgba_pair(src/role,view,"idle",0)
            x=xi*w+3
            d.text((x+3,y+5),role+" / "+view,fill="#faf1d8")
            big.paste(view_tile(fr,ma,w-2,h,3),(x,y+20))
            x=3*w+xi*112+3
            big.paste(view_tile(fr,ma,110,120,.49,True),(x,y+81))
            big.paste(view_tile(fr,ma,110,120,.49),(x,y+204))
            d.text((x+3,y+65),view+" .49 gray",fill="#faf1d8")
    big.save(dest/"officers-close-and-far.png",optimize=True)


def motion(src,dest,role,view,scale):
    w,h=(352,350) if scale==3 else (110,92)
    actions=MARKERS[:-1] if view=="side" else MARKERS
    total=Image.new("RGB",(w*len(actions)+6,h+44),"#22271e")
    d=ImageDraw.Draw(total)
    d.text((5,3),f"{role} · {view} · {scale:g}× · team dyed / render-stage",fill="#faf1d8")
    for xi,(act,i,alt) in enumerate(actions):
        fr,ma=rgba_pair(src/role,view,act,i,alt)
        x=xi*w+3
        d.text((x+3,22),"attack II" if alt else act,fill="#faf1d8")
        total.paste(view_tile(fr,ma,w-2,h,scale),(x,42))
    total.save(dest/f"{role}-{view}-{scale:g}x.png",optimize=True)


if __name__=="__main__":
    p=argparse.ArgumentParser()
    p.add_argument("frames",type=Path)
    p.add_argument("--out",type=Path,required=True)
    p.add_argument("--roles",default=",".join(ROLES))
    p.add_argument("--idle",action="store_true")
    a=p.parse_args()
    a.out.mkdir(parents=True,exist_ok=True)
    roles=a.roles.split(",")
    contact(a.frames,a.out,roles)
    if not a.idle:
        for r in roles:
            for v in VIEWS:
                for scale in (3,.49):
                    motion(a.frames,a.out,r,v,scale)
