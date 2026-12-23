"""Four articulated infantry views for Black Day's visual trial (painted, not simulation).

The original torso, individual complete legs and scabbard stay editable. Legs are
skinned as overlapping thigh/shin pieces, not an entire animated character. Arms
use the project's Blender upper arm, forearm and fist. A pike's puffed shoulder
is taken from the approved painted pikeman, independently of the arm's rotation.
Coordinates are image coordinates in the 192x144 cell, before the 0.49 game zoom.
"""

from functools import lru_cache
import json
from math import atan2, ceil, cos, floor, hypot, pi, radians, sin
from pathlib import Path

from PIL import Image, ImageChops, ImageColor, ImageDraw

import build_army as rig


S = 3
SIZE = (192, 144)
RS = Image.Resampling
LEGS = ("leg_left", "leg_right")  # Screen halves: left/right in this view.
MOTIONS = ("idle", "walk", "ready", "attack", "reload", "climb", "hit")
SWING_FOOT = (0., 0., 0., -3., -7., -4.)
SWING_KNEE = (0., 0., 0., .64, 1., .55)
CLIMB_FOOT = (0., 0., -1., -7.0, -13., -7.)
CLIMB_HAND = (43., 43., 46., 58., 67., 54.)
WEAPON_NAMES = {"swordsman": "arming", "pikeman": "pike"}
# The sword is presented edge-on halfway through the recovery; it never draws a
# sideways arc that would read as an east/west attack. Angles are screen-space.
SWORD_FRONT = ((102., .78), (101., .72), (107., .57), (134., .37), (-118., .60), (-108., .93))
# A hit is already in contact on frame zero; recover into the exact neutral stance.
# The first two hit phases are the author-approved double impulse.
# Every directional artist uses this amplitude once, not again per limb.
RECOIL = (2., 1.52, .58, .23, .08, 0.)
SWORD_BACK = ((-88., .78), (-86., .75), (-80., .62), (-63., .46), (-64., .72), (-72., .93))
PIKE_FRONT = ((83., .64), (83., .61), (88., .49), (108., .28), (-105., .50), (-101., .92))
PIKE_BACK = ((-87., .64), (-87., .61), (-85., .53), (-77., .49), (-77., .74), (-79., .92))


def front_hit_drop(frame):
    """Screen displacement of the loaded pelvis, not a jump away from camera."""
    return 3.4 * RECOIL[frame]


def front_hit_knee(frame, edge, lead):
    """Flex at a hip in compression; BOTH heels retain their original sockets."""
    weight = RECOIL[frame]
    return edge * (3.15 if lead else 2.10) * weight, (.55 if lead else .82) * weight


def add(a, b):
    return a[0] + b[0], a[1] + b[1]


def sub(a, b):
    return a[0] - b[0], a[1] - b[1]


def mul(a, k):
    return a[0] * k, a[1] * k


def unit(v):
    n = max(.001, hypot(*v))
    return v[0] / n, v[1] / n


def mix(a, b, t):
    return add(a, mul(sub(b, a), t))


def turn(v, theta):
    return v[0]*cos(theta) - v[1]*sin(theta), v[0]*sin(theta) + v[1]*cos(theta)


def perp(v):
    return -v[1], v[0]


@lru_cache(maxsize=180)
def rgba(path):
    with Image.open(path) as im:
        return im.convert("RGBA")


@lru_cache(maxsize=8)
def manifest(root, name):
    base = root / "assets/art/units/painted/views"
    desc = json.loads((base / "parts" / (name+".json")).read_text(encoding="utf8"))
    return {item["id"]: (base / item["path"], tuple(item["box"])) for item in desc["layers"]}


