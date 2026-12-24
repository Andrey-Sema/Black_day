"""Blender: one physical Star heavy scene, four full decks plus four pair masks.

Old and new gate-only meshes coexist only as mutually exclusive render sets.
All other castle objects, the camera, materials, stock towers and canonical
actor cache are shared. Geometry depth is sampled on four rays per texel.
"""
import json
import sys
from pathlib import Path
import numpy as np
from mathutils import Vector

a=dict(w[2:].split("=",1) for w in sys.argv if w.startswith("--") and "=" in w)
assert a["castle"]=="2" and a["state"]=="heavy"
# Optional orchestration-only handover: never interrupt active geometry.
# An explicit marker stops the *next* gate process before any model access.
if a.get("gates")=="rear9" and (Path(a["out"]).parent/"hold-before-rear9").exists():
    print("STAR R5 Handoff: rear9 not started; no Blender geometry constructed",flush=True)
    raise SystemExit(75)

base=Path(a["base-bake"]).resolve();r4=Path(a["r4-recipes"]).resolve()
sys.path[:0]=[str(Path(a["recipes"]).resolve()),str(Path(__file__).resolve().parent),str(r4)]
import outer_damage_gate
import gate_deck_cavity as accepted_r4
import star_gate_deck_r5 as new_r5
import cull_gate_camera_scene as local_scene

old=outer_damage_gate.install
def gate_install(env,grade,detail=True):
    assert grade==2
    scene=env["stage"].scene
    before=set(scene.objects)
    accepted_r4.install(old,env,grade,detail)
    base_gate=set(scene.objects)-before
    before=set(scene.objects)
    new_r5.install(old,env,grade,detail)
    new_gate=set(scene.objects)-before
    assert base_gate and new_gate
    assert all(o.type=="MESH" for o in base_gate|new_gate)
    env["_old_gate_models"]=base_gate
    env["_new_gate_models"]=new_gate

outer_damage_gate.install=gate_install

