"""Bake all selected gate pairs from one physical castle scene for one wall source."""
import hashlib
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


a = dict(w[2:].split("=", 1) for w in sys.argv if w.startswith("--") and "=" in w)
repo, pilot = (Path(a[k]).resolve() for k in ("repo", "pilot"))
recipes = Path(a.get("recipes", str(Path(__file__).parent))).resolve()
castle_id = int(a.get("castle", "1"))
state = a["state"]
ALL_GATES = ("front9", "front16", "rear9", "rear16")
names = tuple(a.get("gates", ",".join(ALL_GATES)).split(","))
assert names and len(set(names)) == len(names) and set(names) <= set(ALL_GATES)
assert state in ("intact", "light", "heavy", "even", "odd", "all")
output_parent = Path(a["out"])
output_parent.mkdir(parents=True, exist_ok=True)
source = repo / "tools/art/castles/bake.py"
index = json.loads((repo/"assets/art/fortress/keeps/keeps.json").read_text())
row = index[str(castle_id)]
name, keeps, d = row["name"], row["cells"], index["density"]
assert name == ("crown", "star", "wards", "river", "forge", "bridge", "bells")[castle_id - 1]
assert d == 1.5
ATLAS_SIZE = (2560, (1832, 1824, 1852, 1692, 1628, 1792, 1856)[castle_id - 1])
RUBBLE_SAMPLES = 10
samples = int(a.get("samples", "6"))
OWNER_NAMES = tuple(k for g in ALL_GATES for k in (g, g + " far"))
blueprint = recipes / "gate_pair_actors.py"
ruin_source = recipes / "gate_pair_ruin.py"
source_root = repo / "tools/art"


def gate_rect(plan, key):
    near, far = [next(t for t in plan["towers"] if t["key"] == k)
                 for k in (key, key + " far")]
    radius = max(near["r"], far["r"])
    width = round(radius + 17) * 2
    rise = far["r"] * (1.3 if far["shape"] == "round"
                       else {"pyramid": .95, "spire": 2.3, "cone": 1.15}.get(far["top"], .90))
    x = math.floor(near["x"] - width / 2)
    y = math.floor(far["y"] * .66 - (far["h"] + rise + 27) * .75 - radius * .14 - 8)
    y -= y % 2
    bottom = math.ceil(near["y"] * .66 + (radius + 5.5) * .66 + 8)
    height = 2 * math.ceil((bottom - y) / 2)
    right = max(cx + cw for cx, cy, cw, ch, ax, ay in keeps)
    wpx = math.floor(min(width, right - x) * d + 1e-6)
    hpx = round(height * d)
    assert wpx > 0 and hpx > 0
    return x, y, wpx / d, hpx / d, wpx, hpx


def original_stock(env):
    scene = env["stage"].scene
    positions = {t["key"]: Vector((t["x"], -t["y"], 0))
                 for t in env["PLAN"]["towers"] if t["key"] in OWNER_NAMES}
    assert set(positions) == set(OWNER_NAMES)
    assert len({tuple(p) for p in positions.values()}) == 8
    stock = {key: set() for key in positions}
    old = env["done"]
    def done(b):
        local = b.offset - env["BASE"]
        owner = next((key for key, p in positions.items() if (local - p).length < .01), None)
        if owner is None:
            return old(b)
        before = set(scene.objects)
        result = old(b)
        stock[owner].update(set(scene.objects) - before)
        return result
    env["done"] = done
    try:
        env["towers"]()
    finally:
        env["done"] = old
    assert all(stock.values()), "all eight gate tower groups must be captured"
    env["FACES"][:] = [f for f in env["FACES"] if not (
        f[1] is None and any(abs(p.x - f[0][0]) < .01 and abs(p.y - f[0][1]) < .01
                             for p in positions.values()))]
    env["_pair_stock"] = stock


def actor_signature(plan, rect):
    h = hashlib.sha256(json.dumps([castle_id, plan["look"], plan["towers"], rect, d],
                                   sort_keys=True).encode())
    inputs = [Path(__file__), source, blueprint, ruin_source, source_root/"bake_castle.py",
              source_root/"env_kit.py"] + sorted((source_root/"bd").glob("*.py"))
    for path in inputs:
        h.update(path.read_bytes())
    return h.hexdigest()


