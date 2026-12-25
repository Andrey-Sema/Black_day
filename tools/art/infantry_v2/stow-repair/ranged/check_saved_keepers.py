"""Verify exact timeline stow-only changes, actual mesh contacts and keeper topology."""
import bpy
from pathlib import Path
from hashlib import sha256
from mathutils.bvhtree import BVHTree
import json,sys
oldroot,newroot,out=map(Path,sys.argv[sys.argv.index('--')+1:])
keys=['erenwald_pavise','sarven_pavise','erenwald_crossbowman','sarven_crossbowman']

def digest(p):return sha256(p.read_bytes()).hexdigest()

def open_blend(p):
    bpy.ops.wm.open_mainfile(filepath=str(p),load_ui=False)
    sc=bpy.context.scene
    return sc,next(o for o in sc.objects if o.type=='ARMATURE')

def poses(sc,rig):
    res=[]
    for frame in range(sc.frame_start,sc.frame_end+1):
        sc.frame_set(frame)
        dg=bpy.context.evaluated_depsgraph_get()
        obj=rig.evaluated_get(dg)
        res.append({b.name:tuple(c for row in b.matrix for c in row) for b in obj.pose.bones})
    return res

def geom(obj,dg):
    ev=obj.evaluated_get(dg); m=ev.to_mesh(preserve_all_data_layers=False,depsgraph=dg)
    m.calc_loop_triangles()
    vs=[ev.matrix_world@v.co for v in m.vertices]
    ts=[tuple(t.vertices) for t in m.loop_triangles]
    mats=[m.materials[t.material_index].name if m.materials[t.material_index] else '' for t in m.loop_triangles]
    ev.to_mesh_clear()
    return vs,ts,mats

def tree(geom):
    v,f,_=geom
    return BVHTree.FromPolygons(v,f,all_triangles=True)

def components(g):
    v,t,m=g
    pending=set(range(len(t))); owner={}
    for i,face in enumerate(t):
        for k in face: owner.setdefault(k,[]).append(i)
    answer=[]
    while pending:
        i=pending.pop(); stack=[i]; connected=[i]
        while stack:
            i=stack.pop()
            for k in t[i]:
                for j in owner[k]:
                    if j in pending:
                        pending.remove(j);stack.append(j);connected.append(j)
        answer.append((v,[t[i] for i in connected],[m[i] for i in connected]))
    return answer

results=[]
for key in keys:
    fac,role=key.split('_')
    path_old=oldroot/role/(key+'.blend')
    path_new=newroot/key/(key+'.blend')
    if not path_new.exists(): path_new=newroot/role/(key+".blend")
    if not path_new.exists():continue
    old,rig=open_blend(path_old); expected=poses(old,rig)
    sc,rig=open_blend(path_new); actual=poses(sc,rig)
    assert expected==actual,(key,'skeleton changed')
    keep=[o for o in sc.objects if o.name.startswith('Climb-only ')]
    armor=next(o for o in sc.objects if o.name.startswith('Field brigandine'))
    start=sc.timeline_markers.get('climb').frame
    r={'id':key,'original_sha256':digest(path_old),'candidate_sha256':digest(path_new),'unchanged_bone_frames':len(expected),'frames':[]}
    for frame in range(sc.frame_start,sc.frame_end+1):
        sc.frame_set(frame);dg=bpy.context.evaluated_depsgraph_get()
        ons=start<=frame<start+6
        assert all(o.hide_render!=ons and o.hide_viewport!=ons for o in keep)
        if not ons:continue
        b=tree(geom(armor,dg)); contacts=[]
        for o in keep:
            side='L' if 'pavise carry tabs' in o.name else 'R'
            props=[p for p in sc.objects if p.type=='MESH' and p.parent==rig and p.parent_bone=='prop.'+side and not p.hide_render]
            ps=[tree(geom(p,dg)) for p in props]
            cm=components(geom(o,dg))
            leather=[]
            for c in cm:
                assert len(set(c[2]))==1
                if 'leather' in c[2][0].lower():leather.append(tree(c))
            assert len(leather)==(2 if 'pavise carry tabs' in o.name else 1),o.name
            parts=[dict(armor_triangles=len(a.overlap(b)),prop_triangles=sum(len(a.overlap(p)) for p in ps)) for a in leather]
            # Check the thin seam also physically intersects its leather substrate.
            stitch=[tree(c) for c in cm if c[2][0].lower().find('cord')>=0]
            stitches=[sum(len(s.overlap(l)) for l in leather) for s in stitch]
            contacts.append({'mesh':o.name,'parts':parts,'stitch_intersections':stitches})
        r['frames'].append({'frame':frame,'contacts':contacts})
    results.append(r)
    print(key,[(x['frame'],[(c['mesh'],c['parts']) for c in x['contacts']]) for x in r['frames']],flush=True)
out.write_text(json.dumps(results,indent=2)+'\n')
