"""True front/back launcher handling and pavisier: direction is authored, never mirrored.

The left arm supports the barrel/prod or bears the pavise. The right works the
lock, cocks the bow or swings the blade. A pack, oak back and crossed bottle
straps distinguish the three rear quarters even with weapons partly occluded.
"""
from functools import lru_cache
from math import cos, pi, radians, sin
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

import build_army as army
import soldier_views_melee as j
from soldier_views_clotharm import cloth as quilted, gauntlet, two_link
from soldier_views_fieldarms import Suit, arm_layer, draw_leg, line, moved, poly

SUITS = {
    "crossbowman": Suit(45,100,36,21,13.5,.92,"crossbow","bow", "#284386","#635c51","#735039"),
    "pavise": Suit(45,100,39,22,14.1,.85,"sword","shield", "#294c99","#655c53","#6c4935"),
    "arquebusier": Suit(45,100,37,22,13.3,.95,"musket","shot", "#253e92","#6e6452","#74543e"),
}
UNITS=tuple(SUITS)
CONTACT=(1.,.86,.60,.33,.14,0.)
def pose(u,v,row,f):
    s=SUITS[u];front=v=="front";g=1 if front else -1;p=f*pi/3
    if row==4 and u=="pavise":row=0
    dx=dy=roll=0.
    if row==0:dy=-.40*sin(p);roll=.005*sin(p)
    if row==1:dx=.85*cos(p);dy=-.68*abs(sin(p));roll=.019*cos(p)
    if row==2:dy=.77;dx=-.8*g;roll=-.027*g
    if row==3:
        k=CONTACT[f];dx=-1.20*g*k;dy=(-1.6 if front else 1.35)*k;roll=.043*g*k
    if row==4:dx=.58*cos(p);dy=.88+.54*sin(p);roll=.020*g*cos(p)
    if row==5:dx=1.10*cos(p);dy=-1.9-1.4*abs(sin(p));roll=.040*cos(p)
    if row==6:k=j.RECOIL[f];dx=1.17*g*k;dy=j.front_hit_drop(f) if front else -5.25*g*k;roll=.046*g*k
    c=(64.,89.)
    def tr(a):return j.add(j.add(c,(dx,dy)),j.turn(j.sub(a,c),roll))
    sr=tr((64-g*s.shoulders,s.crown+s.crest_to_shoulder));sl=tr((64+g*s.shoulders,s.crown+s.crest_to_shoulder))
    er=moved(sr,-4.65*g,13.3);el=moved(sl,3.2*g,12)
    hr=tr((64-8.4*g,83.));hl=tr((64+7.*g,80.))
    # Grip-local X follows the stock, Y cuts the slim steel barrel; the
    # transverse prod of the bow remains broad when the stock turns in depth.
    axis=(-.32*g,-.87);cross=(.95*g,-.14)
    if row in (0,1,6):
        swing=(.43*sin(p) if row==0 else 1.45*cos(p) if row==1 else 1.1*j.RECOIL[f])
        hr=moved(hr,-.4*g,swing);hl=moved(hr,-3.5*g,-8.+.4*swing);er=moved(er,0,.6*swing);el=moved(el,0,-.3*swing)
    if row in (2,3):
        k=1. if row==2 else CONTACT[f]
        # Facing camera: keep the right shoulder on screen-left; fire on frame 0
        # straight out of the image plane, retaining a short visible sightline.
        hr=j.mix(hr,tr((64-11*g,73.4 if front else 69.4)),k)
        axis=j.mix(axis,(-.25*g,.53*g),k)
        hl=moved(hr,axis[0]*11,axis[1]*11+1.2);er=moved(sr,-6.9*g,8.1);el=moved(sl,2.4*g,13.6)
    if row==4:
        # Cocking the crossbow or returning the rammer: separate front-hand path.
        hr=tr((64-10*g,83+.95*sin(p)));axis=(-.46*g,-.86)
        reach=(8.,14.,21.,16.,10.,7.)[f]
        hl=moved(hr,axis[0]*reach+2.*g,axis[1]*reach+1.2)
        el=moved(sl,1.5*g,9.6+sin(p))
    if u=="pavise":
        hr=moved(sr,-4.15*g,18.+(.55*sin(p) if row<2 else 0.))
        hl=moved(sl,4.8*g,18.5);er=moved(sr,-6.3*g,12.2);el=moved(sl,4.8*g,11.5)
        if row in (2,3):
            k=1 if row==2 else CONTACT[f];gt=-4.5 if row==2 else (21.8 if front else -6.)
            hr=j.mix(hr,moved(sr,-4.4*g,gt),k)
    if not front and u!="pavise" and row!=5:
        # A sliver past the world-right shoulder gives the viewer the real
        # muzzle/prod outline without drawing the weapon through an opaque back.
        gap=(8.5 if u=="crossbowman" else 6.7) if row in (2,3) else 5.6
        hr=moved(hr,gap,-.5);hl=moved(hl,gap,-.5)
        axis=(axis[0]+.17,axis[1])
    if row==6:
        k=j.RECOIL[f]
        hr=moved(hr,-2.25*g*k,2.65*g*k);hl=moved(hl,2.3*g*k,2.40*g*k)
        er=moved(er,-2.1*g*k,-1.1*g*k);el=moved(el,2.0*g*k,-.7*g*k)
        axis=j.turn(axis,.14*g*k)
    if row==5:
        for i,sh in enumerate((sr,sl)):
            off=-g if i==0 else g;t=(f+i*3)%6
            hand=(64+off*(s.shoulders+1.8),s.crown-3+j.CLIMB_HAND[t]-43.)
            elbow=(sh[0]+off*6.,sh[1]+.48*(hand[1]-sh[1]))
            if i==0:hr,er=hand,elbow
            else:hl,el=hand,elbow
    if u!="pavise" and row!=5 and (front or u=="crossbowman"):
        aim=1. if row==2 else CONTACT[f] if row==3 else 0.
        # Both hands are indexed on the SAME weapon. In frontal release
        # the support hand wraps its underside; the trigger hand is at the cheek.
        # The barrel is foreshortened in projection, never rotated to face sideways.
        if front:
            loose=tr((62.0,84.0+.65*sin(p)));shouldered=tr((56.5,72.0))
            hr=j.mix(loose,shouldered,aim)
            axis=j.mix((.19,-.82),(.025,.23),aim)
            grip_dist=(12.2 if u=="crossbowman" else 17.0)
            if row==4:
                grip_dist=(6.,10.,17.,20.,13.,8.)[f]
                hr=moved(hr,-.65,1.2*sin(p)); axis=(.33,-.72)
            if row==6:
                hr=moved(hr,-1.4*j.RECOIL[f],.8*j.RECOIL[f]);axis=j.turn(axis,.14*j.RECOIL[f])
            hl=moved(hr,axis[0]*grip_dist+1.6,axis[1]*grip_dist+1.8)
            er=two_link(sr,hr,-1,13.2,12.9);el=two_link(sl,hl,1,14.3,14.6)
            # Elbow sockets stay within the span of their layered shoulder caps.
            er=(max(sr[0]+.1,er[0]),er[1]);el=(min(sl[0]-.1,el[0]),el[1])
        else:
            # Set the LEFT (screen-left in rear view) wrist outside the near hip:
            # the hand wraps the fore-end seen beside the body; not a cut sleeve.
            hl=tr((46.2,79.+.75*sin(p)-5.35*aim))
            if row==6:hl=moved(hl,-.5*j.RECOIL[f],.6*j.RECOIL[f])
            axis=(-.64,-.61) if aim<.6 else (-.32,-.33)
            hr=moved(hl,-axis[0]*15.5,-axis[1]*15.5)
            el=two_link(sl,hl,-1,12.7,12.5);er=moved(sr,2.1,13.8)
    if u=="arquebusier" and not front and row!=5:
        # From the rear, the left elbow bends forward across the near side of
        # the stock. The tunic hides the inner forearm, not an empty sleeve cap.
        # Keep the right hand at the lock, on screen-right. The forward
        # left palm supports the fore-end past the sternum (hidden by his
        # back); a round bent elbow stays visible just below the left puff.
        dist=(7.,11.,17.,20.,15.,9.)[f] if row==4 else 13.7
        hl=moved(hr,axis[0]*dist,axis[1]*dist+1.3)
        el=moved(sl,-1.25,11.4+.72*sin(p))
    return dict(front_hit_crouch=front and row==6,trunk=tr,centre=c,shift=(dx,dy),roll=roll,row=row,sr=sr,er=er,hr=hr,sl=sl,el=el,hl=hl,
                axis=axis,cross=cross,g=g)


