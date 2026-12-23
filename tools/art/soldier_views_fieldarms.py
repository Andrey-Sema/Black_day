"""Directional peasant/line infantry: original painted turnarounds on the same
jointed limb, boot and weapon conventions as the trial. No simulated game logic.

The height and suit for each entry come from its OWN side-facing standing art.
Both views use the same world-right grip; the rear is not a flipped front.
"""
from dataclasses import dataclass
from functools import lru_cache
from math import atan2, cos, pi, radians, sin
from pathlib import Path

from PIL import Image, ImageColor, ImageDraw, ImageChops

import build_army as rig
import soldier_views_melee as joints
import soldier_views_clotharm as tailoring


@dataclass(frozen=True)
class Suit:
    crown: int
    waist: int
    width: int
    crest_to_shoulder: int
    shoulders: float
    gait: float
    weapon: str
    motion: str
    sleeve: str
    hose: str
    boot: str
    plate: bool = False


SUITS = {
    "militia": Suit(50, 99, 34, 19, 12, .87, "club", "club",
                    "#294987", "#625b4f", "#785337"),
    "spearman": Suit(48, 101, 33, 20, 12, .93, "spear", "spear",
                    "#d3bea0", "#716456", "#785d43"),
    "halberdier": Suit(43, 99, 38, 22, 14, 1.05, "halberd", "hew",
                      "#314888", "#606444", "#5f4836", True),
}
UNITS = tuple(SUITS)
DELTA = (1., .87, .59, .34, .12, 0.)


def moved(p, dx=0., dy=0.):
    return (p[0] + dx, p[1] + dy)


def tint(rgb, amount):
    return tuple(round(min(255,max(0,c*amount))) for c in ImageColor.getrgb(rgb))


def vertices(points):
    return [tuple(round(v*joints.S) for v in p) for p in points]


def line(draw, points, color, width):
    draw.line(vertices(points), fill=color, width=max(1,round(width*joints.S)),joint="curve")


def poly(draw, points, color):
    draw.polygon(vertices(points),fill=color)


def boot(draw, p, edge, fore, s):
    x,y=p; v=1 if fore else -1
    # A front rounded toe catches light. Rear exposes a heel block and pull seam.
    if fore:
        shape=[(-3,-6),(2,-6),(3.4,-3),(4.0,-1.5),(3.3,.0),(-3.8,.0),(-4.4,-1.2),(-4.1,-2.8),(-2.8,-4.4)]
    else:
        shape=[(-2.8,-6.6),(2.3,-6.5),(2.7,-3.7),(3.3,-2.2),(3.1,0),(-3.8,0),(-4,-2),(-2.7,-4)]
    def pt(a,b):return x+a*(1+edge*.025),y+b
    pts=[pt(a,b) for a,b in shape]
    poly(draw,pts,tint(s.boot,.95))
    line(draw,[pt(-3.6,-.7),pt(-.2,-.2),pt(3.4,-.65)],tint(s.boot,.57),1.15)
    line(draw,[pt(-2.5,-4.3),pt(-1.5,-3.1),pt(1,-2.6)] if fore else [pt(-.5,-5.5),pt(-.7,-2.2)],tint(s.boot,1.31),.7)
    if s.plate and fore:
        line(draw,[pt(-2.6,-4.6),pt(-.3,-4.1),pt(.9,-3.4)],"#babbb2",.75)


def foreleg(draw, hip, knee, foot, fore, s):
    # Smooth, overlapping painted cylinder bands; the knee and ankle keep their
    # own centres. Their rotation must never distort the rested sole.
    def tube(a,b,w0,w1,col):
        d=joints.unit(joints.sub(b,a));n=joints.perp(d)
        if n[0]>0:n=joints.mul(n,-1.)
        for i in range(11):
            u=(i/11)*2-1;v=((i+1)/11)*2-1
            light=.64+.46*sin(pi*(i+.5)/11)+.16*(i/11)
            points=[joints.add(a,joints.mul(n,w0*u)),joints.add(a,joints.mul(n,w0*v)),
                    joints.add(b,joints.mul(n,w1*v)),joints.add(b,joints.mul(n,w1*u))]
            poly(draw,points,tint(col,light))
    ankle=moved(foot,0,-3.4)
    tube(hip,knee,4.6 if s.plate else 4.25,3.1,("#3c4776" if s.motion=="spear" else s.hose))
    tube(moved(knee,0,-1.55),ankle,3.55,2.65,("#82908c" if s.plate else s.boot))
    if s.motion=="club":
        # A pair of wool garters closes each boot; leave leather below exposed.
        for a,b in ((.12,.32),(.37,.50)):
            tube(joints.mix(knee,ankle,a),joints.mix(knee,ankle,b),3.65,3.48,"#273958")
    if s.plate:
        line(draw,[moved(knee,-.8,.6),moved(ankle,-.7,.4)],"#c0c4b4",.83)
        x,y=knee
        poly(draw,[(x-3.3,y-1),(x-1.6,y-3),(x+1.7,y-2.4),(x+3.4,y),
                   (x+1.7,y+2.4),(x-2,y+2.2)],"#707a70")
        line(draw,[(x-2.2,y-.8),(x-.7,y-2.1),(x+1.7,y-1.8)],"#c6c8bb",.72)
    elif fore:
        line(draw,[moved(knee,-2.6,2.7),moved(knee,1.8,3.4)],tint(s.boot,1.14),.83)


