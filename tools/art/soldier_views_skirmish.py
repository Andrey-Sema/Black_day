"""Individual Black Day directional rigs: buckler footman, estoc master and slinger.

Soft upper-arm geometry is layered UNDER the painted shoulder. The original
metal pauldron or sleeve covers the join; this keeps a rounded outer silhouette
while the lower arm and hand remain free at the elbow.
"""
from functools import lru_cache
from math import cos, pi, radians, sin
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

import build_army as army
import soldier_views_melee as j
from soldier_views_fieldarms import Suit, draw_leg, arm_layer, line, poly, moved
from soldier_views_marksmen import ellipse

SUITS={
    "rondashier":Suit(45,99,40,21,14.,.86,"arming","buckler","#31406e","#5c5957","#684b35",False),
    "swordmaster":Suit(42,100,39,23,13.1,1.05,"estoc","thrust","#435679","#777c77","#69543c",True),
    "slinger":Suit(52,101,32,18,10.6,.98,"sling","sling","#584d41","#625947","#6b503b",False),
}
UNITS=tuple(SUITS)
SETTLE=(1.,.87,.64,.36,.14,0.)
def pose(u,view,row,f):
    s=SUITS[u];g=1 if view=="front" else -1;t=pi*f/3
    if row==4 and u!="slinger":row=0
    bx=by=roll=0.
    if row==0: by=-.39*sin(t);roll=.006*sin(t)
    if row==1: bx=s.gait*cos(t);by=-.74*abs(sin(t));roll=.019*cos(t)
    if row==2: bx=-.75*g;by=.72;roll=-.026*g
    if row==3: k=SETTLE[f];bx=.9*g*k;by=1.25*g*k;roll=.042*g*k
    if row==4: by=(.35,.82,.95,.72,.3,0.)[f];bx=.58*g*sin(t)
    if row==5: bx=1.05*cos(t);by=-2.2-1.49*abs(sin(t));roll=.039*cos(t)
    if row==6: k=j.RECOIL[f];bx=1.28*g*k;by=-5.33*g*k;roll=.057*g*k
    c=(64.,89.)
    def tr(a):return j.add(j.add(c,(bx,by)),j.turn(j.sub(a,c),roll))
    sr=tr((64-g*s.shoulders,s.crown+s.crest_to_shoulder));sl=tr((64+g*s.shoulders,s.crown+s.crest_to_shoulder))
    er=moved(sr,-4*g,12.4);hr=moved(sr,-3.8*g,19.3)
    el=moved(sl,3.2*g,12.9);hl=moved(sl,2.6*g,20.8)
    angle=-110 if g>0 else -69;reach=.91
    if row in (0,1):
        k=.52 if row==0 else 1.9
        hr=moved(hr,-.5*g*sin(t),k*cos(t));hl=moved(hl,.43*g*sin(t),-k*cos(t))
        angle+=2.1*sin(t)*(1 if row==1 else .34)
    if row==2:
        if u=="slinger":
            hr=moved(sr,-6.3*g,-6.8);er=moved(sr,-9.8*g,4.9);hl=moved(sl,-4.*g,16.4)
        else:
            hr=moved(sr,-3.4*g,8.5 if u=="rondashier" else 12.)
            er=moved(sr,-7.8*g,9.2)
            if u=="swordmaster":hl=moved(hl,-7.*g,-3.2)
            angle=(-129 if g>0 else -50) if u=="rondashier" else (111 if g>0 else -77)
            reach=.79 if u=="rondashier" else .49
    if row==3:
        k=SETTLE[f]; hr=j.mix(hr,moved(sr,-5.1*g,(18.2 if g>0 else -4.4) if u!="slinger" else (8.7 if g>0 else -8.)),k)
        er=j.mix(er,moved(sr,-8.1*g,9.4 if g>0 else 4.1),k)
        if u=="swordmaster":hl=moved(hl,1.9*g*k,3.5*k)
        if u!="slinger":
            angle=(103,106,118,137,-126,-110)[f] if g>0 else (-84,-83,-76,-63,-64,-69)[f]
            reach=(.76,.73,.54,.39,.68,.91)[f]
    if row==4: # a stone genuinely travels from pouch to the open cup
        key=((-.2,21.),(-.6,24.),(-1.,22.),(-7.,17.),(-11.,12.),(-13.,10.))[f]
        hl=moved(sl,key[0]*g,key[1]);hr=moved(sr,-3.6*g,15.+f*.35)
        el=moved(sl,3.3*g,13.+.75*sin(t))
    if row==5:
        for i,sh in enumerate((sr,sl)):
            t0=(f+i*3)%6;edge=-g if i==0 else g
            hand=(64+edge*(s.shoulders+1.25),s.crown-2.8+j.CLIMB_HAND[t0]-43)
            elbow=(sh[0]+edge*6.35,sh[1]+.5*(hand[1]-sh[1]))
            if i==0:er,hr=elbow,hand
            else:el,hl=elbow,hand
    if row==6:
        k=j.RECOIL[f];hr=moved(hr,-2.65*g*k,2.55*g*k);hl=moved(hl,2.8*g*k,2.65*g*k)
        er=moved(er,-2.05*g*k,-1.1*g*k);el=moved(el,2.4*g*k,-.8*g*k);angle+=11.4*g*k
    return dict(g=g,row=row,trunk=tr,shift=(bx,by),centre=c,roll=roll,sr=sr,er=er,hr=hr,sl=sl,el=el,hl=hl,angle=angle,reach=reach)


