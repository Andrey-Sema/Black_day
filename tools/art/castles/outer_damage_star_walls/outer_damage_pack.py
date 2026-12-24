"""Publish castle-local Blender damage using the *existing* packed-cell registration.

The two live sheets are exact copies of the game's intact sheet outside their localized
physical slices. Front/rear breaks deliberately cut away the distant vertical end face
that projects over a ground opening: the tactical camera cannot otherwise see passage.
"""
import argparse
import json
import math
import random
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter
from shapely.geometry import MultiPoint, LineString, Point, Polygon, box
from shapely.ops import unary_union

D=1.5
OR=(1860,680)
FULL=(3480,3360)


def sheetmask(points):
    return [(round((x+OR[0])*D),round((y+OR[1])*D)) for x,y in points]


def composite_rgba(fg,bg,mask):
    """Feather in premultiplied space; return straight RGBA, with source exact outside."""
    a=np.asarray(fg);b=np.asarray(bg);m=np.asarray(mask);raw=np.array(bg)
    full=(m==255);raw[full]=a[full]
    edge=(m>0)&~full
    if edge.any():
        one=a[edge].astype(np.float32);two=b[edge].astype(np.float32);w=m[edge,None].astype(np.float32)/255
        aa=w*one[:,3:4];bb=(1-w)*two[:,3:4];den=aa+bb
        raw[edge,:3]=np.rint((aa*one[:,:3]+bb*two[:,:3])/np.maximum(den,1e-5)).clip(0,255).astype(np.uint8)
        raw[edge,3]=np.rint(den[:,0]).astype(np.uint8)
    raw[(raw[:,:,3]==0)&(m>0)]=0
    return Image.fromarray(raw)


def gate_owner(gate_all,tower,idx):
    """Generate union from gates' original mask and published world_rect, including at overlaps."""
    m=Image.new('L',idx['size']);src=Image.open(tower).convert('L')
    gates=json.loads(Path(gate_all).read_text())['gates']
    for v in gates.values():
        x,y,w,h=v['world_rect']; bb=tuple(round((p+o)*D) for p,o in zip((x,y,x+w,y+h),OR*2))
        layer=np.zeros((bb[3]-bb[1],bb[2]-bb[0]),np.uint8)
        for l,t,cw,ch in v['cells']:
            crop=src.crop((l,t,l+cw,t+ch)).resize((layer.shape[1],layer.shape[0]),Image.Resampling.NEAREST)
            np.maximum(layer,np.asarray(crop),out=layer)
        layer=Image.fromarray(layer)
        for x,y,w,h,ax,ay in idx['cells']:
            xx,yy,rr,bt=tuple(round((p+o)*D) for p,o in zip((x,y,x+w,y+h),OR*2))
            l,t,r,b=max(xx,bb[0]),max(yy,bb[1]),min(rr,bb[2]),min(bt,bb[3])
            if l>=r or t>=b:continue
            dest=(ax+l-xx,ay+t-yy,ax+r-xx,ay+b-yy)
            chunk=layer.crop((l-bb[0],t-bb[1],r-bb[0],b-bb[1]))
            m.paste(Image.fromarray(np.maximum(np.asarray(chunk),np.asarray(m.crop(dest)))),dest[:2])
    return m


def own_pixels(P, side, k):
    """Exact game draw region: vertical side + court work; side walls own columns."""
    if side in ('north','south'):
        left,right=P.WEST+k*64+1.5,min(-32,P.WEST+(k+1)*64)-1.5
        return box(left,-1400 if side=='north' else P.SPAN*.66-232,right,72 if side=='north' else 2200)
    top,bottom=k*64*.66-60+1.75,(k+1)*64*.66-60-1.75
    rear=side=='rear'
    outer=box(-2800 if rear else -32,top,P.WEST+64 if rear else 900,bottom)
    lo,hi=max(72,top),min(P.SPAN*.66-232,bottom)
    if lo<hi:
        return outer.union(box(P.WEST+64 if rear else -192,lo,P.WEST+224 if rear else -32,hi))
    return outer


