"""Articulated engineer, bill and greatsword: their own painted tools and coats.

Soft shoulders are independent cut volumes from the front OR rear wardrobe.
They rotate a fraction of the upper arm, over its socket and under the forearm.
The side view only supplies scale, original weapon and team-value reference.
"""
from dataclasses import replace
from functools import lru_cache
from math import atan2, cos, degrees, pi, radians, sin
from pathlib import Path

import numpy as np
from PIL import Image, ImageChops, ImageDraw, ImageFilter

import build_army as army
import soldier_views_fieldarms as field
import soldier_views_melee as j
import soldier_views_clotharm as tailoring


SUITS = {
    "sapper": field.Suit(45,101,40,22,14.0,.96,"hammer","hammer",
                         "#2b4588","#675d4c","#694d36"),
    "billman": field.Suit(44,101,39,23,13.6,1.0,"bill","hook",
                          "#405079","#374b8a","#644e37"),
    "greatsword": field.Suit(40,99,40,25,14.6,1.06,"greatblade","blade",
                             "#344d89","#354275","#534337",True),
}
UNITS=tuple(SUITS)
CONTACT=(1.,.86,.57,.30,.12,0.)
# All coordinates are fractions of the actual trimmed 360px torso, not a
# generic cap shared by these fighters. The inner boundaries trace the seams.
CAPS={
    "sapper":((-.022,.40),(.09,.368),(.214,.326),(.240,.397),(.292,.519),
              (.264,.609),(.20,.664),(.12,.694),(.062,.682),(.00,.625),(-.02,.53)),
    "billman":((-.02,.44),(.07,.395),(.161,.374),(.218,.399),(.239,.476),
               (.245,.575),(.209,.649),(.155,.627),(.089,.565),(.03,.513),(-.02,.48)),
    "greatsword":((-.02,.44),(.06,.410),(.145,.378),(.200,.355),(.235,.426),
                  (.282,.535),(.252,.638),(.190,.705),(.11,.701),(.044,.652),(-.02,.554)),
}


@lru_cache(maxsize=32)
def layers(root,unit,view):
    im=j.rgba(root/"assets/art/units/painted/views"/f"{unit}_{view}.png")
    if unit=="billman":
        # Both views are actual armless sources trimmed to the cuirass armhole.
        # A quilted shoulder is an independent patch, never a hanging upper arm.
        shoulders=[]
        for side in ("left","right"):
            patch=j.rgba(root/"assets/art/units/painted/views/parts"/f"{unit}_{view}_shoulder_{side}.png")
            box=patch.getchannel("A").getbbox()
            shoulders.append((box,patch.crop(box)))
        return im,shoulders
    w,h=im.size;parts=[];base=im.copy()
    for left in (True,False):
        outline=[((x if left else 1-x)*w,y*h) for x,y in CAPS[unit]]
        m=Image.new("L",im.size);ImageDraw.Draw(m).polygon(outline,fill=255)
        m=m.filter(ImageFilter.GaussianBlur(.75))
        cap=im.copy();cap.putalpha(ImageChops.multiply(im.getchannel("A"),m))
        box=cap.getchannel("A").getbbox(); assert box
        # Leave a small underlap; rotation must not expose a transparent seam.
        cut=m.filter(ImageFilter.MinFilter(13))
        base.putalpha(ImageChops.subtract(base.getchannel("A"),cut))
        parts.append((box,cap.crop(box)))
    return base,parts


def cap(dst,root,u,v,st,part):
    s=SUITS[u];front=v=="front";screen_left=(part=="r")==front
    body,parts=layers(root,u,v);box,tex=parts[0 if screen_left else 1]
    if u=="billman":
        # This cap is the shoulder of the moving upper arm. Keeping it on the
        # neutral torso creates two downward "arms" while his hands climb.
        sh,el=st["s"+part],st["e"+part];d=j.unit(j.sub(el,sh));normal=j.perp(d)
        # Preserve the painted anatomical side when the bone is pointing up.
        if normal[0]<0:normal=j.mul(normal,-1)
        along=j.mul(d,.96);ww=8.6;hh=11.1
        pivot=j.mix(sh,el,.31)
        a=j.mul(normal,ww/tex.width);b=j.mul(along,hh/tex.height)
        origin=j.sub(j.sub(pivot,j.mul(a,tex.width*.5)),j.mul(b,tex.height*.50))
        j.stamp(dst,tex,origin,a,b)
        return
    w,h=body.size; sx=s.width/w;sy=(s.waist-s.crown)/h
    x0=64-s.width*.5;y0=s.crown
    sign=-1 if screen_left else 1
    ax=64+sign*.34*s.width;ay=s.crown+s.crest_to_shoulder-1.
    origin=(x0+box[0]*sx,y0+box[1]*sy)
    elbow,shoulder=st["e"+part],st["s"+part];d=j.sub(elbow,shoulder)
    swing=(degrees(atan2(d[1],d[0]))-90.+180.)%360.-180.
    # Rounded cloth rolls over the shoulder, not with the whole arm like a stick.
    a=st["roll"]+radians(max(-46.,min(46.,(swing+sign*17.)*.49)))
    pivot=st["trunk"]((ax,ay)); px=j.add(pivot,j.turn(j.sub(origin,(ax,ay)),a))
    j.stamp(dst,tex,px,j.turn((sx,0),a),j.turn((0,sy),a))