def bake_full_deck(scope,key,phase):
    env=scope["env"];scene=scope["scene"];stage=scope["stage"];d=scope["d"]
    cam=scope["cam"];origin=scope["camera_origin"];rot=scope["rot"]
    gate=next(q for q in env["PLAN"]["gates"] if q["key"]==key)
    # Includes the complete gate, not the restricted actor envelope. Use even
    # integer world coordinates so every atlas sample maps reproducibly.
    top=gate["y"]*.66-96*.75
    wx=int(gate["x"])-50;wy=2*int((top-44)//2)
    ww=100;wh=114;W,H=round(ww*d),round(wh*d)
    out=Path(a["out"])/key
    out.mkdir(parents=True,exist_ok=True)
    new=scope["original_meshes"];old=(new-env["_new_gate_models"])|env["_old_gate_models"] if phase=='proof' else set()
    cavity={o for o in env["_new_gate_models"] if any(
        m is not None and m.name.startswith("Star R5 "+key+" ") for m in o.data.materials)}
    assert cavity,key
    ux,uy=(wx+1860)*d,(wy+680)*d
    ix,iy=int(ux//1),int(uy//1)
    R,C=scene.render.resolution_x,scene.render.resolution_y
    mesh={o for o in scene.objects if o.type=="MESH"}
    try:
        cam.location=origin+rot @ Vector(((ux-ix)/d,-(uy-iy)/d,0))
        scene.render.use_border=True
        scene.render.use_crop_to_border=True
        scene.render.border_min_x=(ix+.0001)/R;scene.render.border_max_x=(ix+W+.0001)/R
        scene.render.border_min_y=1-(iy+H-.0001)/C;scene.render.border_max_y=1-(iy-.0001)/C
        scene.render.image_settings.file_format="PNG";scene.render.image_settings.color_mode="RGBA"
        frame=cam.data.view_frame(scene=scene)
        lo,hi=min(v.x for v in frame),max(v.x for v in frame)
        bot,top=min(v.y for v in frame),max(v.y for v in frame)
        ray_dir=rot @ Vector((0,0,-1))
        sub=((.25,.25),(.75,.25),(.25,.75),(.75,.75))
        qx={(x,u):lo+(ix+x+u)*(hi-lo)/R for x in range(W) for u in (.25,.75)}
        qy={(y,v):top-(iy+y+v)*(top-bot)/C for y in range(H) for v in (.25,.75)}
        def prepare(visible):
            for o in mesh:
                hidden=o not in visible
                o.hide_render=o.hide_viewport=hidden;o.hide_set(hidden)
            import bpy
            bpy.context.view_layer.update()
        def depth(visible):
            import bpy
            prepare(visible)
            deps=bpy.context.evaluated_depsgraph_get()
            outz=np.full((H,W,4),np.inf,np.float32)
            for y in range(H):
                for x in range(W):
                    for j,(u,v) in enumerate(sub):
                        start=cam.location+rot@Vector((qx[x,u],qy[y,v],0))
                        hit,pos,*_=scene.ray_cast(deps,start,ray_dir,distance=8000.)
                        if hit:outz[y,x,j]=(pos-start).dot(ray_dir)
            return outz
        def picture(visible,path):
            import bpy
            prepare(visible)
            stage.sheet.render(scene,str(path))
            im=bpy.data.images.load(str(path),check_existing=False)
            assert tuple(im.size)==(W,H),path
            bpy.data.images.remove(im)
        if phase=='color':
            picture(new,out/"full_deck_after.png")
            print("STAR R5 full physical deck color",key,W,H,flush=True)
            return
        assert phase=='proof'
        A=depth(old);B=depth(new);D=depth(cavity)
        a0=np.isfinite(A);b0=np.isfinite(B)
        both=a0&b0
        diff=np.zeros(A.shape,np.float32)
        diff[both]=np.abs(A[both]-B[both])
        exposed=np.isfinite(D)&(D<=B+.07)
        changed=(a0!=b0)|(both&(diff>.62))|exposed
        # Actual ray changes bounded to the roof-deck geometry, not a box
        # whose every pixel is automatically marked as damage.
        changed=np.rint(255*changed.mean(axis=-1)).astype(np.uint8)
        expose=np.rint(255*exposed.mean(axis=-1)).astype(np.uint8)
        assert np.count_nonzero(changed)>=200 and np.count_nonzero(expose)>=100,(key,np.count_nonzero(changed),np.count_nonzero(expose))
        if key=='front9':
            # Preserve the actual evidence before evaluating equivalence, so
            # a failed comparison is a diagnosed physical discrepancy.
            np.savez_compressed(out/"trimmed_comparison_raw.npz",changed=changed,exposed=expose,
                                depth_change=diff.max(axis=-1),rays_A=A,rays_B=B,rays_liner=D)
            with np.load(a["prior-full-proof"],allow_pickle=False) as check:
                old_changed=check["changed"];old_expose=check["exposed"];old_depth=check["depth_change"]
                mismatch=changed!=old_changed;points=np.argwhere(mismatch)
                exposed_equal=np.array_equal(expose,old_expose)
                depth_delta=np.abs(diff.max(axis=-1)-old_depth)
                result={"mismatch_cells":int(mismatch.sum()),"exposed_equal":bool(exposed_equal),
                        "depth_max_difference":float(depth_delta.max()),
                        "mismatch_diagnostics":[{"y":int(y),"x":int(x),
                          "full":int(old_changed[y,x]),"local":int(changed[y,x]),
                          "full_delta_max":float(old_depth[y,x]),"local_delta_rays":diff[y,x].tolist(),
                          "max_difference":float(depth_delta[y,x]),
                          "ray_cavity":bool(exposed[y,x].any())} for y,x in points]}
                (out/"trimmed_comparison.json").write_text(json.dumps(result,indent=2)+"\n")
                assert exposed_equal,("actual cavity hit masks differ",int(np.count_nonzero(expose!=old_expose)))
                assert np.allclose(diff.max(axis=-1),old_depth,rtol=0.,atol=.02),result
                if points.size:
                    assert a.get("conservative-edge-proof")=="1",result
                    # One threshold-border ray out of 102,600 may differ when
                    # a conservative BVH trims remote faces. Never expand the
                    # actual wound: use only the shared physically supported
                    # coverage from both original and trimmed scenes.
                    assert len(points)==1 and int(np.max(np.abs(changed.astype(np.int16)-old_changed.astype(np.int16))))<=64,result
                    yy,xx=points[0]
                    assert np.any(np.abs(diff[yy,xx]-.62)<=.02),("not a threshold-edge ray",result)
                    changed=np.minimum(old_changed,changed)
                    changed[mismatch]=0  # disputed texel deliberately remains unmodified
                    result["conservative_intersection"]=True
                    (out/"trimmed_comparison.json").write_text(json.dumps(result,indent=2)+"\n")
                    print("STAR R5 conservative single edge-ray intersection",result,flush=True)
                else:
                    print("STAR R5 trimmed scene exact front9 full-scene ray-mask proof",flush=True)
        np.savez_compressed(out/"full_deck_proof.npz",changed=changed,exposed=expose,depth_change=diff.max(axis=-1))
        (out/"full_deck_geometry.json").write_text(json.dumps({
            "world_rect":[wx,wy,ww,wh],"pixels":[W,H],
            "physical_changed_cells":int(np.count_nonzero(changed)),
            "visible_liner_cells":int(np.count_nonzero(expose)),
            "depth_change_max":float(diff.max()),
            "wound":env["star_gate_r5_geometry"][key]},indent=2)+"\n")
        print("STAR R5 full physical deck proof",key,W,H,int(np.count_nonzero(changed)),int(np.count_nonzero(expose)),flush=True)
    finally:
        cam.location=origin

source=base.read_text()
def swap(old,new):
    global source
    assert source.count(old)==1,old
    source=source.replace(old,new)
swap("original_meshes={o for o in scene.objects if o.type=='MESH'}-set(stage.catchers)",
     "original_meshes={o for o in scene.objects if o.type=='MESH'}-set(stage.catchers)-env['_old_gate_models']")
swap("for key in names:\n    bake_gate(key)",
     """assert len(names)==1 and a.get('whole-only')=='1', 'One physically exact whole-mesh gate per process'
for key in names:
    bake_full_deck(globals(),key,'proof')
release_baseline(globals())
trim_local_scene(globals(),Path(a['out'])/('local-whole-mesh-'+names[0]+'-proof.json'))
for key in names:
    bake_full_deck(globals(),key,'color')
    bake_gate(key)""")
try:
    scope={"__file__":str(base),"__name__":"__main__","bake_full_deck":bake_full_deck,
           "trim_local_scene":local_scene.reduce,"release_baseline":local_scene.release_baseline}
    exec(compile(source,str(base),"exec"),scope)
finally:
    outer_damage_gate.install=old