def gate_pixels(P, gate):
    if gate['face'] in ('east','west'):
        return own_pixels(P,'rear' if gate['face']=='west' else 'front',int(gate['y']//64))
    return own_pixels(P,gate['face'],int((gate['x']-P.WEST)//64))


def draw_polygon(mask,g):
    if g.is_empty:return
    if g.geom_type=='Polygon':
        brush=ImageDraw.Draw(mask)
        brush.polygon(sheetmask(g.exterior.coords),fill=255)
        for ring in g.interiors:brush.polygon(sheetmask(ring.coords),fill=0)
    elif hasattr(g,'geoms'):
        for q in g.geoms:draw_polygon(mask,q)


def mask_for(stage, plan, idx,P):
    full=Image.new('L',FULL)
    start=P.WEST+P.MODULE
    end=-32
    for s in plan['impact_sites']:
        q=s['footprint']; z=s['ceiling']
        mask=MultiPoint([(x,-y*.66-h*.75) for x,y in q for h in (z-9,97)]).convex_hull.buffer(3,
          join_style='bevel')
        k,side=s['k'],s['side']
        # The north/south walls own a vertical screen column. East and west own
        # a 42.24-pixel band above the walkway, not a UV-cell or the ground Y.
        if side in ('front','rear'):
            ymin=k*64*.66-60+1.75;ymax=(k+1)*64*.66-60-1.75
            clip=box(-3000,ymin,500,ymax)
        else:
            clip=box(max(start,P.WEST+k*64)+1.5,-1400,min(end,P.WEST+(k+1)*64)-1.5,3000)
        if plan.get('debris_profile'):
            clip=own_pixels(P,side,k)
            draw_polygon(full,mask.intersection(clip))
        else:
            for p in [mask.intersection(clip)]:
                if p.geom_type=='Polygon' and not p.is_empty:
                    ImageDraw.Draw(full).polygon(sheetmask(p.exterior.coords),fill=255)
        # A separate small deposit is physically at ground level. Have no deposit
        # spill into an adjacent screen-band module. For front/rear it is omitted.
        if side not in ('front','rear'):
            x,y=s['center']; x+=s['outer'][0]*4; y+=s['outer'][1]*4
            lo,hi=sorted((x-s['width'],x+s['width']))
            geom=box(lo,-y*.66-6,hi,-y*.66+7).intersection(clip)
            if not geom.is_empty and geom.geom_type=='Polygon':
                ImageDraw.Draw(full).polygon(sheetmask(geom.exterior.coords),fill=255)
    for g in plan['gates']:
        vertical=g['face'] in ('east','west');h=96 if vertical else g['h'];w=72 if vertical else g['w']
        r=random.Random(round(g['x']*33+g['y']*7)+123)
        sg=1 if r.random()<.5 else -1
        centerx=g['x']+sg*w*.29
        centery=(g['y']+(42 if vertical else 48)-3)*.66-h*.75
        rw=w*(.23 if stage==1 else .34)
        p=[(centerx-rw,centery-12),(centerx+rw,centery-12),(centerx+rw,centery+5),
           (centerx+rw*.4,centery+(10 if stage==1 else 20)),(centerx-rw,centery+4)]
        if plan.get('debris_profile'):draw_polygon(full,Polygon(p).intersection(gate_pixels(P,g)))
        else:ImageDraw.Draw(full).polygon(sheetmask(p),fill=255)
    return full.filter(ImageFilter.GaussianBlur(.55))


def archmask(stage,plan,P=None):
    m=Image.new('L',FULL)
    for g in plan['gates']:
        vertical=g['face'] in ('east','west'); w=72 if vertical else g['w'];h=96 if vertical else g['h']
        r=random.Random(round(g['x']*33+g['y']*7)+123);sg=1 if r.random()<.5 else -1
        x=g['x']+sg*(w*.23 if vertical else 16)
        z=h-17 if vertical else 53
        y=(g['y']+(42 if vertical else 49.5))*.66-z*.75
        wx=(6 if stage==1 else 11) if vertical else (7 if stage==1 else 12)
        wy=5 if stage==1 else 9
        q=sheetmask([(x-wx,y-wy),(x+wx,y+wy)])
        if plan.get('debris_profile') and P:
            shape=Point(x,y).buffer(1,quad_segs=20)
            from shapely.affinity import scale
            draw_polygon(m,scale(shape,wx,wy,origin=(x,y)).intersection(gate_pixels(P,g)))
        else:
            ImageDraw.Draw(m).ellipse([q[0],q[1]],fill=255)
    return m.filter(ImageFilter.GaussianBlur(.55))


def packed(im,row):
    full=Image.new(im.mode,row['size'])
    for x,y,w,h,l,t in row['cells']:
        # Crops use round of each absolute endpoint (not round of the local extent).
        b=tuple(round((u+o)*D) for u,o in zip((x,y,x+w,y+h),OR*2))
        full.paste(im.crop(b),(l,t))
    return full


def xy_for_cell(grid):
    x,y,w,h,l,t=grid
    rw=round((x+w+OR[0])*D)-round((x+OR[0])*D)
    rh=round((y+h+OR[1])*D)-round((y+OR[1])*D)
    X=(np.arange(rw)+round((x+OR[0])*D)+.5)/D-OR[0]
    Y=(np.arange(rh)+round((y+OR[1])*D)+.5)/D-OR[1]
    return X[None,:],Y[:,None],(l,t,l+rw,t+rh)


def stitch_guard(coverage,row,P):
    # Absolute camera-space ownership, not packed-cell edges: E/W bands run across
    # multiple packed cells and a packed N/S cell can contain an E/W tower.
    for cell in row['cells']:
        X,Y,d=xy_for_cell(cell)
        across=(X>=P.WEST+64)&(X< -32)&((Y<72)|(Y>=P.SPAN*.66-232))
        u=(X-P.WEST)/64;v=(Y+60)/(64*.66)
        dist=np.where(across,np.abs(u-np.rint(u))*64,np.abs(v-np.rint(v))*64*.66)
        margin=coverage[d[1]:d[3],d[0]:d[2]]
        # A pair of bilinear samples stays identical across an arbitrary mixed
        # neighbour. Smoothly recover the authored scar over the next 2 pixels.
        fade=np.clip((dist-.95)/1.75,0,1);fade=fade*fade*(3-2*fade)
        margin[:]=np.rint(margin*fade).astype(np.uint8)


def breaches(ref, allref, orig, idx, profile, i, variant, protected, P, lost, reveal=None, previous=None):
    # Work on this exact hand-authored variant. Never substitute intact masonry,
    # never redraw a healthy neighbour, and never move an atlas island.
    result=ref.copy()
    changes=[]
    mass=unary_union([p for p,h,_ in profile.masses if h==P.HEIGHT])
    for grid in idx['cells']:
        X,Y,dest=xy_for_cell(grid)
        mreg=np.zeros((dest[3]-dest[1],dest[2]-dest[0]),dtype=np.uint8)
        rgba=np.array(ref.crop(dest));original=rgba.copy()
        src=np.asarray(orig.crop(dest)).astype(np.int16)
        fixed=np.asarray(protected.crop(dest))>0 if protected else np.zeros(rgba.shape[:2],bool)
        for side in ('front','rear'):
            for k in range(1,P.FRONT-1):
                if variant!='all' and k%2!=(variant=='odd'):continue
                # Same ragged course ends across the three sheets; the all texture
                # has a slightly lower bank at its ends as neighbours no longer stand.
                y0=k*P.MODULE*.66-60; band=P.MODULE*.66
                if Y[-1,0]<y0 or Y[0,0]>y0+band:continue
                t=(Y-y0)/band
                sec=LineString([(-3600,(k+.5)*P.MODULE),(800,(k+.5)*P.MODULE)])
                s=mass.intersection(sec).intersection(box(-280,-3000,350,3000) if side=='front'
                         else box(P.WEST-320,-3000,P.WEST+100,3000))
                if s.is_empty:continue
                l,_,r,_=s.bounds
                if X[0,0]>r+7 or X[0,-1]<l-7:continue
                # Existing ruin source contains real shaded blocks from the same
                # castle. Keep the abutment stones and occasional loose blocks.
                seed=(i*913+k*879+(0 if side=='front' else 1499))
                rr=random.Random(seed)
                phase=rr.uniform(0,6)
                qx=np.floor(X/3.0)*3.0
                left=.19+.048*np.sin(qx*.13+phase)+.029*np.cos(qx*.28+phase)
                right=.81+.052*np.cos(qx*.16+phase)-.031*np.sin(qx*.23+phase)
                # A ruined vertical band can use ODD/EVEN even with its forward
                # neighbour also ruined. A full-width top/bottom sill then hangs
                # across the double breach. Keep only isolated lateral brick teeth,
                # never a cross-wall lamella. All receives ground rubble only.
                if i==2 and variant!='all':
                    edge=np.minimum(abs(qx-l),abs(qx-r))
                    tooth=np.clip((7.5-edge)/7.5,0,1)
                    left=np.minimum(left,.10*tooth)
                    right=np.maximum(right,1-.09*tooth)
                if variant=='all':
                    left=np.full(qx.shape,0.0);right=np.full(qx.shape,1.0)
                region=(X>l-13)&(X<r+13)&(t>left)&(t<right)
                for j in range(0 if variant=='all' else 4):
                    # A trickle of marginal stones, never a continuous sill.
                    cx=rr.uniform(l,r);cy=rr.choice((.23,.77))+rr.uniform(-.06,.06)
                    dx=(X-cx)/rr.uniform(1.5,3.6);dy=(t-cy)*band/rr.uniform(1.2,2.6)
                    region&=(dx*dx+dy*dy>1)
                # Regions visually identical to intact castle are static decorations
                # if located outside its curtain. Preserve those roofs and entire
                # turret ownership; do not paste intact or the auxiliary fallen sheet.
                eq=np.max(np.abs(rgba[:,:,:3].astype(np.int16)-src[:,:,:3]),axis=2)<18
                outside=False
                for tw in profile.towers:
                    if abs(tw['x']-(l+r)*.5)>tw['r']+(r-l)*.5+8:continue
                    if tw.get('key','')[:4] in ('fron','rear'):continue
                    R=tw['r']+3;yt=tw['y']*.66
                    outside=outside|((abs(X-tw['x'])<R)&(Y<yt+R*.66+3)&(Y>yt-tw['h']*.75-R*1.8-4))
                mreg[region&~(eq&outside)]=255
                region&=~(fixed|(eq&outside))
                # No texture, dust or opaque colour under the breach. Ground shows
                # through; only the physically baked sparse banks are retained.
                rraster=np.asarray(allref.crop(dest))
                count=int(np.count_nonzero(region&(rgba[:,:,3]>180)))
                if count:changes.append((side,k,count))
                rgba[region]=rraster[region]
        if lost is not None:
            # Existing destroyed sheets alternate: do not touch the opposite,
            # healthy parity. Every revealed hole stays open in the same owner.
            lx=dest[0]; ty=dest[1]
            lostpx=lost[ty:dest[3],lx:dest[2]]
            # CastleArt.areas partitions side columns and up-facing E/W bands.
            across=(X>=P.WEST+64)&(X< -32)&((Y<72)|(Y>=P.SPAN*.66-232))
            place=np.where(across,np.floor((X-P.WEST)/64),np.floor((Y+60)/(.66*64))).astype(int)
            valid=(place>0)&(place<np.where(across,P.SIDE,P.FRONT)-1)
            parity=np.ones_like(valid) if variant=='all' else (place%2==(variant=='odd'))
            if i==2 and previous is not None:
                # Some N/S gatehouses and inner gate coping genuinely survive at
                # zero wall HP. Carry the existing heavy damage in the pixels of
                # their still-matching original stone, not onto rubble/new terrain.
                oldsurf=np.asarray(orig.crop(dest)).astype(np.int16)
                heavy=np.asarray(previous.crop(dest)).astype(np.int16)
                kept=(np.max(np.abs(rgba[:,:,:3].astype(np.int16)-oldsurf[:,:,:3]),axis=2)<42)
                aged=(np.max(np.abs(heavy[:,:,:3]-oldsurf[:,:,:3]),axis=2)>9)
                carry=kept&aged&(rgba[:,:,3]>190)&(oldsurf[:,:,3]>190)&(heavy[:,:,3]>190)&valid&parity&~fixed
                rgba[carry,:3]=heavy[carry,:3]
            rgba[lostpx&valid&parity&~fixed]=0
            mreg[lostpx&valid&parity]=255
        result.paste(Image.fromarray(rgba),dest[:2])
        if reveal is not None:reveal.paste(Image.fromarray(mreg),dest[:2])
    return result,changes


def physical_ruin(ref,raw,row,P,variant,gate_owned,corner):
    """Use the new, expanded geometry only where the destroyed N/S module owns art."""
    pic=np.array(ref);new=np.asarray(packed(raw,row));lock=(np.asarray(gate_owned)>0)|corner
    n=0
    for cell in row['cells']:
        X,Y,d=xy_for_cell(cell)
        which=np.floor((X-P.WEST)/64).astype(int)
        on_side=(X>=P.WEST+64)&(X<-32)&((Y<72)|(Y>=P.SPAN*.66-232))
        valid=on_side&(which>0)&(which<P.SIDE-1)
        parity=np.ones_like(valid) if variant=='all' else (which%2==(variant=='odd'))
        dst=np.s_[d[1]:d[3],d[0]:d[2]]
        changed=valid&parity&~lock[dst]
        n+=int(np.any(pic[dst]!=new[dst],axis=-1)[changed].sum())
        pic[dst][changed]=new[dst][changed]
    print(variant,'expanded physical N/S affected px',n,flush=True)
    return Image.fromarray(pic)


def main():
    a=argparse.ArgumentParser();a.add_argument('id',type=int);a.add_argument('--source',type=Path,required=True)
    a.add_argument('--work',type=Path,required=True);a.add_argument('--output',type=Path,required=True)
    a.add_argument('--recipes',type=Path,default=Path(__file__).resolve().parent)
    a.add_argument('--gate-owned',type=Path);a.add_argument('--gate-json',type=Path);a.add_argument('--gate-mask',type=Path)
    a.add_argument('--breach-only',action='store_true'); a.add_argument('--physical-ruins',action='store_true'); f=a.parse_args()
    sys.path.insert(0,str(f.recipes.resolve()));import plan as P
    src=f.source;out=f.output;out.mkdir(parents=True,exist_ok=True)
    cfg=json.loads((src/'keeps.json').read_text());assert cfg['density']==D
    row=cfg[str(f.id)]; keep=row['name'];c=P.PLANS[keep]()
    img=Image.open(src/f'{f.id}_intact.webp').convert('RGBA');row['size']=img.size
    fixed=Image.open(f.gate_owned).convert('L') if f.gate_owned else gate_owner(f.gate_json,f.gate_mask,row)
    assert fixed.size==img.size
    corner_file=f.work/'corner_only_L8.png'
    corner_plane=Image.open(corner_file).convert('L') if corner_file.is_file() else Image.open(f.work/'corner_only.png').convert('RGBA').getchannel('A')
    corner=np.asarray(packed(corner_plane,row))>0
    lost=None
    if not f.breach_only:
        base=np.asarray(img)
        for s,name in [(1,'light'),(2,'heavy')]:
            case=json.loads((f.work/f'{keep}_{s}.json').read_text())
            raw=Image.open(f.work/f'live_{s}.png').convert('RGBA');assert raw.size==FULL,raw.size
            action=np.array(packed(mask_for(s,case,row,P),row));action[np.asarray(fixed)>0]=0
            # A corner's bounding box includes up to four other live wall bands.
            # Reserve only the actual distinct projected corner silhouette.
            action[corner]=0
            arches=archmask(s,case,P)
            aux=f.work/f'gate_detail_{s}.png'
            if aux.exists():
                detail=Image.open(aux).convert('RGBA')
                raw=composite_rgba(detail,raw,arches)
            # The localized detail pass changes only real face blocks and ring stones;
            # shadow-contours of the twin turrets keep mask precedence.
            am=np.asarray(packed(arches,row))
            np.maximum(action,am,out=action)
            action[(np.asarray(fixed)>0)|corner]=0
            stitch_guard(action,row,P)
            live=packed(raw,row)
            revised=np.array(composite_rgba(live,img,Image.fromarray(action))); alpha=revised[...,3]
            if s==1:lost=(base[...,3]>170)&(alpha<70)
            else:revised[lost]=[0,0,0,0]
            # At this stage original covered no previous holes at the next stage.
            Image.fromarray(revised).save(out/f'castle_{f.id}_{name}.png',compress_level=6)
            print(s, 'diff',int(np.any(base!=revised,axis=2).sum()),'real silhouette removed',
                int(((base[...,3]>170)&(alpha<70)).sum()),flush=True)
    lightpath=out/f'castle_{f.id}_light.png'
    heavypath=out/f'castle_{f.id}_heavy.png'
    if lightpath.exists() and heavypath.exists():
        lost=(np.asarray(img)[...,3]>170)&(np.minimum(np.asarray(Image.open(lightpath))[...,3],
                                                np.asarray(Image.open(heavypath))[...,3])<70)
    allref=packed(Image.open(f.work/'low_banks.png').convert('RGBA'),row)
    previous=Image.open(heavypath).convert('RGBA') if f.id==2 and heavypath.exists() else None
    for name in ('even','odd','all'):
        ref=Image.open(src/f'{f.id}_{name}.webp').convert('RGBA');assert ref.size==img.size
        if f.physical_ruins and f.id>1:
            physical=Image.open(f.work/f'ruin_{name}.png').convert('RGBA')
            assert physical.size==FULL,physical.size
            ref=physical_ruin(ref,physical,row,P,name,fixed,corner)
        reveal=Image.new('L',img.size)
        locked=(Image.fromarray(np.maximum(np.asarray(fixed),corner.astype(np.uint8)*255))
                if f.id>1 else fixed)
        new,changes=breaches(ref,allref,img,row,c,f.id,name,locked,P,lost,reveal,previous)
        reveal.save(f.work/f'cutaway_{name}.png',compress_level=6)
        assert changes, f'no actual opened passage: {name}'
        new.save(out/f'{f.id}_{name}.webp',lossless=True,quality=82,method=4,exact=True)
        print(name,'freshly cleared opaque px',sum(v for _,_,v in changes),
              'distinct opened bands',len(set((d,k) for d,k,n in changes)),flush=True)

    if f.id==2:
        from outer_star_shoulder import shoulder
        from outer_star_spines import spines
        if not f.breach_only:
            tempo=out/'castle_2_light_refine.png'
            shoulder(f.work,src,fixed,f.recipes,lightpath,heavypath,tempo)
            tempo.replace(lightpath)
        walls=out/'2_all.webp';tempo=out/'2_all_refine.webp'
        spines(f.work,src,fixed,walls,tempo)
        tempo.replace(walls)


if __name__=='__main__':main()
