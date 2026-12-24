"""Restore the measured real AA bank pixels at Star's adjacent-west seam.

The all-ruin reference retained four fully opaque pixels from the old
gate-owned texture at the exact previously observed rear16/k14 boundary.
Their selected rays cannot hit that wall, but Cycles still sees its grounded
bank at subpixel coverage. Do not erase the AA or broad-fringe any other
source: retain the exact rendered bank RGBA, limited to the documented seam.
"""
import argparse
import ast
import hashlib
import json
import shutil
from pathlib import Path

import numpy as np
from PIL import Image

p = argparse.ArgumentParser(description=__doc__)
for name in ('source', 'out', 'raw', 'repo', 'packer', 'pilot', 'owner', 'support', 'garden-dir', 'proof'):
    p.add_argument('--' + name, type=Path, required=True)
a = p.parse_args()
stem = 'castle_2_gate_pairs'
assert a.source.resolve() != a.out.resolve(), 'preserve the unmodified audit source'
a.out.mkdir(parents=True, exist_ok=True)
meta = json.loads((a.source / (stem + '.json')).read_text())
g = meta['gates']['rear16']
geo = g['world_rect']
assert geo == [-1635, 508, 94.0, 254.0]
x, y, w, h = g['wall_cells']['all']
assert (w, h) == (141, 381)

idx = json.loads((a.repo / 'assets/art/fortress/keeps/keeps.json').read_text())
fn = next(n for n in ast.parse(a.packer.read_text()).body if isinstance(n, ast.FunctionDef) and n.name == 'patch')
scope = {'np': np, 'cells': idx['2']['cells'], 'd': idx['density']}
exec(compile(ast.Module([fn], []), str(a.packer), 'exec'), scope)
project = scope['patch']


def rgba(path):
    return np.asarray(Image.open(path).convert('RGBA')).copy()


def plane(path):
    L = np.asarray(Image.open(path).convert('L'))
    q = np.zeros((*L.shape, 4), np.uint8)
    q[..., 3] = L
    return project(q, geo, (w, h))[..., 3]


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


source_path = a.source / (stem + '_underlay.png')
before = rgba(source_path)
after = before.copy()
plate = after[y:y+h, x:x+w]
original = before[y:y+h, x:x+w]
ref = project(rgba(a.pilot / 'export/2_all.webp'), geo, (w, h))
bank = rgba(a.raw / 'rear16/bank_all.png')
owner = plane(a.owner)
support = plane(a.support)
garden = plane(a.garden_dir / 'west_garden_rim_all_native_L8.png')
with np.load(a.raw / 'rear16/mask_all.npz', allow_pickle=False) as f:
    cut, stock, hide = f['cut'], f['old'], f['hide']
with np.load(a.raw / 'rear16/physical_zero_rays_all.npz', allow_pickle=False) as f:
    selected = np.where(f['cut_subrays'], f['bank_depth'], f['static_depth'])
    ray_hits = np.isfinite(selected).any(axis=-1)
    all_cut = f['cut_subrays'].all(axis=-1)

# This exact projected row terminates the first ruined k14, before the
# neighbour k15. Restrict the physical replacement to the observed artifact.
assert int((geo[1] + (97+.5)/1.5 + 60)//(.66*64)) == 14
seam = np.zeros((h, w), bool)
seam[97, 120:141] = True
eligible = (seam & all_cut & (cut == 255) & ~ray_hits & (stock == 0) &
            (owner == 255) & (support == 0) & (garden == 0) &
            (ref[..., 3] >= 112) & (original[..., 3] >= 112) &
            (bank[..., 3] > 2) & (bank[..., 3] < 96))
points = np.argwhere(eligible)
assert points.tolist() == [[97, 124], [97, 125], [97, 126], [97, 127]], points.tolist()
assert np.array_equal(original[eligible], ref[eligible]), 'not the inherited opaque reference'
# Ensure this is also independent of all actual actors (not only cell 10).
actors = rgba(a.source / (stem + '.png'))
for i, (ax, ay, aw, ah) in enumerate(g['cells']):
    actual_actor_alpha = (actors[ay:ay+ah, ax:ax+aw, 3].astype(np.int64) * (255-hide[i]) + 127)//255
    assert not np.any(actual_actor_alpha[eligible]), (i, 'visible actor would be affected')

plate[eligible] = bank[eligible]
changed = np.any(before != after, axis=-1)
expected = np.zeros_like(changed)
expected[y:y+h, x:x+w] = eligible
assert np.array_equal(changed, expected), 'unrelated source changed'
assert np.all(plate[..., 3][eligible] > 0), 'real AA must be kept'
assert np.all(plate[..., 3][eligible] < original[..., 3][eligible])

for ext in ('.png', '.json'):
    shutil.copyfile(a.source / (stem + ext), a.out / (stem + ext))
    assert sha(a.source / (stem + ext)) == sha(a.out / (stem + ext))
dest_path = a.out / (stem + '_underlay.png')
Image.fromarray(after).save(dest_path, optimize=True)
assert np.array_equal(rgba(dest_path), after)
proof = {
    'scope': 'R5 Star rear16 all-ruin boundary k14; actual Cycles bank AA replacement, not alpha erasure',
    'before_sha256': sha(source_path), 'after_sha256': sha(dest_path),
    'source_raw_bank_sha256': sha(a.raw / 'rear16/bank_all.png'),
    'source_physical_ray_sha256': sha(a.raw / 'rear16/physical_zero_rays_all.npz'),
    'candidate_texels': [{'local_xy': [int(px), int(py)], 'old_rgba': original[py,px].tolist(),
                          'actual_bank_rgba': bank[py,px].tolist()}
                         for py,px in points],
    'all_four_cut_subrays': True, 'actual_selected_ray_hits': 0,
    'native_stock_owner_values': owner[eligible].tolist(), 'grounded_support_alpha': support[eligible].tolist(),
    'garden_alpha': garden[eligible].tolist(), 'visible_actor_slots_affected': 0,
    'exact_all_other_rgba_unchanged': True,
    'fully_erased_texels': 0,
}
a.proof.write_text(json.dumps(proof, indent=2)+'\n')
print(a.proof.read_text())
