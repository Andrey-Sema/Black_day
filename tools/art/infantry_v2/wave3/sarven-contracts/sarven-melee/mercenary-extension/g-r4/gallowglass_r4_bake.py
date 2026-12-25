"""Physical recovery correction for the extra-long axe, no atlas crop/scale."""
from pathlib import Path
import sys
from mathutils import Vector
P=Path(__file__).resolve().parent;sys.path.insert(0,str(P.parent))
import bake_mercenaries as base
old_author=base.author
def author(role="gallowglass",samples=24,ss=2):
    r=old_author(role,samples,ss)
    if role!="gallowglass":return r
    before=r.pose_hook
    def move(r,action,i,var):
        before(r,action,i,var)
        if action!="attack" or var!=1 or i not in (3,4):return
        d=r.prop_delta("R");v=(d.to_3x3()@Vector((0,0,1))).normalized()
        # Preserve common physical prop length and both hand sockets.
        # Recover a little more sideways before returning to idle,
        # keeping the long real axe away from the top of the frame.
        k=.29 if i==3 else .60
        goal=v.lerp(Vector((.76,-.28,.58)),k).normalized()
        q=v.rotation_difference(goal)@d.to_quaternion()
        p=d@r.neutral_grip("R");p.z-=.019 if i==3 else .041
        r.paired_grip("R",p,q,r.off_grip)
    r.pose_hook=move
    return r
if __name__=="__main__":
    base.author=author;base.main()
