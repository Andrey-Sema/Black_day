"""Quantify the five locked Erenwald poses' contact and joint invariants."""
import argparse
from pathlib import Path
import json
import sys
import bpy
from mathutils import Vector

HERE=Path(__file__).resolve().parent
sys.path[:0]=[str(HERE),str(HERE.parent/"rig")]
from render_erenwald import build, ROLES
from infantry_rig import REST, VIEW_ROWS, FRAMES


def inspect(role):
    r=build(role,4,1)
    r.pose("idle",0)
    at_rest={name:r.goal[name].copy() for name in r.goal}
    h=at_rest["pelvis"].translation.z
    extras=("death","attack2")
    max_grip_error=0
    min_length=float("inf")
    max_length=0
    clip={}
    for a in VIEW_ROWS+extras:
        for col in range(FRAMES):
            r.pose("attack" if a=="attack2" else a,col,int(a=="attack2"))
            if a=="hit":
                feet={s:(r.goal["foot."+s].translation-at_rest["foot."+s].translation).length 
                      for s in ("R","L")}
                clip[col]={"pelvis_drop_m":h-r.goal["pelvis"].translation.z,
                           "planted_ankle_error_m":max(feet.values())}
            for side in ("R","L"):
                for a_b,b_b in (("thigh","shin"),("shin","foot"),
                               ("upper_arm","forearm"),("forearm","hand")):
                    a_name,b_name=a_b+"."+side,b_b+"."+side
                    d=(r.goal[b_name].translation-r.goal[a_name].translation).length
                    expected=(REST[a_name][1]-REST[a_name][0]).length
                    min_length=min(min_length,d/expected)
                    max_length=max(max_length,d/expected)
            max_grip_error=max(max_grip_error,r.wrist_errors.get("paired",0.0))
    variants=[]
    for variation in (0,1):
        r.pose("attack",0,variation)
        weapon_dir=r.delta("prop.R").to_quaternion() @ Vector((0,0,1))
        variants.append([float(v) for v in weapon_dir])
    assert max_grip_error < .0002, (role,max_grip_error)
    assert .9999<min_length<1.0001 and .9999<max_length<1.0001,(role,min_length,max_length)
    assert max(v["planted_ankle_error_m"] for v in clip.values()) < .0002, (role,clip)
    assert clip[0]["pelvis_drop_m"] > .09 and clip[1]["pelvis_drop_m"]>.06, (role,clip)
    assert abs(clip[5]["pelvis_drop_m"])<.0002, (role,clip)
    assert all(v[1]<-.58 for v in variants), (role,variants)
    return {"rigid_segment_length_range_vs_rest": [min_length,max_length],
        "paired_grip_max_error_m":max_grip_error,"hit":clip,"contact_axes":variants}


def main():
    a=argparse.ArgumentParser()
    a.add_argument("--out",type=Path,required=True)
    args=a.parse_args(sys.argv[sys.argv.index("--")+1:])
    data={r:inspect(r) for r in ROLES}
    args.out.write_text(json.dumps(data,indent=2)+"\n")
    print("Erenwald motion invariants passed:",", ".join(data))

if __name__=="__main__":
    main()
