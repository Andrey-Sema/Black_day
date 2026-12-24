"""Cheap pre-bake crop QA through real ortho matrices, including all animations."""
import json
from pathlib import Path
import sys
import bpy
import numpy as np

sys.path.insert(0,str(Path(__file__).resolve().parent))
from bake_union import author
from infantry_rig import scene_camera, VIEW_ROWS, SIDE_ROWS

def points(obj,sample_dense=False):
    if obj.hide_render:
        return None
    # Pose-changing cloth is evaluated; rigid gear world transforms still use
    # exact hull vertices instead of loose 3D object bounding box corners.
    deps=bpy.context.evaluated_depsgraph_get()
    o=obj.evaluated_get(deps)
    data=o.to_mesh()
    coords=np.empty(len(data.vertices)*3,dtype=np.float32)
    data.vertices.foreach_get("co",coords)
    coords=coords.reshape((-1,3)).astype(np.float64)
    out=coords @ np.asarray(o.matrix_world)[:3,:3].T+np.asarray(o.matrix_world)[:3,3]
    o.to_mesh_clear()
    return out


def check(rig,view):
    cam=scene_camera(view)
    sc=bpy.context.scene
    w,h=192,144
    deps=bpy.context.evaluated_depsgraph_get()
    transform=np.asarray(cam.calc_matrix_camera(deps,x=w,y=h)@cam.matrix_world.inverted())
    result=[]
    for action in (SIDE_ROWS if view=="side" else VIEW_ROWS):
        if action=="reload":continue
        for v in (0,1) if action=="attack" else (0,):
            for i in range(6):
                rig.pose(action,i,variant=v)
                tr=np.vstack([p for obj in rig.owns if (p:=points(obj)) is not None and len(p)])
                ndc=tr @ transform[:3,:3].T+transform[:3,3]
                x=(ndc[:,0]+1)*w*.5
                y=(1-ndc[:,1])*h*.5
                result.append(dict(view=view,action=action,alt=v,frame=i,
                        bbox=[float(k) for k in (min(x),min(y),max(x),max(y))]))
    return result

result={}
for role in ("swordsman","spearman","pikeman","rondashier","militia"):
    rig=author(role,samples=1,supersample=1)
    samples=[s for view in ("front","side","back") for s in check(rig,view)]
    result[role]={"samples":len(samples),"outliers":[s for s in samples
        if s["bbox"][0]<2.5 or s["bbox"][1]<2.5 or s["bbox"][2]>189.5 or s["bbox"][3]>141.5],
        "idle":[s for s in samples if s["action"]=="idle" and s["frame"]==0]}
Path(sys.argv[-1]).write_text(json.dumps(result,indent=2)+"\n")
