"""Read saved Blender poses and verify existing props/garments contact a new visual keeper."""
import bpy
import json,sys
from pathlib import Path
from hashlib import sha256
from mathutils.bvhtree import BVHTree

OLD,NEW,OUT=(Path(arg).resolve() for arg in sys.argv[sys.argv.index('--')+1:])

def load(path):
    bpy.ops.wm.open_mainfile(filepath=str(path),load_ui=False)
    s=bpy.context.scene
    a=next(o for o in s.objects if o.type=="ARMATURE")
    return s,a

def matrices(s,a):
    result={}
    for f in range(s.frame_start,s.frame_end+1):
        s.frame_set(f); dg=bpy.context.evaluated_depsgraph_get()
        pose=a.evaluated_get(dg).pose
        result[f]={b.name:[float(v) for row in b.matrix for v in row] for b in pose.bones}
    return result

def mesh(o,dg):
    x=o.evaluated_get(dg); data=x.to_mesh()
    try:
        data.calc_loop_triangles()
        v=[x.matrix_world@p.co for p in data.vertices]
        t=[tuple(p.vertices) for p in data.loop_triangles]
        return v,BVHTree.FromPolygons(v,t,all_triangles=True)
    finally:x.to_mesh_clear()

def contact(a,b):
    av,at=a;bv,bt=b
    gap=min(min(at.find_nearest(p)[3] for p in bv),min(bt.find_nearest(p)[3] for p in av))
    crossings=len(at.overlap(bt))
    return {"sampled_surface_gap_mm":round(1000*gap,5),"triangle_overlaps":crossings}

s,a=load(OLD); prior=matrices(s,a)
s,a=load(NEW); revised=matrices(s,a)
assert prior.keys()==revised.keys()
poses=list(prior)
diff=max(abs(v-w) for f in poses for key in prior[f] for v,w in zip(prior[f][key],revised[f][key]))
new=next(o for o in s.objects if o.name.startswith("Climb-only stitched costume keeper"))
prop=next(o for o in s.objects if o.parent==a and o.parent_bone=="prop.R")
anchor=next(o for o in s.objects if o.name.startswith(("Campaign bandolier","Flat mended stone bag","Arched slinger's stone satchel")))
start=s.timeline_markers["climb"].frame
results=[]
for f in poses:
    s.frame_set(f)
    dg=bpy.context.evaluated_depsgraph_get()
    visible=not new.evaluated_get(dg).hide_render
    assert visible==(start<=f<start+6),(f,visible)
    if visible:
        shape=mesh(new,dg)
        c1,c2=contact(shape,mesh(prop,dg)),contact(shape,mesh(anchor,dg))
        results.append({"frame":f-start,"prop_to_keeper":c1,"keeper_to_existing_carry_kit":c2,
                        "connected":all(x["triangle_overlaps"]>0 for x in (c1,c2))})
r={"original_sha256":sha256(OLD.read_bytes()).hexdigest(),"new_sha256":sha256(NEW.read_bytes()).hexdigest(),
   "original_pose_matrices_identical":not bool(diff),"max_pose_matrix_delta":diff,
   "original_pose_slots":len(poses),"climb_visible_slots":len(results),
   "prop":prop.name,"anchor":anchor.name,"contact_by_frame":results,
   "all_frames_physically_supported":all(x["connected"] for x in results)}
OUT.write_text(json.dumps(r,indent=2)+"\n")
print(json.dumps(r,indent=2))
assert diff<1e-6 and len(results)==6 and r["all_frames_physically_supported"]
