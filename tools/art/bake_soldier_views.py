"""Bake directional infantry in registered waves from painted articulated parts.

Python with Pillow and NumPy. Use --check for a read-only deterministic rebake.
Stage-one approvals, legacy atlases, shaders and game rules are never overwritten.
"""


import argparse
import io
import re
import hashlib
from functools import lru_cache
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

import build_army as rig
from soldier_views_wave_catalog import WAVES, READY, RANGED, render_unit, side_prefix, comparison_sheet, action_gif
ROOT = Path(__file__).resolve().parents[2]
VIEWS = ROOT / "assets/art/units/painted/views"
DOCS = ROOT / "docs/art/soldier_views"
UNITS = ("swordsman", "archer", "pikeman")
SIZE = (rig.WIDTH, rig.HEIGHT)
BG = "#6e785f"


def require(ok, message):
    if not ok:
        raise ValueError(message)


def rgba(path):
    with Image.open(path) as image:
        require(image.mode == "RGBA", f"Missing straight RGBA in {path}")
        return image.copy()


def flatten(image):
    return image.get_flattened_data() if hasattr(image, "get_flattened_data") else image.getdata()


def player_colors():
    text = (ROOT / "src/view/art/heraldry.gd").read_text(encoding="utf-8")
    def first(name):
        match = re.search(rf'^const {name}:.*?Color\("([0-9a-fA-F]{{6}})"\)', text, re.M)
        require(match, f"Missing default player swatch {name}")
        return bytes.fromhex(match.group(1))
    return first("CLOTH"), first("TRIM")


def colorize(body, mask, colors):
    """Neutral daylight from soldiers.gdshader; compute review PNGs off-line.

    Same float64 operation sequence and ties-to-even as the scalar shader
    reference; the appearance of every locked review sheet is part of --check.
    """
    raw=np.asarray(body); weights=np.asarray(mask)
    require(np.array_equal(raw[...,3],weights[...,3]),"Mask alpha mismatch")
    require(not np.any(weights[...,2]),"Non-zero blue in cloth mask")
    pixel=raw[...,:3].astype(np.float64)
    luma=(.3*pixel[...,0]+.6*pixel[...,1]+.1*pixel[...,2])[...,None]/255.
    shade=np.minimum(1.,1.5*luma)
    value=np.maximum(.18,.82+(luma-.56)*1.6)
    cloth,trim=map(list,colors)
    wr=.88*weights[...,0,None]/255.; wg=weights[...,1,None]/255.
    dye=np.asarray(cloth)*np.minimum(value,1)+np.array([255,247.35,229.5])*np.maximum(0,value-1)*.45
    base=pixel*(1-wr)+dye*wr
    out=np.empty_like(raw)
    out[...,:3]=np.clip(np.rint(base*(1-wg)+np.asarray(trim)*shade*wg),0,255).astype("uint8")
    out[...,3]=raw[...,3]; out[raw[...,3]==0]=0
    return Image.fromarray(out)


# Compact original grid lettering keeps sheets byte-identical without system fonts or locale.
GLYPHS = {
 "А":"0e11111f111111","Б":"1f10101e11111e","В":"1e11111e11111e","Г":"1f101010101010",
 "Д":"0e0a0a0a0a1f11","Е":"1f10101e10101f","Ж":"1515150e151515","И":"11111315191111",
 "З":"0e11010601110e","Й":"0a001113151911","К":"11121418141211","Л":"0f090909090911","М":"111b1515111111",
 "Н":"1111111f111111","О":"0e11111111110e","П":"1f111111111111","Р":"1e11111e101010",
 "С":"0f10101010100f","Т":"1f040404040404","У":"1111110f01011e","Ф":"040e1515150e04",
 "Х":"11110a040a1111","Ц":"1212121212121f","Ч":"1111110f010101","Ш":"1515151515151f",
 "Щ":"1515151515151f","Ы":"1111111d15151d","Ь":"1010101e11111e","Э":"1e01010f01011e",
 "Ю":"1619191d191916","Я":"0f11110f050911","Ё":"0a1f101e10101f",
 "B":"1e11111e11111e","L":"1010101010101f","A":"0e11111f111111","C":"0f10101010100f",
 "K":"11121418141211","D":"1e11111111111e","Y":"11110a04040404",
 "0":"0e11131519110e","1":"040c040404040e","2":"0e11010204081f","4":"02060a121f0202",
 "9":"0e11110f01020c","×":"0000110a040a11",":":"00040000040000",",":"00000000040408",
 "/":"01010204081010"," ":"00000000000000",".":"00000000000004",
}


