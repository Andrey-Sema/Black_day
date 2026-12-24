"""Bake one compact Crown gate pair for a selected actual wall plate.

Run under Blender, with --repo, --pilot, --state, --gate, --plan and --out.
The stage-wide authored wall is not baked into the sixteen actor cells.
"""
import json
import math
import random
import sys
from collections import defaultdict
from pathlib import Path
from types import SimpleNamespace

import bpy
import bmesh
import numpy as np
from mathutils import Vector


a = dict(w[2:].split('=', 1) for w in sys.argv if w.startswith('--') and '=' in w)
repo, pilot = (Path(a[k]).resolve() for k in ('repo', 'pilot'))
recipes = Path(__file__).resolve().parent
state, key = a['state'], a['gate']
output = Path(a['out'])
output.mkdir(parents=True, exist_ok=True)
source = repo / 'tools/art/castles/bake.py'
variants = ('intact', 'light', 'heavy', 'even', 'odd', 'all')
assert state in variants and key in ('front9', 'front16', 'rear9', 'rear16')
manifest = json.loads((recipes/'source_gate_rects.json').read_text())
wx, wy, ww, wh = manifest['gates'][key]['world_rect']
keeps = json.loads((repo/'assets/art/fortress/keeps/keeps.json').read_text())['1']['cells']
d = manifest['density']
ww = min(ww, max(x+w for x,y,w,h,l,t in keeps) - wx)
W, H = round(ww*d), round(wh*d)
assert W > 0 and H > 0
samples = int(a.get('samples', '6'))


def original_stock(env):
    stock = set()
    scene = env['stage'].scene
    positions = [Vector((t['x'],-t['y'],0)) for t in env['PLAN']['towers'] if t['key'] in (key,key+' far')]
    assert len(positions) == 2
    old = env['done']
    def done(b):
        local = b.offset-env['BASE']
        if not any((local-p).length < .01 for p in positions):
            return old(b)
        before = set(scene.objects)
        result = old(b)
        stock.update(set(scene.objects)-before)
        return result
    env['done']=done
    try:
        env['towers']()
    finally:
        env['done']=old
    env['FACES'][:] = [f for f in env['FACES'] if not (f[1] is None and any(
        abs(p.x-f[0][0])<.01 and abs(p.y-f[0][1])<.01 for p in positions))]
    env['_pair_stock']=stock


sys.path.insert(0,str(recipes))
sys.argv += [f'--source={source}', f"--plan={a['plan']}", f'--density={d}', f'--samples={samples}']
if state in ('light','heavy'):
    sys.argv += ['--grade='+str(1 if state=='light' else 2)]
    live=recipes/'outer_damage_render.py'
    code=live.read_text().split('\nfor catcher in env[',1)[0]
    assert "env['towers']()" in code
    captured={'__file__':str(live),'__name__':'gate_layer','capture_stock':original_stock}
    exec(compile(code.replace("env['towers']()",'capture_stock(env)'),str(live),'exec'),captured)
    env=captured['env']
else:
    env={'__file__':str(source),'__name__':'gate_layer'}
    exec(compile(source.read_text().rsplit('\nmaterials()\n',1)[0],str(source),'exec'),env)
    env['materials']()
    env['masonry']()
    original_stock(env)
    for fn in ('gates','guns','rocks','ivy'):
        env[fn]()

stage=env['stage']
scene=stage.scene
stock=env['_pair_stock']
assert stock
static=set(o for o in scene.objects if o.type=='MESH')-stock-set(stage.catchers)
banks=set()
if state in ('even','odd','all'):
    bank_source=recipes/'outer_breach_rubble.py'
    bank_code=bank_source.read_text().split("for s in plan['impact_sites']:",1)[1].split("\ns=env['stage']",1)[0]
    before=set(scene.objects)
    bank_plan=json.loads(Path(a.get('bank-plan',str(pilot/'crown_1.json'))).read_text())
    scope={'env':env,'plan':bank_plan,'M':env['M'],'b':env['builder'](seed=1023,bevel=.3),
           'random':random,'math':math}
    exec(compile("for s in plan['impact_sites']:"+bank_code,str(bank_source),'exec'),scope)
    banks=set(scene.objects)-before

blueprint=recipes.parent/'gate_pair_actors.py'
actor_code=blueprint.read_text().split('# One consistent strike',1)[1]
pose=SimpleNamespace(inked=stage.inked,soft=stage.soft,quiet=stage.quiet)
scope={**env, 'ctx':env,'stage':pose,'name':'crown','bpy':bpy,'bmesh':bmesh,'math':math,
       'random':random,'defaultdict':defaultdict,'Vector':Vector}
exec(compile('# One consistent strike'+actor_code,str(blueprint),'exec'),scope)
actors=[]
for owner in (key,key+' far'):
    i,t=next((i,t) for i,t in enumerate(env['PLAN']['towers']) if t['key']==owner)
    origin=env['BASE']+Vector((t['x'],-t['y'],0))
    pose.cell=lambda _slot, origin=origin: origin.copy()
    phase=[]
    for n in range(4):
        before=set(scene.objects)
        if n < 3:
            scope['tower'](i,t,n,0)
        else:
            b=env['builder'](t['x'],t['y'],seed=200+i,bevel=.35)
            env['broken'](b,t)
            env['done'](b)
        group=set(scene.objects)-before
        assert group,(owner,n)
        phase.append(group)
    actors.append(phase)

