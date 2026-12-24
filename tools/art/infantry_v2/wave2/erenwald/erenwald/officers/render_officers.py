"""Offline armature stage for three higher-rank Erenwald infantry."""
import argparse
import os
import sys
from math import cos, radians, tau
from pathlib import Path

HERE=Path(__file__).resolve().parent
BASE=HERE.parent
sys.path[:0]=[str(HERE),str(BASE),os.environ.get("BD_INFANTRY_RIG",str(BASE.parent/"rig"))]
import bpy
from mathutils import Vector as V, Quaternion
from infantry_rig import Rig,new_scene,scene_camera,render_frame,render_mask,VIEW_ROWS,SIDE_ROWS,FRAMES
from erenwald_materials import library
from officer_kits import IDS,materials,make,scabbard_pose


def hook(role):
    def pose(r,act,col,variant):
        if act=="hit" and col==5:
            r.pose("idle",0,0,apply=False)
            r.action,r.col,r.variant=act,col,variant
            return
        if act=="climb":
            # Separate weapon rides through a stow loop on its source kit.
            if role=="war_captain":
                bow=Quaternion((1,0,0),radians(-17))
                limb=Quaternion((0,1,0),radians(-24))
                e=r.delta("spine")
                r.set_prop("R",e@V((-.156,.191,1.219)),e.to_quaternion()@bow@limb)
            else:
                p,q=scabbard_pose(role)
                e=r.delta("pelvis")
                r.set_prop("R",e@p,e.to_quaternion()@q)
            return
        if act=="death":
            return
        def rotation(axis,roll):
            return V((0,0,1)).rotation_difference(V(axis).normalized()) @ Quaternion((0,0,1),radians(roll))
        g=r.goal["prop.R"].translation.copy()
        e=r.goal["prop.L"].translation.copy()
        k=(1.,.85,.62,.37,.14,0.)[col]
        if act in ("idle","walk","reload"):
            a={
                 "swordmaster":(-.39,-.48,.79),
                 "drill_captain":(-.45,-.60,.66),
                 "war_captain":(-.49,-.51,.71)
               }[role]
            b={
                 "swordmaster":(-.261,-.365,1.298),
                 "drill_captain":(-.305,-.288,1.157),
                 "war_captain":(-.342,-.254,1.190)
               }[role]
            target=V(b)
            if act=="walk":
                target.y+=.052*cos(col*tau/6)
                target.z+=.021*cos(col*tau/3)
            r.grip("R",target,rotation(a,{"swordmaster":44,"drill_captain":-11,"war_captain":-27}[role]))
        elif act=="ready":
            target={"swordmaster":(-.27,-.33,1.397),"drill_captain":(-.36,-.257,1.523),
                    "war_captain":(-.345,-.189,1.47)}[role]
            axis={"swordmaster":(-.55,-.70,.47),"drill_captain":(-.58,.22,.79),"war_captain":(-.45,.03,.88)}[role]
            r.grip("R",target,rotation(axis,{"swordmaster":47,"drill_captain":28,"war_captain":-24}[role]))
        elif act=="attack":
            directions={
                "swordmaster":((-.34,-.94,-.083),(-.45,-.78,.44)),
                "drill_captain":((-.46,-.83,-.31),(-.65,-.73,.19)),
                "war_captain":((-.39,-.86,-.36),(-.56,-.76,.32)),
            }[role]
            if role=="swordmaster":
                g.x-=.031*k; g.y-=.045*k; g.z+=(.058 if variant==0 else .113)*k
            elif role=="drill_captain":
                g.x-=.029*k; g.y+=.013*k; g.z+=.091*k if variant==0 else .034*k
            else:
                g.x-=.041*k; g.y-=.032*k; g.z+=(.029 if variant==0 else .093)*k
            axis=r.delta("prop.R").to_quaternion()@V((0,0,1))
            r.grip("R",g,rotation(axis.lerp(V(directions[variant]),k).normalized(),22 if role!="war_captain" else -29))
    return pose


class OfficerRig(Rig):
    def __init__(self, role):
        super().__init__("Erenwald officers / " + role)
        self.role=role

    def _fall(self,col):
        super()._fall(col)
        if self.role in ("swordmaster","war_captain") and col>=2:
            # Slip the long blade off the body's plane as the wrist yields.
            # Keep weapon and hand on one grip, not a cropped/smaller sword.
            exposure=((0.,0.,.16,.44,.66,.73) if self.role=="swordmaster" else (0.,0.,.09,.22,.34,.44))[col]
            g=self.goal["prop.R"].translation
            q=Quaternion((0,0,1),exposure)@self.delta("prop.R").to_quaternion()
            self.grip("R",g,q)