# Copy only a part's projected bounding rectangle, keeping its original alpha.
# ax and ay are the image-space x/y bases per source pixel. All coordinates
# remain fractional until this one high-resolution rasterization pass.
def stamp(dst, image, origin, ax, ay):
    x, y = origin; a, c = ax; b, d = ay; det = a*d-b*c
    if abs(det) < 1.e-8:
        return
    box = image.getbbox()
    if box is None:
        return
    x0, y0, x1, y1 = box
    corners = [(x+i*a+j*b, y+i*c+j*d) for i,j in ((x0,y0),(x1,y0),(x1,y1),(x0,y1))]
    left = max(0, floor(min(i for i,_ in corners)*S)-2)
    top = max(0, floor(min(j for _,j in corners)*S)-2)
    right = min(dst.width, ceil(max(i for i,_ in corners)*S)+2)
    bottom = min(dst.height, ceil(max(j for _,j in corners)*S)+2)
    if right <= left or bottom <= top:
        return
    ox, oy = left/S - x, top/S - y
    m = (d/det/S, -b/det/S, (d*ox-b*oy)/det,
         -c/det/S, a/det/S, (-c*ox+a*oy)/det)
    local = image.transform((right-left,bottom-top), Image.Transform.AFFINE, m, RS.BICUBIC)
    dst.alpha_composite(local,(left,top))


def rect(dst, im, box, anchor=(0.,0.), translate=(0.,0.), angle=0.):
    x,y,w,h = box
    pivoted = add(add(anchor,translate),turn((x-anchor[0],y-anchor[1]),angle))
    stamp(dst, im, pivoted, turn((w/im.width,0.),angle),turn((0.,h/im.height),angle))


def mapped_bone(dst, im, box, source_a, source_b, dst_a, dst_b, stretch_width=1.):
    src = sub(source_b,source_a); target=sub(dst_b,dst_a)
    u=unit(src); v=perp(u); q=unit(target); n=perp(q)
    k=hypot(*target)/max(.01,hypot(*src))
    def vec(z):
        return add(mul(q,(z[0]*u[0]+z[1]*u[1])*k),mul(n,(z[0]*v[0]+z[1]*v[1])*stretch_width))
    origin=add(dst_a,vec(sub(box[:2],source_a)))
    stamp(dst, im, origin, vec((box[2]/im.width,0.)),vec((0.,box[3]/im.height)))


@lru_cache(maxsize=24)
def flex_leg(path):
    """Two complete load-bearing volumes at a knee, with ~5 native px overlap.

    Both artists' legs already have a fully painted clothed knee. Do not split
    them at one scanline: the overlapping patches rotate about the SAME joint.
    """
    raw=rgba(path); w,h=raw.size
    def piece(upper):
        a=raw.getchannel("A"); mask=Image.new("L",(1,h))
        values=[]
        for i in range(h):
            v=(i+.5)/h
            f=(.604-v)/.042 if upper else (v-.418)/.046
            values.append(round(255*max(0.,min(1.,f))))
        mask.putdata(values); out=raw.copy()
        out.putalpha(ImageChops.multiply(a,mask.resize((w,h))))
        return out
    return piece(True),piece(False)


@lru_cache(maxsize=50)
def limb(root,name,dye):
    base=root/"assets/art/units/gear"
    im=rgba(base/("arm_"+name+".png")).copy()
    with Image.open(base/("arm_"+name+"_dye.png")) as dye_im:
        dye_weights=dye_im.convert("L").tobytes()
    tint=ImageColor.getrgb(dye); pixels=[]
    for (r,g,b,a),m in zip(im.getdata(),dye_weights):
        if m and a:
            weight=m/255.; light=(r+g+b)/(3*205.)
            rgb=tuple(round(v+(min(255,t*light)-v)*weight) for v,t in zip((r,g,b),tint))
        else:
            rgb=(r,g,b)
        pixels.append((*rgb,a))
    im.putdata(pixels)
    return im


@lru_cache(maxsize=4)
def puff(root):
    # The actual round, slashed sleeve on Black Day's painted side-view trooper.
    # Its far edge borders the cuirass. Trace the seam rather than a rectangular
    # crop, or the stage-one flat shoulder will return when the arm rotates.
    im=rgba(root/"assets/art/units/painted/pikeman.png")
    sx,sy=im.width/214.,im.height/360.
    outline=((1,167),(4,152),(11,140),(22,131),(35,125),(50,121),
             (63,123),(76,129),(86,136),(95,147),(99,158),(100,170),
             (97,181),(91,192),(82,201),(69,208),(53,213),(39,212),
             (24,208),(14,201),(6,193),(2,182))
    mask=Image.new("L",im.size);ImageDraw.Draw(mask).polygon(
        [(round(x*sx),round(y*sy)) for x,y in outline],fill=255)
    out=im.copy();out.putalpha(ImageChops.multiply(im.getchannel("A"),mask))
    return out.crop(out.getbbox())


