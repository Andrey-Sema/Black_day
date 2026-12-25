"""Bake Sarven Union infantry to the editable rig + pose renders.

Usage: blender -b -t 2 --python bake_union.py -- swordsman --mode preview
       blender -b -t 2 --python bake_union.py -- rondashier --mode atlas
The separate assemble_union.py runs with ordinary Python/Pillow.
"""
import argparse
import sys
from pathlib import Path
import bpy

THIS=Path(__file__).resolve().parent
sys.path[:0]=[str(THIS),str(THIS.parent/"rig")]

from infantry_rig import Rig, new_scene, render_frame, render_mask, VIEW_ROWS, SIDE_ROWS
import union_kit


def args():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("role",choices=["swordsman","militia","spearman","pikeman","rondashier"])
    p.add_argument("--mode",choices=["preview","atlas","source"],default="preview")
    p.add_argument("--samples",type=int,default=10)
    p.add_argument("--scale",type=int,default=None)
    p.add_argument("--variants",action="store_true")
    p.add_argument("--idle-only",action="store_true",help="review silhouette/mask cheaply before full pose sample")
    p.add_argument("--only-alt",action="store_true",help="re-render only the alternate strike row")
    p.add_argument("--output",type=Path,default=THIS/"out")
    return p.parse_args(sys.argv[sys.argv.index("--")+1:])


def author(role,samples=24,supersample=2):
    scene=new_scene(samples=samples,supersample=supersample)
    scene.cycles.use_denoising=False
    rig=Rig("Sarven | "+role)
    prof={
        "pikeman":("pike",.48),
        "spearman":("spear",.31),
        "militia":("sword",0),
        "rondashier":("sword",0),
        "swordsman":("sword",0),
    }
    profile,grip=prof[role]
    rig.configure_weapon(profile,off_grip=grip,shield=role=="rondashier")
    from infantry_materials import palette
    base=palette("sarven", ("swordsman","spearman","pikeman","rondashier","militia").index(role)%3)
    # Use shared anatomical face rig, mitts and separately jointed limb
    # clothes. Hide default faction-agnostic overgarment and helmet parts.
    rig.body(base,omit={"torso","helmet","skirt","belt"})
    for obj in list(rig.owns):
        if obj.name.startswith(("Overlapping tunic waist","Belting around waist",
                                "Oval waist buckle","Buckle tongue")):
            rig.owns.remove(obj)
            bpy.data.objects.remove(obj,do_unlink=True)
    union_kit.build(rig,role)
    scene["faction"]="Sarven Union"
    scene["unit_id"]=role
    scene["source_credits"]="Original procedural construction; no external models, images or HDRIs"
    scene["reference_main"]="0a66375b92968a176e61ae65e3874b61fa92aa1e"
    return rig

def run(a):
    supersample=a.scale or (3 if a.mode=="preview" else 2)
    rig=author(a.role,a.samples,supersample)
    folder=a.output/a.role
    folder.mkdir(parents=True,exist_ok=True)
    if a.mode in ("preview","source"):
        rig.bake_actions()
        if a.variants:
            rig.bake_actions(action_names=("attack",),variant=1)
        # Set an inspectable default camera, with the standing pose loaded.
        from infantry_rig import scene_camera
        scene_camera("front")
        for screen in bpy.data.screens:
            for area in screen.areas:
                if area.type=="VIEW_3D":
                    space=area.spaces.active
                    space.region_3d.view_perspective="CAMERA"
                    space.shading.color_type="MATERIAL"
                    space.overlay.show_extras=False
                    space.overlay.show_floor=False
                    space.overlay.show_axis_x=False
                    space.overlay.show_axis_y=False
        bpy.ops.wm.save_as_mainfile(filepath=str(folder/f"sarven_{a.role}.blend"),compress=True)
    if a.mode=="source":
        return
    for view in ("front","side","back"):
        rows=SIDE_ROWS if view=="side" else VIEW_ROWS
        desired=("attack",) if a.only_alt else (("idle",) if a.idle_only else (("idle","ready","attack","climb","hit") if a.mode=="preview" else rows))
        for state in desired:
            row=rows.index(state) if state in rows else None
            if row is None:
                continue
            if state=="reload":
                continue     # exact copy of idle (melee)
            for col in ([0] if a.mode=="preview" else range(6)):
                for variant in ([1] if a.only_alt else ([0,1] if state=="attack" and a.variants else [0])):
                    name=f"{view}_{state}_{col}_{variant}"
                    png=folder/f"{name}.png"
                    mask=folder/f"{name}_mask.png"
                    if png.exists() and mask.exists():
                        continue
                    render_frame(rig,view,row,col,png,variant=variant)
                    render_mask(rig,mask)


if __name__=="__main__":
    run(args())
