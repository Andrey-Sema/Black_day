"""Bake the second attack for foot troops from the stock painted rig and Blender kit.

The first attack is never rebaked. Column zero is the existing combat event; columns
one through five show follow-through and recovery, never additional hits/shots.
Output: 1152 x 144 RGBA strips + matched textile coverage, 192 x 144 cell/64,121 foot.
Run from tools/art with: python3 bake_foot_attack2.py --out=/path [...unit ids]
"""
from argparse import ArgumentParser
from dataclasses import replace
from math import cos, sin
from pathlib import Path
from PIL import Image
import build_army as rig
from army_designs import DESIGNS

# Six artist key poses in grip-space. x forward, y down from shoulder, angle (deg).
# No reversal of the first strip: center of mass, elbow, support hand and blade are posed.
TRACKS = {
    "low_lunge": [(29,23,-10),(33,21,-8),(30,18,-14),(22,19,-30),(16,18,-48),(14,12,-68)],
    "rising_cut": [(23,20,-14),(27,11,-42),(20,3,-77),(15,5,-101),(15,13,-86),(16,16,-65)],
    "high_chop": [(29,16,-15),(31,21,10),(26,26,28),(22,24,16),(18,21,-14),(15,14,-51)],
    "low_hook": [(26,22,4),(30,25,10),(27,22,4),(19,16,-22),(13,10,-50),(15,14,-70)],
    "raised_point": [(27,10,-24),(30,8,-27),(26,10,-23),(21,15,-37),(17,19,-50),(16,15,-63)],
    "low_point": [(27,23,9),(31,23,10),(26,20,4),(20,15,-15),(16,15,-37),(16,13,-58)],
    "shield_riposte": [(25,21,-11),(29,20,-9),(25,16,-23),(19,12,-44),(15,16,-64),(13,16,-69)],
    "stock_snap": [(19,12,-23),(13,11,-34),(12,13,-29),(14,16,-21),(19,18,-9),(18,20,-4)],
    "bow_volley": [(23,-1,-38),(23,0,-36),(22,1,-30),(20,7,-18),(18,12,-6),(16,16,8)],
    "kneeling_bolt": [(19,19,-13),(17,21,-22),(16,22,-17),(17,20,-8),(18,18,4),(17,17,11)],
    "sling_return": [(21,2,-38),(27,5,-4),(28,14,28),(22,21,53),(16,20,91),(13,14,133)],
    "baton_check": [(26,12,-26),(29,17,-5),(25,20,12),(21,18,-3),(16,17,-28),(16,13,-65)],
}
TYPES = {
    "militia":"rising_cut", "swordsman":"low_lunge", "rondashier":"shield_riposte",
    "greatsword":"low_lunge", "swordmaster":"rising_cut", "spearman":"low_point",
    "pikeman":"raised_point", "billman":"low_hook", "halberdier":"high_chop",
    "guard_pike":"low_point", "imperial_guard":"raised_point",
    "slinger":"sling_return", "archer":"bow_volley", "crossbowman":"kneeling_bolt",
    "arquebusier":"stock_snap", "musketeer":"stock_snap", "faith_sword":"rising_cut",
    "badh_rodakh":"kneeling_bolt", "pavise":"shield_riposte", "witch_hunter":"kneeling_bolt",
    "marshal":"low_hook", "warden":"rising_cut", "baron_general":"rising_cut",
    "imperial_marshal":"baton_check",
}
# Pose the root while supporting soles stay planted through the stock foot rig.
WEIGHT = {
    "pierce": ((.76, .93, .77, .45, .21, .03), (2,3,2,1,0,0)),
    "arc": ((.66, .84, .90, .62, .18, .04), (1,0,-1,2,1,0)),
    "hook": ((.72, .87, .63, .26, -.08, -.03), (2,3,3,1,0,0)),
    "kneel": ((.38, .28, .15, .10, .02, 0), (13,14,13,10,6,2)),
    "volley": ((-.18, -.23, -.21, -.13, -.05, 0), (-1,-1,0,0,1,1)),
    "shot": ((.36, -.12, -.16, -.09, .04, .09), (7,9,8,6,4,2)),
}
TWO_HAND = {"pike","spear","bill","halberd","greatblade"}

