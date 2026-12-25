"""Editable source + 2D raw frames for Sarven specialist infantry."""
from __future__ import annotations
import argparse
from pathlib import Path
import sys
import bpy

P=Path(__file__).resolve().parent
sys.path[:0]=[str(P),str(P.parent),str(P.parent.parent/"rig")]

from infantry_rig import Rig, new_scene, render_frame, render_mask, scene_camera, VIEW_ROWS, SIDE_ROWS
from infantry_materials import palette
from mercenary_kits import ROLES, build, tone


def author(role,samples=24,ss=2):
    scene=new_scene(samples=samples,supersample=ss)
    scene.cycles.use_denoising=False
    r=Rig("Sarven specialist | "+role)
    r.configure_weapon("halberd" if role=="gallowglass" else "sword",off_grip=.42 if role=="gallowglass" else .18)
    base=palette("sarven",ROLES.index(role)%3)
    if role=="gallowglass":
        base["hose"]=tone("Quiet dark trousers","34302d","645a4d",.78,scale=23,bump=.0014,weave=True)
    elif role=="landsknecht":
        base["hose"]=tone("Old mismatched mercenary hose","4e4337","8b7257",.79,scale=24,bump=.0013,weave=True)
    r.body(base,omit={"torso","helmet","belt","skirt"})
    for ob in list(r.owns):
        if ob.name.startswith("Overlapping tunic waist"):
            r.owns.remove(ob)
            bpy.data.objects.remove(ob,do_unlink=True)
    build(r,role)
    scene["faction"]="sarven_union"
    scene["role"]=role
    scene["assets_source"]="Original Black Day procedural geometry and materials; no asset imports"
    return r


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("role",choices=ROLES)
    p.add_argument("--samples",type=int,default=24)
    p.add_argument("--mode",choices=("preview","full","source","alt"),default="preview")
    p.add_argument("--out",type=Path,default=P/"out")
    a=p.parse_args(sys.argv[sys.argv.index("--")+1:])
    dest=a.out/a.role;dest.mkdir(parents=True,exist_ok=True)
    r=author(a.role,a.samples,3 if a.mode=="preview" else 2)
    if a.mode in ("preview","source"):
        r.bake_actions()
        r.bake_actions(action_names=("attack",),variant=1)
        scene_camera("front")
        bpy.ops.wm.save_as_mainfile(filepath=str(dest/("sarven_"+a.role+".blend")),compress=True)
    if a.mode=="source":
        return
    for v in ("front","side","back"):
        rows=SIDE_ROWS if v=="side" else VIEW_ROWS
        for state in rows:
            if state=="reload" or (a.mode=="alt" and state!="attack"):continue
            if a.mode=="preview" and state in ("walk","death"):continue
            for f in range(6) if a.mode in ("full","alt") else (0,):
                variants=(1,) if a.mode=="alt" else (0,1) if state=="attack" else (0,)
                for var in variants:
                    name=f"{v}_{state}_{f}_{var}"
                    color=dest/(name+".png");mask=dest/(name+"_mask.png")
                    if color.exists() and mask.exists():continue
                    render_frame(r,v,state,f,color,variant=var)
                    render_mask(r,mask)


if __name__=="__main__":
    main()
