"""Star R5 isolated support; preserve unowned cells and live sheets byte-wise."""
import json
from pathlib import Path

import numpy as np
from PIL import Image, ImageFilter

D=1.5
OR=(1860,680)
SIZE=(2560,1824)
FULL=(3480,3360)
Y_GROUND=832*.66


def cell_info(cell):
    x,y,w,h,l,t=cell
    a,b,c,d=(round((u+o)*D) for u,o in zip((x,y,x+w,y+h),OR*2))
    px=(np.arange(a,c)+.5)[None,:]/D-OR[0]
    py=(np.arange(b,d)+.5)[:,None]/D-OR[1]
    return (a,b,c,d),(l,t,l+c-a,t+d-b),px,py


def pack(source,row):
    atlas=Image.new(source.mode,SIZE)
    for cell in row['cells']:
        bounds,dest,_,_=cell_info(cell)
        atlas.paste(source.crop(bounds),dest[:2])
    return atlas


def read_planes(work,row):
    work=Path(work)
    meta=json.loads((work/'west_support_rect.json').read_text())
    x,y,w,h=meta['world_rect']
    assert (x,y,w,h)==(-1712,372,148,238) and meta['projection_density']==D
    box=(round((x+OR[0])*D),round((y+OR[1])*D))
    def stage(name):
        tile=Image.open(work/f'west_{name}.png').convert('RGBA')
        assert tile.size==tuple(meta.get('raw_pixels',meta['pixels'])),(name,tile.size)
        assert tuple(meta['pixels'])==(222,357)
        if 'actual_crop_offset' in meta:
            aligned=Image.new('RGBA',tuple(meta['pixels']))
            aligned.paste(tile,tuple(meta['actual_crop_offset']))
            tile=aligned
        sample=np.asarray(tile)[...,3]
        assert (sample>220).sum()>1000 and not np.any(np.r_[sample[0,:],sample[-1,:],sample[:,0],sample[:,-1]]>20),(name,'crop clips actor')
        canvas=Image.new('RGBA',FULL);canvas.paste(tile,box)
        return canvas
    actor_stage=stage('actor');support_stage=stage('support')
    actor=pack(actor_stage,row);support=pack(support_stage,row)
    support.getchannel('A').save(work/'west_support_native_L8.png',compress_level=6)
    actor.getchannel('A').save(work/'west_actor_native_L8.png',compress_level=6)
    nearby=pack(actor_stage.getchannel('A').filter(ImageFilter.MaxFilter(13)),row)
    return np.asarray(actor),np.asarray(support),np.asarray(nearby)>0


def compose_support(wall,cutaway,stock,old,gate,row,planes,variant):
    """PIL RGBA wall/stock/old and L8 cutaway/gate; return wall, cutaway, proof."""
    assert variant in ('even','odd','all')
    assert all(p.size==SIZE for p in (wall,cutaway,stock,old,gate))
    actor,support,nearby=planes
    wall=wall.convert('RGBA');old=np.asarray(old.convert('RGBA'))
    stock=np.asarray(stock.convert('RGBA'));before=np.asarray(wall)
    fixed=np.asarray(gate.convert('L'))>0
    mask=np.zeros(fixed.shape,bool);upper=mask.copy();fringe=mask.copy()
    scope=mask.copy();lanes={k:mask.copy() for k in range(10,16) if variant=='all' or k%2==(variant=='odd')}
    for cell in row['cells']:
        _,(l,t,r,b),x,y=cell_info(cell); p=np.s_[t:b,l:r]
        k=np.floor((y+60.0)/42.24).astype(int)
        west=(x>=-1712)&(x<-1564)&(y>=372)&(y<610)
        owned=(k>=10)&(k<=15)&((variant=='all')|(k%2==(variant=='odd')))
        scope[p]=west
        mask[p]=west&owned
        upper[p]=west&(y<Y_GROUND-59)
        fringe[p]=west&(y<Y_GROUND-12)
        for idx,lane in lanes.items():
            lane[p]=(k==idx)&(x>=-1534)&(x<-1497)
    supported=(support[...,3]>0)&scope
    assert not ((support[...,3]>0)&~scope).any()
    assert ((support[...,3]>220)&(actor[...,3]<60)).sum()>150,'distinct physical footing invisible'
    tint_good=upper&(actor[...,3]>242)&(stock[...,3]>242)&(np.max(np.abs(actor[...,:3].astype(np.int16)-stock[...,:3]),axis=2)<50)
    delta=(np.median(stock[tint_good,:3].astype(np.int16)-actor[tint_good,:3],axis=0)
           if tint_good.any() else np.zeros(3))
    physical=np.array(support)
    physical[supported,:3]=np.clip(physical[supported,:3].astype(np.float32)+np.rint(np.clip(delta,-16,16)),0,255).astype(np.uint8)
    physical[tint_good&(physical[...,3]>245),:3]=stock[tint_good&(physical[...,3]>245),:3]
    editable=mask&~fixed
    leftover_artifact=editable&fringe&nearby&~supported&(old[...,3]>0)&np.all(before==old,axis=-1)
    area=editable&supported
    result=np.array(before);result[leftover_artifact]=0
    combined=np.asarray(Image.alpha_composite(Image.fromarray(result),Image.fromarray(physical)))
    result[area]=combined[area]
    cut=np.array(cutaway.convert('L'));cut[leftover_artifact]=255
    cut[mask&supported]=255
    assert np.array_equal(result[fixed|~mask],before[fixed|~mask])
    assert np.all(cut[mask&supported] == 255)
    lane_open={}
    for k,lane in lanes.items():
        lane_open[str(k)]=round(float((result[...,3][lane]<64).mean()),4)
        assert np.array_equal(result[lane],before[lane]),('inner lane changed',k)
    return Image.fromarray(result),Image.fromarray(cut),dict(
        support_pixels=int(area.sum()),removed_ghost_pixels=int(leftover_artifact.sum()),
        cutaway_preserved_pixels=int((mask&supported).sum()),
        protected_gate_overlap=int((fixed&mask&supported).sum()),
        gate_actor_bytes_changed=0,inner_lane_open_ratios=lane_open,
        tint_offset=np.rint(np.clip(delta,-16,16)).astype(int).tolist(),
    )
