"""Shield captain R4: real short officer's helmet fan and collar/arm rank kit."""
from pathlib import Path
import sys
from math import sin,pi
from mathutils import Vector
P=Path(__file__).resolve().parent
sys.path.insert(0,str(P.parent))
import bake_specialists as base
from sarven_specialists import art_materials,solid,bind,tone,mesh,tube,ribbon,ellipsoid

r3_author=base.author
def author(role="shield_captain",samples=24,ss=2):
    r=r3_author(role,samples,ss)
    if role!="shield_captain":return r
    m=art_materials();H=lambda o:bind(r,"head",o);S=lambda o:bind(r,"spine",o)
    m["crest_linen"]=tone("shield_officer_pale_plume","978362","d7c298",.75,scale=38,bump=.0013)
    m["crest_warm"]=tone("shield_officer_warm_vane","77604b","c29d72",.73,scale=38,bump=.0013)
    # A compact crest fan FIXED to the helmet, not a banner pole or
    # a feather sticking randomly from an arm. Distinct from E flag.
    # Multiple actual vane planes give a broad silhouette in all axes.
    H(ellipsoid("Forged brow crest fixing",(0,.030,1.813),(.038,.047,.036),m["brass"],20,10))
    for i,(tip,width,axis) in enumerate((
          ((-.145,.191,2.065),.067,(.79,.48,-.22)),
          ((-.192,.210,2.018),.054,(.41,-.84,-.18)),
          ((-.103,.161,1.996),.058,(.91,-.30,-.18)))):
        start=Vector((-.019+i*.016,.040,1.818));end=Vector(tip);u=Vector(axis).normalized()
        line=[start.lerp(end,j/18)+Vector((-.028*sin(pi*j/18),.007*sin(pi*j/18),.032*sin(pi*j/18)))
             for j in range(19)]
        H(tube("Physically mounted short plume quill",line,.0036,m["tan"],6))
        vv=[]
        for j,p in enumerate(line):
            t=j/18;s=max(.002,width*(sin(pi*t)**1.1)*(.85 if j%4==0 else 1))
            vv.extend((p-u*s,p+Vector((0,-.004,0)),p+u*s*.83))
        ff=[(j*3+i,j*3+i+1,(j+1)*3+i+1,(j+1)*3+i)for j in range(18)for i in range(2)]
        H(solid(mesh("Compact pale clipped officer crest vane",vv,ff,
                     m["crest_linen"] if i!=1 else m["crest_warm"]),.003))
    # The figure is visibly an officer without depending on color: raised
    # crossing textile collar and an actual larger hilt-arm pauldron rim.
    for face in (-1,1):
        q=[(-.194,.073*face,1.468),(-.135,.141*face,1.438),(-.056,.158*face,1.388),
             (.035,.165*face,1.386),(.132,.136*face,1.426),(.187,.073*face,1.471)]
        S(ribbon("Folded rank livery collar over existing steel",q,.061,m["over"],facing=(0,face,0)))
        S(tube("Broached contrasting collar piping",[(x,y+.004*face,z-.021)for x,y,z in q],.0062,m["cuff"]))
    S(ellipsoid("Solid officer clasp above guard",(-.062,-.172,1.397),(.027,.016,.023),m["brass"]))
    a=[(-.202,-.072,1.461),(-.252,-.096,1.462),(-.310,-.075,1.431),
       (-.308,.003,1.412),(-.278,.080,1.436),(-.224,.093,1.461),(-.196,.039,1.477),(-.251,.007,1.493)]
    obj=solid(mesh("Independent offered officer's upper arm pauldron",a,[(7,i,(i+1)%7)for i in range(7)],
             m["worn_iron"]),.010,.004)
    bind(r,"upper_arm.R",obj)
    bind(r,"upper_arm.R",tube("High contrast steel and brass officer shoulder edge",a[:7],.0068,m["polished"]))
    return r

if __name__=="__main__":
    base.author=author
    base.main()
