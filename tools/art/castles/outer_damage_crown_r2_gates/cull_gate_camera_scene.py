"""Cull actual meshes which cannot project into any gate crop or nearby area.

No geometry inside a retained polygon is regenerated, no UV/material/vertex
attribute is altered. Projection bounds are exact conservative orthographic
bounds with 180 field px padding for nearby cast/AO geometry. Keep the face
if any of its projected bounds intersects the padded crop.
"""
import gc
import json
import math
from pathlib import Path
import bpy
import bmesh
import numpy as np

def reduce(scope, path, padding=180.):
    whole_only=scope.get("a",{}).get("whole-only")=="1"
    scene=scope["scene"];cam=scope["cam"];d=scope["d"];env=scope["env"]
    assert cam.data.type=="ORTHO"
    R,C=scene.render.resolution_x,scene.render.resolution_y
    frame=cam.data.view_frame(scene=scene)
    lo,hi=min(v.x for v in frame),max(v.x for v in frame)
    bottom,top=min(v.y for v in frame),max(v.y for v in frame)
    # Retain the union of the complete new/old deck crops and actual larger
    # actor-composition underlay crops, with common conservative light margin.
    rects=[]
    for key in scope["names"]:
        wx,wy,ww,wh,_,_=scope["gate_rect"](env["PLAN"],key)
        q=next(g for g in env["PLAN"]["gates"] if g["key"]==key)
        gtop=q["y"]*.66-96*.75
        fx=q["x"]-50;fy=2*int((gtop-44)//2)
        for x,y,w,h in ((wx,wy,ww,wh),(fx,fy,100,114)):
            rects.append(((x+1860-padding)*d,(y+680-padding)*d,
                         (x+w+1860+padding)*d,(y+h+680+padding)*d))
    def intersects(x0,y0,x1,y1):
        out=np.zeros(np.shape(x0),bool)
        for l,t,r,b in rects:out|=(x1>=l)&(x0<=r)&(y1>=t)&(y0<=b)
        return out
    bpy.context.view_layer.update()
    inverse=cam.matrix_world.inverted()
    all_mesh={o for o in scene.objects if o.type=="MESH"}-set(env["stage"].catchers)
    before=after=empty=edited=0
    for o in sorted(all_mesh,key=lambda v:v.name):
        m=o.data;nf=len(m.polygons)
        before+=nf
        if not nf:continue
        # Whole-object cull can avoid creating a BMesh for completely
        # irrelevant remote gate towers/cliffs. The object ID remains alive.
        xform=np.asarray(inverse@o.matrix_world,dtype=np.float64)
        def screen(co):
            camera=co@xform[:3,:3].T+xform[:3,3]
            return np.column_stack(((camera[:,0]-lo)/(hi-lo)*R,(top-camera[:,1])/(top-bottom)*C))
        box=screen(np.asarray(o.bound_box,dtype=np.float64))
        if not intersects(box[:,0].min(),box[:,1].min(),box[:,0].max(),box[:,1].max()):
            old_data=o.data;o.data=bpy.data.meshes.new("Crown R2 remote geometry absent")
            if not old_data.users:bpy.data.meshes.remove(old_data)
            empty+=1
            continue
        if not len(m.loops) or not len(m.vertices):continue
        coords=np.empty(len(m.vertices)*3,np.float32);m.vertices.foreach_get("co",coords)
        xy=screen(coords.reshape((-1,3)).astype(np.float64))
        vid=np.empty(len(m.loops),np.int32);m.loops.foreach_get("vertex_index",vid)
        starts=np.empty(nf,np.int32);m.polygons.foreach_get("loop_start",starts)
        vx,vy=xy[vid,0],xy[vid,1]
        x0=np.minimum.reduceat(vx,starts);x1=np.maximum.reduceat(vx,starts)
        y0=np.minimum.reduceat(vy,starts);y1=np.maximum.reduceat(vy,starts)
        keep=intersects(x0,y0,x1,y1)
        if keep.all() or whole_only:
            after+=nf;continue
        if not keep.any():
            old_data=o.data;o.data=bpy.data.meshes.new("Crown R2 remote geometry absent")
            if not old_data.users:bpy.data.meshes.remove(old_data)
            empty+=1;continue
        if m.users>1:
            o.data=m.copy();m=o.data
        bm=bmesh.new();bm.from_mesh(m);bm.faces.ensure_lookup_table();bm.faces.index_update()
        assert len(bm.faces)==nf
        delete=[f for f in bm.faces if not keep[f.index]]
        bmesh.ops.delete(bm,geom=delete,context="FACES_ONLY")
        loose=[v for v in bm.verts if not v.link_faces]
        if loose:bmesh.ops.delete(bm,geom=loose,context="VERTS")
        bm.to_mesh(m);bm.free();m.update()
        assert len(m.polygons)==int(keep.sum()),(o.name,len(m.polygons),int(keep.sum()))
        after+=len(m.polygons);edited+=1
    bpy.context.view_layer.update()
    gc.collect()
    assert 0<after<before and edited+empty>0
    report={"original_polygons":before,"remaining_polygons":after,"edited_meshes":edited,
            "remote_meshes_emptied":empty,"padding_world_px":padding,
            "faces_in_actual_crop_recreated":False,
            "method":"whole remote object cull only; retained meshes exact" if whole_only else "conservative projected polygon bbox cull, no vertex changes"}
    Path(path).write_text(json.dumps(report,indent=2)+"\n")
    print("CROWN R2 physical local scene memory reduction",report,flush=True)

def release_baseline(scope):
    env=scope["env"]
    old=env["_old_gate_models"]
    for o in list(old):
        data=o.data
        bpy.data.objects.remove(o,do_unlink=True)
        if data and not data.users:bpy.data.meshes.remove(data)
    env["_old_gate_models"]=set()
    bpy.context.view_layer.update()
    for scene in bpy.data.scenes:scene.render.use_persistent_data=False
    gc.collect()
    print("CROWN R2 removed all baseline gate geometry before Cycles",len(old),flush=True)
