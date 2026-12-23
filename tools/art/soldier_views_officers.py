"""Four officer turnarounds from armless, full-skirted original paintings.

The sockets attach the player's existing gauntlet, sleeve and weapon pieces.
The body's painted hem and belt are a single surface, including under recoil.
"""
from functools import lru_cache
from math import cos, hypot, pi, radians, sin
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

import build_army as army
import soldier_views_fieldarms as field
import soldier_views_melee as joint
from soldier_views_clotharm import cloth, gauntlet, two_link

S=field.Suit
SUITS={
    'captain':S(43,101,36.5,23,11.3,.99,'sabre','club','#293e86','#70665a','#654831',True),
    'baron_general':S(38,99,44.2,24,15.4,1.06,'waraxe','hew','#293d73','#34487b','#574433',True),
    'marshal':S(41,99,41,23.2,15.2,.94,'mace','hew','#2c3c69','#67665c','#554331',True),
    'warden':S(42,100,38.5,24,12.9,1.06,'wardenblade','spear','#385087','#626546','#5b4633'),
}
HEM={'captain':107.5,'baron_general':108.5,'marshal':108.,'warden':108.}
UNITS=tuple(SUITS)

@lru_cache(None)
def cloth_color(root,u,v):
    """The indigo is the player's cloth; fur, steel, gold and burgundy are not tint layers."""
    img=joint.rgba(root/'assets/art/units/painted/views'/f'{u}_{v}.png')
    a=np.array(img);r,g,b=a[...,:3].astype('int16').transpose(2,0,1)
    indigo=(b>r+7)&(b>g+4)&(a[...,3]>0)
    # Tag dark woven indigo in the offline working image only. Its brightness
    # is recovered below rather than bleaching the wool or dyeing nearby steel.
    a[...,2]=np.where(indigo,np.maximum(b,np.minimum(245.,1.19*r+48.)),b)
    return Image.fromarray(a)

