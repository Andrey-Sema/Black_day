"""Star R5 narrow source compositing, driven by actual owner registration.

The color from Blender's sparse physical repairs is used only where the
acknowledged source defect exists. No opaque RGB is synthesized in a breach.
The cutaway remains marked where old physical walls have been replaced, so
the gate depth pass can raycast the same actual new support/endface meshes.
"""
import argparse,hashlib,json,sys
from pathlib import Path
from PIL import Image
import numpy as np
from shapely.geometry import Polygon
import outer_damage_pack as B
from outer_star_r3_plan import projected
import plan as P

def openimg(path,mode='RGBA'):
    return Image.open(path).convert(mode)

def rgb_luma(b):
    return b[...,0]*.2126+b[...,1]*.7152+b[...,2]*.0722

def diff(a,b):
    return np.any(a!=b,axis=-1)

def sha(p):
    return hashlib.sha256(p.read_bytes()).hexdigest()

def world_plane(rect,row):
    x,y,w,h=rect
    box=((round((x+B.OR[0])*B.D),round((y+B.OR[1])*B.D)),
         (round((x+w+B.OR[0])*B.D),round((y+h+B.OR[1])*B.D)))
    bounds=(*box[0],*box[1])
    return bounds

def visible_stage(crop,rect,row):
    x,y,x1,y1=world_plane(rect,row)
    if crop.size!=(x1-x,y1-y):
        # Blender float32 border_max_y=0.525 floors 1763.9999 on this
        # exact Star crop. The source has a transparent margin: register
        # the actual 314 rows starting one pixel lower, never rescale.
        assert crop.size==(x1-x,y1-y-1),(crop.size,(x1-x,y1-y))
        alpha=np.asarray(crop)[...,3]
        assert not np.any(np.r_[alpha[0,:],alpha[-1,:],alpha[:,0],alpha[:,-1]]), 'physical crop touches border'
        y+=1
    stage=Image.new('RGBA',B.FULL)
    stage.paste(crop,(x,y))
    return np.asarray(B.packed(stage,row))