def blade(dst,u,st,f,slung=False):
    name=SUITS[u].weapon;im=army.weapon_picture(name)
    p=st['hr'];angle=st['angle'];reach=st['reach']
    if slung:p=st['trunk']((64.,88.));angle=-113 if st['g']>0 else -66;reach=.71
    v=(cos(radians(angle)),sin(radians(angle)))
    a=j.mul(v,reach/army.WEAPON_DENSITY);b=j.mul(j.perp(v),1./army.WEAPON_DENSITY)
    origin=j.sub(j.sub(p,j.mul(a,im.width/2)),j.mul(b,im.height/2));j.stamp(dst,im,origin,a,b)


def shield(dst,root,st,slung=False):
    g=st["g"];p=st["trunk"]((64.,82.)) if slung else moved(st["hl"],2.7*g,-1.5)
    w=23.8 if slung or g>0 else 18.8;h=26.8
    if slung==(g<0):
        im=painted_torso(root/"assets/art/units/gear/steel_buckler.png")
        j.rect(dst,im,(p[0]-w*.5,p[1]-h*.5,w,h))
    else:
        dr=ImageDraw.Draw(dst);ellipse(dr,p,w*.5,h*.5,"#53534c");ellipse(dr,moved(p,0,-.4),w*.43,h*.44,"#817562")
        for off in (-.27,.19):line(dr,[moved(p,-w*.31,h*off),moved(p,w*.36,h*off+.9)],"#59422e",2.4)
        line(dr,[moved(p,-2.1,-5.1),moved(p,1.55,-3),moved(p,1.65,4),moved(p,-.8,6.1)],"#b39066",1.35)


def sling(dst,st,f,slung=False):
    d=ImageDraw.Draw(dst);g=st["g"];r=st["row"];p=st["hr"] if not slung else st["trunk"]((64-g*10,86.))
    if r==3 and not slung:
        # Contact is at f0: the two cords uncouple and fly outward, with the
        # stone already beyond the opened pouch, never beside an unthrown sling.
        a=(7,5,2,-1,-3,-3)[f];b=(13,14,15,13,10,9)[f]
        cup=moved(p,-g*a,g*b)
        ext=moved(cup,-6.1*g,(4 if g>0 else -4))
        line(d,[p,moved(cup,-1.3*g,-1),cup],"#ac8b5f",1.18);line(d,[cup,ext],"#d4bd8b",1.)
        if f==0:ellipse(d,moved(cup,-3.5*g,6.5*g),1.55,1.35,"#c0b297")
    elif r==2 and not slung:
        cup=moved(p,-10*g,-12);line(d,[p,moved(cup,-2,1),cup],"#b69a6c",1.2)
        line(d,[moved(p,1.5*g,1),moved(cup,1.1*g,-.2)],"#d3c19a",1.)
    else:
        cup=moved(p,-3.3*g,11.3 if not slung else 7.5)
        line(d,[p,moved(cup,-2.8*g,-2.8),cup],"#a2865c",1.17);line(d,[moved(p,1.1*g,.5),moved(cup,2*g,-2),cup],"#d8bf91",1.)
        if r==4 and f in (2,3,4):ellipse(d,st['hl'],1.6,1.25,"#b3a388")
    ellipse(d,cup,2.65,1.7,"#795738");line(d,[moved(cup,-1.65,-.45),moved(cup,1.2,-.2)],"#be9b67",.77)


