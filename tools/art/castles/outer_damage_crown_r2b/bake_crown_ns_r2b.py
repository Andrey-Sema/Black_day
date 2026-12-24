"""Sparse real Blender A/B for Crown N/S static gate-deck cavities.

Only the canonical original four adjacent static tower meshes and two
north/south gates; preserve their original authored indices/seeds. No
terrain/curtain, full castle, E/W pair or gameplay files are rendered.
Physical depth and cavity visibility are raycast in exact existing camera
registration, and two actual before/after color crops are rendered.
"""
from pathlib import Path
import json,sys
import bpy
import numpy as np
from mathutils import Vector

a=dict(s[2:].split('=',1) for s in sys.argv if s.startswith('--') and '=' in s)
assert float(a.get('density','1.5'))==1.5
source=Path(a['source']).resolve()
code=source.read_text().rsplit('\nmaterials()\n',1)[0]
tower_loop='    for i, t in enumerate(PLAN["towers"]):'
gate_loop='    for i, g in enumerate(PLAN["gates"]):'
assert code.count(tower_loop)==1 and code.count(gate_loop)==1
code=code.replace(tower_loop,tower_loop+"\n        if t['key'] not in ('north -1','north 1','south -1','south 1'): continue")
code=code.replace(gate_loop,gate_loop+"\n        if g['face'] not in ('north','south'): continue")
env={'__file__':str(source),'__name__':'__main__'}
exec(compile(code,str(source),'exec'),env)
sys.path[:0]=[str(Path(__file__).resolve().parent),str(Path(a['r2-recipes']).resolve())]
from outer_damage_gate import install as original
from crown_ns_deck_cavity import install as repaired
env['materials']()
stage=env['stage'];scene=stage.scene
before=set(scene.objects);env['towers']();static={o for o in set(scene.objects)-before if o.type=='MESH'}
assert static
# Both gate sets use the same full indices, RNG and author deformation.
# detail=True retains the authored arch chip present in R1 gate detail,
# but only roof-depth changes will be selected in the output.
before=set(scene.objects);original(env,2,detail=True);old={o for o in set(scene.objects)-before if o.type=='MESH'}
before=set(scene.objects);repaired(original,env,2,detail=True,refine_north=a.get('refine-north')=='1');new={o for o in set(scene.objects)-before if o.type=='MESH'}
assert old and new
cavity={key:{o for o in new if any(m is not None and m.name.startswith('Crown R2b '+key+' ') for m in o.data.materials)} for key in ('north','south')}
assert all(cavity.values())
for o in stage.catchers:o.hide_render=True
stage.sheet.camera_and_light(scene,samples=int(a.get('samples','12')))
scene.cycles.use_denoising=False
cam=scene.camera;origin=cam.location.copy();rot=cam.rotation_euler.to_matrix();ray=rot@Vector((0,0,-1))
d=1.5;R,C=scene.render.resolution_x,scene.render.resolution_y
assert (R,C)==(3480,3360),(R,C)
all_mesh={o for o in scene.objects if o.type=='MESH'}
sub=((.25,.25),(.75,.25),(.25,.75),(.75,.75))

def prepare(objects):
    for o in all_mesh:
        hide=o not in objects
        o.hide_render=o.hide_viewport=hide;o.hide_set(hide)
    bpy.context.view_layer.update()

def draw(objects,path,expected):
    prepare(objects)
    stage.sheet.render(scene,str(path))
    png=bpy.data.images.load(str(path),check_existing=False)
    assert tuple(png.size)==expected,(path,png.size,expected)
    bpy.data.images.remove(png)

def depth(objects,qx,qy,w,h):
    prepare(objects);deps=bpy.context.evaluated_depsgraph_get()
    out=np.full((h,w,4),np.inf,np.float32)
    for y in range(h):
        for x in range(w):
            for j,(u,v) in enumerate(sub):
                start=cam.location+rot@Vector((qx[x,u],qy[y,v],0))
                hit,pos,*_=scene.ray_cast(deps,start,ray,distance=8000.)
                if hit:out[y,x,j]=(pos-start).dot(ray)
    return out

out=Path(a['out']);out.mkdir(parents=True,exist_ok=True)
summary={}
for key in (('north',) if a.get('ns-target')=='north' else ('north','south')):
    gate=next(g for g in env['PLAN']['gates'] if g['key']==key)
    # Entire upper deck and adjacent roof silhouettes, no arched door.
    # Exact even world coordinates keep native atlas registration integer.
    wy=2*int((gate['y']*.66-118*.75-18)//2)
    wx=-832;ww=128;wh=88;W,H=round(ww*d),round(wh*d)
    ix,iy=round((wx+1860)*d),round((wy+680)*d)
    scene.render.use_border=True;scene.render.use_crop_to_border=True
    scene.render.border_min_x=(ix+.001)/R;scene.render.border_max_x=(ix+W+.001)/R
    scene.render.border_min_y=(C-iy-H+.001)/C;scene.render.border_max_y=(C-iy+.001)/C
    cam.location=origin
    frame=cam.data.view_frame(scene=scene);lo,hi=min(v.x for v in frame),max(v.x for v in frame)
    bot,top=min(v.y for v in frame),max(v.y for v in frame)
    qx={(x,u):lo+(ix+x+u)*(hi-lo)/R for x in range(W) for u in (.25,.75)}
    qy={(y,v):top-(iy+y+v)*(top-bot)/C for y in range(H) for v in (.25,.75)}
    A=depth(static|old,qx,qy,W,H)
    B=depth(static|new,qx,qy,W,H)
    D=depth(cavity[key],qx,qy,W,H)
    aa,bb=np.isfinite(A),np.isfinite(B);both=aa&bb
    # A new deck cannot make the arch or tower silhouette disappear.
    diff=np.zeros(A.shape,np.float32);diff[both]=np.abs(A[both]-B[both])
    overlap=np.isfinite(D)&bb&(D<=B+.10)
    changed=(aa!=bb)|(both&(diff>.62))|overlap
    # Identify only visible actual physical ray changes; keep the broader
    # local source untouched rather than paint a box onto the deck.
    mask=np.rint(255*changed.mean(axis=-1)).astype(np.uint8)
    exposed=np.rint(255*overlap.mean(axis=-1)).astype(np.uint8)
    assert (exposed>0).sum()>80 and (mask>0).sum()>120,(key,int((mask>0).sum()),int((exposed>0).sum()))
    assert not np.any(aa!=bb),(key,'outer gate/roof alpha silhouette changed')
    np.savez_compressed(out/f'{key}_physical.npz',mask=mask,exposed=exposed,
                      depth_change=diff.max(axis=-1),rays_old=A,rays_new=B,rays_cavity=D)
    draw(static|old,out/f'{key}_before.png',(W,H))
    draw(static|new,out/f'{key}_after.png',(W,H))
    summary[key]=dict(world_rect=[wx,wy,ww,wh],pixels=[W,H],atlas_origin=[ix,iy],
        physical_changed_pixels=int((mask>0).sum()),visible_core_pixels=int((exposed>0).sum()),
        maximum_depth_change=round(float(diff.max()),4),alpha_ray_changes=0)
    print('CROWN R2b actual N/S physical depth',key,summary[key],flush=True)
summary['geometry']=env['crown_r2b_ns_geometry']
(out/'crown-ns-r2b-source.json').write_text(json.dumps(summary,indent=2)+'\n')
print('CROWN R2b sparse N/S two physical A/B crops ready',flush=True)
