"""Verify independent prop/hand contact, planted soles, joints and two strikes."""
from pathlib import Path
import argparse
import json
import sys
HERE=Path(__file__).resolve().parent
sys.path[:0]=[str(HERE),str(HERE.parent),str(HERE.parent.parent/"rig")]
from mathutils import Vector
from infantry_rig import FRAMES, REST, VIEW_ROWS
from render_mercenaries import build,IDS,NEUTRAL


def audit(role):
    r=build(role,4,1)
    r.pose("idle",0)
    neutral=dict(r.goal)
    lengths=[]
    grip_errors=[]
    off_grip_errors=[]
    hit=[]
    contact=[]
    for act in VIEW_ROWS+("death","attack2"):
        for i in range(FRAMES):
            r.pose("attack" if act=="attack2" else act,i,int(act=="attack2"))
            for side in ("R","L"):
                chain=(("thigh","shin"),("shin","foot"),("upper_arm","forearm"),("forearm","hand"))
                for a,b in chain:
                    a,b=a+"."+side,b+"."+side
                    l=(REST[a][1]-REST[a][0]).length
                    lengths.append((l - (r.goal[b].translation-r.goal[a].translation).length)**2)
            if act!="climb":
                w=r.delta("hand.R") @ REST["prop.R"][0]
                grip_errors.append((w-r.goal["prop.R"].translation).length)
                wl=r.delta("hand.L") @ REST["prop.L"][0]
                target=r.goal["prop.R"].translation + r.delta("prop.R").to_quaternion() @ Vector(
                    (0,0,NEUTRAL[role][-1]))
                off_grip_errors.append((wl-target).length)
            if act=="hit":
                feet=[(r.goal[n].translation-neutral[n].translation).length for n in ("foot.R","foot.L")]
                hit.append((neutral["pelvis"].translation.z-r.goal["pelvis"].translation.z,max(feet)))
            if act in ("attack","attack2") and i==0:
                q=r.delta("prop.R").to_quaternion()
                contact.append(q@Vector((0,0,1)))
    assert max(lengths)<1e-10,(role,"bone stretches",max(lengths)**.5)
    assert max(grip_errors)<1e-5,(role,"hand and prop separated",max(grip_errors))
    assert not off_grip_errors or max(off_grip_errors)<1e-5,(role,"second hand drifts",off_grip_errors)
    assert hit[0][0]>.150 and hit[1][0]>.105 and hit[5][0]==0 and max(h[1] for h in hit)<1e-5,(role,"hit lift or foot sliding",hit)
    angle=contact[0].angle(contact[1])
    assert min(-v.y for v in contact)>.63 and angle>.28,(role,"contact variants not distinct/facing forward",angle)
    return {"max_joint_error_m":max(lengths)**.5,"max_grip_error_m":max(grip_errors),
      "off_grip_error_m":max(off_grip_errors,default=0.0),
      "impact_pelvis_drop_m":[d for d,_ in hit],"max_foot_drift_m":max(h[1] for h in hit),
      "strike_axis": [list(v) for v in contact],"strike_angle_rad":angle}


if __name__=="__main__":
    p=argparse.ArgumentParser()
    p.add_argument("--out",type=Path)
    p.add_argument("--roles",default=",".join(IDS))
    args=p.parse_args(sys.argv[sys.argv.index("--")+1:])
    result={role:audit(role) for role in args.roles.split(",")}
    message=json.dumps(result,indent=2)+"\n"
    if args.out:
        args.out.write_text(message)
    print(message)