@lru_cache(None)
def tweed(root,u,view):
    im=np.array(j.rgba(root/'assets/art/units/painted/views'/f'{u}_{view}.png'))
    # Select a different patch of actual woven costume, clear of straps,
    # metals, the face and the solid green background (the sources are RGBA).
    h,w=im.shape[:2]
    boxes={'rondashier':(.42,.69,.53,.80),'swordmaster':(.45,.62,.56,.74),
           'slinger':(.41,.66,.52,.80)}
    a,b,c,d=boxes[u];patch=im[int(h*b):int(h*d),int(w*a):int(w*c),:3].astype('float32')
    vals=.26*patch[:,:,0]+.56*patch[:,:,1]+.18*patch[:,:,2]
    vals=np.clip((vals-vals.mean())*.65,-18,18)
    return np.asarray(Image.fromarray(vals).resize((13,17),Image.Resampling.BILINEAR))


def finish(tile,u,view,root):
    tile=Image.composite(tile,Image.new('RGBA',tile.size),tile.getchannel('A').point(lambda a:255 if a else 0))
    raw=np.asarray(tile)
    color,m=army.cloth_split(tile.copy())
    # Preserve folds in the dyed cloth rather than saturating a uniform neutral.
    lum=.52*raw[...,1]+.48*raw[...,0]
    y,x=np.indices(lum.shape)
    # Only the newly painted hem uses this textile. Its appearance stays
    # subdued beside the original brigandine, half-cloak, or wool vest.
    w=tweed(root,u,view)
    hem=(y>=95)&((raw[...,2].astype(float)-raw[...,0])>37)
    lum=np.where(hem,np.maximum(7.,lum*.65+w[y%17,x%13]),lum)
    val=np.clip(np.rint(33+1.28*lum),39,189).astype('uint8');gray=Image.fromarray(val)
    return Image.composite(Image.merge('RGBA',(gray,gray,gray,tile.getchannel('A'))),color,m.getchannel('R')),m


@lru_cache(None)
def painted_torso(path):
    arr=np.array(j.rgba(path),dtype="uint8")
    r,g,b=arr[...,:3].astype("int16").transpose(2,0,1)
    weft=(b-r>=8)&(b-g>=4)&(arr[...,3]>=64)
    # Woven blue photographed under warm light still belongs to the team;
    # preserve its lightness in the dye ramp, not the numerical hue key.
    arr[...,2]=np.where(weft,np.maximum(b,np.minimum(225,r*1.17+46)),b).astype("uint8")
    return Image.fromarray(arr)