for o in stage.catchers:
    o.hide_render=True
stage.sheet.camera_and_light(scene,samples=samples)
scene.cycles.use_denoising=False
cam=scene.camera
rot=cam.rotation_euler.to_matrix()
ux,uy=(wx+1860)*d,(wy+680)*d
ix,iy=math.floor(ux),math.floor(uy)
cam.location += rot @ Vector(((ux-ix)/d,-(uy-iy)/d,0))
R,C=scene.render.resolution_x,scene.render.resolution_y
scene.render.use_border=True
scene.render.use_crop_to_border=True
scene.render.border_min_x=(ix+.0001)/R
scene.render.border_max_x=(ix+W+.0001)/R
scene.render.border_min_y=1-(iy+H-.0001)/C
scene.render.border_max_y=1-(iy-.0001)/C
scene.render.image_settings.file_format='PNG'
scene.render.image_settings.color_mode='RGBA'
frame=cam.data.view_frame(scene=scene)
l,r=min(x.x for x in frame),max(x.x for x in frame)
b,t=min(x.y for x in frame),max(x.y for x in frame)
ray_dir=rot @ Vector((0,0,-1))
mesh={o for o in scene.objects if o.type=='MESH'}
sub=((.25,.25),(.75,.25),(.25,.75),(.75,.75))

def prepare(visible):
    for o in mesh:
        hidden=o not in visible
        o.hide_render=hidden
        o.hide_viewport=hidden
        o.hide_set(hidden)
    bpy.context.view_layer.update()

def depth(visible):
    if not visible:
        return np.full((H,W,4),np.inf,np.float32)
    prepare(visible)
    dep=bpy.context.evaluated_depsgraph_get()
    out=np.full((H,W,4),np.inf,np.float32)
    qx={(x,u): l+(ix+x+u)*(r-l)/R for x in range(W) for u in (.25,.75)}
    qy={(y,v): t-(iy+y+v)*(t-b)/C for y in range(H) for v in (.25,.75)}
    for y in range(H):
        for x in range(W):
            for j,(u,v) in enumerate(sub):
                start=cam.location+rot @ Vector((qx[x,u],qy[y,v],0))
                hit,pos,*_=scene.ray_cast(dep,start,ray_dir,distance=8000.0)
                if hit:
                    out[y,x,j]=(pos-start).dot(ray_dir)
    return out

def picture(visible,path):
    prepare(visible)
    stage.sheet.render(scene,str(path))
    img=bpy.data.images.load(str(path),check_existing=False)
    assert tuple(img.size)==(W,H),(path,tuple(img.size),(W,H))
    bpy.data.images.remove(img)

def cut_mask():
    cut=np.zeros((H,W,4),dtype=bool)
    if state not in ('even','odd','all'):
        return cut
    assert 'carve' in a,'Astra final packed breach exclusion mask is required for zero states'
    image=bpy.data.images.load(a['carve'],check_existing=False)
    pw,ph=image.size
    assert (pw,ph)==(2560,1832),(pw,ph)
    buf=np.empty((ph,pw,4),dtype=np.float32)
    image.pixels.foreach_get(buf.reshape(-1))
    buf=buf[::-1,:,0]>.5
    for j,(u,v) in enumerate(sub):
        X,Y=np.meshgrid(wx+(np.arange(W)+u)/d,wy+(np.arange(H)+v)/d)
        for xx,yy,ww,hh,px,py in keeps:
            own=(X>=xx)&(X<xx+ww)&(Y>=yy)&(Y<yy+hh)
            cut[...,j][own]=buf[np.floor(py+(Y[own]-yy)*d).astype(int),np.floor(px+(X[own]-xx)*d).astype(int)]
    bpy.data.images.remove(image)
    return cut

wall_z=depth(static)
orig_z=depth(stock)
cut=cut_mask()
visible_old=np.isfinite(orig_z)&(orig_z<=wall_z+.05)
old=np.rint(255*visible_old.mean(axis=-1)).astype(np.uint8)
if banks:
    wall_z=np.where(cut,depth(banks),wall_z)
picture(static,output/f'wall_{state}.png')
if banks:
    picture(banks,output/f'bank_{state}.png')

cache=output/'actor_depth.npz'
if cache.exists():
    with np.load(cache) as f:
        z=f['z']
    assert z.shape==(2,4,H,W,4),z.shape
else:
    z=np.asarray([[depth(g) for g in phases] for phases in actors],np.float32)
    np.savez_compressed(cache,z=z)

mattes=[]
for ix_cell in range(16):
    near,far=divmod(ix_cell,4)
    actor_z=np.minimum(z[0,near],z[1,far])
    hit=np.isfinite(actor_z)
    behind=hit&(wall_z+.05<actor_z)
    mattes.append(np.rint(255*behind.sum(axis=-1)/np.maximum(1,hit.sum(axis=-1))).astype(np.uint8))
    path=output/f'actor_{ix_cell:02d}.png'
    if state=='intact' and not path.exists():
        picture(actors[0][near]|actors[1][far],path)
np.savez_compressed(output/f'mask_{state}.npz',hide=np.asarray(mattes),old=old,
                    cut=np.rint(255*cut.mean(axis=-1)).astype(np.uint8))
(output/'geometry.json').write_text(json.dumps({'world_rect':[wx,wy,ww,wh],'pixels':[W,H]})+'\n')
print('CROWN GATE LAYERS',key,state,W,H,flush=True)
