"""Pack independent gate-pair actor colors, wall plates and depth visibility masks."""
import argparse
import base64
import json
import zlib
from pathlib import Path
import numpy as np
from PIL import Image
from scipy.ndimage import distance_transform_edt

p=argparse.ArgumentParser(description=__doc__)
for key in ('repo','pilot','raw','output'):
    p.add_argument('--'+key,type=Path,required=True)
p.add_argument('--castle',type=int,default=2)
p.add_argument('--gate-stock-owner',type=Path)
p.add_argument('--protected-support',type=Path,required=True)
p.add_argument('--protected-garden-dir',type=Path)
p.add_argument('--cleanup-report',type=Path,required=True)
p.add_argument('--skip-zero-cleanup',action='store_true',help='audit golden only; never production output')
p.add_argument('--ownership-only',action='store_true',help='generate the native L8 mask from intact geometry before wall baking')
GATES=('front9','front16','rear9','rear16')
WALLS=('intact','light','heavy','even','odd','all')
p.add_argument('--gates',nargs='+',default=GATES,choices=GATES)
a=p.parse_args()
a.output.mkdir(parents=True,exist_ok=True)
idx=json.loads((a.repo/'assets/art/fortress/keeps/keeps.json').read_text())
d=idx['density']
cells=idx[str(a.castle)]['cells']
stem=f'castle_{a.castle}_gate_pairs'

def load(path):
    with Image.open(path) as im:
        return np.asarray(im.convert('RGBA')).copy()

def patch(source,area,dims):
    wx,wy,ww,wh=area
    width,height=dims
    X,Y=np.meshgrid(wx+(np.arange(width)+.5)/d,wy+(np.arange(height)+.5)/d)
    out=np.zeros((height,width,4),np.uint8)
    for x,y,w,h,ax,ay in cells:
        own=(X>=x)&(X<x+w)&(Y>=y)&(Y<y+h)
        if not own.any():
            continue
        sx,sy=ax+(X[own]-x)*d-.5,ay+(Y[own]-y)*d-.5
        dx=np.floor(sx).astype(int)
        dy=np.floor(sy).astype(int)
        fx=(sx-dx)[:,None]
        fy=(sy-dy)[:,None]
        rs=ax+round(w*d)-1
        bt=ay+round(h*d)-1
        aa=source[np.clip(dy,ay,bt),np.clip(dx,ax,rs)]
        ab=source[np.clip(dy,ay,bt),np.clip(dx+1,ax,rs)]
        ba=source[np.clip(dy+1,ay,bt),np.clip(dx,ax,rs)]
        bb=source[np.clip(dy+1,ay,bt),np.clip(dx+1,ax,rs)]
        out[own]=np.rint((aa*(1-fx)+ab*fx)*(1-fy)+(ba*(1-fx)+bb*fx)*fy).astype(np.uint8)
    return out

def premix(one,two,mask):
    f=mask[...,None].astype(np.float32)/255
    x=one.astype(np.float32)
    y=two.astype(np.float32)
    ax=x[...,3:4]*(1-f)
    ay=y[...,3:4]*f
    alpha=ax+ay
    rgb=(x[...,:3]*ax+y[...,:3]*ay)/np.maximum(alpha,1e-8)
    return np.rint(np.concatenate((rgb,alpha),axis=2)).astype(np.uint8)