def ellipse(d,p,rx,ry,fill):
    x,y=p;d.ellipse(tuple(round(t*j.S) for t in (x-rx,y-ry,x+rx,y+ry)),fill=fill)


def launcher(dst,u,st,f,grip=None,axis=None,on_back=False):
    g=st["g"];v=axis or st["axis"];grip=grip or st["hr"];row=st["row"]
    perspective=1. if row==2 and g>0 else CONTACT[f] if row==3 and g>0 else 0.
    def p(a,b=0):return (grip[0]+v[0]*a+g*b*(1.-.29*perspective),
                           grip[1]+v[1]*a-(.18-.155*perspective)*b)
    dr=ImageDraw.Draw(dst)
    if u=="crossbowman":
        # Carved stock, groove, nut and stirrup: drawn in a depth-aware basis.
        poly(dr,[p(-12,-1.8),p(18,-1.9),p(22,-1.),p(22,1),p(8,2),p(-11,3)],"#624736")
        line(dr,[p(-10,1.45),p(2,1.15),p(18,.48)],"#b38b60",1.35)
        line(dr,[p(-1,-.1),p(22,-.18)],"#594135",1.05)
        l,r,m=p(13,-15),p(13,15),p(18,0)
        if g>0 and row in (2,3) and (row==2 or f<2):
            # Raised tips, forward-curving limbs, released string nearer the
            # face than the short rail. An end-on bow is not a horizontal stick.
            l=moved(l,1.2,-2.5);r=moved(r,-1.1,-2.3);m=moved(m,0,1.95)
        line(dr,[l,p(16,-8),m,p(16,8),r],"#4e4339",2.6)
        line(dr,[l,p(16,-8),m,p(16,8),r],"#b6a080",1.14)
        if g>0 and row in (2,3) and (row==2 or f<2):
            ellipse(dr,moved(m,0,2.2),1.8,2.4,"#6b5542")
            line(dr,[moved(m,-1,1.8),moved(m,0,3.4),moved(m,1,2.)],"#c6bca7",.8)
        pulled=(10 if row==2 else (0,1,2,4,6,7)[f] if row==3 else (2,4,7,9,11,12)[f] if row==4 else 5)
        line(dr,[l,p(13-pulled),r],"#d4c3a0",.85)
        if row==2 or row==4 and f>=4:
            line(dr,[p(13-pulled),p(23)],"#d0b68b",1.25);poly(dr,[p(25),p(22,-1.3),p(22,1.3)],"#bfc7bb")
        line(dr,[p(21,-2.5),p(24.8,-2.2),p(25.,2.),p(21,2.5)],"#777a6c",1.)
    else:
        # Oak buttstock and steel lock have the same length relationship as
        # the original lateral arquebus with a flared, dark barrel mouth.
        poly(dr,[p(-15,-1.45),p(-4,-2.2),p(21,-1.7),p(29,-1),p(28,1.55),p(0,1.8),p(-13,4.5)],"#64422c")
        line(dr,[p(-12,2.7),p(-2,1.2),p(21,.75)],"#b18a62",1.22)
        line(dr,[p(-2,-1.65),p(32,-1.35)],"#4c4e4c",3.3)
        line(dr,[p(0,-2.35),p(32,-2.12)],"#a7aca1",1.17)
        for a in (4.,22.,28.):line(dr,[p(a,-2.6),p(a,1.20)],"#a88a60",1.4)
        if row in (2,3) and g>0:
            z=p(32,-1.52);ellipse(dr,z,3.30,3.05,"#45494a");ellipse(dr,moved(z,-.1,-.1),2.80,2.47,"#c0bca9");ellipse(dr,moved(z,.12,.16),1.74,1.49,"#343532")
        if row==4 and f in (1,2,3,4):
            ext=(0,6,12,9,4,0)[f]
            line(dr,[p(27,-3.8),p(30+ext,-3.8)],"#cbb186",1.11)
        line(dr,[p(1,0),p(-2,-3.4),p(-1.4,-4.2)],"#b29a71",1.25)


