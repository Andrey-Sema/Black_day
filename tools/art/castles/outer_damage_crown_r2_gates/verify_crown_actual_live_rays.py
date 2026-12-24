"""Independent actual heavy visibility/stock mask re-derivation."""
import argparse,json,hashlib
from pathlib import Path
import numpy as np

p=argparse.ArgumentParser()
for name in ('raw','prior','out'):p.add_argument('--'+name,type=Path,required=True)
a=p.parse_args();report={}
sha=lambda q:hashlib.sha256(q.read_bytes()).hexdigest()
for gate in ('front9','front16','rear9','rear16'):
    r=a.raw/gate;old=a.prior/gate
    assert (r/'geometry.json').read_bytes()==(old/'geometry.json').read_bytes()
    assert sha(r/'actor_depth.npz')==sha(old/'actor_depth.npz')
    with np.load(r/'actor_depth.npz',allow_pickle=False) as f:z=f['z']
    with np.load(r/'physical_live_rays_heavy.npz',allow_pickle=False) as f:
        static=f['static_depth'];stock=f['stock_depth']
    assert static.shape==stock.shape==z.shape[2:]
    old_mask=np.rint(255*(np.isfinite(stock)&(stock<=static+.05)).mean(axis=-1)).astype(np.uint8)
    expected=[]
    for slot in range(16):
        near,far=divmod(slot,4)
        actor=np.minimum(z[0,near],z[1,far]);hit=np.isfinite(actor)
        behind=hit&(static+.05<actor)
        expected.append(np.rint(255*behind.sum(axis=-1)/np.maximum(1,hit.sum(axis=-1))).astype(np.uint8))
    expected=np.asarray(expected)
    with np.load(r/'mask_heavy.npz',allow_pickle=False) as f:
        assert np.array_equal(f['old'],old_mask) and np.array_equal(f['hide'],expected) and not f['cut'].any(),gate
    report[gate]={'actual_visibility_texels':int(expected.size),'actual_stock_depth_rays':int(stock.size),
                  'immutable_actor_depth_sha256':sha(r/'actor_depth.npz'),'exact':True}
a.out.write_text(json.dumps(report,indent=2)+'\n')
print('Crown actual heavy visibility',sum(q['actual_visibility_texels'] for q in report.values()),'exact')
