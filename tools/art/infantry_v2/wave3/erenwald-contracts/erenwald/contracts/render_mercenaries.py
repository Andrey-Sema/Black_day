"""Generate animated rig and exact sprite render-stage for the two contracts."""
import argparse
import os
from math import cos,radians,tau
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
from mercenary_kits import IDS,make,materials


NEUTRAL={
    "gallowglass":((-.215,-.323,1.104),(.513,-.325,.795),-24,.352),
    "landsknecht":((-.225,-.333,1.323),(-.561,-.433,.708),46,-.286),
}
READY={
    "gallowglass":((-.193,-.379,1.201),(.347,-.724,.594),-29),
    "landsknecht":((-.244,-.376,1.360),(-.645,-.654,.390),47),
}
STRIKE={
    "gallowglass":((.619,-.779,-.101),(.280,-.841,.493)),
    "landsknecht":((-.430,-.785,-.440),(-.411,-.763,.486)),
}


def roll(axis,twist):
    z=V((0,0,1))
    return z.rotation_difference(V(axis).normalized())@Quaternion(z,radians(twist))


def sling_mount(role):
    if role=="gallowglass":
        return V((-.080,.190,1.166)),roll((.630,.045,.774),47)
    return V((.162,.151,1.506)),roll((-.380,.167,-.910),12)


def sling(role,m):
    p,q=sling_mount(role)
    d=Matrix.Translation(p) @ q.to_matrix().to_4x4()
    part="spine"
    if role=="landsknecht":
        tube=loft("Tie-down sword scabbard on diagonal harness, not held by the hand",
             [(.119,0,0,.048,.028),(.300,0,0,.054,.027),(.710,0,0,.041,.022),
              (1.105,0,0,.029,.014),(1.322,0,0,.008,.008)],m["leather2"],"prop.L",n=27,wave=.021)
    a,b=[p+q@V((0,0,z)) for z in ((.12,.33) if role=="gallowglass" else (.19,.36))]
    for n,c in enumerate((a,b)):
        route=[(-.040+.069*n,.124,1.306-.11*n), (c.x-.022,c.y+.018,c.z+.021),
               (c.x+.022,c.y+.026,c.z+.017),(c.x+.029,c.y-.011,c.z-.022),
               (.086+.02*n,.110,1.335-.125*n)]
        path("Carried gear belt is actually anchored around body",route,.017,m["leather2"],part)


def pose_hook(role):
    def apply(r,act,c,v):
        if role=="landsknecht":
            p,q=sling_mount(role)
            anchor=r.delta("spine")
            r.set_prop("L",anchor@p,anchor.to_quaternion()@q)
        if act=="hit" and c==5:
            r.pose("idle",0,0,apply=False)
            r.action,r.col,r.variant=act,c,v
            return
        if act=="climb":
            p,q=sling_mount(role)
            d=r.delta("spine")
            r.set_prop("R",d@p,d.to_quaternion()@q)
            return
        p0,axis0,z0,d=NEUTRAL[role]
        if act in ("idle","walk","reload","ready"):
            point,axis,z=(READY[role] if act=="ready" else (p0,axis0,z0))
            p=V(point)
            if act=="walk":
                p.y+=.057*cos(c*tau/6)
                p.z+=.029*cos(c*tau/3)
                z+=4*cos(c*tau/6)
            r.paired_grip("R",p,roll(axis,z),d)
        elif act=="attack":
            k=(1.,.83,.62,.39,.16,0.)[c]
            p=r.goal["prop.R"].translation.copy()
            p.z+=(.032 if not v else .119)*k
            p.y-=.062*k
            a=V(axis0).lerp(V(STRIKE[role][v]),k)
            if role=="gallowglass":
                p.x-=.035*k
            else:
                p.x-=.045*k
            spin=(((-48 if v else -71)-z0)*k if role=="gallowglass" else (-15 if v else 10)*k)
            r.paired_grip("R",p,roll(a,z0+spin),d)
        elif act=="hit":
            k=(1.,.75,.48,.22,.07,0.)[c]
            p=V(p0)+V((-.060,.143,-.062))*k
            a=V(axis0).lerp(V((.63 if role=="gallowglass" else -.63,.28,.71)),k)
            r.paired_grip("R",p,roll(a,z0+17*k),d)
    return apply


