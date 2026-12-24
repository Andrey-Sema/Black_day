"""Correct Crown R2 west support depth bank contract without touching art.

The old R2 color RGB/alpha is authoritative and unchanged. Cutaway 255
here means the independent bank raycast resolves the true physical flank
and footing; 0 would allow the obsolete virgin wall to hide it. This does
not add a hole to the rendered wall or change a gameplay passage.
"""
import argparse,hashlib,json
from pathlib import Path
from PIL import Image
import numpy as np
from outer_damage_pack import xy_for_cell
import plan as P

OLD={'even':'65b2aa1737dc673a51159b171b9c2f9983b2198e39506b9546229c939f22b918',
     'odd':'5ee9d9cb4dea92513ae910d6919851ad32981b7dabab481a5808f322b9583d4a',
     'all':'0528ba56dfd6d39c0d303251de0557bc4ffe1ea43b7f4f391ac415dfd28601b2'}
EXACT={'even':(19943,'697ad7a6a2bb751a5cd2322d53d126c1ddebfd0cdf5c69223dd4fc8a9181e857'),
       'odd':(18478,'99b98e98c4db195fdd33d9c3ec2ccae8ebf30ec5c85c9969912cd5e3620ec66f'),
       'all':(38421,'99f4eff04fefc7b58a4861f20476fa8ec386c755eaea1db94881dce985d7119f')}
SUPPORT='d867dd64afc00419d29b8319ebe62b6b8572136d1e3ddb97f3891b1ef5db3a88'
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()

def main():
    a=argparse.ArgumentParser()
    for k in ('source','r2','support','out'):a.add_argument('--'+k,type=Path,required=True)
    f=a.parse_args();f.out.mkdir(parents=True,exist_ok=True)
    assert sha(f.support)==SUPPORT
    support=np.asarray(Image.open(f.support).convert('L'))>0
    assert support.shape==(1832,2560)
    row=json.loads((f.source/'keeps.json').read_text())['1']
    report={}
    for v,(count,expected) in EXACT.items():
        path=f.r2/f'cutaway_{v}.png';assert sha(path)==OLD[v]
        before=np.asarray(Image.open(path).convert('L'));after=before.copy()
        owned=np.zeros(support.shape,bool)
        for cell in row['cells']:
            X,Y,d=xy_for_cell(cell);sl=np.s_[d[1]:d[3],d[0]:d[2]]
            across=(X>=P.WEST+64)&(X<-32)&((Y<72)|(Y>=P.SPAN*.66-232))
            k=np.where(across,np.floor((X-P.WEST)/64),np.floor((Y+60)/(.66*64))).astype('int32')
            valid=(k>0)&(k<np.where(across,P.SIDE,P.FRONT)-1)
            owned[sl]=valid&((k%2==(v=='odd')) if v!='all' else True)
        active=support&owned;after[active]=255
        diff=before!=after
        assert int(diff.sum())==count and np.all(before[diff]==0)
        assert np.all(after[diff]==255) and not (diff&~active).any()
        dest=f.out/path.name;Image.fromarray(after).save(dest,compress_level=6)
        assert sha(dest)==expected,(v,sha(dest),expected)
        report[v]=dict(changed=count,sha256=expected,old_sha256=OLD[v],color_or_alpha_assets_changed=0)
    (f.out/'support-cut-proof.json').write_text(json.dumps(report,indent=2)+'\n')
    print(report)
if __name__=='__main__':main()
