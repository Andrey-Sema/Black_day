"""Diagnostic only: actual unhelmeted crown versus accepted old visible-outline caveat."""
from pathlib import Path
import sys,json,bpy
from mathutils import Vector
from bpy_extras.object_utils import world_to_camera_view
sys.path.insert(0,str(Path(__file__).resolve().parent));import stylized_pilot as sp
role=sys.argv[-1];r=sp.setup(role,8);out={}
for act in ('idle','hit'):
    sp.pose(r,act,0);out[act]={}
    for view in sp.VIEWS:
        sp.camera(view);dg=bpy.context.evaluated_depsgraph_get();sc=bpy.context.scene
        o=next(o for o in r.owns if o.name.startswith('Large expressive jaw and cranium')).evaluated_get(dg)
        p=[world_to_camera_view(sc,sc.camera,o.matrix_world@v.co)for v in o.data.vertices]
        py=min(144*(1-x.y)for x in p)
        out[act][view]={'bare_cranium_top_y':round(py,4),'projected_bare_cranium_height_from_ground_y121':round(121-py,4)}
out['caveat']='Projection of actual evaluated unhelmeted cranium mesh at exact fixed camera; old painted atlas does not expose bare skull, only armor/hood, so direct ±2px bare comparison is unavailable.'
Path(f'editable/{role}/projected-head.json').write_text(json.dumps(out,indent=2)+'\n')
print(role,out)
