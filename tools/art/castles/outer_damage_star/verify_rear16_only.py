"""Prove the repaired only heavy rear16 staging, including retained depths/cells."""
import argparse
from pathlib import Path
import hashlib
import json

import numpy as np
from PIL import Image

p=argparse.ArgumentParser(description=__doc__)
for key in ('r3','r4','previous','candidate','out'):
    p.add_argument(key,type=Path)
a=p.parse_args()
stem='castle_2_gate_pairs'
def sha(x):
    return hashlib.sha256(x.read_bytes()).hexdigest()

before=json.loads((a.r3/(stem+'.json')).read_text())
after=json.loads((a.r4/(stem+'.json')).read_text())
assert before.keys()==after.keys()
assert {k:v for k,v in before.items() if k!='gates'}=={k:v for k,v in after.items() if k!='gates'}
assert sha(a.r3/(stem+'.png'))==sha(a.r4/(stem+'.png')),'never rerender untouched actor colors'
assert before['gates'].keys()==after['gates'].keys()
A=np.asarray(Image.open(a.r3/(stem+'_underlay.png')).convert('RGBA'))
B=np.asarray(Image.open(a.r4/(stem+'_underlay.png')).convert('RGBA'))
changes=np.any(A!=B,axis=2)
xo,yo,w,h=before['gates']['rear16']['wall_cells']['heavy']
count=int(changes.sum())
assert 18<=count<9000, count
assert count==int(changes[yo:yo+h,xo:xo+w].sum()),'no outside underlay changes'
for gate,row in before['gates'].items():
    after_row=after['gates'][gate]
    assert {k:v for k,v in row.items() if k!='visibility'}=={k:v for k,v in after_row.items() if k!='visibility'}
    for state,mask in row['visibility'].items():
        if (gate,state)!=('rear16','heavy'):
            assert mask==after_row['visibility'][state], (gate,state)
    if gate!='rear16':
        assert row==after_row, gate

unchanged={}
for name in ('castle_2_light.png','2_even.webp','2_odd.webp','2_all.webp'):
    x=a.previous/'export'/name; y=a.candidate/'export'/name
    unchanged[name]=sha(x)
    assert unchanged[name]==sha(y)
for kind in ('even','odd','all'):
    name=f'cutaway_{kind}.png'
    unchanged[name]=sha(a.previous/name)
    assert unchanged[name]==sha(a.candidate/name)
data=dict(allowed_only='rear16 heavy',unchanged_wall_and_zero_sources=unchanged,
          changed_underlay_pixels=count,changed_wall_metadata_only='rear16 heavy visibility',
          actor_png_sha256=sha(a.r4/(stem+'.png')),
          final_asset_hashes={f.name:sha(f) for f in a.r4.iterdir() if f.is_file()})
a.out.write_text(json.dumps(data,indent=2)+'\n')
print(a.out.read_text())