class ContractRig(Rig):
    def __init__(self,role):
        super().__init__("Erenwald paid companies / "+role)
        self.role=role

    def _fall(self,c):
        super()._fall(c)
        if c<2:
            return
        p=self.goal["prop.R"].translation.copy()
        # Lay the prop down with a physical wrist-plane turn as the body falls.
        tilt=((.00,.00,.12,.25,.36,.43) if self.role=="gallowglass"
              else (.00,.00,.21,.52,.83,.92))[c]
        q=Quaternion((0,0,1),tilt)@self.delta("prop.R").to_quaternion()
        self.paired_grip("R",p,q,NEUTRAL[self.role][-1])
        if self.role=="landsknecht":
            # The scabbard pivots on its real fitting as the belt settles.
            shelf=self.goal["prop.L"].translation
            sq=self.delta("prop.L").to_quaternion()
            a=sq@V((0,0,1))
            if a.z<-.11:
                flat=V((a.x,a.y,-.11)).normalized()
                self.set_prop("L",shelf,a.rotation_difference(flat)@sq)


def build(role,spp=26,super_=2):
    new_scene(spp,super_)
    scene=bpy.context.scene
    scene.cycles.use_denoising=False
    scene.cycles.seed=2412
    scene.world.node_tree.nodes.get("Background").inputs["Color"].default_value=(.63,.59,.53,1)
    scene.render.use_persistent_data=True
    r=ContractRig(role)
    m=materials(library())
    if role=="gallowglass":
        m["wool"]["team_r"]=.49
    b=r.body({"hose":m["wool" if role=="gallowglass" else "gores"],
              "leather":m["leather2" if role=="gallowglass" else "leather"]},
       omit={"torso","skirt","hips","belt","foot","upper_arm","forearm","head"})
    for ob in b:
        if str(ob.get("body_part","")).startswith("leg."):
            ob.data.materials.append(m["pants"])
            ob.data.materials.append(m["rust"])
            for f in ob.data.polygons:
                if f.center.z<.37:
                    f.material_index=1
                elif role=="landsknecht" and str(ob.get("body_part",""))=="leg.L":
                    f.material_index=2
    known={o.name for o in bpy.context.collection.objects}
    make(role,m)
    sling(role,m)
    for ob in list(bpy.context.collection.objects):
        if ob.name in known:
            continue
        tag=ob["part"]
        if tag.startswith("prop."):
            r.attach_prop(ob,tag[-1])
        else:
            r.attach(ob,tag)
    r.configure_weapon("spear" if role=="gallowglass" else "sword",
       off_grip=NEUTRAL[role][-1],pose_hook=pose_hook(role))
    return r


def main():
    p=argparse.ArgumentParser()
    for name,d in (("roles",",".join(IDS)),("views","front,side,back")):
        p.add_argument("--"+name,default=d)
    p.add_argument("--out",type=Path,default=HERE/"frames")
    p.add_argument("--spp",type=int,default=26)
    p.add_argument("--super",type=int,default=2)
    for k in ("idle","atlas","blend","resume","contact_only"):
        p.add_argument("--"+k.replace("_","-"),action="store_true")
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
        n=0
        for view in a.views.split(","):
            if a.atlas:
                seq=[(s,i,0) for s in (SIDE_ROWS if view=="side" else VIEW_ROWS)
                     if s!="reload" for i in range(FRAMES)]
                seq.extend(("attack",i,1) for i in range(FRAMES))
            elif a.contact_only:
                seq=[("attack",0,0),("attack",0,1)]
            elif a.idle:
                seq=[("idle",0,0)]
            else:
                seq=[("idle",0,0),("ready",0,0),("attack",0,0),("attack",0,1),
                     ("hit",0,0),("walk",2,0),("climb" if view!="side" else "death",2,0)]
            for act,i,v in seq:
                title=f"{view}-{act}{'_2' if v else ''}-{i}"
                x,m=dest/(title+".png"),dest/(title+"_mask.png")
                if not a.resume or not (x.exists() and m.exists()):
                    render_frame(r,view,act,i,x,v)
                    render_mask(r,m)
                n+=1
        print("CONTRACT DONE",role,n,flush=True)

if __name__=="__main__":
    main()
