"""Evaluate exact saved Blend animation against render-pose matrix receipt."""
from pathlib import Path
import sys,json,hashlib,bpy
root=Path(sys.argv[sys.argv.index('--')+1]);role=sys.argv[-1]
reference=json.loads((root/'pose-preflight'/role/'pose-proof.json').read_text())
blend=root/'editable'/role/(role+'.blend')
bpy.ops.wm.open_mainfile(filepath=str(blend.resolve()),load_ui=False)
sc=bpy.context.scene;rig=bpy.data.objects['BD_S1_'+role];checks=[]
for frame,ref in enumerate(reference,1):
    sc.frame_set(frame);obj=rig.evaluated_get(bpy.context.evaluated_depsgraph_get())
    err=max(abs((obj.matrix_world@b.matrix)[j][k]-ref['bones'][name][j][k]) for name,b in obj.pose.bones.items() for j in range(4)for k in range(4))
    rec={'frame':frame,'action':ref['action'],'col':ref['frame'],'max_matrix_delta':err}
    if role=='archer':
        curve=bpy.data.objects['Attached bowstring through tips'].evaluated_get(bpy.context.evaluated_depsgraph_get())
        pts=[curve.data.splines[0].points[i].co.to_3d() for i in range(3)]
        draw=1000*(pts[1]-(pts[0]+pts[2])/2).length
        rec['draw_delta_mm']=abs(draw-ref['bowstring']['center_draw_mm'])
    checks.append(rec)
result={'role':role,'sha256':hashlib.sha256(blend.read_bytes()).hexdigest(),'actual_saved_frames':len(checks),
        'max_matrix_delta':max(x['max_matrix_delta']for x in checks),'max_draw_delta_mm':max((x.get('draw_delta_mm',0)for x in checks),default=0),'checks':checks}
(root/'editable'/role/'saved-pose-match.json').write_text(json.dumps(result,indent=2)+'\n')
print(json.dumps({k:v for k,v in result.items()if k!='checks'}))
if result['max_matrix_delta']>.00001 or result['max_draw_delta_mm']>.005:raise RuntimeError('Saved editable pose differs from evaluated preflight')