def stroke(design, frame, top):
    x,y,degrees=TRACKS[TYPES[design.id]][frame]
    # Outfit differences: drill of an imperial guard, length of an arquebus or a
    # layman's buckler must not give their entire squad the same line of action.
    if design.id=="imperial_guard": y-=2; degrees-=4
    if design.id=="badh_rodakh": y-=3; degrees-=5
    if design.id=="witch_hunter": y+=1; degrees+=4
    if design.id=="musketeer": x-=2; degrees+=6
    if design.id=="pavise": y-=4; x+=2
    return (x, top+y), degrees * 0.017453292519943295

def bow(canvas, d, pose, top, grip, angle):
    """Elevated quick release; string vibrates with no second nocked arrow."""
    x,y=grip
    ux,uy=cos(angle),sin(angle)
    a=tuple((x+ux*(1.3-7*(k/4)**2)-uy*k*5.3,
             y+uy*(1.3-7*(k/4)**2)+ux*k*5.3) for k in range(-4,5))
    pull=(4.0,.8,2.6,1.3,1.0,.9)[pose.step]
    anchor=(x-(7+pull)*ux,y-(7+pull)*uy)
    release=((-8,4),(-13,5),(-12,9),(-7,14),(-1,18),(5,20))[pose.step]
    rear=(release[0],top+release[1]); elbow=(-14,top+release[1]+7)
    near=(7*d.girth,top+8); support=(x-4,y+8)
    rig.limb(canvas,d,near,support,grip,4.5*d.girth,near=False)
    rig.limb(canvas,d,(-7*d.girth,top+6),elbow,rear,5.1*d.girth)
    canvas.line((a[0],anchor,a[-1]),"#d7c6a3",1.0)
    canvas.line(a,"#483426",4.8)
    canvas.line(a,"#aa7548",2.8)
    canvas.line(tuple((xx-.5,yy-.5) for xx,yy in a),"#d4a66a",.85)
    rig.fist(canvas,d,rear,elbow,d.girth)
    rig.fist(canvas,d,grip,support,.93*d.girth,near=False)

def arms(canvas,d,p,top,waist):
    h,theta=stroke(d,p.step,top)
    x,y=h; u,v=cos(theta),sin(theta)
    if d.weapon=="bow": return bow(canvas,d,p,top,h,theta)
    def at(a,b=0): return (x+a*u-b*v,y+a*v+b*u)
    if d.weapon in TWO_HAND:
        # Pole/grip bake is held with both hands; short two-hand hilt requires
        # less spacing than a pike shaft.
        other=at(-5.4 if d.weapon=="greatblade" else -12.3)
    elif d.kit in ("gun","crossbow"): other=at(12.1)
    elif d.kit=="shield": other=(11.5+(2.4,3,2.5,1.6,1,0)[p.step],waist-11)
    elif d.motion=="sling": other=(5,top+20)
    else: other=(9-(3,2,2,1,0,0)[p.step],waist)
    far=rig.kit_arm(canvas,d,(8*d.girth,top+7),other,False)
    near=rig.kit_arm(canvas,d,(-8*d.girth,top+6),h,True)
    rig.overlap_arm(canvas,d,p,top,waist)
    if d.kit in ("gun","crossbow"): rig.kit_launcher(canvas,d,p,at)
    elif d.weapon=="sling": rig.specialist_gear(canvas,d,p,h,theta)
    elif d.id=="swordsman":
        if not rig.paste_weapon(canvas,"arming",h,theta):
            raise ValueError("missing stock arming-sword bake")
    else: rig.weapon(canvas,d,p,h,theta)
    rig.fist(canvas,d,other,far,.92*d.girth,near=False)
    rig.fist(canvas,d,h,near,d.girth)
    if d.kit=="shield":
        name,w,l=rig.SHIELD_KITS[d.id]
        canvas.paint_image(*rig.painted_prop(name),other[0]-w*.52,other[1]-l*.52,w,l)

