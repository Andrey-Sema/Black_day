"""Bake second ability strokes from Black Day's existing ground-unit part rig.

No source atlas is re-encoded. Only the six action cells + their team channel
are emitted. Use in the repository as:
python3 tools/art/bake_special_attack2.py --out assets/art/units/army/attack2
"""
import argparse
from dataclasses import replace
from hashlib import sha256
from math import cos, sin, radians
from pathlib import Path
import sys

from PIL import Image

NORMAL = """scout_rider gendarme winged_hussar dragoon reiter sapper medic standard
drummer grenadier saboteur fire_mage life_mage curse_mage patriarch orc_raider
goblin_sapper tunneler bone_guard grave_pike necromancer grave_lord risen troll
hill_giant wight refugees""".split()
COMMAND = ["captain", "captain_mounted"] + [
    stem + "_captain" + suffix
    for stem in ("drill", "war", "shield")
    for suffix in ("", "_empire", "_horde", "_undead", "_beasts")
]

# Poses list lead hand X, height relative to shoulder, and weapon angle (degrees).
# Frame 0 of the attack state is the simulation contact/release. Follow-through
# can continue, but never imply a second attack, projectile or later contact.
STROKES = {
    # Low underhand pass on horseback; arm relaxes into the saddle.
    "lance": ((28,18,3),(30,19,6),(27,19,4),(22,16,-5),(18,13,-15),(16,12,-25)),
    "sabre": ((26,8,-58),(23,3,-86),(18,3,-105),(14,9,-93),(15,15,-71),(17,18,-51)),
    "straight": ((29,13,-6),(30,13,-2),(25,13,-11),(20,14,-31),(17,16,-54),(15,17,-69)),
    "rising": ((26,9,-36),(24,4,-62),(19,2,-91),(13,6,-105),(14,12,-86),(16,16,-63)),
    "downbeat": ((23,25,39),(22,31,55),(17,29,36),(13,22,2),(11,16,-42),(13,14,-68)),
    "shield_lunge": ((28,13,-9),(30,14,-5),(24,17,-18),(18,18,-40),(16,18,-59),(15,17,-66)),
    "throw_low": ((26,20,0),(29,16,0),(28,13,0),(24,12,0),(20,16,0),(15,21,0)),
    "cast_high": ((21,5,-72),(17,2,-101),(13,4,-105),(11,8,-95),(14,13,-80),(15,17,-67)),
    "cast_low": ((25,21,-26),(27,24,-14),(23,21,-30),(17,16,-58),(13,14,-80),(13,16,-74)),
    "blessing": ((19,3,-91),(17,2,-94),(16,4,-89),(17,9,-83),(16,14,-77),(14,18,-67)),
    "grove": ((20,24,-15),(25,19,-30),(24,11,-49),(19,9,-67),(15,12,-77),(14,17,-70)),
    "couched": ((29,21,11),(31,22,13),(26,22,8),(21,19,-1),(18,16,-12),(15,14,-26)),
    "shot": ((21,13,2),(17,11,-16),(13,9,-24),(16,10,-19),(19,12,-12),(20,15,-4)),
    "roll": ((27,24,0),(28,26,0),(25,26,0),(21,23,0),(18,21,0),(13,17,0)),
    "reach": ((22,23,0),(23,27,0),(20,29,0),(17,26,0),(14,23,0),(13,20,0)),
    "wave": ((19,10,-51),(21,12,-37),(19,16,-36),(16,17,-48),(11,16,-64),(12,16,-73)),
    "ward": ((20,21,0),(22,16,0),(19,11,0),(14,12,0),(12,17,0),(14,20,0)),
}


def stroke(d):
    if d.weapon == "lance": return "lance" if d.id == "gendarme" else "couched"
    if d.weapon in ("carbine", "pistol"): return "shot"
    if d.weapon == "sabre": return "sabre" if d.mount else "straight"
    if d.kit == "shield": return "shield_lunge"
    if d.id == "life_mage": return "grove"
    if d.id == "patriarch": return "blessing"
    if d.id == "fire_mage": return "cast_high"
    if d.kit == "ritual" or d.weapon == "curse_staff": return "cast_low"
    if d.kit == "medic": return "reach"
    if d.kit == "drum" or d.weapon == "banner": return "wave"
    if d.weapon == "bomb": return "throw_low"
    if d.weapon == "boulder": return "roll"
    if d.weapon in ("unarmed", "bundle"): return "ward"
    if d.weapon == "spear": return "couched"
    if d.weapon in ("sword", "estoc", "greatblade"): return "straight"
    if d.weapon in ("hammer", "pick", "grave_mace", "mace"): return "rising"
    return "downbeat"