def sheet_bounds(images,columns):
    mx=max(w for w,h in images)
    my=max(h for w,h in images)
    return mx+4,my+4,Image.new('RGBA',(columns*(mx+4),(len(images)+columns-1)//columns*(my+4)))

def place(image,buf,x,y):
    h,w=buf.shape[:2]
    image.paste(Image.fromarray(buf),(x,y))
    return [x,y,w,h]

top=a.repo/'assets/art/fortress/keeps'
geo={g:json.loads((a.raw/g/'geometry.json').read_text()) for g in a.gates}
physical={g:tuple(v['pixels']) for g,v in geo.items()}
for g,v in geo.items():
    x,y,w,h=v['world_rect']
    assert physical[g]==(round(w*d),round(h*d))
    assert x+w<=max(c[0]+c[2] for c in cells)
slots={g:{'world_rect':geo[g]['world_rect'],'cells':[],'wall_cells':{},'visibility':{}} for g in a.gates}
intact=load(top/f'{a.castle}_intact.webp')
expected=intact.shape[:2]
owner_plane=load(a.gate_stock_owner) if a.gate_stock_owner else None
assert owner_plane is None or owner_plane.shape[:2]==expected
# Four subpixel rays classify physical stock ownership. Canonical ivy and filtered roof
# edges can extend a few pixels outside it. Remove only inherited alpha close to that
# actual footprint but separated from genuine wall-only geometry.
fringes={}
ownership={}
inherited={}
ruin_alpha_diagnostic={}
support_plane=np.asarray(Image.open(a.protected_support).convert('L'))
assert support_plane.shape==expected and support_plane.any()
support_rgba={}
for state in ("even","odd","all"):
    plane=support_plane
    if a.protected_garden_dir is not None:
        garden=np.asarray(Image.open(a.protected_garden_dir/f"west_garden_rim_{state}_native_L8.png").convert('L'))
        assert garden.shape==expected
        plane=np.maximum(plane,garden)
    q=np.zeros((*expected,4),np.uint8);q[...,3]=plane
    support_rgba[state]=q
for g in a.gates:
    ref0=patch(intact,slots[g]['world_rect'],physical[g])
    wall0=load(a.raw/g/'wall_intact.png')
    with np.load(a.raw/g/'mask_intact.npz') as f:
        old0=f['old']>0
    a0=load(a.raw/g/'actor_00.png')
    stock_distance=distance_transform_edt(~(old0|(a0[...,3]>0)))
    wall_distance=distance_transform_edt(wall0[...,3]==0)
    ghost=(ref0[...,3]>0)&(stock_distance<=8)&(wall_distance>1.5)
    fringes[g]=((distance_transform_edt(~ghost)<=2.1)&(stock_distance<=8)
                if ghost.any() else np.zeros_like(ghost))
    ownership[g]=old0 | (fringes[g] & (ref0[...,3]>0))
    inherited[g]=(ref0, stock_distance,
                  patch(owner_plane,slots[g]['world_rect'],physical[g])[...,0]
                  if owner_plane is not None else np.zeros(ref0.shape[:2],np.uint8))
if a.ownership_only:
    native=np.zeros(expected,np.uint8)
    for g in a.gates:
        local=ownership[g]
        gx,gy,gw,gh=geo[g]['world_rect']
        ph,pw=local.shape
        for cx,cy,cw,ch,ax,ay in cells:
            w,h=round(cw*d),round(ch*d)
            X,Y=np.meshgrid(cx+(np.arange(w)+.5)/d,cy+(np.arange(h)+.5)/d)
            inside=(X>=gx)&(X<gx+gw)&(Y>=gy)&(Y<gy+gh)
            u=np.floor((X[inside]-gx)*d).astype(int)
            v=np.floor((Y[inside]-gy)*d).astype(int)
            region=native[ay:ay+h,ax:ax+w]
            region[inside]=np.maximum(region[inside],255*local[np.clip(v,0,ph-1),np.clip(u,0,pw-1)])
    assert set(np.unique(native))<={0,255}
    dest=a.output/f'castle_{a.castle}_gate_owned.png'
    Image.fromarray(native).save(dest,optimize=True)
    print(dest,native.shape,int(np.count_nonzero(native)))
    raise SystemExit(0)

px,py,actors=sheet_bounds([physical[g] for g in a.gates for _ in range(16)],8)
for gi,g in enumerate(a.gates):
    for i in range(16):
        arr=load(a.raw/g/f'actor_{i:02}.png')
        n=gi*16+i
        assert arr.shape[:2]==physical[g][::-1] and arr[...,3].any(),(g,i)
        slots[g]['cells'].append(place(actors,arr,(n%8)*px+2,(n//8)*py+2))
actors.save(a.output/(stem+'.png'),optimize=True)
px,py,underlays=sheet_bounds([physical[g] for _ in WALLS for g in a.gates],len(a.gates))
for wi,wall in enumerate(WALLS):
    src=top/f'{a.castle}_intact.webp' if wall=='intact' else (
        a.pilot/'export'/f'castle_{a.castle}_{wall}.png' if wall in ('light','heavy')
        else a.pilot/'export'/f'{a.castle}_{wall}.webp')
    final=load(src)
    assert final.shape[:2]==expected
    for g in a.gates:
        with np.load(a.raw/g/f'mask_{wall}.npz',allow_pickle=False) as f:
            hide,old,cut=f['hide'],f['old'],f['cut']
            if a.castle != 1:
                with np.load(a.raw/g/'actor_depth.npz',allow_pickle=False) as actor_cache:
                    assert f['signature'].item()==actor_cache['signature'].item(),(g,wall)
        assert hide.shape==(16,*physical[g][::-1]) and old.shape==cut.shape==physical[g][::-1]
        assert hide.dtype==old.dtype==cut.dtype==np.uint8
        assert np.any(old),(g,wall)
        # A full breach can leave both gate actors unobstructed. The zero
        # visibility field is valid when the authored cut exists.
        assert np.any(hide) or (wall in ('even','odd','all') and np.any(cut)),(g,wall)
        color=load(a.raw/g/f'wall_{wall}.png')
        if wall in ('even','odd','all'):
            bank=load(a.raw/g/f'bank_{wall}.png')
            color=premix(color,bank,cut)
            # Do not erase genuine antialiased material merely because a
            # rendered color sample is tiny. The actual selected four rays
            # are an independent physical support witness.
            with np.load(a.raw/g/f'physical_zero_rays_{wall}.npz',allow_pickle=False) as proof:
                selected=np.where(proof['cut_subrays'],proof['bank_depth'],proof['static_depth'])
                actual_ray_hit=np.isfinite(selected).any(axis=-1)
            assert actual_ray_hit.shape==cut.shape
        ref=patch(final,slots[g]['world_rect'],physical[g])
        wall_guard=(distance_transform_edt(color[...,3]==0)>1.5 if np.any(color[...,3])
                    else np.ones(color.shape[:2],bool))
        clean=fringes[g]&wall_guard&(old==0)&(ref[...,3]>0)
        if wall in ('even','odd','all'):
            support=patch(support_rgba[wall],slots[g]['world_rect'],physical[g])[...,3]
            clean &= (support==0)&~actual_ray_hit
        keep=(old==0)&~clean
        plate=np.where(keep[...,None],ref,color)
        # Never extend a physical wall underlay into author-approved transparent gaps.
        # Preserve transparent RGB bytes of the reference for deterministic source comparisons.
        plate[ref[...,3]==0]=ref[ref[...,3]==0]
        assert np.array_equal(plate[keep],ref[keep])
        assert np.all(plate[clean,3]==0),(g,wall)
        print(g,wall,'removed inherited fringe pixels',int(clean.sum()))
        if wall in ('even','odd','all'):
            intact_patch, stock_distance, authored_owner=inherited[g]
            # Remove a stock roof/flag/tower edge only when this is actually
            # inherited art, and neither the physically rendered wall nor
            # the physically grounded bank occupies the pixel after carving.
            # A disconnected component alone is not evidence of hovering.
            same_stock=np.max(np.abs(ref.astype(np.int16)-intact_patch.astype(np.int16)),axis=2)<=17
            none_physical=(color[...,3]<=2)&~actual_ray_hit
            old_silhouette=(stock_distance<=6)&(intact_patch[...,3]>0)
            verified_erasure=(cut==255)&(authored_owner>0)
            # The actual R5 authored, fully open cut is authoritative. A
            # physical low bank/cap/footing must appear in its render or
            # protected alpha. If none exists, a legacy wall pixel is not
            # supported even when it was never a stock tower pixel.
            verified_open_cut=(cut==255)&none_physical
            orphan=(plate[...,3]>0)&none_physical&(old==0)&(
                (same_stock&old_silhouette) | verified_erasure | verified_open_cut)
            if a.castle != 2 or owner_plane is None or a.skip_zero_cleanup:
                orphan[:]=False
            # Full-value physical west support alpha comes from its genuine render,
            # not an inferred opaque bounding box. A roof/foot which is now grounded
            # is not a legacy orphan simply because it resembles a stock actor.
            orphan &= support==0
            assert not np.any(orphan & ((color[...,3]>2)|actual_ray_hit))
            plate[orphan]=0
            ruin_alpha_diagnostic[(g,wall)]=int(np.count_nonzero(orphan))
            clear=(cut==255)&(bank[...,3]==0)&(ref[...,3]==0)
            assert np.all(plate[clear,3]==0),(g,wall)
        gi=a.gates.index(g)
        slots[g]['wall_cells'][wall]=place(underlays,plate,gi*px+2,wi*py+2)
        blob=zlib.compress(hide.tobytes(),9)
        assert zlib.decompress(blob)==hide.tobytes()
        slots[g]['visibility'][wall]=base64.b64encode(blob).decode('ascii')
underlays.save(a.output/(stem+'_underlay.png'),optimize=True)
metadata={'density':d,'layered':1,'gates':slots,
          'stage_order':'4*near+far; 0 intact, 1 light, 2 heavy, 3 ruin',
          'visibility':'zlib uint8; 16 row-major actor-occlusion cells per wall source'}
(a.output/(stem+'.json')).write_text(json.dumps(metadata,indent=2)+'\n')
print('pack',len(slots),'gates;',actors.size,underlays.size,'; RGBA upper MiB',
      round(4*(actors.width*actors.height+underlays.width*underlays.height)/1048576,2))

a.cleanup_report.write_text(json.dumps({g+':'+w:n for (g,w),n in ruin_alpha_diagnostic.items()},indent=2)+'\n')
if ruin_alpha_diagnostic:
    print('Physically unsupported inherited pixels:',
          {a+':'+b:n for (a,b),n in ruin_alpha_diagnostic.items()})
