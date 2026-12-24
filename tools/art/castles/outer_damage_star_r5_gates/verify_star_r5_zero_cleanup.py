"""Check source attribution for every pixel removed from a gate ruin plate."""
import argparse
import ast
import hashlib
import json
from pathlib import Path

import numpy as np
from PIL import Image
from scipy.ndimage import distance_transform_edt

p=argparse.ArgumentParser(description=__doc__)
for name in ('golden','candidate','pilot','raw','owner','repo','packer','output'):
    p.add_argument('--'+name,type=Path,required=True)
p.add_argument('--support',type=Path,required=True)
p.add_argument('--garden-dir',type=Path)
a=p.parse_args()
stem='castle_2_gate_pairs'
def rgba(path):
    return np.asarray(Image.open(path).convert('RGBA')).copy()
def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()
for fixed in (stem+'.png',stem+'.json'):
    assert sha(a.golden/fixed)==sha(a.candidate/fixed),(fixed,'actor/visibility changed')
m=json.loads((a.golden/(stem+'.json')).read_text())
canon=a.repo/'assets/art/fortress/keeps'
cells=json.loads((canon/'keeps.json').read_text())['2']['cells']
names={'patch','premix'}
f=[n for n in ast.parse(a.packer.read_text()).body if isinstance(n,ast.FunctionDef) and n.name in names]
env=dict(np=np,cells=cells,d=1.5)
exec(compile(ast.Module(f,[]),str(a.packer),'exec'),env)
patch=env['patch']; premix=env['premix']
original=rgba(canon/'2_intact.webp')
owner=rgba(a.owner)
support_plane=np.asarray(Image.open(a.support).convert('L'))
support={}
for state in ('even','odd','all'):
    plane=support_plane
    if a.garden_dir:
        q=np.asarray(Image.open(a.garden_dir/f'west_garden_rim_{state}_native_L8.png').convert('L'))
        plane=np.maximum(plane,q)
    q=np.zeros((*plane.shape,4),np.uint8);q[...,3]=plane;support[state]=q
underlay_a=rgba(a.golden/(stem+'_underlay.png'))
underlay_b=rgba(a.candidate/(stem+'_underlay.png'))
allowed=np.zeros(underlay_a.shape[:2],bool)
loss={}
for key,row in m['gates'].items():
    root=a.raw/key
    act=rgba(root/'actor_00.png')
    with np.load(root/'mask_intact.npz',allow_pickle=False) as f:
        old0=f['old']
    geo=row['world_rect']
    dist=distance_transform_edt(~((old0>0)|(act[...,3]>0)))
    for state,box in row['wall_cells'].items():
        x,y,w,h=box
        yx=np.s_[y:y+h,x:x+w]
        A=underlay_a[yx]
        B=underlay_b[yx]
        gone=np.any(A!=B,axis=2)
        if state in ('intact','light','heavy'):
            assert not np.any(gone),(key,state)
            continue
        allowed[yx]=True
        assert np.all(A[...,3][gone]>0) and np.all(B[gone]==0),(key,state,'not pure alpha removal')
        with np.load(root/f'mask_{state}.npz',allow_pickle=False) as f:
            cut=f['cut']; stock=f['old']
        rgb=premix(rgba(root/f'wall_{state}.png'),rgba(root/f'bank_{state}.png'),cut)
        authored=patch(owner,geo,(w,h))[...,0]
        stock_ref=patch(original,geo,(w,h))
        ref=patch(rgba(a.pilot/'export'/f'2_{state}.webp'),geo,(w,h))
        same=np.max(np.abs(stock_ref.astype(np.int16)-ref.astype(np.int16)),axis=-1)<=17
        recognized=(same&(dist<=6)&(stock_ref[...,3]>0))|(cut==255)
        assert np.all(recognized[gone]),(key,state)
        assert np.all(patch(support[state],geo,(w,h))[...,3][gone]==0),(key,state,'grounded support was changed')
        assert np.all(rgb[...,3][gone]<=2),(key,state,'physical stone or real bank was erased')
        with np.load(root/f'physical_zero_rays_{state}.npz',allow_pickle=False) as proof:
            selected=np.where(proof['cut_subrays'],proof['bank_depth'],proof['static_depth'])
            hit=np.isfinite(selected).any(axis=-1)
        assert not np.any(hit[gone]),(key,state,'actual physical ray was incorrectly removed')

        assert np.all(stock[gone]==0),(key,state,'physical live stock was erased')
        assert np.all(ref[...,3][gone]>0),(key,state)
        loss[f'{key}:{state}']=int(gone.sum())
assert np.array_equal(underlay_a[~allowed],underlay_b[~allowed]),'an unrelated pixel was modified'

stat={'scope':'offline gate packing; changed only unsupported inherited RGBA in zero-stage wall plates',
      'unchanged_actor_sha256':sha(a.golden/(stem+'.png')),
      'unchanged_visibility_json_sha256':sha(a.golden/(stem+'.json')),
      'original_ruin_source_webp_sha256':{v:sha(a.pilot/'export'/f'2_{v}.webp') for v in ('even','odd','all')},
      'original_ruin_cutaway_sha256':{v:sha(a.pilot/f'cutaway_{v}.png') for v in ('even','odd','all')},
      'removed_unbacked_original_pixels':loss,'total':sum(loss.values()),
      'verified_no_added_alpha':True,'verified_no_bank_or_physical_wall_alpha_removed':True,'verified_grounded_support_unchanged':True,
      'camera_game_shot':'not verified'}
a.output.write_text(json.dumps(stat,indent=2)+'\n')
print(a.output.read_text())