def socket_pose(s, front, row, f):
    sign=1 if front else -1; w=s.shoulders; p=f*pi/3.
    logical=0 if row==4 else row
    by=0.; bx=0.; roll=0.
    if logical==0:
        by=-.43*sin(p);roll=.004*sin(p)
    elif logical==1:
        bx=1.05*cos(p);by=-.7*abs(sin(p));roll=.017*cos(p)
    elif logical==2:
        bx=-.75*sign;by=.65;roll=-.026*sign
    elif logical==3:
        bx=.67*sign*DELTA[f];by=1.0*sign*DELTA[f];roll=.048*sign*DELTA[f]
    elif logical==5:
        by=-2.0-1.45*abs(sin(p));bx=1.1*cos(p);roll=.038*cos(p)
    elif logical==6:
        k=joints.RECOIL[f];by=joints.front_hit_drop(f) if front else -5.4*k*sign;bx=1.25*k*sign;roll=.057*k*sign
    centre=(64.,s.waist-8.5)
    def trunk(pt):return joints.add(joints.add(centre,(bx,by)),joints.turn(joints.sub(pt,centre),roll))
    sr=trunk((64.-sign*w,s.crown+s.crest_to_shoulder));sl=trunk((64.+sign*w,s.crown+s.crest_to_shoulder))
    if s.motion=="club":
        er=moved(sr,-5.1*sign,12.3);hr=moved(sr,-4.5*sign,19.)
        el=moved(sl,3.8*sign,12.2);hl=moved(sl,1.9*sign,22.5)
        theta=-113 if front else -67; reach=.92
    else:
        er=moved(sr,-6.*sign,13.3);hr=moved(sr,3.2*sign,23.0)
        el=moved(sl,-3.2*sign,13.2);hl=(64.,s.crown+34)
        theta=(-104 if front else -76)+(1.0 if s.motion=="hew" else -1.)*sign;reach=.95
    if logical in (0,1):
        drift=(1.5*cos(p) if logical else .32*sin(p))
        hr=moved(hr,0,drift);hl=moved(hl,0,-drift);el=moved(el,.25*sin(p),-.65*drift)
        theta += (.7 if not logical else 2.3)*sin(p)
    if logical in (2,3):
        k=1 if logical==2 else DELTA[f]
        if logical==2:
            # Club goes up for a short, nervous blow; polearm guards differ:
            # the spearman points early, the halberdier winds the axe-head high.
            if s.motion=="club":
                hr=moved(sr,-6.2*sign,-5.0);er=moved(sr,-9.3*sign,4.8)
                theta,reach=(-121 if front else -59),.94
            elif s.motion=="hew":
                hr=moved(sr,-3.3*sign,8.6);er=moved(sr,-8.8*sign,10.6)
                theta,reach=(-126 if front else -54),.80
            else:
                hr=moved(sr,2*sign,17.6);er=moved(sr,-8*sign,11.6)
                theta,reach=(105 if front else -79),.51
        else:
            # A longitudinal contact at frame zero. Keep the iron outside the
            # boot silhouette so it still reads at 0.49x in the same team colour.
            if s.motion=="club":
                strike,rat=(106 if front else -78),.89
                h=moved(sr,-5.6*sign,13.7 if front else -3.2)
            elif s.motion=="hew":
                strike,rat=(103 if front else -84),.73
                h=moved(sr,-1.5*sign,20. if front else -1.8)
            else:
                strike,rat=(94 if front else -85),.70
                h=moved(sr,-1.1*sign,21. if front else -2.)
            hr=joints.mix(hr,h,k)
            er=joints.mix(er,moved(sr,-8.2*sign,(11 if front else 6.5)),k)
            if front:
                theta=(strike,strike-2,strike+8,128,-122,theta)[f]
                reach=(rat,rat*.94,rat*.74,.38,.63,reach)[f]
            else:
                theta=(strike,strike+2,strike+5,-65,-66,theta)[f]
                reach=(rat,rat*.96,rat*.78,.47,.68,reach)[f]
        if s.motion=="club":hl=joints.mix(hl,moved(sl,-4.4*sign,12.),k)
    if logical==6:
        k=joints.RECOIL[f];er=moved(er,-2.6*sign*k,-.8*k)
        hr=moved(hr,-2.4*sign*k,2.1*k*sign);el=moved(el,2.5*k*sign,-.9*k)
        hl=moved(hl,2.6*k*sign,2.1*k*sign);theta+=8.5*k*sign
        if front and s.weapon in ("spear","bill"):
            # Keep the tail behind the hip while the body sits into its knees.
            theta-=13.*k;reach*=1.-.15*k
    if s.motion!="club":
        d=(cos(radians(theta)),sin(radians(theta)))
        hl=joints.add(hr,joints.mul(d,10.8*reach));el=moved(sl,-2.2*sign,13.7)
    if front and s.weapon=="halberd" and logical!=5:
        # Bringing the grip toward the sternum lets both anatomical elbows
        # flex: the far forearm was a 25 px flat bar crossing the breastplate.
        shift=6.5 if logical in (0,1) else 4.2 if logical in (2,3) else 5.4
        hr=moved(hr,shift,0)
        shaft=(cos(radians(theta)),sin(radians(theta)))
        # In a descending blow the support palm is on the heel of the shaft.
        along=-9.0 if shaft[1]>.20 else 11.3
        hl=joints.add(hr,joints.mul(shaft,along*reach))
        er=tailoring.two_link(sr,hr,-1,14.4,14.2)
        el=tailoring.two_link(sl,hl,1,15.2,15.6)
    if logical==5:
        for j,sh in enumerate((sr,sl)):
            q=(f+3*j)%6;lateral=-sign if j==0 else sign
            hand=(64+lateral*(s.shoulders+1.3),s.crown-2.+(joints.CLIMB_HAND[q]-43.))
            elbow=(sh[0]+lateral*6.4,sh[1]-.5+(hand[1]-sh[1])*.53)
            if not j:hr,er=hand,elbow
            else:hl,el=hand,elbow
    return dict(front_view=front,trunk=trunk,shift=(bx,by),centre=centre,roll=roll,row=logical,front_hit_crouch=front and row==6,
                sr=sr,er=er,hr=hr,sl=sl,el=el,hl=hl,theta=theta,reach=reach)


