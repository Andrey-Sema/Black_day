"""Swordmaster R8 correction of actual estoc material and guard grip.

Extends frozen R7 artist source. R7 movement for all states except idle
and ready remains unchanged. The blade uses the same actual polished
steel material in all three cameras and all animation states.
"""
from pathlib import Path
import sys
from mathutils import Vector,Quaternion
P=Path(__file__).resolve().parent
sys.path.insert(0,str(P.parent))
import bake_officers as base
from sarven_officers import tone

r7_author=base.author

def author(role="swordmaster",samples=24,ss=2):
    r=r7_author(role,samples,ss)
    if role!="swordmaster":
        return r
    b=next(o for o in r.owns if o.name.startswith("Original blade blank"))
    b.data.materials[0]=tone("estoc fine ground steel","9ca8a9","cacec4",
        .48,.38,scale=53,bump=.00031)
    b.data.materials[1]=tone("estoc tempered bright filed bevel","b2b9b8","e3e2d4",
        .36,.40,scale=73,bump=.00020)
    prior=r.pose_hook
    def guard(r,action,i,var):
        prior(r,action,i,var)
        if action in ("idle","ready"):
            d=r.prop_delta("R")
            p=d@r.neutral_grip("R")
            v=Vector((-.52,-.42,.75)) if action=="idle" else Vector((-.48,-.67,.60))
            q=Vector((0,0,1)).rotation_difference(v.normalized())
            # One common physically rotated wrist for every camera.
            r.grip("R",p,Quaternion(v.normalized(),.40)@q)
    r.pose_hook=guard
    return r

if __name__=="__main__":
    base.author=author
    base.main()