@lru_cache(None)
def panel(root,u,v):
    """A separate pleated piece of this officer's actual mantle, not a dye overlay on armour."""
    front=v=='front'
    w,h=144,232
    m=Image.new('L',(w,h));d=ImageDraw.Draw(m)
    if u=='warden':
        pts=[(.23,.04),(.52,.05),(.68,.19),(.62,.34),(.73,.52),(.89,.84),
             (.78,.93),(.62,.94),(.50,.98),(.30,.93),(.18,.96),(.08,.91),(.18,.65),(.23,.33)]
        # His hunting coat remains olive: the indigo half-cape drapes from the
        # clasp over one hip, on opposite sides when turning the actual body.
    else:
        pts=[(.33,.02),(.68,.06),(.62,.25),(.72,.48),(.84,.85),(.75,.98),
             (.54,.91),(.34,.99),(.13,.94),(.20,.78),(.33,.38)]
    if not front:pts=[(1.-x,y) for x,y in pts]
    d.polygon([(round(x*w),round(y*h)) for x,y in pts],fill=255)
    yy,xx=np.indices((h,w));x=xx/(w-1);y=yy/(h-1)
    fabric=cloth_color(root,u,v)
    patch=fabric.crop((int(fabric.width*.36),int(fabric.height*.39),
                       int(fabric.width*.61),int(fabric.height*.47))).convert("L").resize((37,32),Image.Resampling.LANCZOS)
    texture=np.asarray(patch,dtype=float);grain=texture[(yy//3)%32,(xx//2)%37]-texture.mean()
    # Converging weight-bearing folds; ochre thread follows the lower edge.
    xl=x if front else 1-x
    fan=(xl-.44)/(1+y*.78)
    bright=48+10*np.cos(fan*56-1.5*y)+7*np.cos(fan*31+y*2.9)+grain*.21-11*xl
    shade=np.zeros((h,w,4),'uint8')
    shade[...,:3]=np.clip(np.stack((bright*.81,bright*.94+3,bright*1.17+50),axis=-1),0,255)
    shade[...,3]=np.asarray(m.filter(ImageFilter.GaussianBlur(.45)))
    return Image.fromarray(shade)

def pose(u,v,row,f):
    s=SUITS[u];front=v=='front';sg=1 if front else -1;st=field.socket_pose(s,front,row,f)
    if row==5:return st
    sr,sl=st['sr'],st['sl'];theta=st['theta']
    if row==3:theta+=(-1. if u=='marshal' else 7.8)*sg*field.DELTA[f]
    st['theta']=theta;ax=(cos(radians(theta)),sin(radians(theta)))
    hr=st['hr']
    if u in ('warden','captain') and row in (0,1,6):
        hr=field.moved(sr,-.8*sg,17.6+.8*sin(f*pi/3))
    if row==3 and front:hr=field.moved(hr,-2.9*field.DELTA[f],0)
    st['hr']=hr
    if u=='baron_general':
        st['hl']=joint.add(hr,joint.mul(ax,6.1))
    else:st['hl']=field.moved(sl,-2.5*sg,17.2+.4*sin(f*pi/3))
    for z in 'rl':
        a=st['s'+z];h=st['h'+z];d=joint.sub(h,a);span=hypot(*d)
        if span>23.8:
            h=joint.add(a,joint.mul(d,23.8/span));st['h'+z]=h
        st['e'+z]=two_link(a,h,(-1 if z=='r' else 1)*sg,12.3,11.9)
    return st

def render_pair(unit,view,row,frame,*,root):
    if row==4 or (row==6 and frame==5):row,frame=0,frame if row==4 else 0
    u=unit;s=SUITS[u];front=view=='front';g=1 if front else -1
    root=Path(root);st=pose(u,view,row,frame)
    dst=Image.new('RGBA',(192*joint.S,144*joint.S))
    for i in (0,1):field.draw_leg(dst,s,st,front,frame,i)
    def arm(z,upper):
        a,e,h=(st[k+z] for k in 'seh')
        if u in ('captain','warden') and upper:
            cloth(dst,a,e,palette=s.sleeve,weight=1.49,heading=-1 if z=='r' else 1)
        elif u in ('captain','warden') and not upper:
            cloth(dst,e,h,palette=('#6a665b' if u=='captain' else '#756854'),weight=1.18,heading=-1 if z=='r' else 1)
            if u=='captain':
                # Narrow woven facing underneath the officer's gold-trimmed cuffs.
                a1=joint.mix(e,h,.59);a2=joint.mix(e,h,.84)
                dr=ImageDraw.Draw(dst);field.line(dr,[a1,a2],'#304a8c',4.5)
                field.line(dr,[joint.mix(a1,a2,.81),a2],'#b69a59',.72)
        else:
            field.arm_layer(dst,root,u,s,st,z,upper=upper,low=not upper)
            if upper:
                im=joint.limb(root,'upper_plate',s.sleeve)
                joint.segment(dst,im,joint.mix(a,e,-.05),joint.mix(a,e,.68),1.15)
    def palm(z):
        axis=(cos(radians(st['theta'])),sin(radians(st['theta']))) if row!=5 else (1.,0.)
        gauntlet(dst,st['h'+z],axis,right=z=='r',front=front,light='#82766a' if s.plate else '#78614a')
    def body():
        img=cloth_color(root,u,view)
        joint.rect(dst,img,(64-s.width*.5,s.crown,s.width,HEM[u]-s.crown),st['centre'],st['shift'],st['roll'])
        if u in ('warden','baron_general'):
            # The heraldic scarf continues from the side-view collar down the
            # off-hand hip; the baron instead has an exposed indigo tabard.
            if u=='warden':
                box=(62. if front else 43.,s.crown+22.,23.5,42.)
            else:
                box=(48. if front else 66.,s.crown+37.,17.5,33.)
            joint.rect(dst,panel(root,u,view),box,st['centre'],st['shift'],st['roll'])
    def weapon(slung=False):
        if slung:field.prop(dst,s,st['trunk']((62.,86.)),(-115 if front else -65),.80)
        else:field.prop(dst,s,st['hr'],st['theta'],st['reach'])
    if row==5:
        if front:weapon(True)
        body()
        if not front:weapon(True)
        for z in 'lr':arm(z,True);arm(z,False);palm(z)
    elif front:
        body()
        for z in 'lr':arm(z,True);arm(z,False)
        weapon();palm('r');palm('l')
    else:
        # Right hand and equipment point away from the viewer. Only the
        # outside shoulder/elbow contour is visible beside the officer's back.
        for z in 'lr':arm(z,True);arm(z,False)
        weapon();palm('r');palm('l');body()
    im=dst.resize(joint.SIZE,Image.Resampling.LANCZOS)
    a=im.getchannel('A');im=Image.composite(im,Image.new('RGBA',im.size),a.point(lambda x:255 if x else 0))
    raw=np.array(im);neutral,mask=army.cloth_split(im.copy())
    lum=raw[...,0]*.43+raw[...,1]*.57
    grey=Image.fromarray(np.clip(43.+1.53*lum,38,223).astype('uint8'))
    return Image.composite(Image.merge('RGBA',(grey,grey,grey,a)),neutral,mask.getchannel('R')),mask
