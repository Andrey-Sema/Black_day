"""Directional infantry batches and the compact field-scale review boards."""
import io
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[2]
ARMY = ROOT / "assets/art/units/army"
WAVES = (
    ("swordsman", "archer", "pikeman"),
    ("militia", "crossbowman", "pavise", "spearman", "halberdier", "arquebusier"),
    ("sapper", "rondashier", "billman", "greatsword", "swordmaster", "slinger"),
    ("drill_captain", "war_captain", "shield_captain", "captain", "baron_general", "marshal", "warden"),
    ("bone_guard", "grave_pike", "wight", "risen", "necromancer", "grave_lord"),
    ("orc_raider", "goblin_sapper", "tunneler", "drill_captain_horde", "war_captain_horde", "shield_captain_horde"),
    ("medic", "standard", "drummer", "saboteur", "fire_mage", "frost_mage", "life_mage", "curse_mage"),
    ("imperial_guard", "guard_pike", "musketeer", "grenadier", "witch_hunter", "imperial_marshal"),
    tuple(n+"_"+f for f in ("empire","undead","beasts") for n in ("drill_captain","war_captain","shield_captain")),
    tuple(sorted(p.name[5:-10] for p in (ARMY/"captains").glob("unit_player_*_atlas.png") if "_attack2_" not in p.name)),
    ("faith_sword", "badh_rodakh", "patriarch", "refugees", "troll", "hill_giant"),
)
# A new artist registers a unit only when both its real reference and its rig exist.
READY = set(WAVES[0] + WAVES[1] + WAVES[2] + WAVES[3])
RANGED = {"archer","crossbowman","arquebusier","slinger","necromancer","grave_lord",
          "fire_mage","frost_mage","life_mage","curse_mage","musketeer","grenadier"}
BG="#6e785f"
INK="#ede9dc"
HEADER="#263127"
STRIPE="#3c4a38"
LEFT=144
CW=142
W=LEFT+CW*6+12
FONT=ImageFont.load_default()


def render_unit(name):
    if name=="archer":
        from soldier_views_archer import render_pair
    elif name in ("swordsman","pikeman"):
        from soldier_views_melee import render_pair
    elif name in ("militia","spearman","halberdier"):
        from soldier_views_fieldarms import render_pair
    elif name in ("crossbowman","pavise","arquebusier"):
        from soldier_views_marksmen import render_pair
    elif name in ("sapper","billman","greatsword"):
        from soldier_views_arsenal import render_pair
    elif name in ("rondashier","swordmaster","slinger"):
        from soldier_views_skirmish import render_pair
    elif name in ("captain","baron_general","marshal","warden"):
        from soldier_views_officers import render_pair
    elif name in WAVES[3]:
        from soldier_views_barons import render_pair
    else:
        raise ValueError("No directional wardrobe registered for " + name)
    return render_pair


def side_prefix(name):
    return (ARMY/"captains" if name.startswith("player_") else ARMY)/("unit_"+name)


def label(draw, pos, text, ink=INK):
    draw.text(pos,text,font=FONT,fill=ink)


def board(n, names, title):
    h=72+len(names)*139
    img=Image.new("RGB",(W,h),BG)
    d=ImageDraw.Draw(img)
    d.rectangle((0,0,W,38),fill=HEADER)
    label(d,(14,10),"BLACK DAY  /  INFANTRY")
    label(d,(205,10),f"WAVE {n:02d}   /   {title}")
    d.rectangle((0,39,W,67),fill=STRIPE)
    for i,txt in enumerate(("SIDE  1:1","FRONT  1:1","BACK  1:1","SIDE  0.49x","FRONT  0.49x","BACK  0.49x")):
        label(d,(LEFT+i*CW+19,47),txt)
    for j,name in enumerate(names):
        y=70+j*139; label(d,(10,y+63),name.replace("_"," "))
        d.line((8,y+138,W-9,y+138),fill="#87937a")
    return img


def paste_sprite(img, sprite, i, j):
    ratio=1. if i<3 else .49
    if ratio!=1:
        size=tuple(round(z*ratio) for z in sprite.size)
        sprite=sprite.resize(size,Image.Resampling.LANCZOS)
    x=LEFT+i*CW+CW//2-round(64*ratio)
    y=70+j*139+123-round(121*ratio)
    img.paste(sprite,(x,y),sprite)


def comparison_sheet(n,names,actions):
    img=board(n,names,"IDLE   /   SAME TEAM DYE AND GROUND LINE")
    for j,u in enumerate(names):
        for i,v in enumerate(("side","front","back")*2):
            paste_sprite(img,actions[u,v][0][0],i,j)
    return img


def action_gif(n,names,actions):
    beat=(100,100,50,100,100,50)
    frames=[];times=[]
    for row,name in ((1,"WALK"),(3,"STRIKE / RELEASE"),(6,"HIT / RECOVER"),(5,"CLIMB")):
        for f in range(6):
            img=board(n,names,f"{name}   /   FRAME {f+1}/6")
            for j,u in enumerate(names):
                for i,v in enumerate(("side","front","back")*2):
                    if v=="side" and row==5:
                        label(ImageDraw.Draw(img),(LEFT+i*CW+16,70+j*139+62),"no side climb")
                        continue
                    k=5 if v=="side" and row==6 else row
                    paste_sprite(img,actions[u,v][k][f],i,j)
            times.append(beat[f] if row==3 else 100)
            frames.append(img)
    # Downsample only the palette-training contact sheet, never the frames.
    samples=[a.resize((W//3,a.height//3),Image.Resampling.NEAREST) for a in frames]
    ref=Image.new("RGB",(samples[0].width*6,samples[0].height*4))
    for i,a in enumerate(samples):ref.paste(a,((i%6)*a.width,(i//6)*a.height))
    pal=ref.quantize(256,method=Image.Quantize.MEDIANCUT,dither=Image.Dither.NONE)
    out=[x.quantize(palette=pal,dither=Image.Dither.NONE) for x in frames]
    stream=io.BytesIO()
    out[0].save(stream,"GIF",save_all=True,append_images=out[1:],loop=0,duration=times,optimize=False,disposal=1)
    stream.seek(0)
    with Image.open(stream) as gif:
        if gif.n_frames!=24:
            raise ValueError("GIF is missing an action phase")
        for i,duration in enumerate(times):
            gif.seek(i)
            if gif.info["duration"]!=duration:raise ValueError("Incorrect game timing")
    return stream.getvalue()
