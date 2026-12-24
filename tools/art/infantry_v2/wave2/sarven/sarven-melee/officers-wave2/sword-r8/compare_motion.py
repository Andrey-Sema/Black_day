from pathlib import Path
import sys,json
from mathutils import Vector
P=Path(__file__).resolve().parent;sys.path.insert(0,str(P))
from sword_r8_bake import r7_author,author
from infantry_rig import REST

poses=[(a,i,v) for a in ("walk","attack","hit","climb","death") for i in range(6)
                  for v in (0,1) if (a=="attack" or v==0)]

def collect(factory):
    r=factory("swordmaster",1,1); result={}
    for a,i,v in poses:
        r.pose(a,i,v)
        result[(a,i,v)]={(name):[float(q) for row in r.goal[name] for q in row] for name in REST}
    return result

x=collect(r7_author); y=collect(author)
delta=max(abs(v-w) for p in poses for n in x[p] for v,w in zip(x[p][n],y[p][n]))
assert delta<1e-7
Path(sys.argv[-1]).write_text(json.dumps(
 {"unaffected_action_frames":len(poses),
 "max_matrix_component_difference":delta,
 "expected":"Only physical guard changed; actual blade material consistent everywhere"},indent=2)+"\n")
print(f"Verified {len(poses)} unaffected source frames, max component delta {delta}")
