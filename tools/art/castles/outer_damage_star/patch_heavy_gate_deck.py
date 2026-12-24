"""Put only the physically rebaked west gate deck into the real heavy wall atlas."""
import argparse
import ast
import hashlib
import json
from pathlib import Path

import numpy as np
from PIL import Image
from scipy.ndimage import map_coordinates

p=argparse.ArgumentParser(description=__doc__)
for key in ('repo','packer','previous','old-raw','new-raw','output'):
    p.add_argument('--'+key,type=Path,required=True)
a=p.parse_args()
original=a.previous/'export/castle_2_heavy.png'
assert hashlib.sha256(original.read_bytes()).hexdigest()=='d8e29a654431ceff31ce83347f75b4c31b3c9aabddddc35a3014f81166fe6f40'
density=1.5
castle=a.repo/'assets/art/fortress/keeps'
row=json.loads((castle/'keeps.json').read_text())['2']
cells=row['cells']
key='rear16'
gate=a.new_raw/key
geom=json.loads((gate/'geometry.json').read_text())
assert geom==json.loads((a.old_raw/key/'geometry.json').read_text())
wx,wy,ww,wh=geom['world_rect']
w,h=geom['pixels']
assert (wx,wy,ww,wh,w,h)==(-1635,508,94,254,141,381)
cavity_dark=np.asarray(Image.open(gate/'wall_heavy.png').convert('RGBA')).copy()
old_dark=np.asarray(Image.open(a.old_raw/key/'wall_heavy.png').convert('RGBA')).copy()
with np.load(gate/'rear16-cavity-mask.npz',allow_pickle=False) as f:
    exposed=f['visible'].copy()
with np.load(gate/'mask_heavy.npz',allow_pickle=False) as f:
    mask=f['old'].copy()
with np.load(a.old_raw/key/'mask_heavy.npz',allow_pickle=False) as f:
    old_mask=f['old'].copy()

assert cavity_dark.shape==old_dark.shape==(h,w,4) and exposed.shape==(h,w)
delta=np.max(np.abs(cavity_dark.astype(np.int16)-old_dark.astype(np.int16)),axis=2)
footprint=(exposed>0)&(delta>=7)
assert footprint.sum()>=100, ('no visible physical change',int(footprint.sum()))
Y,X=np.where(footprint)
assert X.min()>=84 and X.max()<=w-1 and Y.min()>=160 and Y.max()<=252,(
       'Unexpected physical hurt outside the west gate deck',X.min(),Y.min(),X.max(),Y.max())
contribution=np.rint(np.minimum(1,exposed.astype(np.float64)/176)*255).astype(np.uint8)
contribution[~footprint]=0
source=np.asarray(Image.open(original).convert('RGBA')).copy()
out=source.copy()
within=np.zeros(source.shape[:2],bool)
for cx,cy,cw,ch,ax,ay in cells:
    W,H=round(cw*density),round(ch*density)
    x,y=np.meshgrid(cx+(np.arange(W)+.5)/density,cy+(np.arange(H)+.5)/density)
    relevant=(x>=wx)&(x<wx+ww)&(y>=wy)&(y<wy+wh)
    within[ay:ay+H,ax:ax+W]|=relevant
    if not relevant.any():
        continue
    Y=(y[relevant]-wy)*density-.5
    X=(x[relevant]-wx)*density-.5
    coords=np.asarray([Y,X])
    weight=map_coordinates(contribution,coords,order=1,mode='nearest')/255.
    keep_tower=map_coordinates(np.maximum(mask,old_mask),coords,order=1,mode='nearest')>0
    rgb=np.column_stack([map_coordinates(cavity_dark[...,j],coords,order=1,mode='nearest') for j in range(3)])
    tile=out[ay:ay+H,ax:ax+W]
    prior=tile[relevant]
    weight[keep_tower | (prior[...,3]==0)]=0.
    weight=weight[:,None]
    tile[relevant,:3]=np.rint(prior[:,:3]*(1.-weight)+rgb*weight).astype(np.uint8)

difference=np.any(out!=source,axis=2)
count=int(difference.sum())
assert 18<=count<=3600, ('unexpected exact local delta',count)
assert not (difference & ~within).any()
assert np.array_equal(out[...,3],source[...,3]),'keep actual R3 transit silhouettes untouched'
# Independently use the actual packer's bilinear projection to prove every other pair
# remains identical, not just the raw pixel limits of this writer.
func=next(n for n in ast.parse(a.packer.read_text()).body if isinstance(n,ast.FunctionDef) and n.name=='patch')
env={'np':np,'cells':cells,'d':density}
exec(compile(ast.Module([func],[]),str(a.packer),'exec'),env)
sample=env['patch']
for name in ('front9','front16','rear9','rear16'):
    transform=json.loads((a.old_raw/name/'geometry.json').read_text())
    q,t=transform['world_rect'],transform['pixels']
    is_same=np.array_equal(sample(out,q,t),sample(source,q,t))
    assert is_same==(name!='rear16'), name
dest=a.output
dest.mkdir(parents=True,exist_ok=True)
png=dest/'castle_2_heavy.png'
Image.fromarray(out).save(png,optimize=True)
out_file=dest/'rear16-heavy-cavity-source.json'
out_file.write_text(json.dumps({
    'changed_packed_rgb_pixels':count,'world_rect':geom['world_rect'],
    'actual_visible_depth_cells':int(np.count_nonzero(exposed)),
    'physical_wound_pixels':int(footprint.sum()),'unchanged_alpha':True,
    'other_3_gate_rgba_identical':True,
    'crop_evidence':[int(v) for v in (np.where(footprint)[1].min(),np.where(footprint)[0].min(),
                                     np.where(footprint)[1].max()+1,np.where(footprint)[0].max()+1)],
    'r3_heavy_sha256':hashlib.sha256(original.read_bytes()).hexdigest(),
    'r4_heavy_sha256':hashlib.sha256(png.read_bytes()).hexdigest(),
    'base_model_geometry':json.loads((gate/'rear16-cavity-geometry.json').read_text()),
},indent=2)+'\n')
print(out_file.read_text())
