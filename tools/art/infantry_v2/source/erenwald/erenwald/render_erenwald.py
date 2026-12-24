"""Blender CLI: build editable Erenwald melee models and Godot-compatible frames.

blender -b -t 2 -P render_erenwald.py -- --roles swordsman,pikeman --preview
blender -b -t 2 -P render_erenwald.py -- --roles swordsman --atlas --blend
"""
import argparse
import json
import os
import sys
from pathlib import Path

HERE=Path(__file__).resolve().parent
sys.path[:0]=[str(HERE), os.environ.get("BD_INFANTRY_RIG",str(HERE.parent/"rig"))]
import bpy
from math import radians
from mathutils import Quaternion, Vector
from infantry_rig import Rig, new_scene, render_frame, render_mask, scene_camera, VIEW_ROWS, SIDE_ROWS
from erenwald_kit import BODIES, ROLES, make_figure
from erenwald_materials import library


def pose_hook_for(role):
    def correct(rig, action, col, variant):
        if action=="hit" and col==5:
            # Use the exact same bind pose as the first standing frame, not a
            # second near-neutral pose that snaps the arms or cloth on exit.
            rig.pose("idle",0,0,apply=False)
            rig.action,rig.col,rig.variant=action,col,variant
            return
        # Place the weight into bent knees while the boots remain room-grounded.
        # These role-calibrated stance widths are presentation only.
        if action in ("idle","ready","attack","hit","reload"):
            drop={"swordsman":.016,"spearman":.010,"pikeman":.020,"rondashier":.025,"militia":.009}[role]
            for name,goal in rig.goal.items():
                if not name.startswith(("thigh.","shin.","foot.")):
                    v=goal.translation
                    v.z-=drop
                    goal.translation=v
            for side in ("R","L"):
                a=rig.goal["foot."+side].translation.copy()
                d=-1 if side=="R" else 1
                a.x+=d*(.026 if role=="rondashier" else .013)
                a.y+=d*(.058 if role=="militia" else .039)
                rig.leg(side,a)
        if role in ("swordsman","rondashier","militia") and action in ("idle","walk","reload"):
            g=rig.goal["prop.R"].translation.copy()
            if role=="swordsman":
                d=Vector((-.32,-.42,.855)); g.x+=.011; g.z+=.025; g.y-=.066
            elif role=="rondashier":
                d=Vector((-.26,-.52,.810)); g.x-=.021; g.z-=.014; g.y-=.056
            else:
                d=Vector((-.57,-.57,.605)); g.x+=.008; g.y-=.058; g.z-=.080
            if action=="walk":
                d.y+=.014*col
            q=Vector((0,0,1)).rotation_difference(d.normalized())
            if role=="swordsman":
                q=q @ Quaternion((0,0,1),radians(32))
            rig.grip("R",g,q)
        if action=="attack" and variant and role in ("swordsman","rondashier","militia"):
            weight=(1.,.88,.68,.46,.21,0.)[col]
            if weight:
                g=rig.goal["prop.R"].translation.copy()
                g.x-=.058*weight
                g.y+=.007*weight
                axis=rig.delta("prop.R").to_quaternion() @ Vector((0,0,1))
                # Alternate cut is a lower diagonal contact, not a blade
                # disappearing into the knee. Negative Y remains dominant.
                target=Vector((-.53,-.74,-.417) if role=="swordsman" else (-.36,-.76,-.48)).normalized()
                q=Vector((0,0,1)).rotation_difference(axis.lerp(target,weight).normalized())
                if role=="swordsman":
                    q=q @ Quaternion((0,0,1),radians(-11*weight))
                rig.grip("R",g,q)
        if role=="rondashier" and action not in ("climb","death"):
            # Turn the shield three-quarters without letting the hand leave its bar.
            g=rig.goal["prop.L"].translation.copy()
            g.x-=.022; g.y+=.028
            cant=Quaternion((0,0,1),radians(-37 if action in ("idle","walk","reload") else -24))
            rig.grip("L",g,cant)
        if role in ("pikeman","spearman") and action in ("idle","walk","reload"):
            # Practical staggered carry: tips clearly out of the helmet silhouette.
            g=rig.goal["prop.R"].translation.copy()
            g.x-=.038 if role=="pikeman" else .014
            dir=Vector((.635,-.113,.78)) if role=="pikeman" else Vector((.045,-.37,.928))
            if action=="walk":
                dir=dir.lerp(Vector((.49,-.30,.94)) if role=="pikeman" else Vector((.085,-.44,.894)),.06*col)
            q=Vector((0,0,1)).rotation_difference(dir.normalized())
            rig.paired_grip("R",g,q,rig.off_grip)
        if action=="climb" and role in ("swordsman","rondashier"):
            E=Vector((.207,.048,1.081)); T=Vector((.304,.311,.389 if role=="swordsman" else .518))
            delta=rig.delta("pelvis")
            rear=delta@T; throat=delta@E
            axis=(rear-throat).normalized()
            rot=Vector((0,0,1)).rotation_difference(axis)
            rig.set_prop("R",throat-.104*axis,rot)
    return correct


