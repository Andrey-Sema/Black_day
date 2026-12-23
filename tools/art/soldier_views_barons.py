"""Baronial company captains: their individual painted mantles, helmets and badges.

The pennant, horned trophy and oak shield are the actual side kit, positioned
on a facing-aware back socket. Their sunward cloth, iron and brass stay separate.
"""
from functools import lru_cache
from math import atan2, cos, degrees, pi, radians, sin
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

import build_army as army
import soldier_views_fieldarms as field
import soldier_views_melee as j

SUITS={
    "drill_captain":field.Suit(42,101,41.5,24,13.,1.02,"sabre","club","#29397c","#708078","#584735",True),
    "war_captain":field.Suit(41,101.5,48.,29.,15.1,.94,"waraxe","hew","#394a69","#667571","#534235",True),
    "shield_captain":field.Suit(42,101,43.,23,15.3,.92,"arming","club","#394569","#756856","#5b4939"),
}
UNITS=tuple(SUITS)
KIT={"drill_captain":("pennant",29.),"war_captain":("trophy",18.),"shield_captain":("banner",32.)}
TINT={"drill_captain":(46,83,132,179,221),"war_captain":(22,41,72,111,155),"shield_captain":(36,59,102,152,186)}
CONTACT=(1.,.88,.61,.34,.13,0.)

# The source is a genuinely sleeveless head/torso with its own painted skirt;
# all articulated arms and feet come from the side character's wardrobe.
HEMS = {"drill_captain": (106.,108.), "war_captain": (111.,111.),
        "shield_captain": (106.,107.)}


@lru_cache(maxsize=12)
def coat(root,u,v):
    raw=np.array(j.rgba(root/"assets/art/units/painted/views"/f"{u}_{v}.png"))
    r,g,b=(raw[...,n].astype(float) for n in range(3))
    # Only the actual indigo cloth, never dark metal or warm skin.
    if u=="war_captain":
        # The lower tabard is the baron's livery; his brown cast-steel tassets
        # and belt remain their own materials. Pigment follows the cloth weave.
        h,w=r.shape; y=(np.arange(h)[:,None]+.5)/h
        x=np.abs((np.arange(w)[None,:]+.5)/w-.5)
        textile=((y>.82)|((y>.72)&(x<.16))|((y>.78)&(x<.23)))&(r>g*1.08)&(r>b*1.12)
        lum=.45*r+.40*g+.15*b
        for ch,ratio in enumerate((.62,.77,1.37)):
            raw[...,ch]=np.where(textile,lum*ratio+(4. if ch==2 else 0.),raw[...,ch]).clip(0,255).astype(np.uint8)
        r,g,b=(raw[...,i].astype(float) for i in range(3))
    fabric=(b>r*1.15+3)&(b>g*1.08+2)&(r<137)
    if u=="drill_captain" and v=="back":
        # The central travelling pleat is turned back to its unfaded slate
        # lining. Keep the two outer blue gores and their gold edging heraldic.
        h,w=r.shape;y=(np.arange(h)[:,None]+.5)/h
        x=np.abs((np.arange(w)[None,:]+.5)/w-.5)
        edge=.10+.23*np.clip((y-.47)/.4,0.,1.)
        lining=fabric&(y>.48)&(y<.84)&(x<edge)
        lum=.22*r+.40*g+.38*b
        for ch,k in enumerate((.68,.74,.86)):
            raw[...,ch]=np.where(lining,lum*k,raw[...,ch]).astype(np.uint8)
        fabric &= ~lining
        r,g,b=(raw[...,i].astype(float) for i in range(3))
    raw[...,2]=np.where(fabric,np.maximum(b,r*1.18+45.),b).clip(0,255).astype(np.uint8)
    return Image.fromarray(raw)


def torso(dst,root,u,v,st):
    s=SUITS[u];tex=coat(root,u,v)
    height=HEMS[u][v=="back"]-s.crown
    w=tex.width*height/tex.height*{"drill_captain":1.04,"war_captain":1.15,"shield_captain":1.07}[u]
    # As the pelvis sinks, folds bunch above the knees. Preserve the head,
    # armour and buckle; only the lower cloth shortens, leaving the boots clear.
    if st['row']==6 and st['shift'][1]>0.:
        lift=.62*st['shift'][1]; split=round(tex.height*.70)
        n=max(2,round((height-lift)*tex.height/height)-split)
        top=tex.crop((0,0,tex.width,split))
        hem=tex.crop((0,split,tex.width,tex.height)).resize((tex.width,n),Image.Resampling.LANCZOS)
        tex=Image.new("RGBA",(tex.width,split+n));tex.paste(top);tex.paste(hem,(0,split))
        height-=lift
    # The canvas is centred on the belt, not on the crest sticking out to one side.
    j.rect(dst,tex,(64-w*.5,s.crown,w,height),st['centre'],st['shift'],st['roll'])