sys.path.insert(0, str(recipes))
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
stock_by_owner=env['_pair_stock']
original_meshes={o for o in scene.objects if o.type=='MESH'}-set(stage.catchers)
banks=set()
if state in ('even','odd','all'):
    bank_source=recipes/'outer_breach_rubble.py'
    bank_code=bank_source.read_text().split("for s in plan['impact_sites']:",1)[1].split("\ns=env['stage']",1)[0]
    before=set(scene.objects)
    bank_plan=json.loads(Path(a.get('bank-plan',str(pilot/f'{name}_2.json'))).read_text())
    scope={'env':env,'plan':bank_plan,'M':env['M'],'b':env['builder'](seed=1023,bevel=.3),
           'random':random,'math':math,'prof':bank_plan.get('debris_profile',{}),
           'passages':{(v['side'],v['k']):v for v in bank_plan.get('passages',[])}}
    exec(compile("for s in plan['impact_sites']:"+bank_code,str(bank_source),'exec'),scope)
    banks=set(scene.objects)-before

actor_code = blueprint.read_text()
pose = SimpleNamespace(inked=stage.inked, soft=stage.soft, quiet=stage.quiet)
scope = {**env, "ctx": env, "stage": pose, "name": name, "bpy": bpy, "bmesh": bmesh,
         "math": math, "random": random, "defaultdict": defaultdict, "Vector": Vector}
exec(compile(actor_code, str(blueprint), "exec"), scope)
ruin_scope = {"D": env["D"]}
exec(compile(ruin_source.read_text(), str(ruin_source), "exec"), ruin_scope)


def make_actor_groups(key):
    actors = []
    for owner in (key, key + " far"):
        i, t = next((i, t) for i, t in enumerate(env["PLAN"]["towers"]) if t["key"] == owner)
        origin = env["BASE"] + Vector((t["x"], -t["y"], 0))
        pose.cell = lambda _slot, origin=origin: origin.copy()
        phase = []
        for n in range(4):
            before = set(scene.objects)
            if n < 3:
                scope["tower"](i, t, n, 0)
            else:
                b = env["builder"](t["x"], t["y"], seed=200+i, bevel=.35)
                if name == "crown":
                    env["broken"](b, t)
                else:
                    ruin_scope["ruin"](b, t, name, env["M"], env["B"])
                env["done"](b)
            group = set(scene.objects) - before
            assert group, (owner, n)
            phase.append(group)
        actors.append(phase)
    return actors


for o in stage.catchers:
    o.hide_render = True
stage.sheet.camera_and_light(scene, samples=samples)
scene.cycles.use_denoising = False
cam = scene.camera
rot = cam.rotation_euler.to_matrix()
camera_origin = cam.location.copy()


def bake_gate(key):
    wx, wy, ww, wh, W, H = gate_rect(env["PLAN"], key)
    output = output_parent / key
    output.mkdir(parents=True, exist_ok=True)
    stock = stock_by_owner[key] | stock_by_owner[key + " far"]
    static = original_meshes - stock
    signature = actor_signature(env["PLAN"], [wx, wy, ww, wh, W, H])
    cache = output / "actor_depth.npz"
    z = None
    if cache.exists():
        with np.load(cache, allow_pickle=False) as f:
            if ("signature" in f and f["signature"].item() == signature
                    and f["z"].shape == (2,4,H,W,4)):
                z = f["z"]
    if z is None and state != "intact":
        raise RuntimeError(f"{key}: missing/outdated actor depth. Bake intact first.")
    if z is None:
        for path in output.glob("actor_*.png"):
            path.unlink()
    needs_color = state == "intact" and any(
        not (output / f"actor_{i:02d}.png").exists() for i in range(16))
    actors = make_actor_groups(key) if z is None or needs_color else []
    created = set(o for roles in actors for group in roles for o in group)
    try:
        ux,uy=(wx+1860)*d,(wy+680)*d
        ix,iy=math.floor(ux),math.floor(uy)
        cam.location = camera_origin + rot @ Vector(((ux-ix)/d,-(uy-iy)/d,0))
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
            assert (pw,ph)==ATLAS_SIZE,(pw,ph,ATLAS_SIZE)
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
            old_samples=scene.cycles.samples
            scene.cycles.samples=RUBBLE_SAMPLES
            try:
                picture(banks,output/f'bank_{state}.png')
            finally:
                scene.cycles.samples=old_samples

        if z is None:
            z=np.asarray([[depth(g) for g in phases] for phases in actors],np.float32)
            np.savez_compressed(cache,z=z,signature=np.asarray(signature))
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
                            cut=np.rint(255*cut.mean(axis=-1)).astype(np.uint8),
                            signature=np.asarray(signature))
        (output/'geometry.json').write_text(json.dumps({'world_rect':[wx,wy,ww,wh],'pixels':[W,H]})+'\n')
        print('GATE LAYERS',castle_id,name,key,state,W,H,flush=True)

    finally:
        cam.location = camera_origin
        for o in created:
            data = o.data if o.type == "MESH" else None
            bpy.data.objects.remove(o, do_unlink=True)
            if data is not None and not data.users:
                bpy.data.meshes.remove(data)


for key in names:
    bake_gate(key)
