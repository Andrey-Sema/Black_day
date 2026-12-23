"""Bake the two directional infantry trials from painted articulated parts.

Python with Pillow and NumPy. Use --check for a read-only deterministic rebake.
Stage-one approvals, legacy atlases, shaders and game rules are never overwritten.
"""


import argparse
import io
import re
from pathlib import Path

from PIL import Image, ImageDraw

import build_army as rig
from soldier_views_archer import render_pair as render_archer
from soldier_views_melee import render_pair as render_melee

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
    """Neutral daylight and no ground shadow; soldiers.gdshader: dyed() and trim."""
    require(mask.getchannel("A").tobytes() == body.getchannel("A").tobytes(), "Mask alpha mismatch")
    require(mask.getchannel("B").getextrema() == (0, 0), "Non-zero blue in cloth mask")
    cloth, trim = colors
    pixels = []
    for (r, g, b, a), (red, green, _, _) in zip(flatten(body), flatten(mask)):
        if not a:
            pixels.append((0, 0, 0, 0))
            continue
        luma = (0.3 * r + 0.6 * g + 0.1 * b) / 255
        shade = min(1.0, 1.5 * luma)
        value = max(0.18, 0.82 + (luma - 0.56) * 1.6)
        wr, wg = 0.88 * red / 255, green / 255
        channels = []
        for c, swatch, trim_c, highlight in zip((r, g, b), cloth, trim, (255, 247.35, 229.5)):
            dye = swatch * min(value, 1.0) + highlight * max(0, value - 1.0) * 0.45
            base = c * (1 - wr) + dye * wr
            channels.append(min(255, max(0, round(base * (1 - wg) + trim_c * shade * wg))))
        pixels.append((*channels, a))
    out = Image.new("RGBA", body.size)
    out.putdata(pixels)
    return out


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


# Six source-facing animations; hit and death are not part of this directional trial.
DIRECTIONS = ("front","back")
ROW_NAMES = ("СТОЙКА","ШАГ","ГОТОВНОСТЬ","УДАР","ПЕРЕЗАРЯДКА","ПОДЪЁМ")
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
    require(abs(crown-(47 if unit=="archer" else 45))<=2,f"{name}: crown {crown}")
    require(soles==[121,121],f"{name}: soles at {soles}; support is (64,121)")
    r=mask.getchannel("R").tobytes()
    solid=[v for v,a in zip(r,alpha.tobytes()) if a>=128]
    weighted=sum(solid)/(len(solid)*255)
    hard=sum(v>=128 for v in solid)/len(solid)
    require(.25<=weighted<=.5 and .25<=hard<=.5,
            f"{name}: team cloth weighted={weighted:.2%}, hard={hard:.2%}")
    return crown,weighted,hard


def assemble(unit,view,colors):
    render=render_archer if unit=="archer" else render_melee
    painted, rows, raw = [], [], []
    output=[Image.new("RGBA",(SIZE[0]*6,SIZE[1]*6)) for _ in range(2)]
    idle=[]
    for row in range(6):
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
        if row in (1,3,5):
            require(len({c[0] for c in rehearsal})==6,f"{unit}/{view}/{row}: duplicate phase")
        if row==4 and unit!="archer":
            require(rehearsal==raw[0],f"{unit}/{view}: foot soldier reload is not idle")
        raw.append(rehearsal)
        rows.append(pieces)
    print(f"{unit}/{view}: 36 RGBA poses, crowns {min(x[0] for x in idle)}–{max(x[0] for x in idle)}, "
          f"feet 121, weighted cloth {min(x[1] for x in idle):.1%}–{max(x[1] for x in idle):.1%}, "
          f"solid {min(x[2] for x in idle):.1%}–{max(x[2] for x in idle):.1%}, 3 × 6 unique moving frames")
    require(all(a.size==(1152,864) for a in output),"Atlas geometry mismatch")
    return output,rows


def comparison_sheet(actions):
    w,h=1250,2785
    image=Image.new("RGB",(w,h),BG);d=ImageDraw.Draw(image)
    d.rectangle((0,0,w,42),fill="#263127")
    coloured_label(d,(18,15),"BLACK DAY",2)
    coloured_label(d,(156,18),"ПЕХОТА / ДВИЖЕНИЕ В ДВУХ РАКУРСАХ")
    coloured_label(d,(w-167,18),"ЭТАП 02 / КАДР 1:1")
    for j,unit in enumerate(UNITS):
        top=49+j*911
        d.rectangle((0,top,w,top+32),fill="#384638")
        coloured_label(d,(13,top+9),UNIT_NAMES[unit],2)
        for k,title in enumerate(("СПЕРЕДИ","СО СПИНЫ")):
            coloured_label(d,(395+k*570,top+9),title,2,True)
        for row in range(6):
            y=top+35+row*145
            if row:
                d.line((13,y-1,w-13,y-1),fill="#869179")
            title="ВЫСТРЕЛ" if unit=="archer" and row==3 else ROW_NAMES[row]
            coloured_label(d,(12,y+70),title)
            for k,view in enumerate(DIRECTIONS):
                for f,im in enumerate(actions[unit,view][row]):
                    x=146+k*570+f*91
                    bounds=im.getbbox()
                    require(x+bounds[0]-64 >= x-47 and x+bounds[2]-64 < x+49,
                            f"{unit}/{view}: sheet column would clip/overlap: {bounds}")
                    image.paste(im,(x-64,y),im)
                    if row==0:coloured_label(d,(x,y+132),str(f),middle=True,ink="#e0ddc8")
            d.line((672,y,672,y+141),fill="#64705a")
    return image


