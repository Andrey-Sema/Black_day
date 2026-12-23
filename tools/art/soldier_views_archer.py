"""Painted archer rig for the two wall-facing views. All locations use frame pixels."""
import json
from functools import lru_cache
from math import cos, hypot, pi, sin
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

# Keep seams below the 0.49x game resolution: split the painted limb across the
# bisector at its joint, overlap the two caps, and then downsample only once.
SS = 4
FRAME = (192, 144)
CANVAS = tuple(v * SS for v in FRAME)
ANCHORS = {
    "front": {
        "arm_far": ((49, 74), (45.4, 82.6), (55, 91.5)),
        "arm_near": ((77, 74.5), (77.4, 83), (85, 87.6)),
        "leg_left": ((58, 103.5), (57.3, 111.5), (56, 120.6)),
        "leg_right": ((69, 103.5), (70, 111.5), (72.1, 120.6)),
    },
    "back": {
        "arm_far": ((53.3, 75), (49.3, 81.8), (44, 86)),
        "arm_near": ((78.6, 74), (80.5, 81.8), (76.8, 90.1)),
        "leg_left": ((58.5, 103), (58, 111), (56.5, 120.6)),
        "leg_right": ((70, 103), (70, 111.2), (72.2, 120.6)),
    },
}


def shift(p, x=0.0, y=0.0):
    return p[0]+x, p[1]+y


def mix(a, b, k):
    return tuple(x+(y-x)*k for x, y in zip(a, b))


def mix3(a, b, k):
    return tuple(mix(x,y,k) for x,y in zip(a,b))


def vunit(a, b):
    dx,dy = b[0]-a[0], b[1]-a[1]
    length = hypot(dx,dy)
    if length < 0.01:
        raise ValueError("Zero-length rig bone")
    return dx/length,dy/length,length


@lru_cache(None)
def wardrobe(root, view):
    base = root / "assets/art/units/painted/views"
    rows = json.loads((base/"parts"/f"archer_{view}.json").read_text())["layers"]
    result = {}
    for row in rows:
        key,box = row["id"], row["box"]
        with Image.open(base/row["path"]) as src:
            art = src.convert("RGBA")
        entry = {"box":box,"image":art}
        if key in ANCHORS[view]:
            a,b,c=ANCHORS[view][key]
            u,v,_ = vunit(a,b)
            uu,vv,_ = vunit(b,c)
            norm=hypot(u+uu,v+vv)
            u,v = (u+uu)/norm,(v+vv)/norm
            alpha = np.asarray(art.getchannel("A"))
            xx=(np.arange(art.width)+0.5)*box[2]/art.width + box[0] - b[0]
            yy=(np.arange(art.height)+0.5)*box[3]/art.height + box[1] - b[1]
            distance=xx[None,:]*u+yy[:,None]*v
            halves=[]
            # The upper cap sits under the forearm (or boot); an imperceptible
            # feather on the two cut faces avoids straight lines at deep angles.
            lateral=xx[None,:]*(-v)+yy[:,None]*u
            radius=4.1 if key.startswith("arm") else 3.7
            cap=np.sqrt(np.maximum(0,radius**2-lateral**2))*.61
            for amount in ((cap-distance)/0.75,(distance+cap)/0.75):
                piece=art.copy()
                piece.putalpha(Image.fromarray(np.rint(alpha*np.clip(amount,0,1)).astype("uint8")))
                halves.append(piece)
            entry["segments"]=halves
        result[key]=entry
    return result


