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
from soldier_views_clotharm import cloth, gauntlet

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
    if row==6: k=j.RECOIL[f];bx=1.28*g*k;by=j.front_hit_drop(f) if view=="front" else -5.33*g*k;roll=.057*g*k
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
    return dict(front_hit_crouch=view=="front" and row==6,g=g,row=row,trunk=tr,shift=(bx,by),centre=c,roll=roll,sr=sr,er=er,hr=hr,sl=sl,el=el,hl=hl,angle=angle,reach=reach)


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
    if u in ("swordmaster","slinger"):
        # The mantle has no screen-space horizontal seam: the fine weave fades
        # into the overlapping cuirass rather than changing abruptly at row 95.
        weight=np.clip((y-86.)/24.,0.,1.)*(raw[...,2].astype(float)-raw[...,0]>37)
        lum=lum*(1-.16*weight)+weight*w[y%17,x%13]*.32
    else:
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
    elif u=='slinger':
        # The skirt grows from beneath the leather belt, not the old y=89
        # straight line. Overlapping, curved panels leave the hip sash opaque.
        for e in (-1,1):
            polygon([(2.4*e,97.0),(9.0*e,94.2),(12.4*e,93.9),
                     (15.0*e,101.8),(16.1*e,108.5),(13.6*e,110.1),
                     (8.7*e,111.8),(3.2*e,110.6),(1.15*e,108.1)],'#263c78')
            for x,yy in ((4,97.7),(8.4,96.5),(12.3,95.7)):
                polygon([(x*e,yy),((x+1.2)*e,yy-.2),((x+3.0)*e,108.8),
                         ((x+1.25)*e,110.3)],'#344d87')
                edge([((x-.35)*e,yy+1),((x+.1)*e,102.8),((x+1.45)*e,109.8)],'#213469',.55)
            edge([(15.5*e,108.8),(12.1*e,110.2),(8.6*e,111.1),(4.3*e,110.4)],'#465e8d',.62)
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


# Midpoints on the original shoulder and lower pauldron seam, mapped independently
# for the two paintings. The source torso contains neither of these arms.
SLEEVE_SEAMS={
"rondashier_front":((.204,.473,.127,.818),(.850,.476,.889,.830)),
"rondashier_back":((.195,.466,.139,.810),(.824,.476,.863,.820)),
"swordmaster_front":((.224,.513,.172,.830),(.831,.520,.912,.814)),
"swordmaster_back":((.103,.545,.065,.750),(.803,.504,.877,.818)),
"slinger_front":((.166,.527,.131,.860),(.883,.555,.884,.865)),
"slinger_back":((.157,.535,.132,.855),(.873,.536,.880,.865))}


def sleeve(dst,root,u,v,s,st,z):
    # Screen-left PAINT is distinct from screen-right PAINT, including the
    # single clasp, the pauldron lames and the worn hem of the slinger's shirt.
    i=0 if (z=="r")==(v=="front") else 1;key=u+"_"+v
    im=painted_torso(root/"assets/art/units/painted/views/parts"/
                     (key+"_upper_"+("left","right")[i]+".png"))
    aa,ab,ba,bb=SLEEVE_SEAMS[key][i]
    w=s.width;h=s.waist-s.crown;box=(64.-w/2,s.crown,w,h)
    def orig(x,y):return (box[0]+x*w,box[1]+y*h)
    sh,el=st['s'+z],st['e'+z]
    # The sleeve floats if its former painted armpit is simply cut away.
    # Seat the shoulder socket *inside* the brigandine, with a soft woven
    # gusset under the pauldron. Its edge is only exposed as the arm flexes.
    inward=1 if sh[0]<64 else -1
    socket=j.add(sh,(3.55*inward,1.25))
    cloth(dst,socket,el,palette=("#675741" if u=="slinger" else "#655c55"),
          weight=1.43 if u!="slinger" else 1.37,heading=inward)
    ellipse(ImageDraw.Draw(dst),el,2.45,2.25,"#695e51" if u=="slinger" else "#6c7069")
    j.mapped_bone(dst,im,box,orig(aa,ab),orig(ba,bb),sh,el,1.0)