def glyph_text(draw, pos, value, color, zoom=1, middle=False):
    x, y = pos
    if middle:
        x -= (len(value)*6 - 1)*zoom//2
    for ch in value:
        for row, bits in enumerate(bytes.fromhex(GLYPHS[ch])):
            for col in range(5):
                if bits & (1 << (4-col)):
                    xx, yy = x+col*zoom, y+row*zoom
                    draw.rectangle((xx,yy,xx+zoom-1,yy+zoom-1),fill=color)
        x += 6*zoom


# Directional infantry: side row 5 is a hit, but front/rear row 5 is the ladder.
DIRECTIONS = ("front","back")
ROW_NAMES = ("СТОЙКА","ШАГ","ГОТОВНОСТЬ","УДАР","ПЕРЕЗАРЯДКА","ПОДЪЁМ","ПОПАДАНИЕ")
UNIT_NAMES = dict(zip(UNITS,("МЕЧНИК","ЛУЧНИК","ПИКИНЁР")))
GLYPHS.update({"3":"1e01010e01011e","5":"1f10101e01011e","6":"0e10101e11110e",
               "7":"1f010204080808","8":"0e11110e11110e","–":"0000001f000000",
               "—":"0000001f000000","Ъ":"1810101e11111e","П":"1f111111111111",
               "Ь":"1010101e11111e","/":"01010204081010"})
BEATS = (100,100,50,100,100,50)  # 2, 2, 1, 2, 2, 1 ticks at 20 Hz.


def coloured_label(draw,xy,string,scale=1,middle=False,ink="#efe7cc"):
    glyph_text(draw,xy,string,ink,scale,middle)


def visible_floor_and_head(unit,body):
    # Narrow centre strip covers the actual head (not an upright blade/pike).
    # Each sole is measured independently, not the lowest decoration/weapon.
    alpha=body.getchannel("A").point(lambda a: 255 if a>=64 else 0)
    head=alpha.crop((58,30,71,68)).getbbox()
    require(head is not None,f"{unit}: missing crown")
    sections=((47,112,64,132),(65,112,81,132))
    soles=[]
    for box in sections:
        foot=alpha.crop(box).getbbox()
        require(foot is not None,f"{unit}: missing foot in {box}")
        soles.append(box[1]+foot[3]-1)
    return 30+head[1],soles


@lru_cache(None)
def own_side_crown(unit):
    # Reference the same fighter, never a fixed trial height. The narrow centre
    # strip avoids weapons and the original six-frame strip starts at x=0.
    if unit in UNITS:
        return 47 if unit=="archer" else 45
    im=rgba(str(side_prefix(unit))+"_atlas.png").crop((0,0,*SIZE))
    stripe=im.getchannel("A").point(lambda a:255 if a>=64 else 0).crop((58,2,71,105))
    box=stripe.getbbox()
    require(box is not None,unit+": no central crown in the original atlas")
    return 2+box[1]


def validate_frame(unit,view,row,col,body,mask):
    name=f"{unit}/{view}/{row}:{col}"
    require(body.mode==mask.mode=="RGBA" and body.size==mask.size==SIZE,name+": wrong frame format")
    alpha=body.getchannel("A")
    rect=alpha.getbbox()
    require(rect and rect[0]>=2 and rect[1]>=2 and rect[2]<=SIZE[0]-2 and rect[3]<=SIZE[1]-2,
            f"{name}: empty or cuts frame edge: {rect}")
    require(mask.getchannel("A").tobytes()==alpha.tobytes(),name+": alpha mismatch")
    require(mask.getchannel("B").getextrema()==(0,0),name+": unexpected blue mask")
    if row!=0:
        return
    crown,soles=visible_floor_and_head(unit,body)
    require(abs(crown-own_side_crown(unit))<=2,f"{name}: crown {crown}")
    require(soles==[121,121],f"{name}: soles at {soles}; support is (64,121)")
    r=mask.getchannel("R").tobytes()
    solid=[v for v,a in zip(r,alpha.tobytes()) if a>=128]
    weighted=sum(solid)/(len(solid)*255)
    hard=sum(v>=128 for v in solid)/len(solid)
    require(.25<=weighted<=.5 and .25<=hard<=.5,
            f"{name}: team cloth weighted={weighted:.2%}, hard={hard:.2%}")
    return crown,weighted,hard


