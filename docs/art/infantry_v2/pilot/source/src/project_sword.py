"""Decorative sprite silhouette proof: evaluated visible blade screen length and normalized attack direction."""
from pathlib import Path
import sys,math,json,bpy
from mathutils import Vector
from bpy_extras.object_utils import world_to_camera_view
sys.path.insert(0,str(Path(__file__).resolve().parent));import stylized_pilot as sp
out={}
for label,path in [('r8',Path('r8-sword-original/editable/swordsman.blend')),('final',Path('sword-final-editable/swordsman/swordsman.blend'))]:
    bpy.ops.wm.open_mainfile(filepath=str(path.resolve()),load_ui=False)
    sc=bpy.context.scene;out[label]={}
    for name,frame in [('idle',1),('attack0',19)]:
        sc.frame_set(frame);o=next(o for o in bpy.data.objects if o.name.startswith('Stylized large sword clean diamond edges')).evaluated_get(bpy.context.evaluated_depsgraph_get())
        vv=[v.co.copy()for v in o.data.vertices];low=min(v.z for v in vv);high=max(v.z for v in vv)
        a=sum((v for v in vv if abs(v.z-low)<1e-5),Vector((0,0,0)))/4
        b=sum((v for v in vv if abs(v.z-high)<1e-5),Vector((0,0,0)))/4
        a=o.matrix_world@a;b=o.matrix_world@b
        out[label][name]={'forward_dot':round((b-a).normalized().dot(Vector((0,-1,0))),5),'views':{}}
        for view in sp.VIEWS:
            sp.camera(view);pa,pb=[world_to_camera_view(sc,sc.camera,v)for v in (a,b)]
            dx=(pa.x-pb.x)*192;dy=(pa.y-pb.y)*144
            out[label][name]['views'][view]={'blade_projected_length_px':round(math.hypot(dx,dy),3),'base_xy':[round(pa.x*192,3),round((1-pa.y)*144,3)],'tip_xy':[round(pb.x*192,3),round((1-pb.y)*144,3)]}
Path('sword-silhouette-proof.json').write_text(json.dumps(out,indent=2)+'\n')
print(json.dumps(out))
