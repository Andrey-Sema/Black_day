"""A sewn gambeson forearm in perspective, with cloth volume between two real joints."""
from math import cos, hypot, pi, sin, sqrt
from PIL import ImageColor, ImageDraw
import soldier_views_melee as j


def two_link(s,h,outer,upper=14.3,fore=14.7):
    """Choose the bent outward elbow, not the straight interpolation between joints."""
    v=j.sub(h,s);span=max(.08,hypot(*v));u=j.mul(v,1./span);n=j.perp(u)
    a=min(upper,max(0.,(upper**2-fore**2+span**2)/(2*span)))
    altitude=sqrt(max(0.,upper**2-a*a));base=j.add(s,j.mul(u,a))
    e1=j.add(base,j.mul(n,altitude));e2=j.sub(base,j.mul(n,altitude))
    return max((e1,e2),key=lambda p:outer*(p[0]-s[0])*.68+(p[1]-s[1]))


def cloth(dst,e,w,*,palette,weight=1.,heading=1):
    """Draw a bunched elbow, a conical wrist cuff and short offset creases.

    Model the cross section in screen-space light, not a flat blue cylinder.
    The light changes with the surface normal; extents stay on the two bones.
    """
    d=j.unit(j.sub(w,e));n=j.perp(d)
    if n[0]>.2 or (abs(n[0])<.2 and n[1]>.0):n=j.mul(n,-1)
    dr=ImageDraw.Draw(dst);r,g,b=ImageColor.getrgb(palette)
    def pt(t,x):
        hump=sin(t*pi)*.77
        width=(2.4+.95*sin(min(1.,t*2.25)*pi)-.45*t+.45*sin(t*pi))*weight
        arc=heading*hump*.45
        mid=j.mix(e,w,t)
        p=j.add(mid,j.mul(n,arc+x*width));return (round(p[0]*j.S),round(p[1]*j.S))
    def mul(col,k):return tuple(round(max(0,min(255,ch*k))) for ch in col)
    def ink(points,col,width):
        dr.line([pt(*p) for p in points],fill=col,width=max(1,round(width*j.S)),joint="curve")
    # The lit upper sleeve, mid-tone and deep inner elbow share a smooth ramp.
    for i in range(14):
        a=(-1.+2*i/14);bnd=a+2/14
        for k in range(12):
            t=k/12;zz=(a+bnd)*.5
            light=.42+.49*sqrt(max(0,1-zz*zz))+.31*zz+.08*cos((t*.76-zz*.15)*2*pi)
            dr.polygon([pt(t,a),pt(t,bnd),pt((k+1)/12,bnd),pt((k+1)/12,a)],fill=mul((r,g,b),light))
    # These are asymmetric diagonal gathering folds, not a series of pipe bands.
    for t,who in ((.13,1),(.31,-1),(.52,1)):
        ink([(t-.09,.82*who),(t,.23*who),(t+.12,-.32*who)],mul((r,g,b),.43),1.14)
        ink([(t-.077,.70*who),(t+.024,.32*who),(t+.072,-.06*who)],mul((r,g,b),1.54),.85)
    dr.polygon([pt(.81,-.93),pt(.845,.95),pt(.986,.75),pt(.951,-.72)],fill="#735b42")
    ink([(.847,.72),(.836,.26),(.819,-.76)],"#b49766",.92)
    ink([(.915,.52),(.924,.13),(.946,-.48)],"#4c3d34",.64)


def gauntlet(dst,h,axis,*,right,front,light="#8c714f"):
    """Two knuckles and thumb curl OVER the shaft at its actual grip point."""
    dr=ImageDraw.Draw(dst);u=j.unit(axis);n=j.perp(u);sign=1 if right==front else -1
    def pt(t,w):
        p=j.add(h,j.add(j.mul(u,t),j.mul(n,w*sign)));return tuple(round(x*j.S) for x in p)
    shape=[(-2.8,-1.25),(-1.4,-2.0),(.65,-1.87),(2.35,-.9),(2.0,1.0),
           (.8,1.62),(-.85,1.93),(-2.35,1.05)]
    shape=[(a*1.24,b*1.23) for a,b in shape]
    dr.polygon([pt(*a) for a in shape],fill="#46382c")
    dr.polygon([pt(a,b) for a,b in [(-2.35,-.8),(-.95,-1.48),(.76,-1.42),(1.60,-.55),(.75,1.10),(-1.33,1.10)]],fill=light)
    dr.line([pt(-1.15,-1.16),pt(-.84,-.26),pt(-.24,.14)],fill="#bd986d",width=max(1,round(.7*j.S)))
    dr.line([pt(.23,-1.2),pt(.53,-.37),pt(.29,.36)],fill="#594734",width=max(1,round(.63*j.S)))
