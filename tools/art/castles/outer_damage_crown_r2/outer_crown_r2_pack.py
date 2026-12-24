"""Pack Crown R2 from genuine stone, wall and support renders only.
The five files preserve the original cells and 1.5 density. Gate-pair
owner mask is locked; its full logical rect/actor dimensions are unchanged.
New wall pixels inside the broader gate envelopes are supplied to the
independent gate underlay renderer as agreed with its producer.
"""
from pathlib import Path
from hashlib import sha256
import argparse,json,math,sys
import numpy as np
from PIL import Image,ImageFilter
from scipy.ndimage import label
from shapely.geometry import Polygon,box,LineString
from outer_crown_r2_plan import projected
from outer_damage_pack import FULL,D,OR,packed,draw_polygon,own_pixels,xy_for_cell,stitch_guard,composite_rgba
from outer_damage_qa import cut

WEST_GROUND=832*.66
def stage_crop(path,rect,mode='RGBA'):
    image=Image.open(path).convert(mode)
    dest=Image.new(mode,FULL)
    x,y,w,h=rect
    assert image.size==(round(w*D),round(h*D)),(path,image.size)
    dest.paste(image,(round((x+OR[0])*D),round((y+OR[1])*D)))
    return dest

def facade_projection(q):
    points=[]
    for j in range(32):
        a=math.tau*j/32;x=q['x']+q['half_w']*math.cos(a)
        x=min(q['x_limits'][1],max(q['x_limits'][0],x))
        z=q['z']+q['half_h']*math.sin(a)
        y=q['tower_y']+math.sqrt(max(1,q['radius']**2-(x-q['tower_x'])**2))
        points.append((x,y*.66-z*.75))
    return Polygon(points).buffer(5,join_style='bevel')

def rubble_selection(P,c,row,original,bank):
    """Reuse complete old physical Blender rubble fragments at the actual
    outside base of E/W visible bands, not a cut/pasted painted pebble.
    Light is a strict subset of the heavy deposit.
    """
    from shapely.ops import unary_union
    mass=unary_union([p for p,h,_ in c.masses if h==P.HEIGHT])
    small=np.zeros(original.shape[:2],bool);large=np.zeros_like(small)
    known=(original[...,3]<12)&(bank[...,3]>0)
    # Use exact module strips, outside actual mass lip. Every selected piece
    # comes from the existing genuine low-bank render.
    for cell in row['cells']:
        X,Y,d=xy_for_cell(cell);rect=np.s_[d[1]:d[3],d[0]:d[2]]
        for side in ('front','rear'):
            for k in range(1,P.FRONT-1):
                lo=k*64*.66-60+2;hi=(k+1)*64*.66-60-2
                if Y[-1,0]<lo or Y[0,0]>hi:continue
                y=(k+.5)*64
                line=LineString([(-3000,y),(500,y)])
                section=mass.intersection(line).intersection(box(-300,-200,500,P.SPAN+200) if side=='front' else box(P.WEST-400,-200,P.WEST+100,P.SPAN+200))
                if section.is_empty:continue
                l,_,r,_=section.bounds
                outside=(X>r+.4)&(X<r+20) if side=='front' else (X<l-.4)&(X>l-20)
                pick=known[rect]&outside&(Y>lo)&(Y<hi)
                if not pick.any():continue
                tags,n=label(pick)
                counts=np.bincount(tags.ravel());ids=[j for j in range(1,n+1) if 5<=counts[j]<=700]
                if not ids:continue
                ids.sort(key=lambda j:counts[j])
                chosen=ids[:1]+ids[-3:]
                small[rect]|=np.isin(tags,ids[:1]);large[rect]|=np.isin(tags,chosen)
    assert np.all(large[small])
    print('Physical exterior rubble pixels light/heavy',int(small.sum()),int(large.sum()),flush=True)
    return small,large