def bone(dst, image, box, a, b, c, d, width=1.0):
    """Map a textured bone from source endpoints (a,b) to (c,d).
    The minor axis keeps its painted thickness when foreshortened in depth.
    """
    sx,sy,h=vunit(a,b); tx,ty,k=vunit(c,d)
    m=np.array([[tx*k/h,-ty*width],[ty*k/h,tx*width]]) @ np.array([[sx,sy],[-sy,sx]])
    off=np.array(c)-m@np.array(a)
    x,y,w,height=box
    transformed=np.array([m@p+off for p in ((x,y),(x+w,y),(x,y+height),(x+w,y+height))])*SS
    left,top=np.maximum(np.floor(transformed.min(axis=0)-2).astype(int),(0,0))
    right,bottom=np.minimum(np.ceil(transformed.max(axis=0)+2).astype(int),CANVAS)
    if left>=right or top>=bottom:
        return
    inv=np.diag([image.width/w,image.height/height])@np.linalg.inv(m)/SS
    origin=inv@(np.array([left,top])-off*SS)-np.array([x*image.width/w,y*image.height/height])
    coeff=(inv[0,0],inv[0,1],origin[0],inv[1,0],inv[1,1],origin[1])
    tile=image.transform((right-left,bottom-top),Image.Transform.AFFINE,coeff,Image.Resampling.BICUBIC)
    dst.alpha_composite(tile,(left,top))


def part(dst, entry, dx=0, dy=0):
    x,y,w,h=entry["box"]
    piece=entry["image"].resize((w*SS,h*SS),Image.Resampling.LANCZOS)
    dst.alpha_composite(piece,(round((x+dx)*SS),round((y+dy)*SS)))


def jointed(dst, entry, original, pose):
    for j,segment in enumerate(entry["segments"]):
        bone(dst,segment,entry["box"],original[j],original[j+1],pose[j],pose[j+1])


