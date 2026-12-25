"""Conservative projection and grip audit for the new Erenwald specialists."""
import argparse
from collections import defaultdict
from pathlib import Path
import json
import sys
import bpy

HERE=Path(__file__).resolve().parent
sys.path[:0]=[str(HERE),str(HERE.parent),str(HERE.parent.parent/"rig")]
from render_mercenaries import build, IDS as ROLES
from infantry_rig import FRAMES, SIDE_ROWS, VIEW_ROWS, WIDTH, HEIGHT, scene_camera
from mathutils import Vector
from itertools import product


def main():
    ap=argparse.ArgumentParser()
    ap.add_argument("--roles",default=",".join(ROLES))
    ap.add_argument("--out",type=Path,required=True)
    args=ap.parse_args(sys.argv[sys.argv.index("--")+1:])
    report={}
    for role in args.roles.split(","):
        r=build(role,4,1)
        local={}
        r.pose()
        dep=bpy.context.evaluated_depsgraph_get()
        for obj in r.owns:
            tmp=obj.evaluated_get(dep).to_mesh()
            # Sampling all vertices for props and four to eight for each soft object.
            # Meshes remain unchanged, but world bones move.
            if str(obj.get("part","")).startswith("prop."):
                ix=range(len(tmp.vertices))
                points=[tmp.vertices[i].co.copy() for i in ix]
            else:
                if not len(tmp.vertices):
                    points=[]
                else:
                    spans=tuple((min(p.co[i] for p in tmp.vertices),max(p.co[i] for p in tmp.vertices)) for i in range(3))
                    points=[Vector(p) for p in product(*spans)]
            local[obj.name]=points
            obj.evaluated_get(dep).to_mesh_clear()
        report[role]={"poses":0,"paired_max_m":0.0,"warnings":[],"tightest":[1e5,1e5,-1e5,-1e5]}
        stats=report[role]
        for view in ("front","side","back"):
            ca=scene_camera(view)
            view_matrix=ca.matrix_world.inverted()
            v=ca.data.view_frame(scene=bpy.context.scene)
            x0,x1=min(q.x for q in v),max(q.x for q in v)
            y0,y1=min(q.y for q in v),max(q.y for q in v)
            for mode in list(SIDE_ROWS if view=="side" else VIEW_ROWS)+["attack2"]:
                for idx in range(FRAMES):
                    if mode=="reload":
                        continue
                    r.pose("attack" if mode=="attack2" else mode,idx,int(mode=="attack2"))
                    stats["poses"]+=1
                    e=r.wrist_errors.get("paired",0.0)
                    stats["paired_max_m"]=max(stats["paired_max_m"],e)
                    left,top,right,bottom=1e5,1e5,-1e5,-1e5
                    for obj in r.owns:
                        m=view_matrix @ obj.matrix_world
                        for v in local[obj.name]:
                            p=m @ v
                            x=(p.x-x0)*WIDTH/(x1-x0)
                            y=(y1-p.y)*HEIGHT/(y1-y0)
                            left=min(x,left); top=min(y,top); right=max(x,right); bottom=max(y,bottom)
                    if min(left,top,WIDTH-right,HEIGHT-bottom)<3.0:
                        stats["warnings"].append([view,mode,idx,*[round(n,3) for n in (left,top,right,bottom)]])
                    a,b,c,d=stats["tightest"]
                    stats["tightest"]=[min(a,left),min(b,top),max(c,right),max(d,bottom)]
        print("PREFLIGHT",role,stats["poses"],stats["tightest"],len(stats["warnings"]),stats["paired_max_m"],flush=True)
    args.out.write_text(json.dumps(report,indent=2)+"\n")

if __name__=="__main__":
    main()
