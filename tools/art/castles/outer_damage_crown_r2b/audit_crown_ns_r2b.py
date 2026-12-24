"""Exact delta QA, retaining original Crown R2 tests without relaxation."""
import argparse,hashlib,json
from pathlib import Path
from PIL import Image
import numpy as np
from outer_damage_pack import FULL,packed
from pack_crown_ns_r2b import ownership

def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def img(p,mode='RGBA'):return np.asarray(Image.open(p).convert(mode))
def main():
    a=argparse.ArgumentParser()
    for n in ('source','r2','final','gate-owner','corner','gate-meta','support-cut',
              'r2-qa','r2b-qa','output'):
        a.add_argument('--'+n,type=Path,required=True)
    a.add_argument('--first-candidate',type=Path)
    f=a.parse_args();row=json.loads((f.source/'keeps.json').read_text())['1'];row['size']=(2560,1832)
    gate=img(f.gate_owner,'L')>0
    c=Image.open(f.corner).convert('L')
    corner=np.asarray(packed(c,row) if c.size==FULL else c)>0
    own=ownership(row,gate.shape,json.loads(f.gate_meta.read_text()))
    locked=gate|corner|own['pairs']|own['seam']
    assert sha(f.r2/'castle_1_light.png')==sha(f.final/'castle_1_light.png')
    report=dict(unchanged_light_sha256=sha(f.final/'castle_1_light.png'),
       dimensions=[2560,1832],heavy={},zero={},scope='actual physical N/S texture delta, not in-engine pixels')
    for name,key in (('castle_1_heavy.png','heavy'),('1_even.webp','even'),('1_odd.webp','odd'),('1_all.webp','all')):
        old,new=img(f.r2/name),img(f.final/name)
        assert old.shape==new.shape==(1832,2560,4)
        changed=np.any(old!=new,axis=2)
        assert np.array_equal(old[...,3],new[...,3])
        assert not (changed&locked).any()
        assert not (changed&~(own['north']|own['south'])).any()
        if key=='heavy':mask=img(f.final/'crown_ns_heavy_patch_native_L8.png','L')
        else:
            mask=img(f.final/f'crown_ns_zero_{key}_patch_native_L8.png','L')
            assert sha(f.final/f'cutaway_{key}.png')==sha(f.support_cut/f'cutaway_{key}.png')
            parity=np.ones_like(gate) if key=='all' else own['place']%2==(key=='odd')
            assert not (changed&~parity).any()
        assert not (changed&(mask==0)).any()
        rowreport=dict(changed_pixels=int(changed.sum()),N=int((changed&own['north']).sum()),S=int((changed&own['south']).sum()),
           exact_alpha=True,E_W_gate_corner_seam_changed=0,sha256=sha(f.final/name))
        if f.first_candidate:
            previous=img(f.first_candidate/name)
            assert np.array_equal(previous[own['south']],new[own['south']])
            assert not np.any(np.any(previous!=new,axis=2)&~own['north'])
            rowreport['north_only_refinement_other_bytes_unchanged']=True
        if key=='heavy':report['heavy']=rowreport
        else:report['zero'][key]=rowreport
    A=json.loads(f.r2_qa.read_text());B=json.loads(f.r2b_qa.read_text())
    for k in ('opened_silhouette_pixels','breach_visible_bands','passage_clear_fraction',
              'bit_identical_seam_samples_per_live_stage','sampled_module_owners','preserved_gate_owner_pixels'):
        assert A[k]==B[k],k
    report.update(previous_R2_96_EW_checks_unchanged=True,nested_live_silhouette_unchanged=True,
                  exact_seam_samples=A['bit_identical_seam_samples_per_live_stage'],true_actor_owned=A['preserved_gate_owner_pixels'])
    f.output.write_text(json.dumps(report,indent=2)+'\n')
    print(json.dumps(report,indent=2))
if __name__=='__main__':main()
