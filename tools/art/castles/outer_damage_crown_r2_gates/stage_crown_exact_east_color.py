"""Stage previously accepted East physical RGB only on exact proven equivalence.

The new per-ray files and physical alpha are untouched in their own raw folder.
The pack-input directory is merely links to the verified sources; no old
depth is reconstructed and no West source is substituted.
"""
import argparse
import hashlib
import json
from pathlib import Path

import numpy as np
from PIL import Image

p=argparse.ArgumentParser(description=__doc__)
for k in ('raw','prior','prior-proof','cut-scope','actual-zero-proof','out','report'):
    p.add_argument('--'+k,type=Path,required=True)
a=p.parse_args();a.out.mkdir(parents=True,exist_ok=True)
sha=lambda p:hashlib.sha256(p.read_bytes()).hexdigest()
old_proof=json.loads(a.prior_proof.read_text())
cuts=json.loads(a.cut_scope.read_text())
rays=json.loads(a.actual_zero_proof.read_text())
chosen={};report={}


def rgba(path):
    return np.asarray(Image.open(path).convert('RGBA')).astype(np.int16)


for gate in ('front9','front16','rear9','rear16'):
    old_root=a.prior/gate;new_root=a.raw/gate
    for state in ('even','odd','all'):
        case=gate+':'+state
        if not gate.startswith('front'):
            report[case]={'decision':'new actual physical colour; western bank changed'}
            continue
        old=old_proof[case];proof=cuts[case];actual=rays[case]
        assert old['canonical_zero_geometry_unchanged'] and old['identical_cut']
        assert actual['exact'] and actual['authoritative_native_cut_exact']
        assert actual['four_subray_samples']==old['four_exact_subrays']==proof['total']
        assert proof['total_new_vs_R1']==0
        for name,digest in old['prior_physical_cache'].items():
            assert sha(old_root/name)==digest,(case,name,'accepted prior source changed')
        assert sha(new_root/'actor_depth.npz')==sha(old_root/'actor_depth.npz')
        assert json.loads((new_root/'geometry.json').read_text())==json.loads((old_root/'geometry.json').read_text())
        with np.load(new_root/f'mask_{state}.npz',allow_pickle=False) as new,np.load(old_root/f'mask_{state}.npz',allow_pickle=False) as prev:
            mask_delta={key:int(np.count_nonzero(new[key]!=prev[key])) for key in ('hide','old','cut')}
        differences={}
        for kind in ('wall','bank'):
            name=f'{kind}_{state}.png';x=rgba(old_root/name);y=rgba(new_root/name)
            assert x.shape==y.shape
            alpha_delta=np.abs(x[...,3]-y[...,3])
            opaque=(x[...,3]>=128)&(y[...,3]>=128)
            differences[name]={'alpha_difference_texels':int(np.count_nonzero(alpha_delta)),
              'max_alpha_difference':int(alpha_delta.max()),'rgb_difference_texels':int(np.count_nonzero(np.any(x[...,:3]!=y[...,:3],axis=-1))),
              'mean_opaque_rgb_difference':float(np.abs(x[...,:3]-y[...,:3])[opaque].mean()) if opaque.any() else 0.,
              'prior_sha256':sha(old_root/name),'new_actual_sha256':sha(new_root/name)}
        equal=not any(mask_delta.values()) and all(not q['alpha_difference_texels'] for q in differences.values())
        if equal:
            for name in differences:chosen[gate,name]=old_root/name
        report[case]={'decision':'accepted original physical RGB retained' if equal else 'new actual physical colour retained: no exact source substitution',
                      'canonical_geometry_unchanged':True,'native_cut_subrays_exact':True,
                      'actual_mask_difference_texels':mask_delta,'physical_colour_difference':differences}

for gate in ('front9','front16','rear9','rear16'):
    q=a.out/gate;q.mkdir(exist_ok=True)
    for f in (a.raw/gate).iterdir():
        if not f.is_file():continue
        dst=q/f.name
        source=chosen.get((gate,f.name),f).resolve()
        if dst.is_symlink():
            assert dst.resolve()==source,(gate,f.name,'existing staged source differs')
        else:
            assert not dst.exists(),dst
            dst.symlink_to(source)
        assert sha(dst)==sha(source)

a.report.write_text(json.dumps({'scope':'explicit colour-only source selection; all actual depth/masks retained',
    'accepted_prior_colour_files':len(chosen),'pairs':report},indent=2)+'\n')
print('Crown prior physical East colour files retained by exact geometry/mask/alpha proof:',len(chosen),'/12')
