"""Pack the Crown N/S physical R2b gate cavity, only actual ray-supported pixels.

No E/W, no new alpha, no cutaway alteration, no gate moving components,
no healthy parity change. Existing R2 and separately approved west-support
cut correction are input checkpoints and are never overwritten.
"""
import argparse,hashlib,json,shutil
from collections import deque
from pathlib import Path
from PIL import Image,ImageFilter
import numpy as np
from outer_damage_pack import FULL,packed,xy_for_cell,stitch_guard
import plan as P

def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def rgba(p):return Image.open(p).convert('RGBA')
def l8(p):return Image.open(p).convert('L')
def lum(v):return v[...,0]*.2126+v[...,1]*.7152+v[...,2]*.0722

def seed_components(raw,exposed):
    """Select physically changed contiguous roof-cap/liner components.
    A broad gray cap is replaced only where actual A/B rays prove change
    and it connects to the genuine visible cut. Stray topology/AA specks
    of the sparse scene outside it are deliberately not used.
    """
    assert raw.shape==exposed.shape
    H,W=raw.shape;y,x=np.nonzero(exposed>0)
    assert len(y)>80
    # Crop the edit to the upper deck, not its arched entrance.
    # Exposed liner starts below existing deck; allow top of old flat cap.
    nearby=np.zeros(raw.shape,bool)
    nearby[max(0,int(y.min())-19):min(H,int(y.max())+5),
           max(0,int(x.min())-31):min(W,int(x.max())+25)]=True
    seed=np.asarray(Image.fromarray(exposed).filter(ImageFilter.MaxFilter(9)))>0
    connected=(raw>=128)&nearby;visited=np.zeros(raw.shape,bool);selected=np.zeros(raw.shape,bool)
    for yy,xx in np.argwhere(connected):
        if visited[yy,xx]:continue
        queue=deque([(int(yy),int(xx))]);visited[yy,xx]=True;part=[];touch=False
        while queue:
            j,i=queue.popleft();part.append((j,i));touch|=bool(seed[j,i])
            for v in range(max(0,j-1),min(H,j+2)):
                for u in range(max(0,i-1),min(W,i+2)):
                    if connected[v,u] and not visited[v,u]:
                        visited[v,u]=True;queue.append((v,u))
        if touch:
            ys,xs=zip(*part);selected[ys,xs]=True
    # Actual changed low-AA ray pixels near any selected physical solid.
    fringe=np.asarray(Image.fromarray(selected.astype(np.uint8)*255).filter(ImageFilter.MaxFilter(3)))>0
    mask=np.where(fringe&nearby,raw,0).astype(np.uint8)
    assert int((mask>0).sum())>150
    assert not np.any((mask>0)&(raw==0))
    return mask

def stage_crop(tile,meta,mode,row):
    im=Image.new(mode,FULL)
    assert tile.size==tuple(meta['pixels'])
    im.paste(tile,tuple(meta['atlas_origin']))
    return np.asarray(packed(im,row))

def apply(base,new,mask):
    result=base.copy()
    where=mask>0;w=mask[where,None].astype(np.float32)/255
    result[where,:3]=np.rint(np.clip(base[where,:3].astype(np.float32)*(1-w)+new[where,:3].astype(np.float32)*w,0,255)).astype(np.uint8)
    assert np.array_equal(result[...,3],base[...,3])
    return result

