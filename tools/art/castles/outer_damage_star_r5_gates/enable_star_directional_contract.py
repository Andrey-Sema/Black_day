"""Opt only the physically verified R5 Star gate set into adjacent-end art."""
import argparse
import json
import shutil
from pathlib import Path

p = argparse.ArgumentParser(description=__doc__)
for key in ('source', 'out', 'mixed-proof', 'split-proof'):
    p.add_argument('--' + key, type=Path, required=True)
a = p.parse_args()
assert a.source.resolve() != a.out.resolve()
mixed = json.loads(a.mixed_proof.read_text())
split = json.loads(a.split_proof.read_text())
assert mixed['unsupported_row_pixels'] == 0 and mixed['actual_bank_rays_used']
assert mixed['selected_physical_source'] == 'all' and mixed['physical_bank_pixels'] == 4
assert split['cases'] == 120 and split['physically_supported_losses'] == 0
assert split['unchanged_isolated_or_upper']
stem = 'castle_2_gate_pairs'
doc = json.loads((a.source / (stem + '.json')).read_text())
assert doc['density'] == 1.5 and doc['layered'] == 1
assert tuple(doc['gates']) == ('front9', 'front16', 'rear9', 'rear16')
assert all(len(g['cells']) == 16 for g in doc['gates'].values())
doc['zero_end_contract'] = 'previous_tall_next_low'
a.out.mkdir(parents=True, exist_ok=True)
for ext in ('.png', '_underlay.png'):
    shutil.copyfile(a.source / (stem + ext), a.out / (stem + ext))
(a.out / (stem + '.json')).write_text(json.dumps(doc, indent=2)+'\n')
