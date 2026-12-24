"""Independent metadata, occupancy, transparency and cache audit of Crown R2 gate layers."""
import argparse
import ast
import base64
import hashlib
import json
from pathlib import Path
import zlib

import numpy as np
from PIL import Image

GATES = ('front9', 'front16', 'rear9', 'rear16')
STATES = ('intact', 'light', 'heavy', 'even', 'odd', 'all')
SIZE = (2560, 1832)
DENSITY = 1.5

p = argparse.ArgumentParser(description=__doc__)
for name in ('repo', 'pilot', 'raw', 'packed', 'packer', 'out'):
    p.add_argument('--' + name, type=Path, required=True)
p.add_argument('--actor-proof',type=Path,required=True)
a = p.parse_args()
proof=json.loads(a.actor_proof.read_text())
base = a.repo / 'assets/art/fortress/keeps'
cells = json.loads((base / 'keeps.json').read_text())['1']['cells']
patch_fn = next(n for n in ast.parse(a.packer.read_text()).body if isinstance(n, ast.FunctionDef) and n.name == 'patch')
context = {'np': np, 'cells': cells, 'd': DENSITY}
exec(compile(ast.Module([patch_fn], []), str(a.packer), 'exec'), context)
crop_source = context['patch']

def rgba(path):
    with Image.open(path) as im:
        return np.asarray(im.convert('RGBA')).copy()

def intersect(a, b):
    return a[0] < b[0]+b[2] and b[0] < a[0]+a[2] and a[1] < b[1]+b[3] and b[1] < a[1]+a[3]

def assert_disjoint(rects, dimensions):
    sw, sh = dimensions
    for i, rect in enumerate(rects):
        x, y, w, h = rect
        assert all(type(v) is int for v in rect) and w > 0 and h > 0
        assert x >= 0 and y >= 0 and x+w <= sw and y+h <= sh
        assert not any(intersect(rect, old) for old in rects[:i]), rect

def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()

stem = 'castle_1_gate_pairs'
files = [a.packed/(stem+x) for x in ('.png', '_underlay.png', '.json')]
metadata = json.loads(files[2].read_text())
assert metadata['layered'] == 1 and metadata['density'] == DENSITY
rows = metadata['gates']
assert tuple(rows) == GATES
actors, walls = rgba(files[0]), rgba(files[1])
assert_disjoint([r for row in rows.values() for r in row['cells']], actors.shape[1::-1])
assert_disjoint([r for row in rows.values() for r in row['wall_cells'].values()], walls.shape[1::-1])
world = [r['world_rect'] for r in rows.values()]
assert not any(intersect(one, two) for i, one in enumerate(world) for two in world[:i])
x0 = min(c[0] for c in cells)
y0 = min(c[1] for c in cells)
x1 = max(c[0]+c[2] for c in cells)
y1 = max(c[1]+c[3] for c in cells)
sources = {}
for state in STATES:
    path = base/'1_intact.webp' if state == 'intact' else a.pilot/'export'/(
        f'castle_1_{state}.png' if state in ('light', 'heavy') else f'1_{state}.webp')
    im = rgba(path)
    assert im.shape[1::-1] == SIZE, (state, im.shape)
    sources[state] = im

report = {}
clear = zero_visibility = gpu_cells_bytes = 0
for gate, row in rows.items():
    x, y, w, h = row['world_rect']
    assert x0 <= x and y0 <= y and x+w <= x1 and y+h <= y1
    W, H = int(round(w*DENSITY)), int(round(h*DENSITY))
    assert (W,H) == ((132 if gate.startswith('front') else 141),390)
    assert len(row['cells']) == 16 and set(row['wall_cells']) == set(STATES)
    active = []
    for idx, (u,v,cw,ch) in enumerate(row['cells']):
        assert (cw,ch)==(W,H)
        packed = actors[v:v+H,u:u+W]
        raw = rgba(a.raw/gate/f'actor_{idx:02d}.png')
        assert np.array_equal(packed,raw) and packed[...,3].any(), (gate,idx)
        assert digest(a.raw/gate/f'actor_{idx:02d}.png')==proof['actor_inputs'][gate][f'actor_{idx:02d}.png']
        active.append(hashlib.sha256(packed.tobytes()).hexdigest())
    assert len(set(active))==16, (gate,'states collapsed')
    stat = {}
    with np.load(a.raw/gate/'actor_depth.npz',allow_pickle=False) as f:
        actor_z = f['z']
        signature = hashlib.sha256((a.raw/gate/'actor_depth.npz').read_bytes()).hexdigest()
    assert signature==proof['actor_inputs'][gate]['actor_depth.npz']
    assert actor_z.shape==(2,4,H,W,4)
    assert np.all(np.isfinite(actor_z).any(axis=(2,3,4)))
    for state in STATES:
        u,v,cw,ch = row['wall_cells'][state]
        assert (cw,ch)==(W,H)
        underlay = walls[v:v+H,u:u+W]
        ref = crop_source(sources[state],row['world_rect'],(W,H))
        cleared = (ref[...,3]==0)
        assert np.array_equal(underlay[cleared],ref[cleared]), (gate,state,'transparent source restored')
        clear += int(cleared.sum())
        decoded = np.frombuffer(zlib.decompress(base64.b64decode(row['visibility'][state])),np.uint8).reshape(16,H,W)
        with np.load(a.raw/gate/f'mask_{state}.npz',allow_pickle=False) as f:
            assert np.array_equal(decoded,f['hide'])
            assert f['old'].any()
            cut = int(np.count_nonzero(f['cut']))
        hidden = int(np.count_nonzero(decoded))
        assert hidden or (state in ('even','odd','all') and cut > 0), (gate,state)
        zero_visibility += int(hidden == 0)
        stat[state] = {'depth_occluded_cells':hidden,'physical_cut_cells':cut}
        gpu_cells_bytes += 4*W*H
    report[gate] = {'world_rect':row['world_rect'],'cell_size':[W,H],'unique_actor_states':16,
                    'cache_signature':signature,'walls':stat}
estimate = 2*SIZE[0]*SIZE[1]*4+gpu_cells_bytes
doc = {'scope':'actual Blender source + offline atlas/alpha audit; not in-engine frame',
       'castle':1,'gates':report, 'atlas_bbox': [x0,y0,x1,y1], 'packed_rgba_sources_mib': (actors.nbytes+walls.nbytes)/2**20,
       'retained_transparent_source_pixels':clear, 'valid_zero_visibility_sources':zero_visibility,
       'gpu_composed_pairs_upper_mib':gpu_cells_bytes/2**20,'gpu_total_new_upper_mib':estimate/2**20,
       'sha256':{f.name:digest(f) for f in files}}
a.out.write_text(json.dumps(doc,indent=2)+'\n')
print(json.dumps({k:v for k,v in doc.items() if k!='gates'}, indent=2))