def arm(c, d, shoulder, hand, near, bend=7):
    """Two-segment joint loop. The hand is placed on the authored grip."""
    elbow=(shoulder[0]*.53+hand[0]*.47-1.6, max(shoulder[1],hand[1])+bend)
    A.limb(c,d,shoulder,elbow,hand,(5.25 if near else 4.1)*d.girth,near=near)
    return elbow


def drum(c,d,p,top,waist):
    # Outside-in split hand double: front stick hits while the opposite one
    # rises over the other. No extra strike VFX or simulation attack.
    center=(12,waist-1.5)
    c.paint_image(*A.painted_prop("march_drum"),1.2,center[1]-6.8,22.8,20)
    for side in (-1,1):
        lift=((12,16,14,11,8,6) if side==-1 else (1,4,10,14,12,8))[p.step]
        wrist=(center[0]+side*(6+lift*.14),center[1]-lift)
        elbow=arm(c,d,(side*7.3,top+6.5),wrist,side>0)
        tip=(center[0]+(3 if side==1 else -2),center[1]-4-lift*.5)
        heel=(wrist[0]-(tip[0]-wrist[0])*.25,wrist[1]-(tip[1]-wrist[1])*.25)
        c.line([heel,tip],"#b99764",1.6); c.oval(*tip,1.35,1.1,"#d8bd84",edge=None)
        A.fist(c,d,wrist,elbow,.86,near=side>0)


def hands(c,d,p,top,waist):
    if d.kit=="drum":
        drum(c,d,p,top,waist); return
    i=p.step
    x,y,deg=STROKES[stroke(d)][i]
    if d.id=="goblin_sapper": x*=.82; y*=.82
    if d.kit=="medic":
        c.paint_image(*A.painted_prop("field_satchel"),-21,waist-3,21,18)
    angle=radians(deg); main=(x,top+y)
    def at(u,v=0):
        return (x+u*cos(angle)-v*sin(angle),top+y+u*sin(angle)+v*cos(angle))
    # Every silhouette has an independent offhand: shield, reins, the flag pole,
    # supporting the front stock, a dressing or the recovery of a thrown object.
    far=(7.0,top+24)
    if d.kit=="shield":
        far=((17,21),(19,19),(17,17),(13,18),(10,21),(10,23))[i]
        far=(far[0],top+far[1])
    elif d.weapon in ("carbine","lance") or d.weapon in ("spear","greatblade","banner"):
        far=at(10 if d.weapon=="carbine" else -11)
    elif d.weapon=="boulder": far=(x-12,top+y+4)
    elif d.weapon=="bundle": far=(x-10,top+y+5)
    elif d.kit=="medic": far=(x-6,top+y+7)
    elif d.weapon.endswith("_staff") or d.kit=="ritual":
        far=(x-8+(i-2)*1.15,top+y+(5,3,4,7,10,12)[i])
    elif d.mount: far=(12,waist+5)   # Non-striking hand stays on the reins.
    elif d.weapon in ("unarmed","bomb"): far=(19-2*i,top+18+i)
    front_shoulder=(-8.0*d.girth,top+5.2); back_shoulder=(7.6*d.girth,top+7.7)
    back_elbow=arm(c,d,back_shoulder,far,False,3.8)
    elbow=arm(c,d,front_shoulder,main,True,(3,4,6,8,8,7)[i])
    A.overlap_arm(c,d,p,top,waist)
    if d.weapon in ("carbine","pistol"):
        A.kit_launcher(c,d,p,at)
    elif d.kit=="medic":
        # Dress and press the bandage; no blade or invented offensive effect.
        A.held(c,"salve",main,p)
        c.poly([(x-6,main[1]+1),(x+4,main[1]),(x+6,main[1]+4),
                (x,main[1]+6),(x-7,main[1]+4)],"#ddd3b2",edge="#746e5c")
    elif d.weapon=="bomb" and d.motion=="throw":
        # Payload has already been released when this six-frame state begins.
        pass
    else:
        A.weapon(c,d,p,main,angle)
    A.fist(c,d,far,back_elbow,d.girth*.90,near=False)
    A.fist(c,d,main,elbow,d.girth)
    if d.kit=="shield":
        name,w,h=A.SHIELD_KITS[d.id]
        c.paint_image(*A.painted_prop(name),far[0]-w*.52,far[1]-h*.51,w,h)