def motion(view,row,f):
    back=view=="back"
    s=-1 if back else 1               # anatomical left hand belongs to the bow
    bow="arm_far" if back else "arm_near"
    draw="arm_near" if back else "arm_far"
    lookup=ANCHORS[view]
    bob=[0,-.34,-.65,-.54,-.19,.12][f]
    sway=0.0
    if row==1:
        bob=[.7,0,-.7,.7,0,-.7][f]
        sway=[-.65,-.65,-.2,.65,.65,.2][f]*s
    elif row==5:
        bob=[1,0,-.9,1,0,-.9][f]
        sway=[-1.15,-.6,.45,1.15,.6,-.45][f]*s
    elif row==2:
        bob,sway=-1.2,.6*s
    elif row==3:
        bob=[-.4,-1.35,-.8,-.2,.14,.16][f]
        sway=s*[.8,-.45,-.35,-.2,.08,.12][f]
    elif row==4:
        bob=[.25,.65,.35,-.35,-.9,-1.2][f]
        sway=s*[-.2,-.9,-.6,0,.35,.6][f]
    elif row==6:
        # The impact is at frame zero. Weight yields away from the viewer
        # in the front view, towards the viewer in the rear. Feet stay planted.
        recoil=(2.0,1.48,.55,.24,.09,0.0)[f]
        bob=(-4.5*s*recoil if back else 3.4*recoil)
        sway=-.75*s*recoil
    torso=(sway,bob)
    p={}
    for n,points in lookup.items():
        shoulder,elbow,hand=points
        if n.startswith("leg"):
            i=(f+(0 if n.endswith("left") else 3))%6
            hip=shift(shoulder,sway,bob)
            if row==1:
                # Six screen pixels contact-to-toe-off while this foot is on
                # the ground. The opposite foot lifts only during its return.
                depth=[3.5,1.15,-1.15,-3.5,-1.95,1.95][i]*s
                lift=[0,0,0,0,2.05,2.05][i]
                foot=shift(hand,[0,0,0,0,-.3,.12][i],depth-lift)
                knee=shift(elbow,sway*.3+(.7 if n.endswith("left") else -.7)*lift,
                           bob*.5+depth*.55-lift*.85)
            elif row==5:
                lift=[9.7,7,2.8,.5,3,8.7][i]
                outward=(-1 if n.endswith("left") else 1)
                foot=shift(hand,outward*lift*.22,-lift)
                knee=shift(elbow,outward*(1.4+lift*.33),bob*.45-lift*.67)
            else:
                foot=hand
                knee=shift(elbow,sway*.45,bob*.44)
            p[n]=(hip,knee,foot)
        else:
            p[n]=(shift(shoulder,sway,bob),shift(elbow,sway,bob*.78),shift(hand,sway,bob*.62))
    if row==6:
        # Knees fold sideways rather than stretching the legs; boots stay anchored.
        for n,(hip,knee,foot) in tuple(p.items()):
            if n.startswith("leg"):
                edge=-1 if n.endswith("left") else 1
                if back:
                    p[n]=(hip,shift(knee,edge*2.12*recoil,-.78*recoil*s),foot)
                else:
                    base=lookup[n][1]
                    p[n]=(hip,shift(base,edge*(3.15 if edge<0 else 2.10)*recoil,.65*recoil),foot)
            else:
                a,b,c=p[n];edge=(1 if n==bow else -1)*s
                # Both shoulder sockets belong to the tilted thorax. Match the
                # identical signed rotation used by the original body layer;
                # this matters especially when the bow hand is occluded behind
                # the BACK and the draw elbow is silhouetted against the ground.
                sx,sy=lookup[n][0];t=.072*recoil*s;rx,ry=sx-64.,sy-99.
                shoulder=(64.+sway+rx*cos(t)-ry*sin(t),99.+bob+rx*sin(t)+ry*cos(t))
                elbow=shift(b,(shoulder[0]-a[0])*.67+edge*.72*recoil,
                            (shoulder[1]-a[1])*.44-.18*s*recoil)
                wrist=shift(c,edge*.82*recoil,1.28*s*recoil)
                p[n]=(shoulder,elbow,wrist)
    idle_bow,idle_draw=p[bow],p[draw]
    def target(name, elbow, hand):
        return (p[name][0],elbow,hand)
    if back:
        aim_bow=target(bow,(46,73.8),(45.5,66))
        aim_draw=target(draw,(87.6,71.2),(75,63.4))
    else:
        aim_bow=target(bow,(82.1,84),(70.4,90.7))
        aim_draw=target(draw,(43,74.5),(56.6,65.8))
    tension=0.0
    pose_level=0.0
    arrow=False
    if row==1:
        for ix,n in enumerate((bow,draw)):
            offset=[-2.5,-1.05,1.,2.5,1.05,-1.][(f+ix*3)%6]*s
            a,b,c=p[n];p[n]=(a,shift(b,y=offset*.4),shift(c,y=offset))
    elif row==2:
        p[bow],p[draw]=aim_bow,aim_draw
        tension=pose_level=1.0;arrow=True
    elif row==3:
        # The release is at frame 0. The draw is the separate preceding row.
        pose_level=[1,.97,.88,.65,.37,.12][f]
        recoil=target(draw,shift(aim_draw[1],-1.35*s,-1.9),
                      shift(aim_draw[2],-3.0*s,-1.5 if not back else 1.5))
        p[bow]=mix3(idle_bow,aim_bow,pose_level)
        p[draw]=mix3(idle_draw,recoil,pose_level)
        tension=.12 if f==1 else 0
    elif row==4:
        # Take arrow over the string shoulder, bring it to the nocking point,
        # then draw to the cheek. Mirrored only in anatomy, not in the artwork.
        reach=target(draw,(64-17*s,66),(64+3*s,55))
        nock=target(draw,(64-19*s,80),(64+8*s,82 if not back else 72))
        if f<2:
            p[draw]=mix3(idle_draw,reach,[.60,1][f])
        elif f<4:
            p[draw]=mix3(reach,nock,[.48,1][f-2])
        else:
            p[draw]=mix3(nock,aim_draw,[.52,1][f-4])
        pose_level=[.04,.13,.30,.52,.81,1][f]
        p[bow]=mix3(idle_bow,aim_bow,pose_level)
        tension=[0,0,0,.10,.55,1][f]
        arrow=f>=3
    elif row==5:
        for i,n in enumerate((draw,bow)):
            phase=(f+i*3)%6
            # A raised hand stays on its rung during the downward pull; the
            # reaching arm releases low, passes outside the hood, then regrips.
            side=(-s if n==draw else s)
            x=64+side*[12,12,12,13.5,16,14][phase]
            y=[51.4,58.1,65.1,71.6,62.7,53.5][phase]
            a=p[n][0]
            elbow=(64+side*[16,17.6,18.5,19,23,18.7][phase],
                   [63.5,67.2,71.5,74.5,69.7,63.7][phase]+bob*.32)
            p[n]=(a,elbow,(x,y))
    return p,torso,(bow,draw),pose_level,tension,arrow


