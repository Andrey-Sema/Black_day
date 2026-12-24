"""Prove R3 new holes don't restore unchanged R2 masonry in the frozen rupture."""
from pathlib import Path
import argparse,json
import numpy as np
from PIL import Image
from outer_damage_pack import xy_for_cell

def main():
    arg=argparse.ArgumentParser()
    for n in ('source','old','new','output'):arg.add_argument(n,type=Path)
    a=arg.parse_args()
    row=json.loads((a.source/'keeps.json').read_text())['2']
    orig=np.asarray(Image.open(a.source/'2_intact.webp').convert('RGBA'))
    heavy=np.asarray(Image.open(a.new/'castle_2_heavy.png').convert('RGBA'))
    r2=np.asarray(Image.open(a.old/'castle_2_heavy.png').convert('RGBA'))
    removed=(orig[...,3]>185)&(heavy[...,3]<70)&(r2[...,3]>=70)
    result={}
    for kind in ('even','odd','all'):
        ruin=np.asarray(Image.open(a.new/f'2_{kind}.webp').convert('RGBA'))
        same=(np.max(np.abs(ruin.astype('int16')-orig.astype('int16')),axis=2)<=16)&(orig[...,3]>185)
        count=0;total=0
        for c in row['cells']:
            X,Y,d=xy_for_cell(c)
            across=(X>=-1504)&(X<-32)&((Y<72)|(Y>=1664*.66-232))
            idx=np.where(across,np.floor((X+1568)/64),np.floor((Y+60)/(.66*64))).astype('int32')
            parity=np.ones_like(idx,dtype=bool) if kind=='all' else idx%2==(kind=='odd')
            valid=(idx>0)&(idx<np.where(across,25,26)-1)&parity
            cut=np.s_[d[1]:d[3],d[0]:d[2]]
            count+=int((removed[cut]&same[cut]&valid).sum());total+=int((removed[cut]&valid).sum())
        result[kind]=dict(newly_opened_heavy_silhouette_px=total,restored_old_identical_opaque_surface_px=count)
        assert count==0,(kind,count)
    a.output.write_text(json.dumps(result,indent=2)+'\n')
if __name__=='__main__':main()