def draw_leg(dst,s,st,front,f,i):
    edge=-1 if i==0 else 1; q=(f+3*i)%6; sign=1 if front else -1
    hip=st["trunk"]((64+edge*s.shoulders*.44,s.waist-6.5))
    pos=s.shoulders*.69
    toe=(64+edge*pos,121.); knee=(64+edge*pos*.9,108.5)
    kshift=joints.mul(st['shift'],.4)
    knee=joints.add(knee,kshift)
    if st["row"]==1:
        k=joints.SWING_KNEE[q];toe=moved(toe,edge*.49*k,joints.SWING_FOOT[q]*s.gait)
        knee=moved(knee,edge*2.25*k,(-1.8+.7*sign)*k)
    elif st["row"] in (2,3):
        k=1. if st["row"]==2 else DELTA[f]
        if i==(0 if front else 1):
            toe=moved(toe,edge*.76*k,(-1.25 if st['row']==2 else 2.15*sign)*k)
            knee=moved(knee,edge*1.48*k,1.7*sign*k)
    elif st["row"]==5:
        k=-joints.CLIMB_FOOT[q]/13.
        toe=moved(toe,-edge*1.36*k,joints.CLIMB_FOOT[q]-.85)
        knee=moved(knee,edge*(1.95+2.5*sign)*k,-3.75*k)
    elif st["row"]==6:
        k=joints.RECOIL[f];lead=i==(0 if front else 1)
        if st.get("front_hit_crouch"):
            bend=joints.front_hit_knee(f,edge,lead)
            knee=(64+edge*pos*.9+bend[0],108.5+bend[1])
        else:
            knee=moved(knee,edge*(2.4 if lead else 1.5)*k,-(1.65 if lead else .70)*k*sign)
    draw=ImageDraw.Draw(dst);foreleg(draw,hip,knee,toe,front,s);boot(draw,toe,edge,front,s)