def pose(u,v,row,frame):
    if row==6 and frame==5:return pose(u,v,0,0)
    s=SUITS[u];front=v=="front";g=1 if front else -1;f=frame;p=f*pi/3
    # Common gait, grounded recoil and rung rhythm; distinct grip geometry and
    # action arcs below for a short hammer, a bill and a two-hand greatsword.
    proto=replace(s,motion=("club" if u=="sapper" else "hew"))
    st=field.socket_pose(proto,front,row,f); sr,sl=st['sr'],st['sl']
    if row==5:return st
    if row==4:row=0
    if u=="sapper":
        if row==2:
            st['hr']=field.moved(sr,-6.8*g,-3.8);st['er']=field.moved(sr,-8.9*g,6.1)
            st['theta']=(-126 if front else -54);st['reach']=.94
        elif row==3:
            k=CONTACT[f];st['theta']=(108,103,115,140,-136,-113)[f] if front else (-70,-69,-66,-56,-62,-67)[f]
            st['reach']=(.88,.84,.70,.46,.78,.92)[f]
            st['hr']=j.mix(st['hr'],field.moved(sr,-5.3*g,14. if front else -3.),k)
            st['hl']=j.mix(st['hl'],field.moved(sl,-2.6*g,11.),k)
    elif u=="billman":
        if row==2:
            st['theta']=102. if front else -75.;st['reach']=.56
            st['hr']=field.moved(sr,-.7*g,18.3)
        elif row==3:
            st['theta']=(99,103,117,145,-117,-105)[f] if front else (-83,-80,-74,-60,-62,-75)[f]
            st['reach']=(.74,.69,.54,.42,.69,.95)[f]
            st['hr']=j.mix(st['hr'],field.moved(sr,-2.1*g,20. if front else -3.),CONTACT[f])
        if row in (0,1):
            # Slide the lower hand toward the belly. The opposite forearm now
            # crosses diagonally up to the upper grip with a real bent elbow.
            st['hr']=field.moved(st['hr'],6.7*g,-1.75)
        d=(cos(radians(st['theta'])),sin(radians(st['theta'])))
        if row in (2,3):st['hr']=field.moved(st['hr'],4.0*g,-.8)
        if not front:
            # Show the shaft beside the right hip; both grips are forward of
            # the body, not resting on the centre of its back.
            st['hr']=field.moved(st['hr'],3.0 if row in (0,1) else 3.4,0.)
        along=-10.8 if d[1]>.20 else 13.4
        st['hl']=j.add(st['hr'],j.mul(d,along*st['reach']))
        st['er']=tailoring.two_link(sr,st['hr'],-g,13.2,14.1)
        st['el']=tailoring.two_link(sl,st['hl'],g,14.0,14.7)
        if not front:
            # His left hand grips in front of the coat. Foreshorten the near
            # edge of the upper arm as it turns away from this camera.
            st['el']=j.mix(sl,st['hl'],.25)
            st['el']=field.moved(st['el'],-8.5,7.6)
    else:
        if row in (0,1):
            st['hr']=j.add(st['hr'],(-1.1*g,-3.1));st['theta']=(-113. if front else -67.)+1.1*sin(p)
        elif row==2:
            st['hr']=field.moved(sr,-4.6*g,8.0);st['theta']=(-126. if front else -54.);st['reach']=.87
        elif row==3:
            st['theta']=(107,112,124,147,-128,-113)[f] if front else (-73,-76,-79,-63,-58,-67)[f]
            st['reach']=(.79,.75,.62,.47,.72,.93)[f]
            st['hr']=j.mix(st['hr'],field.moved(sr,-1.4*g,16.7 if front else -4.4),CONTACT[f])
        elif row==6:st['theta']+=(-10. if front else 10.)
        d=(cos(radians(st['theta'])),sin(radians(st['theta'])))
        # Second palm closes on the handle, never halfway along the blade.
        st['hl']=j.sub(st['hr'],j.mul(d,3.9));st['el']=field.moved(sl,-4.7*g,12.2)
    return st