def draw_bow(dst, hand, nock, view, pose_level, tension, arrow, fired):
    # The bright ash curve and leather grip follow the left fist. The taut
    # string is independent, so the weapon really releases, not just the arm.
    s=-1 if view=="back" else 1
    x,y=hand
    top=(x+s*(-2+11*pose_level-1.6*tension),y-29+3*tension)
    bottom=(x+s*(-8-3.8*pose_level+2.5*tension),y+23-2*tension)
    mid=(x,y)
    def cubic(a,b,c,d):
        ts=[i/24 for i in range(25)]
        return [tuple((1-t)**3*u+3*(1-t)**2*t*v+3*(1-t)*t*t*w+t**3*z for u,v,w,z in zip(a,b,c,d)) for t in ts]
    points=cubic(top,(top[0]-2*s,top[1]+5),(x+3*s,y-11),mid)
    points+=cubic(mid,(x+.35*s,y+9),(bottom[0]+3*s,bottom[1]-3.4),bottom)[1:]
    brush=ImageDraw.Draw(dst)
    def line(ps,c,width):
        brush.line([(round(px*SS),round(py*SS)) for px,py in ps],fill=c,width=max(1,round(width*SS)),joint="curve")
    resting=mix(top,bottom,.52)
    string_nock=mix(resting,nock,tension)
    line([top,string_nock,bottom],"#76664c",1.05)
    line([shift(top,-.16),shift(string_nock,-.16),shift(bottom,-.16)],"#d5c9a8",.52)
    for i,(a,b) in enumerate(zip(points,points[1:])):
        t=i/(len(points)-1)
        w=1.1+1.95*sin(pi*t)**.65
        line([a,b],"#473426",w+.48)
        line([shift(a,-.17,-.12),shift(b,-.17,-.12)],"#b68753",w)
        line([shift(a,-.47,-.24),shift(b,-.47,-.24)],"#e4ba84",w*.40)
    for dy in (-1.7,-.8,.1,1.):
        line([(x-1,y+dy),(x+1.1,y+dy+.65)],"#5d4634",.8)
    if arrow or fired:
        # The arrow stays longitudinal. It is only present at release, not a
        # separately animated projectile, so the gameplay projectile is unchanged.
        if fired:
            a=shift(hand,0,s*3.5);tip=shift(hand,2.5*s,s*18)
        else:
            a=string_nock
            tip=(hand[0]+1.85*s,hand[1]+s*5.5)
        line([a,tip],"#6f5131",1.28);line([shift(a,-.2),shift(tip,-.2)],"#d6bd8b",.55)
        ux,uy,_=vunit(a,tip)
        line([a,shift(a,-1.1-ux*3,-uy*3)],"#d4ccac",1)
        arrowhead=(tip,shift(tip,-ux*2.5+uy,-uy*2.5-ux),shift(tip,-ux*2.5-uy,-uy*2.5+ux))
        brush.polygon([(round(px*SS),round(py*SS)) for px,py in arrowhead],fill="#88908a")