def wool(dst,u,st,f):
    """Paint the part of this fighter's real uniform which continues below the belt.

    The master wears a one-shoulder cloak above silver leg harness. The
    rondashier has two riveted brigandine skirts; the slinger's split walking
    tunic is plain unarmoured linen. No metal/boots/skin are team cloth.
    """
    g=st['g'];fn=st['trunk'];d=ImageDraw.Draw(dst)
    wind=(.28 if st['row']==0 else 1.2 if st['row']==1 else .8)*sin(pi*f/3)
    if st['row']==6:wind=1.1*j.RECOIL[f]*g
    def v(x,y):
        return fn((64+g*x+wind*max(0.,(y-93)/22),y))
    def polygon(xy,c):poly(d,[v(x,y) for x,y in xy],c)
    def edge(xy,c,w):line(d,[v(x,y) for x,y in xy],c,w)
    if u=='swordmaster':
        # Drape the near edge outside the bright cuirass, ending on the
        # opposite hip. Herringbone shadow folds give the cape depth.
        polygon([(-14,63),(-5,72),(10,91),(14,103),(10,108),
                 (6,107),(2,110),(-4,108),(-12,112),(-17,108),(-18,96)],'#273e84')
        for x,bot in ((-16,106),(-13,110),(-9,108),(-4,106),(2,106),(7,104)):
            polygon([(-13,65),(x-1,bot-1),(x+1.1,bot),(x+2,bot-1)],'#344f9a')
            edge([(-13,68),(x-.1,bot-1)],'#203776',.65)
        edge([(-17,107),(-12,111),(-4,107),(2,109),(6,106),(10,107)],'#645e43',.73)
        # A divided short overskirt under the steel waist belt.
        for x in (-8,7):
            polygon([(x-6,91),(x+6,92),(x+7,103),(x+2,107),(x-5,106)],'#314b94')
            edge([(x,93),(x+2,104)],'#4260a6',.86)
    else:
        width=16.4 if u=='rondashier' else 15.5
        bottom=108. if u=='rondashier' else 111.6
        for e in (-1,1):
            wa=width; shoulder=(wa-3)*e; he=(wa+1.4)*e
            polygon([(e*.8,89.3),(shoulder,88.7),(he,bottom-3.2),
                     ((wa-2)*e,bottom-.5),((wa-6)*e,bottom-1.1),(1.7*e,bottom+.45)],'#2a4389')
            for l in (3,7.2,11.7):
                polygon([(e*l,91),(e*(l+1.2),92),(e*(l+3.5),bottom-1.4),
                         (e*(l+1.5),bottom-1)],'#375296')
                edge([(e*(l+.4),92.1),(e*(l+1.2),bottom-1.5)],'#263c79',.52)
            edge([(he,bottom-3.4),((wa-2)*e,bottom-.9),((wa-6)*e,bottom-1.5),
                  (1.8*e,bottom)],'#5668a2',.77)
            if u=='rondashier':
                for y in (99.5,104.4):
                    for l in (4.3,10.,13.9):
                        ellipse(d,v(e*l,y),.46,.42,'#a99769')


def render_pair(unit,view,row,frame,*,root):
    if row==6 and frame==5:
        row,frame=0,0
    s=SUITS[unit];root=Path(root);front=view=="front";st=pose(unit,view,row,frame)
    dst=Image.new('RGBA',(192*j.S,144*j.S));f=frame
    for i in (0,1):draw_leg(dst,s,st,front,f,i)
    wool(dst,unit,st,f)
    def upper(z):arm_layer(dst,root,unit,s,st,z,low=False)
    def fore(z):arm_layer(dst,root,unit,s,st,z,upper=False)
    def fist(z):arm_layer(dst,root,unit,s,st,z,hand=True)
    def body():
        im=j.rgba(root/'assets/art/units/painted/views'/f'{unit}_{view}.png')
        j.rect(dst,im,(64-s.width*.5,s.crown,s.width,s.waist-s.crown),st["centre"],st["shift"],st["roll"])
    def held(slung=False):
        if unit=='slinger':sling(dst,st,f,slung)
        else:blade(dst,unit,st,f,slung)
    def guard(slung=False):
        if unit=='rondashier':shield(dst,root,st,slung)
    for z in 'lr':upper(z)
    if row==5:
        if front:held(True);guard(True)
        body()
        if not front:held(True);guard(True)
        for z in 'lr':fore(z);fist(z)
    elif front:
        body();fore('l');fore('r');held();fist('r');fist('l');guard()
    else:
        guard();fore('l');fore('r');held();fist('r');fist('l');body()
    return finish(dst.resize(j.SIZE,Image.Resampling.LANCZOS),unit,view,root)