def arm_layer(dst,root,unit,s,st,side,hand=False,low=True,upper=True):
    sh,el,hr=(st[k+side] for k in ('s','e','h'))
    style=rig.ARMS[unit]; tint_=s.sleeve
    if upper and not hand:joints.segment(dst,joints.limb(root,'upper_'+style[0],tint_), joints.mix(sh,el,-.08),el,1.00)
    if low and not hand:
        if unit=="halberdier" and st.get("front_view"):
            # The above-hand cuff is wrinkled blue wool; keep the steel cuirass
            # and the original plate/puff above the elbow, not a flat blue bar.
            tailoring.cloth(dst,el,hr,palette="#3b5283",weight=1.11,heading=-1 if side=="r" else 1)
        else:
            joints.segment(dst,joints.limb(root,'fore_'+style[1],tint_),joints.mix(el,hr,-.1),hr,.91)
    if low and not hand and unit=="spearman":
        # Rolled linen above a dark navy cuff; the cream upper shirtsleeve is
        # the spearman's distinguishing costume and must remain untouched.
        cuff=joints.limb(root,'fore_'+style[1],"#253e68")
        joints.segment(dst,cuff,joints.mix(el,hr,.11),hr,.96)
    if hand and unit=="halberdier" and st.get("front_view") and st['row']!=5:
        axis=(cos(radians(st["theta"])),sin(radians(st["theta"])))
        tailoring.gauntlet(dst,hr,axis,right=side=="r",front=True,light="#90734c")
        return
    if hand:
        d=joints.unit(joints.sub(hr,el));c=moved(hr,d[0]*1.7,d[1]*1.7)
        joints.segment(dst,joints.limb(root,'fist_'+style[2],rig.HUMAN_SKIN),joints.sub(c,joints.mul(d,7)),joints.add(c,joints.mul(d,7)),1,14.,0.,7.)


def prop(dst,s,grip,theta,reach):
    im=rig.weapon_picture(s.weapon)
    if im is None:raise ValueError(s.weapon+' has no painted weapon')
    direction=(cos(radians(theta)),sin(radians(theta)))
    ax=joints.mul(direction,reach/rig.WEAPON_DENSITY)
    ay=joints.mul(joints.perp(direction),1/rig.WEAPON_DENSITY)
    origin=joints.sub(joints.sub(grip,joints.mul(ax,im.width/2)), joints.mul(ay,im.height/2))
    joints.stamp(dst,im,origin,ax,ay)


def render_pair(unit,view,row,frame,*,root):
    if unit not in SUITS or view not in ('front','back') or row not in range(7) or frame not in range(6):
        raise ValueError((unit,view,row,frame))
    if view=='front' and row==6 and frame==5:
        return render_pair(unit,view,0,0,root=root)
    root=Path(root);s=SUITS[unit];front=view=='front'
    st=socket_pose(s,front,row,frame);dst=Image.new('RGBA',(192*joints.S,144*joints.S))
    for i in (0,1):draw_leg(dst,s,st,front,frame,i)
    def torso():
        im=joints.rgba(root/'assets/art/units/painted/views'/f'{unit}_{view}.png')
        joints.rect(dst,im,(64-s.width*.5,s.crown,s.width,s.waist-s.crown),
                    st['centre'],st['shift'],st['roll'])
    def slung():
        prop(dst,s,st['trunk']((64,83)), -108 if front else -72, .76)
    def arms(side):arm_layer(dst,root,unit,s,st,side)
    def hand(side):arm_layer(dst,root,unit,s,st,side,hand=True)
    def held():prop(dst,s,st['hr'],st['theta'],st['reach'])
    if row==5:
        if front:slung()
        torso()
        if not front:slung()
        for side in ('l','r'):arms(side);hand(side)
    elif front:
        torso();arms('l');arms('r');held();hand('l');hand('r')
    else:
        if s.motion!='club':arm_layer(dst,root,unit,s,st,'l',upper=False);hand('l')
        held();torso()
        arm_layer(dst,root,unit,s,st,'l',low=s.motion=='club')
        if s.motion=='club':hand('l')
        arms('r');hand('r')
    color=dst.resize(joints.SIZE,Image.Resampling.LANCZOS)
    alpha=color.getchannel('A');color=Image.composite(color,Image.new('RGBA',color.size),alpha.point(lambda p:255 if p else 0))
    color,mask=rig.cloth_split(color)
    # Stock painted indigo is much darker than the generic bright neutral dye
    # ramp. Keep the team's true hue and its strength while retaining seams and
    # folds (especially on slashed sleeves); use the side atlas in daylight.
    shade=color.point([round(i*.65) for i in range(256)]*3+list(range(256)))
    return Image.composite(shade,color,mask.getchannel('R')),mask