def pavise(dst,root,st,f,held=True):
    h=st["hl"] if held else st["trunk"]((65.,82.))
    front=st["g"]>0;w=21 if front else 14;h=(h[0]+(3 if front else -4.2),h[1]-.8)
    box=(h[0]-w*.5,h[1]-18.2,w,40.2)
    if front and held or not front and not held:
        tex=j.rgba(root/"assets/art/units/gear/oak_pavise.png"); j.rect(dst,tex,box)
    else:
        # Inner side has linen strips, central rib and leather arm loops, not
        # another team emblem painted through the shield.
        x,y,b,hb=box;d=ImageDraw.Draw(dst)
        poly(d,[(x+1.7,y+2.2),(x+b*.46,y),(x+b-1,y+1.8),(x+b,y+hb-4),(x+2,y+hb),(x,y+hb-2)],"#73583c")
        for i in (1,2,3):line(d,[(x+b*i/4,y+3),(x+b*i/4+.7,y+hb-3)],"#534936",.7)
        for z in (.34,.59):line(d,[(x+1.9,y+hb*z),(x+b-1.1,y+hb*z+1.5)],"#9c7750",2.1)
        line(d,[(x+b*.30,y+hb*.38),(x+b*.60,y+hb*.40),(x+b*.62,y+hb*.48)],"#4a3729",1.6)