def build(role,spp=26,super_=2):
    new_scene(spp,super_)
    scene=bpy.context.scene
    scene.cycles.use_denoising=False
    scene.cycles.seed=2412
    scene.world.node_tree.nodes.get("Background").inputs["Color"].default_value=(.63,.59,.53,1)
    scene.render.use_persistent_data=True
    r=OfficerRig(role)
    m=materials(library(),role)
    m0={"hose":m["navy_dark" if role=="drill_captain" else "pants"],
        "leather":m["skin" if role=="drill_captain" else "boot_black" if role=="war_captain" else "leather_worn"]}
    base=r.body(m0,omit={"torso","skirt","hips","belt","foot","upper_arm","forearm","head"})
    for ob in base:
        if str(ob.get("body_part","")).startswith("leg."):
            ob.data.materials.append(m["pants"])
            ob.data.materials.append(m["dark_hose"] if role=="war_captain" else m["rank_hose"])
            for p in ob.data.polygons:
                if role=="drill_captain":
                    if p.center.z < .46:
                        p.material_index=1
                elif role=="swordmaster" and p.center.z>.38:
                    p.material_index=2
                elif role=="war_captain" and p.center.z>.39 and p.center.y<-.006:
                    p.material_index=2
    old={ob.name for ob in bpy.context.collection.objects}
    make(role,m)
    for ob in list(bpy.context.collection.objects):
        if ob.name in old:
            continue
        bone=ob["part"]
        if bone.startswith("prop."):
            r.attach_prop(ob,bone[-1])
        else:
            r.attach(ob,bone)
    r.configure_weapon("sword",pose_hook=hook(role))
    return r


def main():
    p=argparse.ArgumentParser()
    p.add_argument("--roles",default=",".join(IDS))
    p.add_argument("--views",default="front,side,back")
    p.add_argument("--out",type=Path,default=HERE/"officer-frames")
    p.add_argument("--spp",type=int,default=23)
    p.add_argument("--super",type=int,default=2)
    p.add_argument("--atlas",action="store_true")
    p.add_argument("--blend",action="store_true")
    p.add_argument("--idle",action="store_true")
    p.add_argument("--resume",action="store_true")
    p.add_argument("--only-attack2",action="store_true")
    p.add_argument("--only-carry",action="store_true")
    p.add_argument("--only-death",action="store_true")
    p.add_argument("--only-estoc-carry",action="store_true")
    p.add_argument("--only-carry-proof",action="store_true")
    args=p.parse_args(sys.argv[sys.argv.index("--")+1:] if "--" in sys.argv else [])
    for role in args.roles.split(","):
        rig=build(role,args.spp,args.super)
        dest=args.out.resolve()/role
        dest.mkdir(parents=True,exist_ok=True)
        if args.blend:
            scene_camera("front")
            rig.bake_actions()
            rig.bake_actions(("attack",),1)
            bpy.context.scene.render.filepath="//"
            bpy.context.preferences.filepaths.save_version=0
            bpy.ops.wm.save_as_mainfile(filepath=str(dest/f"{role}-erenwald.blend"),compress=True)
        poses=0
        for view in args.views.split(","):
            if args.only_attack2:
                seq=[("attack",c,1) for c in range(FRAMES)]
            elif args.only_carry:
                seq=[(a,c,0) for a in ("idle","walk","hit") for c in (range(6) if a!="hit" else (5,))]
            elif args.only_death:
                seq=[("death",c,0) for c in range(FRAMES)] if view=="side" else []
            elif args.only_estoc_carry:
                seq=[(a,c,0) for a in ("idle","walk","ready","hit") for c in (range(6) if a!="hit" else (5,))]
            elif args.only_carry_proof:
                seq=[(a,0,0) for a in ("idle","ready")]
            elif args.atlas:
                actions=SIDE_ROWS if view=="side" else VIEW_ROWS
                seq=[(a,c,0) for a in actions if a!="reload" for c in range(FRAMES)]
                seq.extend(("attack",c,1) for c in range(FRAMES))
            elif args.idle:
                seq=[("idle",0,0)]
            else:
                seq=[("idle",0,0),("ready",0,0),("attack",0,0),("attack",0,1),("hit",0,0),
                     ("walk",2,0),("climb",2,0)]
            for a,c,v in seq:
                stem=f"{view}-{a}{'_2' if v else ''}-{c}"
                b=dest/(stem+".png"); m=dest/(stem+"_mask.png")
                if not args.resume or not (b.exists() and m.exists()):
                    render_frame(rig,view,a,c,b,v)
                    render_mask(rig,m)
                poses+=1
        print("OFFICER DONE",role,poses,flush=True)


if __name__=="__main__":
    main()