def build(role,spp,supersample):
    new_scene(spp,supersample)
    sc=bpy.context.scene
    sc.cycles.use_denoising=False
    sc.cycles.seed=2412
    sc.world.node_tree.nodes.get("Background").inputs["Color"].default_value=(.63,.59,.53,1)
    sc.render.use_persistent_data=True
    rig=Rig("Erenwald - "+role)
    mat=library()
    game_mat={"hose":mat["navy_dark"]}
    game_mat.update({"leather":mat["leather_worn" if role in ("swordsman","pikeman","rondashier") else "skin_brown" if role=="militia" else "skin"]})
    base=rig.body(game_mat,omit={"torso","skirt","hips","belt","foot","upper_arm","forearm","head"})
    # The shared anatomy is one weighted trouser per leg; assign authentic cloth
    # panels according to construction, not by screen side or color threshold.
    dye_cut={"swordsman": .603, "spearman": .375, "pikeman": .410, "rondashier": .490, "militia": .213}
    for ob in base:
        if str(ob.get("body_part","")).startswith("leg."):
            ob.data.materials.append(mat["pants"])
            for poly in ob.data.polygons:
                if poly.center.z < dye_cut[role]:
                    poly.material_index=1
    prior={ob.name for ob in bpy.context.collection.objects}
    make_figure(role,mat)
    for ob in list(bpy.context.collection.objects):
        if ob.name not in prior:
            bone=ob["part"]
            if bone.startswith("prop."):
                rig.attach_prop(ob,bone.split(".")[-1])
            else:
                rig.attach(ob,bone)
    rig.configure_weapon(BODIES[role]["weapon"],off_grip=.31 if role=="pikeman" else .245 if role=="spearman" else 0.,shield=role=="rondashier",pose_hook=pose_hook_for(role))
    return rig


def cases(args):
    if args.atlas:
        for view in args.views:
            rows=SIDE_ROWS if view=="side" else VIEW_ROWS
            for row, action in enumerate(rows):
                if action=="reload":  # melee copies exact six idle bytes in packing.
                    continue
                for col in range(6):
                    yield view, action, col, 0
            for col in range(6):
                yield view,"attack",col,1
    else:
        for view in args.views:
            for act,col in (("idle",0),("ready",0),("attack",0),("walk",0),("walk",2),("hit",0),("climb",2)):
                yield view,act,col,0


def next_arg():
    p=argparse.ArgumentParser()
    p.add_argument("--roles",default="swordsman")
    p.add_argument("--views",default="front,side,back")
    p.add_argument("--out",type=Path,default=HERE/"outputs")
    p.add_argument("--preview",action="store_true")
    p.add_argument("--idle",action="store_true")
    p.add_argument("--atlas",action="store_true")
    p.add_argument("--blend",action="store_true")
    p.add_argument("--spp",type=int,default=8)
    p.add_argument("--super",type=int,default=2)
    p.add_argument("--resume",action="store_true")
    p.add_argument("--no-mask",action="store_true")
    p.add_argument("--measure",action="store_true")
    p.add_argument("--actions",help="CSV filter: idle,walk,ready,attack,attack2,hit,climb,death")
    p.add_argument("--cols",help="CSV filter of zero-based frame indexes")
    args=p.parse_args(sys.argv[sys.argv.index("--")+1:] if "--" in sys.argv else [])
    args.roles=args.roles.split(",")
    args.views=args.views.split(",")
    args.actions=set(args.actions.split(",")) if args.actions else None
    args.cols={int(v) for v in args.cols.split(",")} if args.cols else None
    return args


def run():
    args=next_arg()
    for role in args.roles:
        if role not in ROLES:
            raise ValueError(role)
        rig=build(role,args.spp,args.super)
        dest=args.out.resolve()/role
        dest.mkdir(parents=True,exist_ok=True)
        readings=[]
        if args.blend:
            scene_camera("front")
            rig.bake_actions()
            rig.bake_actions(("attack",),1)
            bpy.context.scene.render.filepath="//"
            bpy.context.preferences.filepaths.save_version=0
            bpy.ops.wm.save_as_mainfile(filepath=str(dest/(role+"-erenwald.blend")),compress=True)
        for view,action,col,variant in cases(args):
            if args.idle and action!="idle":
                continue
            if args.actions and (action+("2" if variant else "")) not in args.actions:
                continue
            if args.cols is not None and col not in args.cols:
                continue
            stem=f"{view}-{action}{'_2' if variant else ''}-{col}"
            beauty=dest/(stem+".png"); mask=dest/(stem+"_mask.png")
            if args.measure:
                rig.pose(action,col,variant)
            elif not args.resume or not beauty.exists() or (not args.no_mask and not mask.exists()):
                render_frame(rig,view,action,col,beauty,variant)
                if not args.no_mask:
                    render_mask(rig,mask)
            readings.append({"view":view,"action":action,"frame":col,"variant":variant,"grip_error_m": dict(rig.wrist_errors)})
        (dest/"wrist_audit.json").write_text(json.dumps(readings,indent=2)+"\n")
        print("ERENWALD COMPLETE",role,len(readings),flush=True)
if __name__=="__main__":
    run()
