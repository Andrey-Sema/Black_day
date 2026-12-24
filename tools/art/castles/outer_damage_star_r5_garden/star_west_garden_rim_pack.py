"""Exact masked overlay of the new physical Star k13 garden rim."""
import json
from pathlib import Path

import numpy as np
from PIL import Image

from star_west_footing_pack import FULL,SIZE,cell_info,pack


def read_rim(work,row):
    work=Path(work);meta=json.loads((work/'west_garden_rim_rect.json').read_text())
    assert meta['world_rect']==[-1592,484,56,50] and meta['owner']==13
    tile=Image.open(work/'west_garden_rim.png').convert('RGBA')
    assert tile.size==tuple(meta['pixels'])==(84,75)
    assert tuple(meta['atlas_origin'])==(402,1746)
    plane=Image.new('RGBA',FULL);plane.paste(tile,tuple(meta['atlas_origin']))
    return np.asarray(pack(plane,row))


def compose_garden_rim(wall,cutaway,row,gate,corner,support,gate_meta,rim,variant,exported_mask=None):
    """Only true physical foreground is used; never change actor or healthy pixels."""
    if variant=='even':
        if exported_mask is not None:
            Image.new('L',SIZE).save(exported_mask,compress_level=6)
        return wall,cutaway,dict(upper=0,lower=0,gate_background=0)
    assert variant in ('odd','all') and wall.size==cutaway.size==SIZE
    assert all(a.shape==(SIZE[1],SIZE[0]) for a in (gate,corner,support))
    before=np.asarray(wall.convert('RGBA'));cut=np.array(cutaway.convert('L'))
    locked=(gate>0)|(corner>0)|(support>0)
    upper=np.zeros(locked.shape,bool);lower=upper.copy();pair_rect=upper.copy()
    for cell in row['cells']:
        _,(l,t,r,b),x,y=cell_info(cell); sl=np.s_[t:b,l:r]
        fringe=(x>=-1591)&(x<-1538)&(np.floor((y+60)/42.24)==13)
        if variant=='odd':upper[sl]=fringe&(y>=489.12)&(y<501.5)
        lower[sl]=fringe&(y>=521.6)&(y<531.36)
        for g in gate_meta['gates'].values():
            q,w,h,d=g['world_rect']
            pair_rect[sl]|=(x>=q)&(x<q+h)&(y>=w)&(y<w+d)
    cand=(rim[...,3]>0)&~locked&((upper&~pair_rect)|lower)
    overlap=cand&pair_rect
    assert not (overlap&~lower).any() and int(overlap.sum())<=746
    out=np.array(before); changed=np.asarray(Image.alpha_composite(Image.fromarray(out),Image.fromarray(rim)))
    out[cand]=changed[cand];cut[cand]=255
    assert np.array_equal(out[~cand],before[~cand]) and np.array_equal(out[locked],before[locked])
    if exported_mask is not None:
        selected=np.where(cand,rim[...,3],0).astype(np.uint8)
        Image.fromarray(selected).save(exported_mask,compress_level=6)
    return Image.fromarray(out),Image.fromarray(cut),dict(
        upper=int((cand&upper).sum()),lower=int((cand&lower).sum()),
        gate_background=int(overlap.sum()),gate_actor_bytes_changed=0,
        physical_only=True,center_gap_unchanged=True,
    )