def skirts(dst,u,front,st,f):
    # Independent wool underlayers beneath the actual leather work apron, the
    # billman's tabbed brigandine and the greatsword's tied sash. These sit on
    # the hips, NEVER recolouring iron, rivets, faces or working leather.
    level={"sapper":(12.7,105.6,3.0),"billman":(15.,112.4,1.4),
           "greatsword":(15.0,112.,1.8)}[u]
    width,hem,gap=level
    if u=="sapper" and not front:width,hem=10.,103.
    if u=="greatsword" and not front:width,hem=13.7,110.8
    s=SUITS[u]; belt=s.waist-8.5;draw=ImageDraw.Draw(dst)
    def point(x,y):
        pt=st["trunk"]((64+x,y))
        # Hem lags the waist a little while a knee takes the step or the blow.
        w=max(0,min(1,(y-belt)/(hem-belt)))
        ox,oy=st['shift'];sway=sin(f*pi/3)*(.52 if st['row'] in (1,5) else 0)
        return (pt[0]+sway*w-.18*ox*w,pt[1]-.30*oy*w)
    for side in (-1,1):
        # A taper and dark central slit leave two separately legible knees.
        edges=[(gap*.5,belt),(.79*width,belt),(width+1.,hem-4.),
               (.95*width,hem-1.45),(.64*width,hem),(.29*width,hem-.6),
               (gap,hem-1.3)]
        xy=lambda a,b:point(side*a,b)
        field.poly(draw,[xy(x,y) for x,y in edges],"#273959")
        # Fold highlights follow vertical warp, rather than a painted-on blue
        # rectangle; doubled hems are a narrow second thread at game scale.
        for a,b,color in ((.22,.32,"#354f91"),(.36,.54,"#294173"),
                            (.58,.76,"#38538a"),(.81,.92,"#2f477f")):
            field.poly(draw,[xy(a*width,belt),xy(b*width,belt),xy((b+.09)*width,hem-1.95),
                             xy((a+.07)*width,hem-1.2)],color)
        field.line(draw,[xy(gap,hem-2.25),xy(.50*width,hem-1.4),xy(.86*width,hem-2.1)],
                   "#527090",.72)


def render_pair(unit,view,row,frame,*,root):
    if unit not in SUITS or view not in ("front","back") or row not in range(7) or frame not in range(6):
        raise ValueError((unit,view,row,frame))
    root=Path(root);f=frame;s=SUITS[unit];front=view=="front";st=pose(unit,view,row,f)
    dst=Image.new("RGBA",(192*j.S,144*j.S))
    for i in (0,1):field.draw_leg(dst,s,st,front,f,i)
    skirts(dst,unit,front,st,f)
    def torso():
        im=layers(root,unit,view)[0]
        j.rect(dst,im,(64-s.width*.5,s.crown,s.width,s.waist-s.crown),
               st["centre"],st["shift"],st["roll"])
    def upper(z):
        # Underlying socket stays inside the painted cap even with raised hands.
        field.arm_layer(dst,root,unit,s,st,z,low=False)
        cap(dst,root,unit,view,st,z)
    def lower(z):
        if unit=="billman":
            tailoring.cloth(dst,st["e"+z],st["h"+z],palette="#3a4c6c",weight=1.00,heading=-1 if z=="r" else 1)
        else:field.arm_layer(dst,root,unit,s,st,z,upper=False)
    def hand(z):
        if unit=="billman" and st['row']!=5:
            axis=(cos(radians(st['theta'])),sin(radians(st['theta'])))
            tailoring.gauntlet(dst,st["h"+z],axis,right=z=="r",front=front)
        else:field.arm_layer(dst,root,unit,s,st,z,hand=True)
    def carried():
        theta=-104. if front else -76.
        field.prop(dst,s,st["trunk"]((64,85)),theta,(.77 if unit=="billman" else .88))
    def held():field.prop(dst,s,st['hr'],st['theta'],st['reach'])
    if row==5:
        if front:carried()
        torso()
        if not front:carried()
        for z in "lr":upper(z);lower(z);hand(z)
    elif front:
        torso()
        for z in "lr":upper(z);lower(z)
        held();hand("l");hand("r")
    else:
        if unit=="billman":
            for z in "lr":upper(z);lower(z)
            held();hand("l");hand("r");torso()
            # The rear shoulder rolls overlap the cuirass. Forearms are visible
            # around its edge only; neither cuff is drawn across the back.
            for z in "lr":cap(dst,root,unit,view,st,z)
        else:
            lower("l");hand("l");held();torso();upper("l")
            upper("r");lower("r");hand("r")
            if unit=="sapper":lower("l");hand("l")
    out=dst.resize(j.SIZE,Image.Resampling.LANCZOS)
    out=Image.composite(out,Image.new("RGBA",out.size),out.getchannel('A').point(lambda a:255 if a else 0))
    raw=np.asarray(out);lum=raw[...,1]*.59+raw[...,0]*.41
    neutral,mask=army.cloth_split(out.copy())
    # Separate where the source is indigo from how bright this individual
    # soldier's cloth actually looks under the game's teams and daylight.
    targets={"sapper":(59,99,145,180,207),"billman":(51,84,136,194,217),
             "greatsword":(55,97,148,198,224)}
    lut=np.rint(np.interp(lum,(9,28,50,81,131),targets[unit])).astype(np.uint8)
    grey=Image.fromarray(lut);cl=Image.merge("RGBA",(grey,grey,grey,out.getchannel("A")))
    return Image.composite(cl,neutral,mask.getchannel("R")),mask