@lru_cache(maxsize=8)
def weapon_art(root,kind,hilt_only):
    im=rgba(root/"assets/art/units/gear"/("weapon_"+WEAPON_NAMES[kind]+".png"))
    # Stock weapons have a subtle dark lip, also present in the side atlas.
    from PIL import ImageFilter
    rim=im.getchannel("A").filter(ImageFilter.MaxFilter(rig.WEAPON_RIM))
    framed=Image.new("RGBA",im.size,(*ImageColor.getrgb(rig.INK),0))
    framed.putalpha(rim.point(lambda x:x*rig.WEAPON_RIM_ALPHA//255));framed.alpha_composite(im)
    if hilt_only:
        # Blade goes INSIDE the sheath; only the stock hilt and crossguard appear.
        m=Image.new('L',im.size);ImageDraw.Draw(m).rectangle((0,0,im.width//2+50,im.height),fill=255)
        framed.putalpha(ImageChops.multiply(framed.getchannel("A"),m))
    return framed


def segment(dst,im,a,b,width,length=14.,margin=5.,half=8.):
    direction=unit(sub(b,a));normal=perp(direction)
    if rig.lit_flip(a,b):normal=mul(normal,-1)
    along=mul(direction,hypot(*sub(b,a))*(length+2*margin)/length/im.width)
    across=mul(normal,2*half*width/im.height)
    origin=sub(sub(a,mul(along,im.width*margin/(length+2*margin))),mul(across,im.height/2))
    stamp(dst,im,origin,along,across)


def weapon_stamp(dst,root,kind,origin,theta,reach,hilt_only=False):
    im=weapon_art(root,kind,hilt_only);d=(cos(radians(theta)),sin(radians(theta)))
    ax=mul(d,reach/8);ay=mul(perp(d),1/8)
    o=sub(sub(origin,mul(ax,im.width/2)),mul(ay,im.height/2))
    stamp(dst,im,o,ax,ay)


def posed(unit_id,view,row,frame):
    front=view=="front"; sword=unit_id=="swordsman";sgn=1 if front else -1
    if row==4:row=0
    p=2*pi*frame/6; n=frame
    move=(0.,-.48*sin(p)); roll=.005*sin(p)
    if row==1:
        move=(1.2*cos(p),-.9*abs(sin(p)));roll=.018*cos(p)
    elif row==2:
        move=(-1.15 if front else 1.15,-.5);roll=radians(-2.*sgn)
    elif row==3:
        move=((.8,-.3,.1,0.,-.5,0.)[n]*sgn,(1.0,.8,.3,-.25,-.5,0.)[n]*sgn)
        roll=radians((3.2,3.5,2.1,.8,-.8,0.)[n]*sgn)
    elif row==5:
        move=(1.20*cos(p),-2.8-1.6*abs(sin(p)));roll=.040*cos(p)
    elif row==6:
        k=RECOIL[n]
        move=(1.30*k*sgn, front_hit_drop(n) if front else -5.75*k*sgn)
        roll=radians(3.25*sgn*k)
    anchor=(64.,88.)
    def torso(z):return add(add(anchor,move),turn(sub(z,anchor),roll))
    if sword:
        arm_r=((51.,67.),(45.,78.2),(50.6,79.)) if front else ((76.,67.5),(82.4,78.6),(78.,79.5))
        arm_l=((77.,67.),(81.1,79.),(78.1,89.3)) if front else ((52.0,66.0),(47.,79.3),(49.3,88.8))
        theta=-108. if front else -72.;reach=.93
    else:
        arm_r=((52.,67.0),(46.,79.),(57.,86.)) if front else ((76.,67.),(83.,79.),(71.,86.))
        arm_l=((76.,67.),(70.,80.8),(54.9,75.2)) if front else ((52.,67.),(57.5,80.8),(73.1,75.2))
        theta=-101. if front else -79.;reach=.92
    sr,er,hr=list(map(torso,arm_r));sl,el,hl=list(map(torso,arm_l))
    if row==0:
        hr=add(hr,(.35*sin(p),-.15*sin(p)));theta+=.75*sin(p)
        if sword:hl=add(hl,(-.23*sin(p),.17*sin(p)))
    elif row==1:
        hr=add(hr,(.45*sgn*sin(p),1.9*cos(p)*sgn))
        er=add(er,(-.28*sgn*sin(p),1.0*cos(p)*sgn))
        hl=add(hl,(-.45*sgn*sin(p),-2.15*cos(p)*sgn))
        el=add(el,(.33*sgn*sin(p),-.92*cos(p)*sgn))
        theta+=2.4*cos(p)
    elif row in (2,3):
        t=1. if row==2 else (1.,.90,.66,.39,.15,0.)[n]
        if sword:
            if row==2:
                hr=(48.,62.5) if front else (81.,70.)
                er=(42.,68.) if front else (88.,76.)
                theta,reach=(-141.,.80) if front else (-38.,.75)
            else:
                hr=mix(hr,(44.8,85.5) if front else (76.,65.0),t)
                er=mix(er,(42.8,76.5) if front else (81.,71.),t)
                theta,reach=(SWORD_FRONT if front else SWORD_BACK)[n]
            hl=mix(hl,(73.,77.) if front else (53.,77.),t*.9)
        else:
            if row==2:
                hr=(53.5,81.5) if front else (75.,82.)
                er=(44.,74.) if front else (83.,76.)
                theta,reach=(75.,.46) if front else (-82.,.45)
            else:
                hr=mix(hr,(59.5,87.5) if front else (70.,68.),t)
                er=mix(er,(51.,77.) if front else (81.,73.),t)
                theta,reach=(PIKE_FRONT if front else PIKE_BACK)[n]
            el=mix(el,(75.,83.) if front else (54.,73.),t)
    elif row==6:
        k=RECOIL[n]
        # Brace with the elbows and let the wrist/weapon lag behind the chest.
        er=add(er,(-2.8*k*sgn, -.4*k*sgn))
        hr=add(hr,(-2.2*k*sgn, 2.4*k*sgn))
        el=add(el,(2.5*k*sgn, -.9*k*sgn))
        hl=add(hl,(2.8*k*sgn, 2.1*k*sgn))
        theta+=(11.0 if sword else 7.0)*k*sgn
        if front and not sword:
            # Recoil shortens a raised pike in depth and carries it clear of
            # the head. Do not let the butt stab through the planted shoe.
            theta-=13.*k;reach*=1.-.13*k
    if not sword:
        d=(cos(radians(theta)),sin(radians(theta)))
        hl=add(hr,mul(d,11.4*(.80 if row in (2,3) else 1.)))
    if row==5:
        # Alternating reaching and fixed rungs, with no hand-held sword/pike.
        phases=(n,(n+3)%6);ss=(sr,sl)
        for j,side in enumerate(('right','left')):
            e=phases[j];x=(50. if ss[j][0]<64 else 78.)
            hand=(x+(.6 if x<64 else -.6)*sin(e*pi/3),CLIMB_HAND[e])
            elbow=(x+(-4.7 if x<64 else 4.7),60.+(CLIMB_HAND[e]-50)*.58)
            if j==0:hr,er=hand,elbow
            else:hl,el=hand,elbow
    return dict(fr=front,row=row,move=move,roll=roll,anchor=anchor,torso=torso,
                sr=sr,er=er,hr=hr,sl=sl,el=el,hl=hl,theta=theta,reach=reach)

def draw_legs(dst,name,meta,state,n):
    row=state['row'];front=state['fr'];s=1. if front else -1.
    anchors=[]
    for i,label in enumerate(LEGS):
        path,box=meta[label]; x,y,w,h=box
        p0=(x+w*(.65 if i==0 else .35),y+1.)
        pk=(x+w*.49,y+h*.51)
        pf=(x+w*(.32 if i==0 else .68),y+h-.5)
        t=(n+(3 if i else 0))%6; edge=(-1 if i==0 else 1)
        hip=state['torso'](p0)
        foot=pf; knee=add(pk,mul(state['move'],.42))
        if row==1:
            # Each boot stays put through three support frames. The other
            # travels seven depth pixels, flexing at the knee, then replants.
            f=SWING_KNEE[t];foot=add(pf,(edge*.65*f,SWING_FOOT[t]))
            knee=add(knee,(edge*(1.25+1.9*s)*f,(-2.3+1.0*s)*f))
        elif row in (2,3):
            t=1. if row==2 else (1.,.9,.65,.42,.18,0.)[n]
            lead=0 if front else 1
            if i==lead:
                foot=add(pf,(edge*.95*t,(-1.15 if row==2 else 2.65*s)*t))
                knee=add(knee,(edge*1.9*t,(.7+1.4*s)*t))
            else:
                knee=add(knee,(edge*.6*t,1.2*t))
        elif row==6:
            # Longitudinal recoil flexes both knees without sliding either boot.
            k=RECOIL[n]
            lead = i == (0 if front else 1)
            knee=add(pk,front_hit_knee(n,edge,lead) if front else
                     (edge*(2.6 if lead else 1.55)*k, -(1.85 if lead else .8)*s*k))
        elif row==5:
            f=-CLIMB_FOOT[t]/11.
            foot=add(pf,(edge*(-1.4*f),CLIMB_FOOT[t]-1.0))
            knee=add(knee,(edge*(2.1+2.3*s)*f,-4.0*f))
        # Full round knee overlap is on the anatomical distal thigh/proximal calf.
        thigh,shin=flex_leg(path)
        mapped_bone(dst,shin,box,pk,pf,knee,foot)
        mapped_bone(dst,thigh,box,p0,pk,hip,knee)
        anchors.append(foot)
    return anchors


def draw_arm(dst,root,kind,kindpart,s,e,h,front,primary=False):
    is_pike=kind=='pikeman'
    # These are the same pigment stocks as the approved stance. The unslashed
    # arms never get steel painted onto their sleeves by a palette substitution.
    blue='#293d95' if not is_pike else '#253e95'
    width=1.04 if not is_pike else 1.06
    if kindpart=='upper':
        start=mix(s,e,-.16)  # Leave painted volume *inside* both shoulder sockets.
        segment(dst,limb(root,'upper_sleeve',blue),start,e,width*(.95 if is_pike else 1.))
        if is_pike:
            # Hand-cut circular material cap from the original. Not a scaled
            # angular puffy upper-arm stick. The bulb turns just a few degrees.
            pos=mix(s,e,.21)
            a=radians(max(-12.,min(12.,(e[0]-s[0])*1.15)))
            rect(dst,puff(root),(pos[0]-6.8,pos[1]-6.9,13.6,13.8),pos,angle=a)
    elif kindpart=='fore':
        segment(dst,limb(root,'fore_sleeve' if is_pike else 'fore_vambrace',blue),
                mix(e,h,-.10),h,width*.91)
    else:
        direction=unit(sub(h,e)); center=add(h,mul(direction,1.7))
        segment(dst,limb(root,'fist_bare' if is_pike else 'fist_gauntlet','#bd8b68'),
                sub(center,mul(direction,7*width)),add(center,mul(direction,7*width)),
                width,14.,0.,7.)


def swordbelt_hanger(dst,state):
    """Two visible leather tabs hold the empty scabbard on its rear belt."""
    draw=ImageDraw.Draw(dst)
    def patch(points,col):
        draw.polygon([tuple(round(x*S) for x in state['torso'](p)) for p in points],fill=col)
    patch(((61,82),(62,84),(49.8,89.4),(48.9,87.1)), '#4c382d')
    patch(((60.8,82.3),(61.2,83),(49.8,88),(49.5,87.4)), '#846044')
    patch(((55.7,82.5),(57.1,83.9),(49.1,90.2),(47.9,89.4)), '#614a34')
    patch(((49.5,86),(50.8,86.7),(49.4,89.3),(48.1,88.8)), '#a18758')


def render(unit_id,view,row,frame,root):
    if unit_id not in WEAPON_NAMES or view not in ('front','back') or row not in range(7) or frame not in range(6):
        raise ValueError((unit_id,view,row,frame))
    if view=="front" and row==6 and frame==5:
        return render(unit_id,view,0,0,root)
    name=unit_id+'_'+view;meta=manifest(root,name);state=posed(unit_id,view,row,frame)
    dst=Image.new('RGBA',(SIZE[0]*S,SIZE[1]*S));front=state['fr'];sword=unit_id=='swordsman'
    # Zero-drift feet are painted independently of the moving waist.
    anchors=draw_legs(dst,name,meta,state,frame)
    if front and row==6:
        # The shin rotates about the ankle, but a shoe resting on the ground
        # does not rotate with it. Blend at the boot-top into its fixed sole.
        rest=Image.new("RGBA",dst.size);draw_legs(rest,name,meta,posed(unit_id,view,0,0),0)
        band=Image.new("L",(1,dst.height));band.putdata([
            round(255*max(0.,min(1.,(y/S-116.5)/2.1))) for y in range(dst.height)])
        dst=Image.composite(rest,dst,band.resize(dst.size))
    project=state['torso']; theta=state['theta']; reach=state['reach']
    def static_part(label):
        path,box=meta[label]
        rect(dst,rgba(path),box,state['anchor'],state['move'],state['roll'])
    def arm(side,parts):
        s,e,h=tuple(state[k+side] for k in ('s','e','h'))
        for p in parts:draw_arm(dst,root,unit_id,p,s,e,h,front,side=='r')
    def arms(side):arm(side,('upper','fore'))
    def held():weapon_stamp(dst,root,unit_id,state['hr'],theta,reach)
    if state['row']==5:
        if not sword:
            # The slung pike follows the back/hips; both hands are now free.
            # Draw under the chest when seen from the front, above the back
            # when seen from behind, with no second copy at either hand.
            def slung():
                weapon_stamp(dst,root,unit_id,project((64,84)),(-99 if front else -81),.91)
            if front:slung()
        if sword and front:static_part('scabbard')
        static_part('torso')
        if not sword and not front:slung()
        if sword:
            if not front:
                static_part('scabbard');swordbelt_hanger(dst,state)
            mouth=(78,83) if front else (50,83)
            # Stock grip sits three pixels above the empty sheath throat.
            d=unit((5.,20.) if front else (-10.,21.))
            weapon_stamp(dst,root,unit_id,project(sub(mouth,mul(d,4.8))),
                         atan2(d[1],d[0])*180/pi,.70,True)
        for side in ('l','r'):arms(side);arm(side,('hand',))
    elif front:
        if sword:static_part('scabbard')
        static_part('torso')
        arms('l');arms('r');held()
        arm('l',('hand',));arm('r',('hand',))
    else:
        # Left wrist crosses in FRONT of a back-facing pikeman (hidden from
        # camera), but the left shoulder cap remains in front of the silhouette.
        if not sword:arm('l',('fore','hand'))
        held();static_part('torso')
        if sword:
            static_part('scabbard');swordbelt_hanger(dst,state)
        arm('l',('upper',))
        if sword:arm('l',('fore','hand'))
        arms('r');arm('r',('hand',))
    color=dst.resize(SIZE,RS.LANCZOS)
    # Keep truly empty pixels zeroed; a single premultiplied resize produces
    # straight (not premultiplied) RGBA again.
    solid=color.getchannel('A').point(lambda v: 255 if v else 0)
    color=Image.composite(color,Image.new('RGBA',SIZE),solid)
    return color,anchors,state


def render_pair(unit, view, row, frame, *, root):
    """Return native neutral RGBA + straight-alpha, red/green-channel cloth mask."""
    color,_,_=render(unit,view,row,frame,Path(root))
    # The catalog's painterly swatch becomes the same neutral textile/mask as
    # stock side bakes, including legitimate antialiased coverage on the edge.
    body,mask=rig.cloth_split(color)
    mask.putalpha(body.getchannel('A'))
    return body,mask


def pose_info(unit, view, row, frame, *, root):
    """Analytic landmarks on the *assembled* frame, for semantic timing QA."""
    _,feet,st=render(unit,view,row,frame,Path(root))
    return {'sole_centres':feet,'wrist_r':st['hr'],'wrist_l':st['hl'],
            'weapon_angle_deg': st['theta'], 'projected_reach':st['reach'],
            'weapon_held':st['row']!=5}