def lock_regions(row,gate,corner,meta):
    live=gate|corner
    live=live.copy()
    for cell in row['cells']:
        X,Y,d=B.xy_for_cell(cell);q=live[d[1]:d[3],d[0]:d[2]]
        for g in meta['gates'].values():
            x,y,w,h=g['world_rect'];q|=(X>x-2)&(X<x+w+2)&(Y>y-2)&(Y<y+h+2)
        # Gate specialist's genuine full-deck rectangle extends to the
        # inner side of the published actor rectangle. Lock it too.
        for g in P.star().gates:
            if g['face'] not in ('east','west'):continue
            gx=g['x']-50;gy=2*int((g['y']*.66-96*.75-44)//2)
            q|=(X>gx-2)&(X<gx+102)&(Y>gy-2)&(Y<gy+116)
    return live

def warm_lift(rgb,amount,luma,mask,light_floor):
    # Preserve actual shaded brick channels and texture. Don't brighten
    # transparent pixels or the known intact environment.
    t=np.clip((light_floor-luma)/light_floor,0,1)
    a=(amount*t)[mask,None]
    rgb[mask]=np.rint(np.clip(rgb[mask].astype(np.float32)+a*np.array([1.10,.92,.72]),0,255)).astype(np.uint8)

def live_repair(base,stock,row,locked,work,plans,grade):
    q=plans[grade]
    m=Image.new('L',B.FULL)
    targets=[]
    for s in q['impact_sites']:
        if s['side']!='rear' or not 11<=s['k']<=14 or s['span']<=100:continue
        poly=projected(Polygon(s['footprint']),s['side'],s['ceiling']).intersection(B.own_pixels(P,s['side'],s['k']))
        B.draw_polygon(m,poly)
        targets.append([s['k'],s['lip'],s['span']])
    assert len(targets)>=4
    action=np.asarray(B.packed(m,row))>0
    # The intact R4 surface is a strong provenance guard: only shade a
    # physically changed existing wound, not the static lawn or tower.
    d=np.max(np.abs(base[:,:,:3].astype(np.int16)-stock[:,:,:3].astype(np.int16)),axis=2)
    lm=rgb_luma(base)
    allowed=action&~locked&(base[...,3]>190)&(stock[...,3]>120)&(d>13)&(lm<82)
    source_mask=allowed.copy()
    out=base.copy()
    warm_lift(out[:,:,:3],21 if grade==1 else 27,lm,allowed,82)
    rect=json.loads((work/'west_live_fill_rect.json').read_text())['world_rect']
    layer=visible_stage(openimg(work/f'west_live_fill_{grade}.png'),rect,row)
    w=layer[...,3].astype(np.float32)/255
    # Smooth physical fragment reveal, with substantial alpha for solid brick
    # and reduced weight on anti-aliased edges. Alpha stays exactly the R4 alpha.
    blend=allowed&(layer[...,3]>12)
    w*=np.clip((92-lm)/55,0,1)
    ww=w[blend,None]
    out[blend,:3]=np.rint(np.clip(out[blend,:3]*(1-ww)+layer[blend,:3]*ww,0,255)).astype(np.uint8)
    assert np.array_equal(out[...,3],base[...,3])
    changed=diff(out,base)
    assert not np.any(changed&~source_mask)
    assert not np.any(changed&locked)
    assert changed.sum()>100 and blend.sum()>20, (grade,'physical fragments missed actual dark material',changed.sum(),blend.sum())
    return out,changed,dict(sites=targets,changed_pixels=int(changed.sum()),physical_fragment_pixels=int(blend.sum()),old_dark_luma=[round(float(x),2) for x in np.percentile(lm[source_mask],[10,50,90])],current_dark_luma=[round(float(x),2) for x in np.percentile(rgb_luma(out)[source_mask],[10,50,90])],alpha_changes=0,locked_pixel_changes=0)

def assemble_coords(row,shape,variant):
    new=np.zeros(shape,bool)
    selected={s:new.copy() for s in ('ew','north','south','bottom','spine','active')}
    c=P.star()
    for cell in row['cells']:
        X,Y,d=B.xy_for_cell(cell);dst=np.s_[d[1]:d[3],d[0]:d[2]]
        across=(X>=P.WEST+64)&(X<-32)&((Y<72)|(Y>=P.SPAN*.66-232))
        place=np.where(across,np.floor((X-P.WEST)/64),np.floor((Y+60)/(.66*64))).astype(int)
        valid=(place>0)&(place<np.where(across,P.SIDE,P.FRONT)-1)
        parity=np.ones_like(valid) if variant=='all' else (place%2==(variant=='odd'))
        owned=valid&parity
        t=((Y+60)/(.66*64))%1.0
        selected['active'][dst]=owned
        selected['ew'][dst]=owned&~across
        selected['north'][dst]=owned&across&(Y<72)&(X>=-1120)&(X<-416)
        selected['south'][dst]=owned&across&(Y>=P.SPAN*.66-232)&(X>=-1120)&(X<-416)
        selected['bottom'][dst]=owned&~across&(t>.949)
        # Restrict old "hanging lower seam" cleanup to actual cross-section of
        # each destroyed curtain. A static actor outside the wall remains untouched.
        if variant!='all':
            for s in ('front','rear'):
                for k in range(1,P.FRONT-1):
                    if k%2!=(variant=='odd'):continue
                    if not ((place==k)&~across).any():continue
                    # Owner ranges from the canonical plan, not a hand-drawn rectangle.
                    q=next((q for q in c_r5_sites if q['side']==s and q['k']==k),None)
                    if not q:continue
                    r=(X>=q['x0']-9)&(X<=q['x1']+9)&(place==k)&~across
                    for l,h in q['separate_static_tower_ranges']:r&=~((X>l)&(X<h))
                    selected['spine'][dst]|=r
    return selected

def pack_ruin(variant,base,stock,all_old,lowbank,cut,layer,row,fixed,planes,support,gates,
              pre_support=None,rim_module=None,rim_layer=None,gate_meta=None,rim_mask_dir=None):
    co=assemble_coords(row,base.shape[:2],variant)
    co['ew']&=~fixed
    # Remove orphaned final sub-pixel strip observed in the mixed previous
    # even/next all case: no physical bank occupies the strip, all is truly
    # transparent there, and the old intact/alternate source agrees no actor.
    hanging=co['bottom']&co['spine']&~fixed&(base[...,3]>0)&(all_old[...,3]<40)&(lowbank[...,3]<20)&(cut>0)
    out=base.copy();out[hanging]=0;cutout=cut.copy();cutout[hanging]=255
    source=Image.fromarray(out)
    # Actual physical source wins only in destroyed E/W ownership.
    # Old cut is preserved in the visible newly baked fragment as depth
    # will be provided by these same Blender mesh objects.
    physical=co['ew']&(layer[...,3]>0)
    comp=np.asarray(Image.alpha_composite(source,Image.fromarray(layer)))
    out[physical]=comp[physical]
    cutout[physical]=255
    old_lum=rgb_luma(out);d=np.max(np.abs(out[:,:,:3].astype(np.int16)-stock[:,:,:3].astype(np.int16)),axis=2)
    changed_surface=(d>23)|(stock[...,3]<65)
    warm=(out[...,0]>out[...,1]*1.04)&(out[...,1]>out[...,2]*1.02)
    # A shaded physical ivy/earth joint may be nearly neutral black and
    # is not captured by the strictly red-brick classifier. Include only
    # changed dark materials, never blue flags/roof or untouched stock.
    neutral_dark=(old_lum<56)&(out[...,2].astype(np.int16)<=out[...,0].astype(np.int16)+7)
    north=co['north']&~fixed&(out[...,3]>195)&(warm|neutral_dark)&changed_surface&(old_lum<84)
    south=co['south']&~fixed&(out[...,3]>195)&(warm|neutral_dark)&changed_surface&(old_lum<84)
    warm_lift(out[:,:,:3],37.0,old_lum,north,88)
    now_lum=rgb_luma(out)
    assert np.array_equal(out[fixed],base[fixed])
    assert np.array_equal(out[~co['active']],base[~co['active']])
    # Pair crop needs actual physical mesh depth wherever cut=255; no reset
    # to the obsolete virgin wall in the actor's location.
    wall,cutimg=Image.fromarray(out),Image.fromarray(cutout)
    proof=None;rim_proof=None
    if rim_module is not None:
        assert support is not None and planes is not None and rim_layer is not None
        wall,cutimg,rim_proof=rim_module.compose_garden_rim(wall,cutimg,row,gates,
            fixed,planes[1][...,3],gate_meta,rim_layer,variant,
            exported_mask=rim_mask_dir/f'west_garden_rim_{variant}_native_L8.png')
    if pre_support is not None:
        # Preserve an audit source at the pre-static-actor wall stage; not
        # a production texture and not a replacement for end-to-end checks.
        wall.save(pre_support/f'2_{variant}.webp',lossless=True,quality=82,method=4,exact=True)
    if support is not None:
        wall,cutimg,proof=support.compose_support(wall,cutimg,Image.fromarray(stock),
                   Image.fromarray(base),Image.fromarray(gates.astype(np.uint8)*255),row,planes,variant)
        out=np.asarray(wall);cutout=np.asarray(cutimg)
    assert np.array_equal(out[fixed],base[fixed])
    assert np.array_equal(out[~co['active']],base[~co['active']])
    assert np.count_nonzero(physical)>100
    stats=lambda m,b:[round(float(v),2) for v in np.percentile(b[m],[10,50,90])] if m.any() else []
    return wall,cutimg,dict(new_physical_pixels=int(physical.sum()),orphan_boundary_pixels_removed=int(hanging.sum()),northern_pixels_graded=int(north.sum()),north_before=stats(north,old_lum),north_after=stats(north,now_lum),south_comparison=stats(south,old_lum),locked_pixel_changes=0,other_parity_unchanged=True,support=proof,garden_rim=rim_proof)

def main():
    a=argparse.ArgumentParser()
    for k in ('source','work','old-light','old-heavy','old-ruins','old-masks','gate-owner','gate-meta','corner','r3-plans','out','lowbank'):
        a.add_argument('--'+k,required=True,type=Path)
    a.add_argument('--support-dir',type=Path);a.add_argument('--support-work',type=Path);a.add_argument('--pre-support',type=Path);a.add_argument('--rim-dir',type=Path);a.add_argument('--rim-work',type=Path)
    f=a.parse_args()
    f.out.mkdir(parents=True,exist_ok=True)
    if f.pre_support: f.pre_support.mkdir(parents=True,exist_ok=True)
    row=json.loads((f.source/'keeps.json').read_text())['2'];row['size']=(2560,1824)
    assert openimg(f.source/'2_intact.webp').size==row['size']
    stock=np.asarray(openimg(f.source/'2_intact.webp'))
    gate=np.asarray(openimg(f.gate_owner,'L'))>0
    # Corners have a distinct actor; lock its actual projected silhouette.
    corner_image=openimg(f.corner)
    corner=np.asarray(B.packed(corner_image.getchannel('A'),row))>0
    gate_meta=json.loads(f.gate_meta.read_text())
    locked=lock_regions(row,gate,corner,gate_meta)
    plans={g:json.loads((f.r3_plans/f'star_{g}.json').read_text()) for g in (1,2)}
    report={}
    for grade,name,inpath in ((1,'light',f.old_light),(2,'heavy',f.old_heavy)):
        prev=np.asarray(openimg(inpath))
        out,mask,r=live_repair(prev,stock,row,locked,f.work,plans,grade)
        dest=f.out/f'castle_2_{name}.png'
        Image.fromarray(out).save(dest,compress_level=6)
        Image.fromarray(mask.astype(np.uint8)*255).save(f.out/f'west_live_patch_{name}_L8.png',compress_level=6)
        r['sha256']=sha(dest);report[name]=r
    layers=dict()
    lower=openimg(f.work/'endcaps_bottom.png') if (f.work/'endcaps_bottom.png').is_file() else None
    if lower is not None:
        assert lower.size==B.FULL
        lower=B.packed(lower,row)
    for state,file in (('all','endcaps_low.png'),('isolated','endcaps_isolated.png')):
        pic=openimg(f.work/file);assert pic.size==B.FULL
        base=B.packed(pic,row)
        # Grounded bottom teeth occupy only the last ~9 screen pixels of
        # the band and preserve the central traversable opening. The true
        # mesh is also included by add_endcaps in the gate bank raycast.
        if lower is not None:base=Image.alpha_composite(base,lower)
        layers[state]=np.asarray(base)
    lowbank=np.asarray(B.packed(openimg(f.lowbank),row))
    global c_r5_sites
    c_r5_sites=json.loads((f.work/'star-r5-endcaps-plan.json').read_text())['sites']
    all_old=np.asarray(openimg(f.old_ruins/'2_all.webp'))
    support=None;planes=None
    if f.support_dir is not None:
        sys.path.insert(0,str(f.support_dir.resolve()))
        import star_west_footing_pack as support
        planes=support.read_planes(f.support_work,row)
    rim_module=None;rim_layer=None
    if f.rim_dir:
        assert support is not None and f.rim_work is not None
        sys.path.insert(0,str(f.rim_dir.resolve()))
        import star_west_garden_rim_pack as rim_module
        rim_layer=rim_module.read_rim(f.rim_work,row)
    for v in ('even','odd','all'):
        base=np.asarray(openimg(f.old_ruins/f'2_{v}.webp'))
        cut=np.asarray(openimg(f.old_masks/f'cutaway_{v}.png','L'))
        wall,mask,r=pack_ruin(v,base,stock,all_old,lowbank,cut,
            layers['all' if v=='all' else 'isolated'],row,gate|corner,planes,support,gate,f.pre_support,
            rim_module,rim_layer,gate_meta,f.out)
        dest=f.out/f'2_{v}.webp';m=f.out/f'cutaway_{v}.png'
        wall.save(dest,lossless=True,quality=82,method=4,exact=True)
        mask.save(m,compress_level=6)
        r.update(sha256=sha(dest),cutaway_sha256=sha(m));report[v]=r
    print(json.dumps(report,indent=2))
    (f.out/'star-r5-walls-proof.json').write_text(json.dumps(report,indent=2)+'\n')
if __name__=='__main__':main()