def bent_leg(c, d, p, waist, far):
    """Asymmetric crossbow crouch. A bent back knee lowers; the front boot is planted."""
    hip, knee, sole, _roll = rig.foot_pose(c, d, p, waist, far)
    t = (0.90, 1.0, 0.95, 0.70, 0.40, 0.10)[p.step]
    def lerp(a, b):
        return tuple(x + (y - x) * t for x, y in zip(a, b))
    def planted(x, y):
        ly = y - c.dy
        return x - c.dx - ly * c.lean, ly
    if far:
        knee = lerp(knee, planted(-9, -3.5))
        sole = lerp(sole, planted(-22, -1.6))
    else:
        knee = lerp(knee, planted(18.5, -17.0))
        sole = lerp(sole, planted(16.0, 0.0))
    width = d.girth
    ankle = (sole[0] - .5, sole[1] - 4.0)
    c.rounded_piece(hip, knee, (4.7 if far else 5.2) * width, 3.2 * width,
                    rig.CLOTH_DARK if far else rig.CLOTH, 1)
    c.rounded_piece(knee, ankle, (3.25 if far else 3.8) * width, 2.3 * width,
                    "#625545" if far else "#857055")
    c.line([(ankle[0] - 1.8 * width, ankle[1] - 2.5),
            (ankle[0] + 2.0 * width, ankle[1] - 2.0)], rig.LEATHER[1 if far else 2], 1.0)
    x, y = sole
    heel = (1.8 * t) if far else 0.0
    path = [(x - 3.45 * width, y - 5 - heel), (x + width, y - 5.4 - heel * .4),
            (x + 3.85 * width, y - 2.7), (x + 6.9 * width, y - 1.8),
            (x + 7.25 * width, y), (x - 3.45 * width, y - heel)]
    c.poly(path, "#403329" if far else "#715440", width=0)
    c.line([path[5], path[4]], rig.INK, 1.0)
    if not far:
        c.line(path[1:4], "#ae9576", .8)


def legs(c, d, p, waist, far, track):
    if track == "kneeling_bolt":
        bent_leg(c, d, p, waist, far)
    else:
        rig.painted_leg(c, d, p, waist, far, None)


def frame(d,i):
    track=TYPES[d.id]
    weight=("kneel" if track=="kneeling_bolt" else "shot" if track=="stock_snap" else
            "volley" if track in ("bow_volley","sling_return") else "hook" if track=="low_hook" else
            "pierce" if track in ("low_lunge","low_point","raised_point","shield_riposte") else "arc")
    w,dip=WEIGHT[weight]
    p=replace(rig.pose_for("attack",i),thrust=w[i],bob=dip[i])
    pal=rig.PALETTES[d.palette]
    c=rig.Canvas(dx=5*p.thrust,dy=p.bob,lean=-.10*p.thrust)
    waist=-32*d.stature
    top=waist-21*min(d.stature,1.3)
    legs(c,d,p,waist,True,track)
    rig.cloak(c,d,p,top,waist,*pal)
    legs(c,d,p,waist,False,track)
    if d.motion and d.armor in ("robe","longcoat","wrap","apron","hide"):
        rig.specialist_lower_cloth(c,d,p,waist,pal)
    torso=rig.painted_torso(d.id)
    if torso:
        c.painted_torso(*torso,top,waist)
    else:
        rig.body(c,d,top,waist,pal); rig.head(c,d,3.0,top-8.0,pal)
    arms(c,d,p,top,waist)
    color,mask=c.finish()
    rect=color.getbbox()
    if not rect or min(rect[0],rect[1],rig.WIDTH-rect[2],rig.HEIGHT-rect[3])<2:
        raise ValueError(f"{d.id} frame {i}: gutter {rect}")
    return color,mask

def generate(name,out):
    d=next(d for d in DESIGNS if d.id==name)
    pair=[Image.new("RGBA",(rig.FRAMES*rig.WIDTH,rig.HEIGHT)) for _ in range(2)]
    for i in range(rig.FRAMES):
        for strip,cell in zip(pair,frame(d,i)): strip.paste(cell,(i*rig.WIDTH,0))
    for strip,suffix in zip(pair,("atlas","mask")):
        strip.save(out/f"unit_{name}_attack2_{suffix}.png",optimize=True)
    print(name,TYPES[name],flush=True)

if __name__=="__main__":
    ap=ArgumentParser(description=__doc__)
    ap.add_argument("--out",type=Path,default=rig.OUTPUT/"attack2")
    ap.add_argument("units",nargs="*")
    args=ap.parse_args()
    names=args.units or sorted(TYPES)
    if not set(names)<=set(TYPES): ap.error("unsupported model")
    args.out.mkdir(exist_ok=True,parents=True)
    for name in names: generate(name,args.out)