def render_pair(unit, view, row, frame, *, root):
    import build_army as rig
    if unit!="archer" or view not in ANCHORS or not (0<=row<7 and 0<=frame<6):
        raise ValueError((unit,view,row,frame))
    kit=wardrobe(Path(root),view)
    pose,torso,(bow,draw),level,tension,arrow=motion(view,row,frame)
    canvas=Image.new("RGBA",CANVAS)
    def limb(n):
        if view!="front" or row!=6 or frame==5 or not n.startswith("leg"):
            jointed(canvas,kit[n],ANCHORS[view][n],pose[n]);return
        # The original trial binds a whole boot to the shin. Under deep
        # compression this rotates the toe beneath the ground even when the
        # ankle is planted. Separate the SHOE, bending only the lower shank.
        entry=kit[n];box=entry["box"];aa,bb,cc=ANCHORS[view][n];A,B,C=pose[n]
        hi,lo=entry["segments"]
        bone(canvas,hi,box,aa,bb,A,B)
        ankle=mix(bb,cc,.53);actual=ankle
        alpha=np.asarray(lo.getchannel("A"))
        yy=(np.arange(lo.height)+.5)*box[3]/lo.height+box[1]
        fade=np.clip((yy-ankle[1]+.75)/1.5,0,1)[:,None]
        shin=lo.copy();sole=lo.copy()
        shin.putalpha(Image.fromarray(np.rint(alpha*(1-fade)).astype("uint8")))
        sole.putalpha(Image.fromarray(np.rint(alpha*fade).astype("uint8")))
        bone(canvas,shin,box,bb,ankle,B,actual)
        bone(canvas,sole,box,ankle,cc,actual,cc)
    def body_layer():
        if row!=6 or frame==5:
            part(canvas,kit["torso"],*torso)
            return
        # Tilt chest and hood together around the belt, not a translated cut-out.
        k=(2.,1.48,.55,.24,.09,0.)[frame];sg=-1 if view=="back" else 1
        box=kit["torso"]["box"];a=(64.,99.);b=(64.,57.)
        c=shift(a,*torso);ang=.072*k*sg
        d=shift(c,42*sin(ang),-42*cos(ang))
        bone(canvas,kit["torso"]["image"],box,a,b,c,d)
    def bow_layer():
        if row==5:
            # Slung diagonally across the back; the torso occludes the centre
            # in the front view. Both hands are entirely free to climb.
            x,y,w,h=kit["weapon"]["box"];a=(x+w*.61,y);b=(x+w*.33,y+h)
            bone(canvas,kit["weapon"]["image"],kit["weapon"]["box"],a,b,
                 (80+torso[0],52+torso[1]),(48+torso[0],102+torso[1]),.94)
        elif row in (0,1,6) or (row==4 and frame<2):
            dx=pose[bow][2][0]-ANCHORS[view][bow][2][0]
            dy=pose[bow][2][1]-ANCHORS[view][bow][2][1]
            if row==6 and frame!=5:
                k=(2.,1.48,.55,.24,.09,0.)[frame];sg=-1 if view=="back" else 1
                a=ANCHORS[view][bow][2];b=shift(a,0,-20)
                c=shift(a,dx,dy);angle=-.115*k*sg
                d=shift(c,20*sin(angle),-20*cos(angle))
                bone(canvas,kit["weapon"]["image"],kit["weapon"]["box"],a,b,c,d)
            else:part(canvas,kit["weapon"],dx,dy)
        else:
            draw_bow(canvas,pose[bow][2],pose[draw][2],view,level,tension,arrow,row==3 and frame==0)
    limb("leg_left");limb("leg_right")
    if row==5 and view=="front":bow_layer()
    if row in (2,3,4) and view=="back":
        bow_layer();limb(bow);limb(draw);body_layer()
    elif row==5 and view=="back":
        limb(bow);limb(draw);body_layer();bow_layer()
    else:
        if view=="back":limb(bow)
        body_layer()
        if row!=5:bow_layer()
        if view=="front":limb(bow)
        limb(draw)
    # Premultiplied filtering internally; convert back to straight RGBA for Godot.
    art=canvas.resize(FRAME,Image.Resampling.LANCZOS)
    return rig.cloth_split(art)