def sprite_frames(side_unit,colors):
    prefix=ROOT/"assets/art/units/army"/f"unit_{side_unit}"
    atlas,mask=rgba(f"{prefix}_atlas.png"),rgba(f"{prefix}_mask.png")
    return [[colorize(atlas.crop((f*192,r*144,(f+1)*192,(r+1)*144)),
                      mask.crop((f*192,r*144,(f+1)*192,(r+1)*144)),colors)
             for f in range(6)] for r in range(5)]


def clip(actions,row):
    filename,title={1:("walk.gif","ШАГ"),3:("attack.gif","УДАР И ВЫСТРЕЛ"),
                    5:("climb.gif","ПОДЪЁМ")}[row]
    # Show wind-up separately. Only the six subsequent strike frames count
    # towards the half-second action; the initial/closing holds are labelled.
    cues=([(2,0,250)]+[(row,f,t) for f,t in enumerate(BEATS)]+[(0,0,250)]
          if row==3 else [(row,f,100) for f in range(6)])
    clips=[]
    cols=(("side",157,"СБОКУ"),("front",287,"СПЕРЕДИ"),("back",417,"СО СПИНЫ"))
    if row==5:
        cols=(("front",206,"СПЕРЕДИ"),("back",376,"СО СПИНЫ"))
    for actual,f,t in cues:
        page=Image.new("RGB",(510,443),BG);d=ImageDraw.Draw(page)
        d.rectangle((0,0,510,33),fill="#263127")
        coloured_label(d,(13,10),"BLACK DAY",2);coloured_label(d,(152,13),title)
        phase=ROW_NAMES[actual] if actual!=3 else "УДАР"
        coloured_label(d,(342,13),phase+" / "+str(f))
        d.rectangle((0,34,510,56),fill="#485442")
        for _,x,label in cols:coloured_label(d,(x,41),label,middle=True)
        for i,unit in enumerate(UNITS):
            y=56+i*124
            coloured_label(d,(9,y+55),UNIT_NAMES[unit])
            for view,x,_ in cols:
                sprite=actions[unit,view][actual][f]
                page.paste(sprite,(x-64,y-15),sprite)
            if i<2:d.line((11,y+122,498,y+122),fill="#929a82")
        if row==5:coloured_label(d,(12,430),"БОКОВОГО КАДРА ДЛЯ ПОДЪЁМА НЕТ.")
        else:coloured_label(d,(12,430),"СБОКУ — ШТАТНЫЙ АТЛАС. ОКРАСКА ОДНА ДЛЯ ВСЕХ ВИДОВ.")
        clips.append(page)
    # Train one palette on all the frames; independently selected palettes
    # would shimmer on cloth and steel despite a perfectly static material.
    board=Image.new("RGB",(510,len(clips)*443))
    for i,img in enumerate(clips):board.paste(img,(0,443*i))
    palette=board.quantize(256,method=Image.Quantize.MEDIANCUT,dither=Image.Dither.NONE)
    clip_frames=[a.quantize(palette=palette,dither=Image.Dither.NONE) for a in clips]
    stream=io.BytesIO()
    clip_frames[0].save(stream,"GIF",save_all=True,append_images=clip_frames[1:],loop=0,
                        duration=[q[2] for q in cues],optimize=False,disposal=1)
    stream.seek(0)
    with Image.open(stream) as decoded:
        require(decoded.n_frames==len(cues),f"{filename}: GIF coalesced frames")
        for i,(_,_,dt) in enumerate(cues):
            decoded.seek(i)
            require(decoded.info["duration"]==dt,f"{filename}: incorrect frame duration")
    return filename,stream.getvalue()


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check",action="store_true",help="Reproduce and compare without writing")
    args=parser.parse_args()
    colors=player_colors()
    actions,files={},{}
    for unit in UNITS:
        actions[unit,"side"]=sprite_frames(unit,colors)
        for view in DIRECTIONS:
            atlas,actions[unit,view]=assemble(unit,view,colors)
            for suffix,bitmap in zip(("atlas","mask"),atlas):
                stream=io.BytesIO()
                bitmap.save(stream,"PNG",optimize=True)
                files[ROOT/"assets/art/units/army/views"/f"unit_{unit}_{view}_{suffix}.png"]=stream.getvalue()
    stream=io.BytesIO()
    comparison_sheet(actions).save(stream,"PNG",optimize=True)
    files[DOCS/"sheet.png"]=stream.getvalue()
    for row in (1,3,5):
        filename,blob=clip(actions,row)
        files[DOCS/filename]=blob
    for path,data in files.items():
        if args.check:
            require(path.is_file() and path.read_bytes()==data,f"{path}: differs from repeat bake")
        else:
            path.parent.mkdir(parents=True,exist_ok=True)
            path.write_bytes(data)
    print(f"{len(files)} outputs {'matched byte-for-byte' if args.check else 'written'}; "
          "12 atlases/masks, 1 review sheet and 3 clips; archived stage 1 was not re-baked.")


if __name__=="__main__":
    main()
