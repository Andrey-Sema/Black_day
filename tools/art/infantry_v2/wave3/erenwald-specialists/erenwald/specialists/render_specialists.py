"""Offline figure-rig motion and fixed-camera stage for three new specialists."""
import argparse
import os
from math import cos, radians, tau
from pathlib import Path
import sys

HERE=Path(__file__).resolve().parent
BASE=HERE.parent
sys.path[:0]=[str(HERE),str(BASE),os.environ.get("BD_INFANTRY_RIG",str(BASE.parent/"rig"))]
import bpy
from mathutils import Matrix,Quaternion,Vector as V
from infantry_rig import FRAMES,SIDE_ROWS,VIEW_ROWS,Rig,new_scene,scene_camera,render_frame,render_mask
from erenwald_shapes import loft,path
from erenwald_materials import library
from specialist_kits import IDS,make,materials


RESTING={
    "shield_captain":((-.280,-.303,1.305),(-.336,-.550,.764),45),
    "saboteur":((-.285,-.375,1.192),(-.463,-.575,.674),34),
    "routier":((-.305,-.323,1.192),(-.601,-.503,.624),33),
}
READY={
    "shield_captain":((-.318,-.324,1.396),(-.384,-.762,.520),47),
    "saboteur":((-.326,-.302,1.431),(-.567,-.377,.731),31),
    "routier":((-.31,-.333,1.462),(-.48,-.727,.491),21),
}
STRIKE={
    "shield_captain":((-.500,-.826,-.241),(-.440,-.784,.435)),
    "saboteur":((-.540,-.761,-.358),(-.512,-.761,.373)),
    "routier":((-.511,-.854,-.100),(-.485,-.738,.458)),
}


def roll(axis,angle):
    u=V((0,0,1))
    return u.rotation_difference(V(axis).normalized())@Quaternion(u,radians(angle))


def stowed(role):
    if role=="saboteur":
        anchor=V((-.153,.146,1.145))
        q=roll((-.19,-.18,-.964),-27)
    else:
        anchor=V((.204,.067,1.099))
        q=roll((.115,.260,-.960),9 if role=="routier" else 1)
    return anchor,q


def sling(role,m):
    part="pelvis"
    p,q=stowed(role)
    if role=="saboteur":
        # A single wrap carries weight to sewn belt ends; no unattached pegs.
        slot=p+q@V((0,0,.159))
        coords=[(-.059,.139,1.087),(-.122,.154,1.053),
                (slot.x-.019,slot.y+.020,slot.z+.022),
                (slot.x-.025,slot.y+.008,slot.z-.023),
                (slot.x+.017,slot.y-.019,slot.z-.025),
                (-.121,.101,1.026),(-.061,.129,1.086)]
        path("Single embedded leather loop, belt-supported",coords,.013,m["leather"],part)
        return
    z=[(.110,0,0,.030,.029),(.196,.006,0,.039,.023),
       (.390,.023 if role=="routier" else 0,0,.043 if role=="routier" else .030,.019),
       (.560,.066 if role=="routier" else 0,0,.053 if role=="routier" else .025,.017),
       (.720,.027 if role=="routier" else 0,0,.038 if role=="routier" else .017,.013),
       (.805,0,0,.008,.007)]
    ob=loft("Belt-fixed scabbard; sword stows here on ladder",z,m["leather"],part,n=24)
    ob.matrix_basis=Matrix.Translation(p)@q.to_matrix().to_4x4()@ob.matrix_basis
    for dz in (.054,.143):
        path("Scabbard hip supports",[p+V((-.036,-.023,dz)),p+V((-.007,-.002,dz-.080)),
                    p+q@V((.021,0,.143-dz*.18))],.0086,m["work_hide"],part)


def hook(role):
    def apply(r,act,c,alt):
        if act=="hit" and c==5:
            r.pose("idle",0,0,apply=False)
            r.action,r.col,r.variant=act,c,alt
            return
        if act=="climb":
            p,q=stowed(role)
            d=r.delta("pelvis")
            r.set_prop("R",d@p,d.to_quaternion()@q)
            if role=="shield_captain":
                s=r.delta("spine")
                r.set_prop("L",s@V((-.008,.204,1.263)),
                           s.to_quaternion()@roll((.12,.004,.993),178))
            return
        if act in ("idle","reload","walk","ready"):
            point,axis,k=(READY if act=="ready" else RESTING)[role]
            p=V(point)
            if act=="walk":
                p.y+=.060*cos(c*tau/6)
                p.z+=.026*cos(c*tau/3)
                k+=6*cos(c*tau/6)
            r.grip("R",p,roll(axis,k))
        elif act=="attack":
            end=(1,.84,.62,.38,.14,0)[c]
            p=r.goal["prop.R"].translation.copy()
            p.x-=.024*end
            p.y-=.025*end
            p.z+=(.029 if alt==0 else .104)*end
            a=r.delta("prop.R").to_quaternion()@V((0,0,1))
            r.grip("R",p,roll(a.lerp(V(STRIKE[role][alt]),end),32 if alt==0 else 45))
        if role=="shield_captain" and act!="death":
            p=r.goal["prop.L"].translation.copy()
            p.x+=.063 if act not in ("attack","ready") else .082
            p.y-=.018
            p.z-=.060
            lean=(-.050, .005, 1)
            yaw=-29
            if act=="hit":
                k=(1,.83,.50,.25,.08,0)[c]
                lean=(-.050-.32*k,.005+.15*k,1)
                yaw+=20*k
            r.grip("L",p,roll(lean,yaw))
    return apply