def frame(d,i):
    support=d.kit in ("medic","drum","flag") or d.id in ("refugees","patriarch","life_mage")
    kick=((.48,.60,.31,.05,-.13,-.04) if d.mount else
          (.22,.32,.16,-.04,-.12,0) if support else (.72,.93,.60,.21,-.13,-.03))[i]
    bob=((-.38,-.76,-.38,0,.34,0) if d.mount else (2.1,2.9,1.65,.52,.10,0))[i]
    p=replace(A.pose_for("attack",i),thrust=kick,bob=bob)
    # Mounted canvas uses no shear: horse hooves remain anchored while the
    # rider rotates through the saddle. Feet in the infantry rig are pinned.
    c=A.Canvas(dx=kick*(1.5 if d.mount else 3.4),dy=bob,
               lean=0 if d.mount else (.04 if support else -.075)*kick)
    colors=A.PALETTES[d.palette]; dark,local,light=colors
    if d.mount: A.horse(c,d,p)
    waist=-32*d.stature-(20 if d.mount else 0)
    top=waist-21*min(d.stature,1.3)
    monster=d.head in ("orc","goblin","troll","giant","tunneler")
    A.painted_leg(c,d,p,waist,True,dark if monster else None)
    A.cloak(c,d,p,top,waist,dark,local,light)
    A.painted_leg(c,d,p,waist,False,local if monster else None)
    if d.motion and d.armor in ("robe","longcoat","wrap","apron","hide"):
        A.specialist_lower_cloth(c,d,p,waist,colors)
    torso=A.painted_torso(d.id)
    if torso:
        c.painted_torso(*torso,top,waist)
    else:
        A.body(c,d,top,waist,colors); A.head(c,d,3.,top-8,colors)
    hands(c,d,p,top,waist)
    return c.finish()


def bake(k,d,dest):
    body=Image.new("RGBA",(A.WIDTH*A.FRAMES,A.HEIGHT))
    mask=Image.new("RGBA",body.size)
    hashes=set()
    for i in range(A.FRAMES):
        art,team=frame(d,i); box=art.getbbox()
        if not box or min(box[:2])<2 or box[2]>A.WIDTH-2 or box[3]>A.HEIGHT-2:
            raise ValueError((k,i,box))
        if art.getchannel("A").tobytes()!=team.getchannel("A").tobytes():
            raise ValueError(f"{k}:{i} team and art alpha differ")
        hashes.add(sha256(art.tobytes()).digest())
        body.paste(art,(A.WIDTH*i,0)); mask.paste(team,(A.WIDTH*i,0))
    if len(hashes)!=6: raise ValueError(f"{k} has repeated frames")
    for kind,img in (("atlas",body),("mask",mask)):
        img.save(dest/f"unit_{k}_attack2_{kind}.png",optimize=True)


if __name__=="__main__":
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--project",type=Path,default=Path(__file__).resolve().parents[2])
    parser.add_argument("--out",type=Path,required=True)
    parser.add_argument("units",nargs="*")
    args=parser.parse_args()
    sys.path.insert(0,str(args.project.resolve()/"tools/art"))
    import build_army as A
    designs={d.id:d for d in A.DESIGNS}
    designs["captain_mounted"]=replace(designs["captain"],mount="grey")
    keys=args.units or NORMAL+COMMAND
    if set(keys)-set(NORMAL+COMMAND): raise ValueError("unassigned skin")
    args.out.mkdir(parents=True,exist_ok=True)
    for k in keys:
        bake(k,designs[k],args.out)
        print(k,flush=True)