def main():
    p=argparse.ArgumentParser()
    for name in ('recipes','source','work','previous','gate_owned','corner_only','low_banks'):
        p.add_argument('--'+name.replace('_','-'),type=Path,required=True)
    a=p.parse_args();sys.path.insert(0,str(a.recipes.resolve()));import plan as P
    c=P.crown();row=json.loads((a.source/'keeps.json').read_text())['1'];row['size']=(2560,1832)
    orig=Image.open(a.source/'1_intact.webp').convert('RGBA');base=np.asarray(orig)
    gate=np.asarray(Image.open(a.gate_owned).convert('L'))>0
    corner_im=Image.open(a.corner_only)
    corner=np.asarray(packed(corner_im if corner_im.mode=='L' else corner_im.getchannel('A'),row))>0
    rect=json.loads((a.work/'west_support_rect.json').read_text())['world_rect']
    actor_plane=stage_crop(a.work/'west_actor.png',rect)
    support_plane=stage_crop(a.work/'west_support.png',rect)
    actor=packed(actor_plane,row)
    support=packed(support_plane,row)
    actor_pixels=np.asarray(actor)[...,3]>0
    support_pixels=np.asarray(support)[...,3]>0
    # Existing true west flank silhouette is not a new independent wall
    # wound. Keep it intact through live stage; only underlying rupture footing
    # is modified below.
    # Lock visible upper static tower colors. Lower intact masonry in
    # front of this actor can legitimately split when a module loses HP.
    actor_rgba=np.asarray(actor)
    visible_actor=actor_pixels&(base[...,3]>100)&(np.max(np.abs(actor_rgba.astype('int16')-base.astype('int16')),axis=2)<55)
    for cell in row['cells']:
        X,Y,d=xy_for_cell(cell);r=np.s_[d[1]:d[3],d[0]:d[2]]
        visible_actor[r]&=(Y<WEST_GROUND-50)
    lock=gate|corner|visible_actor
    export=a.work/'export';export.mkdir(exist_ok=True)
    Image.fromarray(np.asarray(support)[...,3]).save(a.work/'west_support_native_L8.png')
    Image.fromarray(np.asarray(actor)[...,3]).save(a.work/'west_actor_native_L8.png')
    rubble=packed(Image.open(a.low_banks).convert('RGBA'),row);bank=np.asarray(rubble)
    fragments=rubble_selection(P,c,row,base,bank)
    envelopes=json.loads((a.work/'gate_rects.json').read_text())['gates']
    previous_mask=None;lost=None
    report={}
    for grade,state in [(1,'light'),(2,'heavy')]:
        plan=json.loads((a.work/f'crown_{grade}.json').read_text())
        raw=packed(Image.open(a.work/f'live_{grade}.png').convert('RGBA'),row)
        raw_arr=np.asarray(raw)
        action=Image.new('L',FULL);ground=Image.new('L',FULL)
        for site in plan['impact_sites']:
            poly=projected(Polygon(site['footprint']),site['side'],site['ceiling'])
            draw_polygon(action,poly.intersection(own_pixels(P,site['side'],site['k'])))
            if site['side'] in ('north','south'):
                x,y=site['center'];y=-y*.66
                draw_polygon(ground,box(x-site['width']-5,y-11,x+site['width']+5,y+11).intersection(own_pixels(P,site['side'],site['k'])))
        for q in plan.get('facade_scars',[]):
            draw_polygon(action,facade_projection(q).intersection(own_pixels(P,q['side'],q['k'])))
        mask=np.asarray(packed(action.filter(ImageFilter.GaussianBlur(.4)),row)).copy()
        ground_mask=(np.asarray(packed(ground,row))>0)&(base[...,3]<12)&(raw_arr[...,3]>0)
        mask[ground_mask]=255
        if grade==2:np.maximum(mask,previous_mask,out=mask)
        mask[lock]=0;stitch_guard(mask,row,P);previous_mask=mask.copy()
        old_img=Image.open(a.previous/'export'/f'castle_1_{state}.png').convert('RGBA')
        old=np.asarray(old_img)
        result=np.array(composite_rgba(raw,old_img,Image.fromarray(mask)))
        # Grounded stones are physically baked and only placed on the originally
        # empty outer skirt at the same owner; never alter a wall/gate pixel.
        fragment=fragments[grade-1]&~lock&(result[...,3]<12)
        marker=fragment.astype('uint8')*255;stitch_guard(marker,row,P)
        result=np.array(composite_rgba(rubble,Image.fromarray(result),Image.fromarray(marker)))
        if grade==2:
            result[lost&~lock]=0
            assert np.max(result[...,3][lost],initial=0)<70,'early missing silhouette regrowth'
        else:lost=(base[...,3]>170)&(result[...,3]<70)
        assert np.array_equal(result[gate],base[gate])
        assert np.array_equal(result[lock],old[lock])
        dst=export/f'castle_1_{state}.png';tmp=dst.with_suffix('.next.png')
        Image.fromarray(result).save(tmp,compress_level=6);tmp.replace(dst)
        changes={}
        for key,v in envelopes.items():
            x,y,w,h=v['world_rect'];crop=(x,y,x+w,y+h)
            before=np.asarray(cut(old_img,row,crop));after=np.asarray(cut(Image.fromarray(result),row,crop))
            changes[key]=int(np.any(before!=after,axis=2).sum())
        report[state]=dict(extra_live_pixels=int(np.any(result!=old,axis=2).sum()),silhouette_removed=int(((base[...,3]>170)&(result[...,3]<70)).sum()),physical_ground_bank_pixels=int((marker>0).sum()),gate_rect_changed_pixels=changes,sha256=sha256(dst.read_bytes()).hexdigest())
        print(state,report[state],flush=True)
    # Coordinate west support with original intact color for its upper tower
    # face, retaining actual physical raw alpha and the new ground geometry.
    physically=np.array(support)
    actor_rgba=np.asarray(actor)
    crown_upper=np.zeros_like(gate);crown_lower=np.zeros_like(gate)
    ghost_field=np.zeros_like(gate)
    near_actor=np.asarray(packed(actor_plane.getchannel('A').filter(ImageFilter.MaxFilter(15)),row))>0
    for cell in row['cells']:
        X,Y,d=xy_for_cell(cell);r=np.s_[d[1]:d[3],d[0]:d[2]]
        crown_upper[r]=(Y<WEST_GROUND-62)&(Y>350)&(X>-1660)&(X<-1524)
        crown_lower[r]=(Y>=WEST_GROUND-62)&(Y<618)&(X>-1664)&(X<-1520)
        ghost_field[r]=(Y<WEST_GROUND-13)&(Y>350)&(X>-1664)&(X<-1520)
    sample=crown_upper&(actor_rgba[...,3]>240)&(base[...,3]>240)
    # Robust palette match, not a painted hole. Shape and texture remain actual
    # physical west tower/footing. Preserve exact stock color on the upper shaft
    # where the original tower was really visible, to keep mixed slices aligned.
    good=sample&(np.max(np.abs(actor_rgba[...,:3].astype('int16')-base[...,:3].astype('int16')),axis=2)<52)
    delta=np.rint(np.median(base[good,:3].astype('float32')-actor_rgba[good,:3].astype('float32'),axis=0)) if good.any() else np.zeros(3)
    delta=np.clip(delta,-16,16)
    physically[support_pixels,:3]=np.clip(physically[support_pixels,:3].astype('float32')+delta,0,255).astype('uint8')
    keep_exact=good&(actor_rgba[...,3]>245)
    physically[keep_exact,:3]=base[keep_exact,:3];physically[keep_exact,3]=actor_rgba[keep_exact,3]
    heavy=np.asarray(Image.open(export/'castle_1_heavy.png').convert('RGBA'))
    changed_heavy=(np.max(np.abs(heavy.astype('int16')-base.astype('int16')),axis=2)>15)
    newly_lost=(base[...,3]>170)&(heavy[...,3]<70)
    for state in ('even','odd','all'):
        ref=np.asarray(Image.open(a.previous/'export'/f'1_{state}.webp').convert('RGBA'))
        result=np.array(ref);old_cut=np.asarray(Image.open(a.previous/f'cutaway_{state}.png').convert('L')).copy()
        clear=old_cut.copy();same=(np.max(np.abs(ref.astype('int16')-base.astype('int16')),axis=2)<=27)&(base[...,3]>185)&(ref[...,3]>185)
        owned=np.zeros(gate.shape,bool)
        for cell in row['cells']:
            X,Y,d=xy_for_cell(cell);r=np.s_[d[1]:d[3],d[0]:d[2]]
            across=(X>=P.WEST+64)&(X<-32)&((Y<72)|(Y>=P.SPAN*.66-232))
            k=np.where(across,np.floor((X-P.WEST)/64),np.floor((Y+60)/(.66*64))).astype('int32')
            valid=(k>0)&(k<np.where(across,P.SIDE,P.FRONT)-1)
            parity=np.ones_like(valid) if state=='all' else (k%2==(state=='odd'))
            owned[r]=valid&parity
        editable=owned&~gate&~corner
        # Carry the new actual damaged core only on a surviving original
        # masonry surface, never over a fallen bank or transparent passage.
        carry=changed_heavy&same&(heavy[...,3]>=70)&editable&~actor_pixels
        result[carry,:3]=heavy[carry,:3]
        open_it=newly_lost&same&editable&~actor_pixels
        result[open_it]=0;clear[open_it]=255
        # Remove the R1 erroneously preserved floating crumb fringe immediately
        # outside the genuine tower actor. Replace only the actual physical
        # actor/plinth/ground rubble silhouette; all adjacent owner stages stay.
        ghost=editable&ghost_field&near_actor&~support_pixels
        result[ghost]=0;clear[ghost]=255
        restore=editable&support_pixels
        result[restore]=physically[restore];clear[restore]=0
        # A tower's physical grounded footprint must not be cut out by the
        # gate pair's cutaway compositor, even where its existing pair mask
        # precedence is maintained in the wall atlas.
        clear[support_pixels&owned]=0
        assert np.array_equal(result[gate],ref[gate])
        assert np.array_equal(result[~owned],ref[~owned])
        dst=export/f'1_{state}.webp';tmp=dst.with_suffix('.next.webp')
        Image.fromarray(result).save(tmp,lossless=True,quality=82,method=4,exact=True);tmp.replace(dst)
        Image.fromarray(clear).save(a.work/f'cutaway_{state}.png',compress_level=6)
        # Check inner lane stays open beside the static west tower at all
        # destroyed module positions, not across its intentionally standing body.
        lanes={}
        final=Image.fromarray(result)
        for k in range(10,17):
            if state!='all' and k%2!=(state=='odd'):continue
            y=k*64*.66-60
            aa=np.asarray(cut(final,row,(-1534,y,-1497,y+42)))[...,3]
            lanes[str(k)]=round(float((aa<70).mean()),4)
        changed_rects={}
        for key,v in envelopes.items():
            x,y,w,h=v['world_rect'];crop=(x,y,x+w,y+h)
            p0=np.asarray(cut(Image.fromarray(ref),row,crop));p1=np.asarray(cut(final,row,crop))
            changed_rects[key]=int(np.any(p0!=p1,axis=2).sum())
        report[state]=dict(restored_physical_west_pixels=int(restore.sum()),removed_old_actor_ghost_pixels=int((ghost&(ref[...,3]>0)).sum()),continued_live_surface_pixels=int(carry.sum()),new_holes=int(open_it.sum()),inner_west_lane_clear_ratio=lanes,gate_rect_changed_pixels=changed_rects,webp_sha256=sha256(dst.read_bytes()).hexdigest(),cutaway_sha256=sha256((a.work/f'cutaway_{state}.png').read_bytes()).hexdigest())
        print(state,report[state],flush=True)
    (a.work/'crown-r2-pack-qa.json').write_text(json.dumps(report,indent=2)+'\n')
    print('R2 packed 5 assets; gate owners preserved; west actor actual alpha and footing supplied.',flush=True)
if __name__=='__main__':main()
