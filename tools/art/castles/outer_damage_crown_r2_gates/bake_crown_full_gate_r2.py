"""Blender: one physical Crown heavy scene, four full decks plus four pair masks.

Old and new gate-only meshes coexist only as mutually exclusive render sets.
All other castle objects, the camera, materials, stock towers and canonical
actor cache are shared. Geometry depth is sampled on four rays per texel.
"""
import hashlib
import json
import sys
from pathlib import Path
import numpy as np
from mathutils import Vector

a=dict(w[2:].split("=",1) for w in sys.argv if w.startswith("--") and "=" in w)
assert a["castle"]=="1" and a["state"]=="heavy"
assert a.get("whole-only")=="1"
base=Path(a["base-bake"]).resolve()
proof=json.loads(Path(a["actor-proof"]).read_text())
plan=json.loads(Path(a["plan"]).read_text())
basis=hashlib.sha256(json.dumps([plan["look"],plan["towers"],plan["gates"]],sort_keys=True).encode()).hexdigest()
assert basis==proof["static_actor_geometry_sha256"],"Accepted Crown actor geometry changed"
sources={"repo":Path(a["repo"]).resolve(),"legacy-recipes":Path(a["recipes"]).resolve()}
for name,digest in proof["original_physical_inputs"].items():
    kind,filename=name.split("/",1)
    p=sources[kind]/filename
    assert hashlib.sha256(p.read_bytes()).hexdigest()==digest,("Actor source changed",p)
gate=a["gates"];assert gate in ("front9","front16","rear9","rear16")
out=Path(a["out"])/gate
original_geometry=(out/"geometry.json").read_bytes()
for filename,digest in proof["actor_inputs"][gate].items():
    assert hashlib.sha256((out/filename).read_bytes()).hexdigest()==digest,(gate,filename)
sys.path[:0]=[str(Path(a["r2-render"]).resolve().parent),str(Path(a["recipes"]).resolve()),str(Path(__file__).resolve().parent)]
import outer_damage_gate
import crown_gate_deck_r2_all as new_r5
import cull_gate_camera_scene as local_scene

old=outer_damage_gate.install
def gate_install(env,grade,detail=True):
    assert grade==2
    scene=env["stage"].scene
    before=set(scene.objects)
    old(env,grade,detail)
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
        m is not None and m.name.startswith("Crown R2 "+key+" ") for m in o.data.materials)}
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
            B=depth(new);D=depth(cavity)
            with np.load(out/"full_deck_reference_rays.npz",allow_pickle=False) as baseline:
                proofs={}
                for name,actual in (("rays_B",B),("rays_liner",D)):
                    prior=baseline[name]
                    hits=np.isfinite(actual)
                    assert np.array_equal(hits,np.isfinite(prior)),(key,name,"whole-cull changed a hit")
                    delta=float(np.max(np.abs(actual[hits]-prior[hits]))) if hits.any() else 0.0
                    assert delta<=.02,(key,name,"whole-cull changed depth",delta)
                    proofs[name]={"matches":int(actual.size),"depth_max_difference":delta,
                                  "same_hit_mask":True}
                (out/"whole_scene_depth_comparison.json").write_text(json.dumps(proofs,indent=2)+"\n")
            picture(new,out/"full_deck_after.png")
            print("CROWN R2 full physical deck color",key,W,H,flush=True)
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
        np.savez_compressed(out/"full_deck_reference_rays.npz",rays_A=A,rays_B=B,rays_liner=D)
        np.savez_compressed(out/"full_deck_proof.npz",changed=changed,exposed=expose,depth_change=diff.max(axis=-1))
        (out/"full_deck_geometry.json").write_text(json.dumps({
            "world_rect":[wx,wy,ww,wh],"pixels":[W,H],
            "physical_changed_cells":int(np.count_nonzero(changed)),
            "visible_liner_cells":int(np.count_nonzero(expose)),
            "depth_change_max":float(diff.max()),
            "wound":env["crown_gate_full_geometry"][key]},indent=2)+"\n")
        print("CROWN R2 full physical deck proof",key,W,H,int(np.count_nonzero(changed)),int(np.count_nonzero(expose)),flush=True)
    finally:
        cam.location=origin

source=base.read_text()
def swap(old,new):
    global source
    assert source.count(old)==1,old
    source=source.replace(old,new)
swap("live=recipes/'outer_damage_render.py'","live=Path(a['r2-render']).resolve()")
swap('if ("signature" in f and f["signature"].item() == signature\n                    and f["z"].shape == (2,4,H,W,4)):\n                z = f["z"]',
     'if f["z"].shape == (2,4,H,W,4):\n                z = f["z"]')
swap("        cut=cut_mask()","        np.savez_compressed(output/'physical_live_rays_heavy.npz',static_depth=wall_z,stock_depth=orig_z)\n        cut=cut_mask()")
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
    f=out/"geometry.json"
    assert json.loads(f.read_text())==json.loads(original_geometry),(gate,"physical gate rectangle changed")
    f.write_bytes(original_geometry)
finally:
    outer_damage_gate.install=old
