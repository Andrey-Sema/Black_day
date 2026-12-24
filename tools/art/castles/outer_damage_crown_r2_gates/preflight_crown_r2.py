"""Strict Crown R2 source/depth/old-cache preflight, no mutable R1 export assumption."""
import argparse,hashlib,json
from pathlib import Path
p=argparse.ArgumentParser()
for k in ('repo','legacy','r1','r1-gates','r2','r2-render','bank-helper','footing-helper','owner','r2b','support','recipe-dir'):
    p.add_argument('--'+k,type=Path,required=True)
a=p.parse_args();R=a.recipe_dir
proof=json.loads((R/'crown_gate_dependency_pins.json').read_text())
actor=json.loads((R/'crown_actor_cache_origin.json').read_text())
east=json.loads((R/'east_zero_cache_proof.json').read_text())
def check(p,s):
    actual=hashlib.sha256(p.read_bytes()).hexdigest();assert actual==s,(str(p),actual,s)
for name,s in proof['r1_gate_assets'].items():check(a.r1_gates/name,s)
for name,s in proof['r1_plans'].items():check(a.r1/name,s)
check(a.r1/'crown_2.json',proof['canonical_old_bank_plan'])
for name,s in proof['r2_plans'].items():check(a.r2/name,s)
for path,key in ((a.r2_render,'r2_renderer_sha256'),(a.bank_helper,'r2b_bank_sha256'),(a.footing_helper,'r2_footing_sha256'),(a.owner,'owner_sha256'),(a.support,'r2_support_l8_sha256'),(a.legacy/'bake_gate_pair_layers_all.py','legacy_generalized_sha256')):
    check(path,proof[key])
for path,s in actor['original_physical_inputs'].items():
    kind,name=path.split('/',1);check((a.repo if kind=='repo' else a.legacy)/name,s)
for g,fs in actor['actor_inputs'].items():
    for name,s in fs.items():check(a.r1/'raw'/g/name,s)
for g,fs in proof['r1_intact_cache'].items():
    for name,s in fs.items():check(a.r1/'raw'/g/name,s)
for case,entry in east.items():
    g,state=case.split(':')
    for name,s in entry['prior_physical_cache'].items():check(a.r1/'raw'/g/name,s)
for name,s in json.loads((R/'final_crown_wall_inputs.json').read_text()).items():check(a.r2b/name,s)
print('Exact immutable Crown R1 gate assets/raw, original canonical source, R2 plans and final wall/bank input SHA preflight passed.')
