"""Read-only evaluated Blender proof: exact pose retention and visual carry contact."""
import bpy
import sys
from pathlib import Path
from hashlib import sha256
from mathutils.bvhtree import BVHTree
from mathutils import Vector
import json
from math import pi,cos
sys.path.insert(0,str(Path(__file__).resolve().parent))
from seat_shield import action_for, surface

ACTIONS=('idle','walk','ready','attack','reload','climb','hit','death','attack 2')
def inspect(src, patched):
    bpy.ops.wm.open_mainfile(filepath=str(src),load_ui=False)
    scene=bpy.context.scene;rig=next(o for o in scene.objects if o.type=='ARMATURE')
    tab=bpy.data.objects.get("Climb shield carry tab stitched to brigandine")
    if patched: assert tab
    metrics=[]
    poses={}
    states=[]
    original_body=next(o for o in scene.objects if o.name.startswith('Brigandine · indigo'))
    handles=[o for o in scene.objects if o.name.startswith('Rondache leather handle')]
    loop=[o for o in scene.objects if o.name.startswith('Shield secondary loop')]
    lining=next(o for o in scene.objects if o.name.startswith('Oak lining behind'))
    shield=next(o for o in scene.objects if o.name.startswith('Rondache · bowl'))
    def distance(a,b):
        va,fa=surface(a);vb,fb=surface(b)
        ta,tb=BVHTree.FromPolygons(va,fa),BVHTree.FromPolygons(vb,fb)
        gap=1000*min(min(tb.find_nearest(p)[3] for p in va),min(ta.find_nearest(p)[3] for p in vb))
        return dict(nearest_sample_mm=round(gap,5),triangle_pairs=len(ta.overlap(tb)))
    for act in ACTIONS:
        action_for(rig,act)
        for i in range(6):
            scene.frame_set(i+1)
            bones=rig.evaluated_get(bpy.context.evaluated_depsgraph_get()).pose.bones
            poses[f"{act}:{i}"]={b.name:[float(v) for row in b.matrix for v in row] for b in bones}
            if patched:
                states.append({"action":act,"phase":i,"visible":not tab.hide_render})
                assert (not tab.hide_render)==(act=='climb')
            if act=='climb':
                r={'phase':i,'handle_to_armor':distance(handles[0], original_body),
                   'shield_to_armor':distance(shield,original_body),
                   'lining_to_armor':distance(lining,original_body)}
                if patched:
                    r.update(handle_to_tab=distance(handles[0],tab),secondary_loop_to_tab=distance(loop[0],tab),
                             tab_to_armor=distance(tab,original_body))
                metrics.append(r)
    return poses,metrics,states

if __name__=='__main__':
    src,patched,out=map(Path,sys.argv[sys.argv.index('--')+1:])
    old,before,_=inspect(src.resolve(),False)
    new,after,vis=inspect(patched.resolve(),True)
    change={}
    for act in ACTIONS:
        for i in range(6):
            f=f"{act}:{i}"
            assert old[f].keys()==new[f].keys()
            for k,v in old[f].items():
                d=max(abs(a-b) for a,b in zip(v,new[f][k]))
                if d>0: change[f+':'+k]=d
    bad={k:v for k,v in change.items() if ":prop.L" not in k or not k.startswith('climb:')}
    assert not bad,bad
    assert len(change)==6,change
    for x in after:
        assert x['handle_to_tab']['nearest_sample_mm']<2 or x['handle_to_tab']['triangle_pairs']
        assert x['tab_to_armor']['nearest_sample_mm']<2 or x['tab_to_armor']['triangle_pairs']
        assert x['shield_to_armor']['triangle_pairs']==0
        assert x['lining_to_armor']['triangle_pairs']==0
    proof={'old_source_sha256':sha256(src.read_bytes()).hexdigest(),
           'new_source_sha256':sha256(patched.read_bytes()).hexdigest(),
           'pose_matrix_changes':change,'unchanged_matrices':sum(len(v) for v in old.values())-len(change),
           'before':before,'after':after,'visibility_actions':vis}
    out.write_text(json.dumps(proof,indent=2,sort_keys=True)+'\n')
    for row in after: print(row)
    print("54 poses:",sum(len(v) for v in old.values())-len(change),"unchanged matrices; exactly 6 shield matrices changed")
