"""Blender 4.3 bake CLI for original Black Day ranged infantry."""
from __future__ import annotations
import argparse
from pathlib import Path
import os
import sys
import json
from mathutils import Vector

HERE=Path(__file__).resolve().parent
sys.path.insert(0,str(HERE))
sys.path.insert(0,os.environ.get("BD_INFANTRY_RIG",str(HERE.parent.parent/"rig")))
import bpy
from infantry_rig import Rig,new_scene,render_frame,render_mask,scene_camera,VIEW_ROWS,SIDE_ROWS
from ranged_kit import build,wrist_range

KINDS=("archer","crossbowman","pavise")
FACTIONS=("erenwald","sarven")
VIEWS=("front","side","back")
POSES=(("idle",0),("ready",0),("attack",0),("walk",3),("climb",1),("reload",3),("hit",0))



def author_timeline(rig):
    """Save sampled pose/prop edits as Blender actions on one labeled timeline."""
    sc=bpy.context.scene
    seq=[(a,0) for a in VIEW_ROWS+("death",)]+[("attack",1)]
    cords=[x for x in rig.owns if x.name.startswith(("Bowstring", "Crossbow string", "Braided split sling", "Climb-only stitched costume keeper"))]
    toggles=[x for x in rig.owns if x.name.startswith(("Nocked arrow","Nocked quarrel","Painted staging rod", "Climb-only stitched costume keeper"))]
    snapshots={x.name:[] for x in cords}
    for marker in tuple(sc.timeline_markers):
        sc.timeline_markers.remove(marker)
    for r,(a,v) in enumerate(seq):
        sc.timeline_markers.new(a+("_alternate" if v else ""),frame=r*6+1)
        for j in range(6):
            f=r*6+j+1
            rig.pose(a,j,v)
            for pb in rig.object.pose.bones:
                for n in ("location","rotation_quaternion","scale"):
                    pb.keyframe_insert(n,frame=f,group=pb.name)
            for mesh in cords:
                snapshots[mesh.name].append([vert.co.copy() for vert in mesh.data.vertices])
            for prop in toggles:
                prop.keyframe_insert("hide_render",frame=f)
                prop.keyframe_insert("hide_viewport",frame=f)
    for obj in cords:
        record=snapshots[obj.name]
        obj.shape_key_add(name="Bind cord")
        for f,positions in enumerate(record,1):
            k=obj.shape_key_add(name=f"Body bowstring position {f:03d}",from_mix=False)
            for point,pos in zip(k.data,positions):
                point.co=pos
            for time in (f-1,f,f+1):
                k.value=1. if time==f else 0.
                k.keyframe_insert("value",frame=time)
            k.value=0.
    sc.frame_start,sc.frame_end=1,6*len(seq)
    sc.frame_set(1)

def run():
    arg=argparse.ArgumentParser(description=__doc__)
    arg.add_argument("--out",type=Path,default=HERE.parent/"renders")
    arg.add_argument("--kind",choices=KINDS)
    arg.add_argument("--faction",choices=FACTIONS)
    arg.add_argument("--view",choices=VIEWS)
    arg.add_argument("--action",choices=VIEW_ROWS+("death",))
    arg.add_argument("--poses",help="Comma-separated action:column preview list")
    arg.add_argument("--col",type=int, default=0,choices=range(6))
    arg.add_argument("--samples",type=int,default=10)
    arg.add_argument("--sample-scale",type=int,default=3,choices=range(1,6))
    arg.add_argument("--preview",action="store_true")
    arg.add_argument("--atlas",action="store_true")
    arg.add_argument("--second-only",action="store_true",help="Refresh only alternate attack row")
    arg.add_argument("--blend",action="store_true")
    arg.add_argument("--blend-actions",action="store_true")
    arg.add_argument("--variant",type=int,default=0,choices=range(3))
    arg.add_argument("--attack-variant",type=int,default=0,choices=(0,1))
    arg.add_argument("--mask-preview",action="store_true")
    arg.add_argument("--resume",action="store_true",help="Only resume the exact same source revision")
    arg.add_argument("--strict",action="store_true",help="Disable adaptive samples, persistent caches and multithreaded render for byte reproducibility")
    ns=arg.parse_args(sys.argv[sys.argv.index("--")+1:] if "--" in sys.argv else [])
    selected=tuple((x.split(":")[0],int(x.split(":")[1])) for x in ns.poses.split(",")) \
        if ns.poses else ()
    for a,c in selected:
        if a not in VIEW_ROWS+("death",) or not 0<=c<6:
            arg.error(f"Unknown pose or frame {a}:{c}")
    quali={}
    for faction in ([ns.faction] if ns.faction else FACTIONS):
        for kind in ([ns.kind] if ns.kind else KINDS):
            sc=new_scene(ns.samples, ns.sample_scale)
            sc.cycles.use_denoising=False
            sc.render.threads_mode="FIXED"
            sc.render.threads=1 if ns.strict else 2
            sc.render.use_persistent_data=not ns.strict
            if ns.strict:
                sc.cycles.use_adaptive_sampling=False
                sc.cycles.seed=71
                sc.cycles.use_animated_seed=False
            name=f"{faction}_{kind}" + (f"_v{ns.variant+1}" if ns.variant else "")
            rig=build(Rig(name),faction,kind,ns.variant)
            dest=ns.out/name
            dest.mkdir(parents=True,exist_ok=True)
            for view in ([ns.view] if ns.view else VIEWS):
                rows=SIDE_ROWS if view=="side" else VIEW_ROWS
                poses=tuple((a,c) for a in rows for c in range(6)) if ns.atlas                      else selected if selected else POSES if ns.preview else ((ns.action or "idle",ns.col),)
                target=dest/view
                target.mkdir(exist_ok=True)
                if ns.second_only:
                    poses=()
                for a,c in poses:
                    path=target/f"{a}_{c}.png"
                    mp=target/f"{a}_{c}_mask.png"
                    have_mask = ns.atlas or ns.mask_preview
                    if ns.resume and path.is_file() and path.stat().st_size > 67 \
                         and (not have_mask or mp.is_file() and mp.stat().st_size > 67):
                        continue
                    render_frame(rig,view,a,c,path,variant=ns.attack_variant if a=="attack" else 0)
                    quali[f"{name}:{view}:{a}:{c}"]=wrist_range(rig)
                    if have_mask:
                        render_mask(rig,mp)
                # The second attack variant is discrete animation, not geometry morph or
                # simulation rules. Correct row layout is preserved for old consumers.
                if ns.atlas or ns.second_only:
                    for i in range(6):
                        path=target/f"attack2_{i}.png"
                        mp=target/f"attack2_{i}_mask.png"
                        if ns.resume and all(x.is_file() and x.stat().st_size>67 for x in (path,mp)):
                            continue
                        render_frame(rig,view,"attack",i,path,variant=1)
                        render_mask(rig,mp)
            if ns.blend:
                if ns.blend_actions:
                    author_timeline(rig)
                else:
                    rig.pose()
                scene_camera("front")
                bpy.ops.wm.save_as_mainfile(filepath=str((dest/f"{name}.blend").resolve()),compress=True)
    fname=(ns.faction or "all")+"_"+(ns.kind or "all")+"_wrist_report.json"
    (ns.out/fname).write_text(json.dumps(quali,indent=2)+"\n")


if __name__=="__main__":
    run()