class SpecialistRig(Rig):
    def __init__(self,role):
        super().__init__("Erenwald specialists / "+role)
        self.role=role

    def _fall(self,c):
        super()._fall(c)
        if c<2:
            return
        # During the side-only fall, the grasped prop and its visible hand
        # turn outward. Same bones, no art-canvas reframe.
        p=self.goal["prop.R"].translation.copy()
        k=(0.,0.,.12,.24,.39,.46)[c]
        q=Quaternion((0,0,1),k)@self.delta("prop.R").to_quaternion()
        self.grip("R",p,q)


def build(role,spp=26,super_=2):
    new_scene(spp,super_)
    scene=bpy.context.scene
    scene.cycles.use_denoising=False
    scene.cycles.seed=2412
    scene.world.node_tree.nodes.get("Background").inputs["Color"].default_value=(.63,.59,.53,1)
    scene.render.use_persistent_data=True
    r=SpecialistRig(role)
    m=materials(library(),role)
    base=r.body({"hose":m["work_hose" if role=="saboteur" else "found_cloth"],"leather":m["boot_black" if role=="shield_captain" else "leather"]},
      omit={"torso","skirt","hips","belt","foot","upper_arm","forearm","head"})
    for ob in base:
        if str(ob.get("body_part","")).startswith("leg."):
            ob.data.materials.append(m["pants"])
            ob.data.materials.append(m["salvaged_hose" if role=="routier" else "work_hose"])
            for p in ob.data.polygons:
                if p.center.z < (.437 if role=="shield_captain" else .350):
                    p.material_index=1
                elif role=="routier" and str(ob.get("body_part",""))=="leg.L":
                    p.material_index=2
    already={o.name for o in bpy.context.collection.objects}
    make(role,m)
    sling(role,m)
    for ob in list(bpy.context.collection.objects):
        if ob.name in already:
            continue
        b=ob["part"]
        if b.startswith("prop."):
            r.attach_prop(ob,b[-1])
        else:
            r.attach(ob,b)
    r.configure_weapon("sword",shield=role=="shield_captain",pose_hook=hook(role))
    return r


def main():
    p=argparse.ArgumentParser()
    p.add_argument("--roles",default=",".join(IDS))
    p.add_argument("--views",default="front,side,back")
    p.add_argument("--out",type=Path,default=HERE/"frames")
    p.add_argument("--spp",type=int,default=26)
    p.add_argument("--super",type=int,default=2)
    p.add_argument("--atlas",action="store_true")
    p.add_argument("--blend",action="store_true")
    p.add_argument("--idle",action="store_true")
    p.add_argument("--idle-quick",action="store_true")
    p.add_argument("--resume",action="store_true")
    a=p.parse_args(sys.argv[sys.argv.index("--")+1:] if "--" in sys.argv else [])
    for role in a.roles.split(","):
        r=build(role,a.spp,a.super)
        dest=a.out.resolve()/role
        dest.mkdir(parents=True,exist_ok=True)
        if a.blend:
            scene_camera("front")
            r.bake_actions()
            r.bake_actions(("attack",),1)
            bpy.context.scene.render.filepath="//"
            bpy.context.preferences.filepaths.save_version=0
            bpy.ops.wm.save_as_mainfile(filepath=str(dest/f"{role}-erenwald.blend"),compress=True)
        count=0
        for view in a.views.split(","):
            if a.atlas:
                seq=[(s,i,0) for s in (SIDE_ROWS if view=="side" else VIEW_ROWS)
                      if s!="reload" for i in range(FRAMES)]
                seq+= [("attack",i,1) for i in range(FRAMES)]
            elif a.idle_quick:
                seq=[("idle",0,0),("attack",0,0),("attack",0,1)]
            elif a.idle:
                seq=[("idle",0,0)]
            else:
                seq=[("idle",0,0),("ready",0,0),("attack",0,0),("attack",0,1),
                    ("hit",0,0),("walk",2,0),("climb" if view!="side" else "death",2,0)]
            for act,c,alt in seq:
                name=f"{view}-{act}{'_2' if alt else ''}-{c}"
                b=dest/(name+".png")
                m=dest/(name+"_mask.png")
                if not a.resume or not (b.exists() and m.exists()):
                    render_frame(r,view,act,c,b,alt)
                    render_mask(r,m)
                count+=1
        print("SPECIALIST DONE",role,count,flush=True)

if __name__=="__main__":
    main()
