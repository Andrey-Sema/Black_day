"""R4 saboteur alternate grip: real hatchet face visible in its raised strike."""
from pathlib import Path
import sys,math
from mathutils import Vector,Quaternion
P=Path(__file__).resolve().parent;sys.path.insert(0,str(P.parent))
import bake_specialists as base
r3_author=base.author

def author(role="saboteur",samples=24,ss=2):
    r=r3_author(role,samples,ss)
    if role!="saboteur":return r
    before=r.pose_hook
    def move(r,action,i,variant):
        before(r,action,i,variant)
        if action!="attack" or variant!=1:return
        d=r.prop_delta("R")
        v=(d.to_3x3()@Vector((0,0,1))).normalized()
        center=d@r.neutral_grip("R")
        q=d.to_quaternion()
        actual=q@Vector((-.5299,-.8480,0))
        desired=Vector((-.54,-.56,.63))
        guide=(desired-v*desired.dot(v)).normalized()
        angle=math.atan2(v.dot(actual.cross(guide)),actual.dot(guide))
        # Same physical haft roll independent of camera, with a natural
        # return to neutral in the last two recovery frames.
        k=(1,.91,.73,.46,.21,0)[i]
        roll=max(-.50,min(.50,angle))*k
        r.grip("R",center,Quaternion(v,roll)@q)
    r.pose_hook=move
    return r

if __name__=="__main__":
    base.author=author
    base.main()