def vambrace(dst,u,el,wrist,z):
    if u=="slinger":
        cloth(dst,el,wrist,palette="#74604d",weight=1.15,heading=1 if z=="l" else -1);return
    # Three articulated steel lames sit OVER a brown/black arming sleeve.
    # Facets are painted from the elbow/socket to the actual wrist, not a tube
    # scaled to bridge a missing arm. Thin warm rims match this unit's chest.
    cloth(dst,el,wrist,palette="#665d53",weight=1.28)
    dr=ImageDraw.Draw(dst);v=j.unit(j.sub(wrist,el));n=j.perp(v)
    if n[0]>.12:n=j.mul(n,-1)
    def q(t,o):return j.add(j.mix(el,wrist,t),j.mul(n,o))
    for x,beg,end in ((2.8,.1,.38),(2.5,.31,.61),(2.1,.55,.87)):
        poly(dr,[q(beg,-x),q(beg-.035,x*.26),q(beg,x),q(end,x*.85),
                 q(end+.07,.12),q(end-.03,-x*.83)],"#676d69" if u=="swordmaster" else "#6a665e")
        line(dr,[q(beg,.48),q(beg+.012,x*.72),q(end-.05,x*.53)],"#c2bbae",.87)
        line(dr,[q(end,-x*.7),q(end+.05,-.07),q(end,.73*x)],
             "#ab956d" if u=="swordmaster" else "#8c8171",.61)


@lru_cache(None)
def master_train(root,view):
    im=j.rgba(root/"assets/art/units/painted/views"/("swordmaster_"+view+".png"))
    a=np.asarray(im);H,W=a.shape[:2]
    region=(.53,.62,.69,.71) if view=="front" else (.31,.54,.49,.69)
    x,y,xx,yy=region;patch=a[int(y*H):int(yy*H),int(x*W):int(xx*W),:3]
    lum=(patch[...,0]*.58+patch[...,1]*.42)
    lum=Image.fromarray(np.clip(lum,0,255).astype("uint8")).resize((102,84),Image.Resampling.BICUBIC)
    y,x=np.mgrid[:84,:102];v=x/101.;q=y/83.;w=.62+.38*q;side=np.abs((v-.51)/(.47*w))
    # Soft, non-horizontal overlap under the belt, and natural scallops at the hem.
    bot=.91-.045*np.sin(3.2*np.pi*v)-.035*np.sin(6*np.pi*v)
    alpha=np.clip((1.-side)*19,0,1)*np.clip((bot-q)*28,0,1)*np.clip((q-.025*np.cos(v*9))*12,0,1)
    val=np.asarray(lum).astype(float)*.60+11-stripe(v,q)
    rgb=np.stack([val*.68+7,val*.88+12,val*1.48+35,alpha*255],axis=-1)
    return Image.fromarray(np.clip(rgb,0,255).astype("uint8"))


def stripe(v,q):
    return 7*np.sin((v*3.3+.22*q)*2*pi)+3*np.sin((v*8.1-.21*q)*2*pi)


def render_pair(unit,view,row,frame,*,root):
    if row==6 and frame==5:
        row,frame=0,0
    s=SUITS[unit];root=Path(root);front=view=="front";st=pose(unit,view,row,frame)
    dst=Image.new('RGBA',(192*j.S,144*j.S));f=frame
    for i in (0,1):draw_leg(dst,s,st,front,f,i)
    wool(dst,unit,st,f)
    if unit=="swordmaster":
        robe=master_train(root,view)
        j.rect(dst,robe,(46 if front else 48,88.5,33 if front else 32,23.8),
               st["centre"],st["shift"],st["roll"])
    def upper(z):sleeve(dst,root,unit,view,s,st,z)
    def fore(z):vambrace(dst,unit,st['e'+z],st['h'+z],z)
    def fist(z):
        v=(1.,0.) if row==5 else j.sub(st["h"+z],st["e"+z])
        gauntlet(dst,st["h"+z],v,right=z=="r",front=front,
                 light="#80654c" if unit=="slinger" else "#948776")
    def body():
        im=painted_torso(root/'assets/art/units/painted/views'/f'{unit}_{view}.png')
        j.rect(dst,im,(64-s.width*.5,s.crown,s.width,s.waist-s.crown),st["centre"],st["shift"],st["roll"])
        if unit=="swordmaster":
            # The cuirass ends in a rolled leather waistbelt, not the upper edge
            # of a blue rectangle. Its lower gilded rim continues into the
            # pleated overcoat; the long side-fold crosses and hides the seam.
            tr=st['trunk'];dr=ImageDraw.Draw(dst)
            def P(x,y):return tr((x,y))
            side=1 if front else -1
            def L(pts,clr,sz):line(dr,[P(*v) for v in pts],clr,sz)
            L([(54,96.3),(60,97.2),(67,97.5),(73.6,95.9)],'#4c4335',2.0)
            L([(55,95.7),(61,96.6),(67,96.7),(73.1,95.3)],'#927952',.68)
            if front:
                L([(66.,95.7),(69.4,95.4),(69.5,97.6),(66.,97.9),(66.,95.7)],'#b29b6e',.62)
            seam=[(64+side*a,b) for a,b in ((-9,88),(-10.4,91),(-12.6,96),(-14.2,100.5),(-14.9,105.9))]
            L(seam,'#263c72',2.0);L([(a+.75*side,b+.35) for a,b in seam],'#485985',.69)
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