def sword(dst,root,st,f,slung=False):
    front=st["g"]>0;row=st["row"];ang=(-111 if front else -69)+1.1*sin(f*pi/3);reach=.95
    if row==6:ang+=11.1*st["g"]*j.RECOIL[f]
    if row==2:ang=-131 if front else -52;reach=.84
    if row==3:
        ang=(105,110,126,-141,-120,-112)[f] if front else (-81,-81,-72,-60,-63,-69)[f]
        reach=(.78,.72,.57,.53,.78,.95)[f]
    pivot=st["hr"] if not slung else st["trunk"]((64.,87.))
    j.weapon_stamp(dst,root,"swordsman",pivot,ang,reach)


def bolts(dst,st):
    dr=ImageDraw.Draw(dst);g=st["g"];a=st["trunk"]((64+g*13,84));x,y=a
    poly(dr,[(x-3.6,y-4.),(x+3,y-4),(x+4.,y+9.5),(x-1.9,y+11.2)],"#795136")
    for i in range(3):
        p=(x-2.1+i*1.9,y-3.)
        line(dr,[p,(p[0]-.9-i*.4,y-11-i*.8)],"#c7aa78",.86)
    line(dr,[(x-3.5,y-3.2),(x+3.3,y-3.6)],"#af865c",1.4)