def pose(u,v,row,f):
    if row==6 and f==5:return pose(u,v,0,0)
    s=SUITS[u];front=v=="front";g=1 if front else -1
    st=field.socket_pose(s,front,row,f);r=st['row'];sr,sl=st['sr'],st['sl'];p=f*pi/3.
    if r==5:return st
    if u=="drill_captain":
        # Twisted sabre salute, non-weapon hand on the belt rather than its blade.
        st['hl']=field.moved(sl,-4.5*g,17.2);st['el']=field.moved(sl,5.2*g,12.4)
        if r in (0,1): st['hr']=field.moved(st['hr'],.8*g,-2.3);st['theta']=(-108 if front else -72)+1.8*sin(p)
        if r==2:st['hr']=field.moved(sr,-5.4*g,-3);st['theta']=(-121 if front else -59)
        if r==3:st['theta']=(107,110,120,145,-128,-110)[f] if front else (-79,-81,-79,-65,-58,-72)[f]
    elif u=="war_captain":
        st['hl']=field.moved(sl,-3.8*g,16.);st['el']=field.moved(sl,3.85*g,10.9)
        if r in (0,1):st['hr']=field.moved(st['hr'],-3.3*g,-2.7);st['theta']=(-113 if front else -67)+1.5*sin(p)
        if r==2:st['hr']=field.moved(sr,-6.1*g,2.);st['theta']=(-136 if front else -44)
        if r==3:
            st['hr']=j.mix(st['hr'],field.moved(sr,-4.4*g,20.2 if front else -2.0),CONTACT[f]);st['theta']=(115,117,127,141,-136,-112)[f] if front else (-72,-74,-73,-63,-57,-67)[f]
            st['reach']=(.79,.76,.60,.43,.62,.92)[f]
    else:
        # Raise the pavise to cover the sword opening. At contact it stays
        # on the OTHER physical arm, so it does not hide the sword completely.
        st['hl']=field.moved(sl,-.75*g,13.8);st['el']=field.moved(sl,2.2*g,9.4)
        if r in (0,1):st['hl']=field.moved(st['hl'],0,.4*sin(p))
        if r==2:st['hl']=field.moved(st['hl'],-1.7*g,-2.);st['theta']=(-120 if front else -60)
        if r==3:st['hl']=field.moved(st['hl'],1.2*g*CONTACT[f],-1.05*CONTACT[f]);st['theta']=(102,105,117,141,-127,-110)[f] if front else (-81,-82,-77,-68,-59,-70)[f]
    if r==6:
        k=j.RECOIL[f];st['hl']=field.moved(st['hl'],g*2.2*k,-.72*k*g);st['el']=field.moved(st['el'],1.1*g*k,-.6*k*g)
    return st

def insignia(dst,root,u,v,st,f):
    style,top=KIT[u];g=1 if v=="front" else -1;r=st['row']; phase=sin(f*pi/3)
    # Pin the pole below the shoulder blades and let the top sway very slightly.
    trophy_socket=12.0 if v=="front" else 11.6
    x=64+g*(trophy_socket if style=="trophy" else 17.)
    rust=(1.6*phase if r==1 else 1.2*phase if r==5 else .32*phase if r==0 else 0.)
    if r==6:rust=-1.1*j.RECOIL[f]*g
    base=st['trunk']((64+g*6.6,93.)); tip=st['trunk']((x+rust,top+{'pennant':4.,'trophy':11.,'banner':2.}[style]))
    dr=ImageDraw.Draw(dst);field.line(dr,[base,tip],"#443226",2.3);field.line(dr,[field.moved(base,-.4),field.moved(tip,-.4)],"#ae8b55",.84)
    frame=0 if rust<-.48 else 2 if rust>.48 else 1
    tex=j.rgba(root/"assets/art/units/gear"/f"badge_{style}_{frame}.png")
    l,rr,lo,hi=army.BADGE_ART[style];w=rr-l;h=hi-lo
    # A pennant always streams outward from the face; seen from the rear,
    # its sewn gold relief is subdued. This flips ONLY its reverse textile.
    fac=-g; x0=tip[0]+l*fac; y0=tip[1]-hi;ang=st['roll']*.55
    j.stamp(dst,tex,(x0,y0),j.turn((w*fac/tex.width,0),ang),j.turn((0,h/tex.height),ang))

