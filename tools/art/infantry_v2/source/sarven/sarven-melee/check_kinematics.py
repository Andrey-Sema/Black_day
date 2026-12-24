"""Audit real skeleton segment lengths and off-hand pole alignment per pose."""
import json
import sys
from pathlib import Path
from mathutils import Vector

P=Path(__file__).resolve().parent
sys.path[:0]=[str(P),str(P.parent/"rig")]
from infantry_rig import REST, VIEW_ROWS, SIDE_ROWS
from bake_union import author

variants={
    "swordsman":("sword",0,False),
    "rondashier":("sword",0,True),
    "spearman":("spear",.31,False),
    "pikeman":("pike",.48,False),
    "militia":("sword",0,False),
}
result={}
for role,(kind,off,shield) in variants.items():
    r=author(role,samples=1,supersample=1)
    samples=[]
    for which in sorted(set(VIEW_ROWS+SIDE_ROWS)):
        if which=="reload":continue
        for v in range(2) if which=="attack" else range(1):
            for f in range(6):
                r.pose(which,f,v,apply=False)
                seg=[]
                for bone in ("thigh","shin","upper_arm","forearm"):
                    for side in ("R","L"):
                        n=bone+"."+side
                        a,b=REST[n][:2]
                        aa=r.delta(n)@a
                        bb=r.delta(n)@b
                        seg.append(abs((aa-bb).length-(a-b).length))
                grips={}
                if which!="climb":
                    for side in ("R","L") if shield or off else ("R",):
                        center=r.delta('hand.'+side)@r.neutral_grip(side)
                        if side=="L" and off:
                            target=r.delta("prop.R")@(r.neutral_grip("R")+Vector((0,0,off)))
                        else:
                            target=r.delta("prop."+side)@r.neutral_grip(side)
                        grips[side]=round((center-target).length,5)
                samples.append(dict(action=which,frame=f,variant=v,
                                    segment_drift=max(seg),socket_error=grips))
    result[role]=dict(test_count=len(samples),
                      max_segment_drift=max(s['segment_drift'] for s in samples),
                      max_socket_error=max(max(s['socket_error'].values(),default=0.) for s in samples),
                      outliers=[s for s in samples if max(s['socket_error'].values(),default=0.)>.026])
dst=Path(sys.argv[-1])
dst.write_text(json.dumps(result,indent=2)+"\n")