def ownership(row,shape,gates):
    fixed=np.zeros(shape,bool);seam=np.zeros_like(fixed);north=fixed.copy();south=fixed.copy()
    places=np.full(shape,-1,dtype=np.int16)
    for cell in row['cells']:
        X,Y,d=xy_for_cell(cell);sl=np.s_[d[1]:d[3],d[0]:d[2]]
        across=(X>=P.WEST+64)&(X<-32)&((Y<72)|(Y>=P.SPAN*.66-232))
        k=np.floor((X-P.WEST)/64).astype(np.int16)
        north[sl]=across&(Y<72)&((k==12)|(k==13))
        south[sl]=across&(Y>=P.SPAN*.66-232)&((k==11)|(k==12))
        places[sl]=np.broadcast_to(k,(d[3]-d[1],d[2]-d[0]))
        u=(X-P.WEST)/64;v=(Y+60)/(64*.66)
        seam[sl]=np.where(across,np.abs(u-np.rint(u))*64,np.abs(v-np.rint(v))*64*.66)<.55
        for g in gates['gates'].values():
            x,y,w,h=g['world_rect'];fixed[sl]|=(X>=x-2)&(X<x+w+2)&(Y>=y-2)&(Y<y+h+2)
        # Sol's complete physical E/W deck crop, not only actor envelopes.
        for g in P.crown().gates:
            if g['face'] not in ('east','west'):continue
            x=g['x']-50;y=2*int((g['y']*.66-96*.75-44)//2)
            fixed[sl]|=(X>=x-2)&(X<x+102)&(Y>=y-2)&(Y<y+116)
    return dict(north=north,south=south,place=places,seam=seam,pairs=fixed)

def main():
    c=argparse.ArgumentParser()
    for k in ('source','r2','work','gate-owner','corner','gate-meta','mask-dir','out'):
        c.add_argument('--'+k,required=True,type=Path)
    f=c.parse_args();f.out.mkdir(parents=True,exist_ok=True)
    row=json.loads((f.source/'keeps.json').read_text())['1'];row['size']=(2560,1832)
    stock=np.asarray(rgba(f.source/'1_intact.webp'))
    old_heavy=np.asarray(rgba(f.r2/'castle_1_heavy.png'))
    old_light=np.asarray(rgba(f.r2/'castle_1_light.png'))
    assert stock.shape==old_light.shape==old_heavy.shape==(1832,2560,4)
    gate=np.asarray(l8(f.gate_owner))>0
    # R1 corner_only_L8 is full canonical stage.
    cc=l8(f.corner)
    corner=np.asarray(packed(cc,row) if cc.size==FULL else cc)>0
    gates=json.loads(f.gate_meta.read_text())
    own=ownership(row,gate.shape,gates)
    locked=gate|corner|own['pairs']|own['seam']
    plan=json.loads((f.work/'crown-ns-r2b-source.json').read_text())
    report={'scope':'actual sparse Blender physical N/S gate roof pixels; no actual game screenshot',
            'logical_size':[2560,1832],'raw_geometry':plan,'live':{},'zero':{}}
    totalmask=np.zeros(gate.shape,np.uint8)
    corrected=old_heavy.copy()
    for k in ('north','south'):
        q=plan[k]
        with np.load(f.work/f'{k}_physical.npz',allow_pickle=False) as z:
            rawmask=seed_components(z['mask'],z['exposed'])
            expose=z['exposed'].copy()
        Image.fromarray(rawmask).save(f.out/f'{k}_physical_selected_L8.png')
        modelold=stage_crop(rgba(f.work/f'{k}_before.png'),q,'RGBA',row)
        modelnew=stage_crop(rgba(f.work/f'{k}_after.png'),q,'RGBA',row)
        mask=stage_crop(Image.fromarray(rawmask),q,'L',row).copy()
        expo=stage_crop(Image.fromarray(expose),q,'L',row)>0
        # Entire alpha and two early-loss silhouettes are retained unchanged.
        permit=own[k]&~locked&(modelnew[...,3]>180)&(old_heavy[...,3]>190)&(old_light[...,3]>65)
        mask[~permit]=0;stitch_guard(mask,row,P)
        # Match the original Crown R2 physical palette locally to avoid an
        # isolated-light seam; no change of underlying actual cavity color.
        rawold=modelold[...,:3]
        diff=np.max(np.abs(rawold.astype(np.int16)-old_heavy[...,:3].astype(np.int16)),axis=2)
        around=np.asarray(Image.fromarray(mask).filter(ImageFilter.MaxFilter(7)))>0
        match=around&(mask==0)&~locked&(modelold[...,3]>240)&(old_heavy[...,3]>240)&(diff<38)
        delta=(np.median(old_heavy[match,:3].astype(np.int16)-rawold[match].astype(np.int16),axis=0)
               if match.sum()>20 else np.zeros(3))
        delta=np.rint(np.clip(delta,-12,12)).astype(np.int16)
        col=np.array(modelnew)
        spot=mask>0
        col[spot,:3]=np.clip(col[spot,:3].astype(np.int16)+delta,0,255).astype(np.uint8)
        after=apply(corrected,col,mask)
        change=np.any(after!=corrected,axis=2)
        assert not np.any(change&locked) and not np.any(change&~own[k])
        assert int(change.sum())>100 and int((expo&spot).sum())>40,(k,change.sum(),(expo&spot).sum())
        report['live'][k]=dict(physical_selected_crop_pixels=int((rawmask>0).sum()),
          physical_changed_native_pixels=int(change.sum()),visible_exposed_core_pixels=int((expo&spot).sum()),
          unchanged_outside_actual_owner=True,alpha_differences=0,tint_offset=delta.tolist(),
          touched_module_counts={str(i):int((change&(own['place']==i)).sum()) for i in (11,12,13)})
        corrected=after
        totalmask=np.maximum(totalmask,mask)
    assert not np.any(np.any(corrected!=old_heavy,axis=2)&locked)
    assert np.array_equal(corrected[...,3],old_heavy[...,3])
    assert np.array_equal(corrected[own['seam']],old_heavy[own['seam']])
    assert np.array_equal(corrected[own['pairs']],old_heavy[own['pairs']])
    shutil.copy2(f.r2/'castle_1_light.png',f.out/'castle_1_light.png')
    Image.fromarray(corrected).save(f.out/'castle_1_heavy.png',compress_level=6)
    Image.fromarray(totalmask).save(f.out/'crown_ns_heavy_patch_native_L8.png',compress_level=6)
    # The old zero variants already contain the same surviving battered gate
    # plateau. Keep transparent passage, actual fallen rubble, other parity,
    # unchanged static gate/tower silhouettes. Apply new material only to
    # compatible old, high-alpha roof-deck pixels of that owner's parity.
    for v in ('even','odd','all'):
        base=np.asarray(rgba(f.r2/f'1_{v}.webp'))
        parity=np.ones_like(locked) if v=='all' else (own['place']%2==(v=='odd'))
        candidate=totalmask.copy()
        comparable=(np.max(np.abs(base[...,:3].astype(np.int16)-old_heavy[...,:3].astype(np.int16)),axis=2)<90)
        same_surface=(base[...,3]>185)&(old_heavy[...,3]>190)&comparable
        candidate[~(parity&same_surface&~locked)]=0
        after=apply(base,corrected,candidate)
        change=np.any(after!=base,axis=2)
        assert not np.any(change&(locked|~parity)) and np.array_equal(after[...,3],base[...,3])
        assert int(change.sum())>100,(v,'no selected actual deck changes')
        Image.fromarray(after).save(f.out/f'1_{v}.webp',lossless=True,quality=82,method=4,exact=True)
        shutil.copy2(f.mask_dir/f'cutaway_{v}.png',f.out/f'cutaway_{v}.png')
        assert sha(f.mask_dir/f'cutaway_{v}.png')==sha(f.out/f'cutaway_{v}.png')
        Image.fromarray(candidate).save(f.out/f'crown_ns_zero_{v}_patch_native_L8.png',compress_level=6)
        report['zero'][v]=dict(changed_pixels=int(change.sum()),unchanged_cutaway=True,alpha_differences=0,
            untouched_wrong_parity=True,untouched_entire_EW_envelope=True,north=int((change&own['north']).sum()),south=int((change&own['south']).sum()))
    report['hashes']={p.name:sha(p) for p in sorted(f.out.iterdir()) if p.suffix in ('.png','.webp')}
    (f.out/'CROWN_R2B_NS_PACK_PROOF.json').write_text(json.dumps(report,indent=2)+'\n')
    print(json.dumps(report,indent=2))
if __name__=='__main__':main()