def render_pair(unit,view,row,frame,*,root):
    if row==6 and frame==5 and view=="front":
        return render_pair(unit,view,0,0,root=root)
    s=SUITS[unit];root=Path(root);front=view=="front";st=pose(unit,view,row,frame)
    dst=Image.new("RGBA",(192*j.S,144*j.S));f=frame
    for i in (0,1):draw_leg(dst,s,st,front,f,i)
    def body():
        im=j.rgba(root/"assets/art/units/painted/views"/f"{unit}_{view}.png")
        j.rect(dst,im,(64-s.width*.5,s.crown,s.width,s.waist-s.crown),st["centre"],st["shift"],st["roll"])
    def tailored():return unit!="pavise" and (front or unit=="crossbowman")
    def fore(z):
        elbow,hand=st["e"+z],st["h"+z]
        quilted(dst,elbow,hand,palette=("#4b5764" if unit=="crossbowman" else "#776a5a"),
              weight=1.36 if unit=="crossbowman" else 1.25,heading=1 if z=="l" else -1)
        if unit=="crossbowman":
            # Short alternating curves model mesh at the elbow under the short quilted sleeve.
            dr=ImageDraw.Draw(dst);vec=j.unit(j.sub(hand,elbow));n=j.perp(vec)
            for h in (1.2,3.15,5.15):
                c=j.add(elbow,j.mul(vec,h))
                for off in (-1.25,.75):
                    a=j.add(c,j.mul(n,off+.35*(h%2)))
                    line(dr,[moved(a,-.5,0),moved(a,0,.55),moved(a,.46,-.15)],"#9c9d93",.47)
    def arms(z):
        if not tailored() and not (unit=="arquebusier" and not front and z=="l"):
            arm_layer(dst,root,unit,s,st,z);return
        a,e=st['s'+z],st['e'+z]
        # Cloth originally ends a little below the shoulder. Continue the
        # soft puff in a curved elbow segment; never paste a box/rigid grey tube.
        quilted(dst,a,e,palette=("#43537e" if unit=="crossbowman" else "#364f85"),
                weight=1.37,heading=-1 if z=="r" else 1)
        fore(z)
    def hand(z):
        if not tailored() and not (unit=="arquebusier" and not front and z=="l"):
            arm_layer(dst,root,unit,s,st,z,hand=True);return
        gauntlet(dst,st["h"+z],st["axis"] if row!=5 else (1.,0.),right=z=="r",front=front,
                 light="#9f805f" if unit=="arquebusier" else "#927350")
    def held():
        if unit=="pavise":sword(dst,root,st,f)
        else:launcher(dst,unit,st,f)
    def on_back():
        if unit=="pavise":pavise(dst,root,st,f,False)
        else:launcher(dst,unit,st,f,st["trunk"]((65.,85.)),(-.36*st["g"],-.73),True)
    if row==5:
        if front:on_back()
        body()
        if not front:on_back()
        for z in "lr":arms(z);hand(z)
    elif front:
        if unit=="crossbowman":bolts(dst,st)
        body();arms("l");arms("r");held();hand("r");hand("l")
        if unit=="pavise":pavise(dst,root,st,f)
        if unit=="arquebusier" and (row==2 or row==3 and f<2):
            # The far end of a gun pointing OUT of the picture occludes
            # its own forehand. Paint the dark opening last, towards the viewer.
            dr=ImageDraw.Draw(dst);a=st["axis"];h=st["hr"]
            z=(h[0]+a[0]*32-1.52,h[1]+a[1]*32+.04)
            ellipse(dr,z,3.55,3.17,"#454849");ellipse(dr,moved(z,-.16,-.25),2.90,2.65,"#c6c1af")
            ellipse(dr,moved(z,.12,.19),1.82,1.62,"#2f3030")
    else:
        if unit=="pavise":pavise(dst,root,st,f)
        # These forearms and the weapon are IN FRONT of the body in the world,
        # therefore BEHIND the coat when the soldier turns his back to camera.
        # Only the sleeve caps and the outward, exposed part of the gun show.
        arms("l");arms("r");held();hand("l");hand("r");body()
        if unit!="crossbowman":
            arm_layer(dst,root,unit,s,st,"r",low=False)
            if unit!="arquebusier":arm_layer(dst,root,unit,s,st,"l",low=False)
            # His bent left forearm is on the far side of the torso; do
            # not repaint a second loose sleeve on top of his leather straps.
        if unit=="crossbowman":
            bolts(dst,st)
            if row!=5:
                # The left elbow, visible upper forearm and holding fingers come
                # round the extended near stock, while the right arm stays farther away.
                fore("l"); hand("l")
    tile=dst.resize(j.SIZE,Image.Resampling.LANCZOS)
    tile=Image.composite(tile,Image.new("RGBA",tile.size),tile.getchannel('A').point(lambda a:255 if a else 0))
    # The saturated blue in the source identifies WHERE the army may dye the
    # fabric; it is not its brightness. Recover the quilt/stripes from RG and
    # place their tones at the measured quantiles of this fighter's SIDE coat.
    raw=np.asarray(tile); level=raw[...,1]*.58+raw[...,0]*.42
    neutral,mask=army.cloth_split(tile.copy())
    shade_steps={
        "crossbowman": ((12,37,51,68,72,116),(62,109,135,167,173,211)),
        "pavise": ((16,44,54,71,77,111),(59,109,151,175,181,215)),
        "arquebusier": ((11,35,49,64,86,150),(62,121,156,188,207,227)),
    }
    orig,target=shade_steps[unit]
    surface=Image.fromarray(np.rint(np.interp(level,orig,target)).astype("uint8"))
    cloth=Image.merge("RGBA",(surface,surface,surface,tile.getchannel("A")))
    return Image.composite(cloth,neutral,mask.getchannel("R")),mask