def assemble(unit,view,colors):
    render=render_unit(unit)
    painted, rows, raw = [], [], []
    output=[Image.new("RGBA",(SIZE[0]*6,SIZE[1]*7)) for _ in range(2)]
    idle=[]
    for row in range(7):
        pieces=[]
        rehearsal=[]
        for col in range(6):
            body,mask=render(unit,view,row,col,root=ROOT)
            result=validate_frame(unit,view,row,col,body,mask)
            if row==0:
                idle.append(result)
            for atlas,cell in zip(output,(body,mask)):
                atlas.paste(cell,(col*SIZE[0],row*SIZE[1]))
            pieces.append(colorize(body,mask,colors))
            rehearsal.append((body.tobytes(),mask.tobytes()))
        if row in (1,3,5,6):
            require(len({c[0] for c in rehearsal})==6,f"{unit}/{view}/{row}: duplicate phase")
        if row==4 and unit not in RANGED:
            require(rehearsal==raw[0],f"{unit}/{view}: foot soldier reload is not idle")
        raw.append(rehearsal)
        rows.append(pieces)
    print(f"{unit}/{view}: 42 RGBA poses, crowns {min(x[0] for x in idle)}–{max(x[0] for x in idle)}, "
          f"feet 121, weighted cloth {min(x[1] for x in idle):.1%}–{max(x[1] for x in idle):.1%}, "
          f"solid {min(x[2] for x in idle):.1%}–{max(x[2] for x in idle):.1%}, 4 × 6 unique moving frames")
    require(all(a.size==(1152,1008) for a in output),"Atlas geometry mismatch")
    return output,rows



def side_frames(name,colors):
    prefix=side_prefix(name)
    atlas,mask=rgba(f"{prefix}_atlas.png"),rgba(f"{prefix}_mask.png")
    if atlas.width!=1152 or atlas.height<864:
        raise ValueError(f"Wrong side atlas for {name}: {atlas.size}")
    return [[colorize(atlas.crop((f*192,r*144,(f+1)*192,(r+1)*144)),
                      mask.crop((f*192,r*144,(f+1)*192,(r+1)*144)),colors)
             for f in range(6)] for r in range(6)]


def png(img):
    stream=io.BytesIO()
    img.save(stream,"PNG",optimize=True)
    return stream.getvalue()


def sha(b):
    return hashlib.sha256(b).hexdigest()


def previous_waves_match(n):
    # Locks include the final output bytes (not only visually similar pixels).
    for j in range(n):
        lock=DOCS/f"wave{j}.sha256"
        require(lock.is_file(),f"Wave {j} must finish before wave {n}")
        for line in lock.read_text().splitlines():
            h,name=line.split("  ",1)
            path=ROOT/name
            require(path.is_file() and sha(path.read_bytes())==h,
                    f"Earlier published output changed: {name}")


def bake(n,names,check,whole):
    previous_waves_match(n)
    colors=player_colors()
    files,actions={},{}
    for unit in names:
        actions[unit,"side"]=side_frames(unit,colors)
        for view in DIRECTIONS:
            atlas,actions[unit,view]=assemble(unit,view,colors)
            for k,img in zip(("atlas","mask"),atlas):
                path=ROOT/"assets/art/units/army/views"/f"unit_{unit}_{view}_{k}.png"
                files[path]=png(img)
    if whole:
        files[DOCS/f"wave{n}.png"]=png(comparison_sheet(n,names,actions))
        files[DOCS/f"wave{n}.gif"]=action_gif(n,names,actions)
        lock=DOCS/f"wave{n}.sha256"
        files[lock]=("".join(f"{sha(b)}  {p.relative_to(ROOT).as_posix()}\n"
                            for p,b in sorted(files.items()))).encode("ascii")
    for p,b in files.items():
        if check:
            require(p.is_file() and b==p.read_bytes(),f"Missing or changed on repeated bake: {p}")
        else:
            p.parent.mkdir(parents=True,exist_ok=True);p.write_bytes(b)
    print(f"Wave {n}: {len(names)} units, {12*7*len(names)} directional frames, "
          f"{len(files)} files {'matched byte-for-byte' if check else 'written'}.")


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    choose=parser.add_mutually_exclusive_group()
    choose.add_argument("--unit",help="Bake only this fighter; preserve wave review files.")
    choose.add_argument("--wave",type=int,choices=range(len(WAVES)))
    choose.add_argument("--all",action="store_true",help="Bake all released waves (default).")
    parser.add_argument("--check",action="store_true",help="Verify deterministic results without writing.")
    args=parser.parse_args()
    if args.unit:
        require(args.unit in READY,f"Unit not yet accepted: {args.unit}")
        n=next(i for i,members in enumerate(WAVES) if args.unit in members)
        bake(n,(args.unit,),args.check,False)
    else:
        for n in (range(len(WAVES)) if args.wave is None else (args.wave,)):
            names=tuple(u for u in WAVES[n] if u in READY)
            if names:bake(n,names,args.check,True)
            elif args.wave is not None:raise ValueError(f"No released units in wave {n}")


if __name__=="__main__":
    main()
