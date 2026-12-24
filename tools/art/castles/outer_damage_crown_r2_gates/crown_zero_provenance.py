"""Record actual Crown original static/stock and new grounded-bank ray provenance."""
import argparse,hashlib,json
from pathlib import Path
import numpy as np

p=argparse.ArgumentParser()
for key in ('repo','raw','prior','legacy','plans','bank-plan','bank-helper','footing-helper','pins','out'):
    p.add_argument('--'+key,type=Path,required=True)
a=p.parse_args();sha=lambda p:hashlib.sha256(p.read_bytes()).hexdigest()
array_sha=lambda ar:hashlib.sha256(np.ascontiguousarray(ar).tobytes()).hexdigest()
sources=[a.repo/'tools/art/castles/bake.py',a.repo/'tools/art/bake_castle.py',a.repo/'tools/art/env_kit.py',
         a.repo/'assets/art/fortress/keeps/keeps.json',*sorted((a.repo/'tools/art/bd').glob('*.py'))]
source_hashes={str(q.relative_to(a.repo)):sha(q) for q in sources}
source_hashes['legacy/bake_gate_pair_layers_all.py']=sha(a.legacy/'bake_gate_pair_layers_all.py')
source_hashes['legacy/outer_breach_rubble.py']=sha(a.legacy/'outer_damage_crown/outer_breach_rubble.py')
summary={'castle':1,'static_sources':source_hashes,'canonical_plan_sha256':{
    s:sha(a.plans/f'crown_{s}.json') for s in ('even','odd','all')},
    'canonical_lowbank_plan_sha256':sha(a.bank_plan),'new_bank_helper_sha256':sha(a.bank_helper),
    'new_footing_helper_sha256':sha(a.footing_helper),'source_pin_manifest_sha256':sha(a.pins),'pairs':{}}
for gate in ('front9','front16','rear9','rear16'):
    r=a.raw/gate;prior=a.prior/gate
    row={'geometry':json.loads((r/'geometry.json').read_text()),
         'actor_depth_sha256':sha(r/'actor_depth.npz'),'zero':{}}
    assert row['actor_depth_sha256']==sha(prior/'actor_depth.npz')
    for state in ('even','odd','all'):
        f=r/f'physical_zero_rays_{state}.npz'
        with np.load(f,allow_pickle=False) as z:
            rays={name:array_sha(z[name]) for name in ('static_depth','stock_depth','bank_depth','cut_subrays')}
        with np.load(r/f'mask_{state}.npz',allow_pickle=False) as z,np.load(prior/f'mask_{state}.npz',allow_pickle=False) as old:
            diff={key:int(np.count_nonzero(z[key]!=old[key])) for key in ('hide','old','cut')}
        if gate.startswith('front'):
            assert diff['cut']==0,(gate,state,'corrected W support modified E/W cut outside West')
        row['zero'][state]={'physical_ray_cache_sha256':sha(f),'actual_array_sha256':rays,
                           'original_aggregate_mask_delta_texels':diff,
                           'original_wall_color_same':sha(r/f'wall_{state}.png')==sha(prior/f'wall_{state}.png'),
                           'original_bank_color_same':sha(r/f'bank_{state}.png')==sha(prior/f'bank_{state}.png')}
    summary['pairs'][gate]=row
a.out.write_text(json.dumps(summary,indent=2)+'\n')
print('Crown physical ray provenance recorded for all 12 zero sources; actual prior aggregate deltas recorded, no missing arrays reconstructed.')