@lru_cache(None)
def shield_facing(root):
    # Sun-faded blue waxed linen over oak. Copper rivets, dents and wooden
    # borders are irreplaceable materials, not areas to dye with the player.
    a=np.array(j.rgba(root/"assets/art/units/gear/oak_pavise.png"))
    r,g,b=(a[:,:,i].astype(float) for i in range(3))
    linen=(b>r*1.05+2)&(b>g*.99)&(g>r*.99)
    a[:,:,2]=np.where(linen,np.maximum(b,r*1.17+47.),b).clip(0,255).astype(np.uint8)
    return Image.fromarray(a)

def shield(dst,root,u,v,st,slung=False):
    if u!="shield_captain":return
    g=1 if v=="front" else -1;sh=st['hl'];row=st['row']
    p=st['trunk']((64.,85.)) if slung else field.moved(sh,1.1*g,4.)
    w=24. if slung or g>0 else 16.8;h=40.5 if slung else 42.
    a=st['roll']*.9+(.05*g if row==2 else -.04*g if row==3 else 0.)
    if row==6:a+=.07*j.RECOIL[min(5,st.get('frame',0))]*g
    if slung==(g<0):
        tex=shield_facing(root);j.rect(dst,tex,(p[0]-w/2,p[1]-h/2,w,h),p,angle=a)
    else:
        dr=ImageDraw.Draw(dst)
        def at(x,y):return j.add(p,j.turn((x*w,y*h),a))
        outline=[(-.41,-.47),(.27,-.5),(.48,-.36),(.44,.43),(.28,.505),(-.39,.48),(-.49,.34),(-.48,-.3)]
        field.poly(dr,[at(x,y) for x,y in outline],"#564737")
        inside=[(-.37,-.43),(.25,-.46),(.42,-.33),(.38,.405),(.25,.45),(-.34,.43),(-.41,.32),(-.41,-.29)]
        field.poly(dr,[at(x,y) for x,y in inside],"#8a704a")
        for x in (-.23,0,.23):field.line(dr,[at(x,-.41),at(x,.42)],"#685238",.73)
        for y in (-.22,.23):field.line(dr,[at(-.39,y),at(.39,y)],"#4e402e",2.2)
        field.line(dr,[at(-.07,-.18),at(.11,-.10),at(.11,.13),at(-.04,.17)],"#ad8c5b",1.65)

def render_pair(unit,view,row,frame,*,root):
    if unit not in SUITS or view not in ("front","back") or row not in range(7) or frame not in range(6):
        raise ValueError((unit,view,row,frame))
    root=Path(root);u=unit;v=view;front=v=="front";s=SUITS[u]
    # The sixth recoil phase is the original resting pose, badge and off-hand included.
    f=0 if row==6 and frame==5 else frame
    st=pose(u,v,row,frame);st['frame']=f;dst=Image.new("RGBA",(192*j.S,144*j.S))
    for i in (0,1):field.draw_leg(dst,s,st,front,f,i)
    if front:insignia(dst,root,u,v,st,f)
    def trunk():torso(dst,root,u,v,st)
    def upper(z):field.arm_layer(dst,root,u,s,st,z,low=False)
    def bottom(z):field.arm_layer(dst,root,u,s,st,z,upper=False)
    def fist(z):field.arm_layer(dst,root,u,s,st,z,hand=True)
    def blade(tied=False):
        if tied:field.prop(dst,s,st['trunk']((64.,88.)),-109 if front else -71,.73)
        else:field.prop(dst,s,st['hr'],st['theta'],st['reach'])
    if row==5:
        if front:blade(True);shield(dst,root,u,v,st,True)
        trunk()
        if not front:insignia(dst,root,u,v,st,f);blade(True);shield(dst,root,u,v,st,True)
        for z in 'lr':upper(z);bottom(z);fist(z)
    elif front:
        trunk()
        for z in 'lr':upper(z);bottom(z)
        blade();fist('r');fist('l');shield(dst,root,u,v,st)
    else:
        # The left hand rests at the front belt (or in the shield strap);
        # its folded forearm must not be painted across the rear of the coat.
        blade();shield(dst,root,u,v,st);upper('l');bottom('l');fist('l')
        trunk();insignia(dst,root,u,v,st,f)
        upper('r');bottom('r');fist('r')
    im=dst.resize(j.SIZE,Image.Resampling.LANCZOS);im=Image.composite(im,Image.new('RGBA',im.size),im.getchannel('A').point(lambda a:255 if a else 0))
    arr=np.array(im);lum=.60*arr[:,:,1]+.40*arr[:,:,0]
    neutral,mask=army.cloth_split(im.copy())
    mapped=np.rint(np.interp(lum,(7,24,48,83,132),TINT[u])).astype(np.uint8);grey=Image.fromarray(mapped)
    cloth=Image.merge("RGBA",(grey,grey,grey,im.getchannel("A")))
    return Image.composite(cloth,neutral,mask.getchannel("R")),mask
