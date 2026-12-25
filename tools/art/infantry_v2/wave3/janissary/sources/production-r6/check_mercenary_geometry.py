"""Check bbox and anatomic reach before a complete raster bake."""
from pathlib import Path
import json, sys

HERE=Path(__file__).resolve().parent
RANGED=HERE.parents[1]
sys.path[:0]=[str(HERE),str(RANGED/'src'),str(RANGED.parent/'rig')]
import bpy
import numpy as np
from infantry_rig import Rig,SIDE_ROWS,VIEW_ROWS,scene_camera,new_scene


def visible_points(rig,depsgraph):
    buffers=[]
    for original in rig.owns:
        item=original.evaluated_get(depsgraph)
        if item.type!='MESH' or item.hide_render:continue
        mesh=item.to_mesh(preserve_all_data_layers=False,depsgraph=depsgraph)
        arr=np.empty(len(mesh.vertices)*3,dtype=np.float32)
        mesh.vertices.foreach_get('co',arr)
        mat=np.array(item.matrix_world,dtype=np.float32)
        buffers.append(arr.reshape((-1,3))@mat[:3,:3].T+mat[:3,3])
        item.to_mesh_clear()
    return np.vstack(buffers)


def test(faction,kind,builder=None):
    if builder is None:
        from mercenary_models import build as builder
    scene=new_scene(4,1); rig=builder(Rig(f'{faction}_{kind}'),faction,kind); marks=[]; min_m=1000; grip=0.0; miss=[]
    for view in ('side','front','back'):
        cam=scene_camera(view);bpy.context.view_layer.update()
        matrix=np.array(cam.matrix_world.inverted(),dtype=np.float32)
        f=np.array(cam.data.view_frame(scene=scene),np.float32)
        lo=f.min(axis=0)[:2]; size=f.max(axis=0)[:2]-lo
        for action in (SIDE_ROWS if view=='side' else VIEW_ROWS):
            for variant in (range(2) if action=='attack' else range(1)):
                for i in range(6):
                    rig.pose(action,i,variant);bpy.context.view_layer.update()
                    mesh=visible_points(rig,bpy.context.evaluated_depsgraph_get())
                    raw=(mesh@matrix[:2,:3].T+matrix[:2,3]-lo)/size
                    coords=raw*np.array((192.,144.))
                    x0,y0=coords.min(axis=0); x1,y1=coords.max(axis=0)
                    margin=float(min(x0,y0,192-x1,144-y1))
                    min_m=min(min_m,margin)
                    if margin<5: marks.append([view,action,variant,i,round(margin,3)])
                    grip=max(grip,max(rig.wrist_errors.values(),default=0))
                    if view=='side' and any(x>.0001 for x in rig.wrist_errors.values()):
                        miss.append([action,variant,i,{k:round(d*1000,3) for k,d in rig.wrist_errors.items()}])
    return {'min_geometry_margin_px':round(min_m,3),'raster_margin_watch':marks,
            'max_ik_reach_error_mm':round(grip*1000,6),'grip_watch':miss,'frames':144}


if __name__=='__main__':
    dest=Path(sys.argv[sys.argv.index('--')+1])
    result={}
    for kind in ('longbowman','arbalester'):
        for faction in ('erenwald','sarven'):
            item=test(faction,kind); result[f'{faction}_{kind}']=item; print(f'{faction} {kind}: {item}',flush=True)
    dest.parent.mkdir(parents=True,exist_ok=True)
    dest.write_text(json.dumps(result,indent=2)+'\n')
