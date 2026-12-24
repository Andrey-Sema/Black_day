"""Only the two Star live atlases from two physically rendered R3 layers.
Previously accepted 3 breach WebPs and masks are immutable. Gate envelope RGBA
remains exactly equal to old reviewed stage; no tower/gate geometry substitution.
"""
from pathlib import Path
from hashlib import sha256
import argparse,json,os,sys
import numpy as np
from PIL import Image,ImageFilter
from shapely.geometry import Polygon,box
from shapely.ops import unary_union
from outer_star_r3_plan import projected
from outer_damage_pack import FULL,packed,draw_polygon,own_pixels,xy_for_cell,stitch_guard,composite_rgba
from outer_star_shoulder import gate_rects
from outer_damage_qa import cut

def main():
    cli=argparse.ArgumentParser()
    for key in ('recipes','source','work','previous','gate_owned','corner_only'):
        cli.add_argument('--'+key.replace('_','-'),type=Path,required=True)
    a=cli.parse_args();sys.path.insert(0,str(a.recipes.resolve()));import plan as P
    row=json.loads((a.source/'keeps.json').read_text())['2'];row['size']=(2560,1824)
    intact=Image.open(a.source/'2_intact.webp').convert('RGBA')
    original=np.asarray(intact)
    gate=np.asarray(Image.open(a.gate_owned).convert('L'))>0
    corner=np.asarray(packed(Image.open(a.corner_only).getchannel('A'),row))>0
    cfg=json.loads((a.work/'star_1.json').read_text())
    envelopes=list(gate_rects(cfg,row))
    protected=Image.new('L',FULL)
    for x,y,w,h in envelopes:draw_polygon(protected,box(x-1,y-1,x+w+1,y+h+1))
    pair=np.asarray(packed(protected,row))>0
    lock=gate|corner|pair
    # The frozen zero-HP sheet can retain a real roof/abutment. Don't introduce
    # new holes on pixels of the retained original masonry in any corresponding
    # rupture variant. Rubble of changed material needn't match the live top.
    unchanged=np.zeros(original.shape[:2],bool)
    for kind in ('even','odd','all'):
        ruin=np.asarray(Image.open(a.previous/f'2_{kind}.webp').convert('RGBA'))
        equal=(np.max(np.abs(ruin.astype('int16')-original.astype('int16')),axis=2)<=16)&(original[...,3]>185)
        for cell in row['cells']:
            X,Y,d=xy_for_cell(cell)
            side=(X>=P.WEST+64)&(X<-32)&((Y<72)|(Y>=P.SPAN*.66-232))
            index=np.where(side,np.floor((X-P.WEST)/64),np.floor((Y+60)/(.66*64))).astype('int32')
            valid=(index>0)&(index<np.where(side,P.SIDE,P.FRONT)-1)
            parity=np.ones_like(valid) if kind=='all' else (index%2==(kind=='odd'))
            rect=np.s_[d[1]:d[3],d[0]:d[2]];unchanged[rect]|=equal[rect]&valid&parity
    # R3 blend only a new physically baked local scar. Old scars elsewhere,
    # including arch details, remain cumulative into the already final ruins.
    output=a.work/'export';output.mkdir(exist_ok=True)
    report={}
    prevmask=None;lost=None
    for grade,name in [(1,'light'),(2,'heavy')]:
        p=json.loads((a.work/f'star_{grade}.json').read_text())
        mask=Image.new('L',FULL)
        for site in p['impact_sites']:
            poly=projected(Polygon(site['footprint']),site['side'],site['ceiling'])
            draw_polygon(mask,poly.intersection(own_pixels(P,site['side'],site['k'])))
        mask=np.asarray(packed(mask.filter(ImageFilter.GaussianBlur(.43)),row)).copy()
        if grade==2:np.maximum(mask,prevmask,out=mask)
        mask[lock|unchanged]=0
        stitch_guard(mask,row,P)
        prevmask=mask.copy()
        existing=Image.open(a.previous/f'castle_2_{name}.png').convert('RGBA')
        raw=packed(Image.open(a.work/f'live_{grade}.png').convert('RGBA'),row)
        result=np.array(composite_rgba(raw,existing,Image.fromarray(mask)))
        if grade==2:
            # R2's pair envelope owns already damaged translucent arch edges.
            # Keep those exact reviewed RGBA, not normalized dark zero bytes.
            result[lost&~lock]=0
            assert np.max(result[...,3][lost],initial=0)<70,'light hole was filled in heavy'
        else:lost=(original[...,3]>170)&(result[...,3]<70)
        old=np.asarray(existing)
        assert np.array_equal(result[lock],old[lock]),'protected roof, corner or full gate region changed'
        assert np.array_equal(original[gate],result[gate]),'original gate owner changed'
        filename=f'castle_2_{name}.png';temp=output/(filename+'.next')
        Image.fromarray(result).save(temp,format='PNG',compress_level=6);temp.replace(output/filename)
        report[name]=dict(total_geometric_mask=int((mask>0).sum()),
            extra_live_pixels=int(np.any(result!=old,axis=2).sum()),
            silhouette_open=int(((original[...,3]>170)&(result[...,3]<70)).sum()),
            sha256=sha256((output/filename).read_bytes()).hexdigest())
        for x,y,w,h in envelopes:
            rect=(x,y,x+w,y+h)
            assert cut(Image.fromarray(result),row,rect).tobytes()==cut(existing,row,rect).tobytes(),(grade,'pair rgba')
        print(name,report[name],flush=True)
    for name in ('2_even.webp','2_odd.webp','2_all.webp'):
        dest=output/name
        if not dest.exists():os.link(a.previous/name,dest)
        assert sha256(dest.read_bytes()).digest()==sha256((a.previous/name).read_bytes()).digest()
    (a.work/'live_pack_r3.json').write_text(json.dumps(report,indent=2)+'\n')
    print('R3: 8/8 envelope comparisons exact; 3/3 immutable rupture WebPs.')
if __name__=='__main__':main()
