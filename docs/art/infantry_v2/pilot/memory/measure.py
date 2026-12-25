"""Read-only atlas memory arithmetic from exact published W1/W2 manifests.
All source art is located by existing Git blob SHA, not changed staging paths.
No atlas is written.
"""
from pathlib import Path
import json, hashlib, math, csv
import numpy as np
from PIL import Image

import argparse
parser=argparse.ArgumentParser(__doc__)
parser.add_argument("--root",type=Path,required=True,help="exact #387 published tree root (commit 38a271c2...)")
parser.add_argument("--backup",type=Path,help="optional original factions directory with exact old files")
parser.add_argument("--out",type=Path,default=Path("."))
args=parser.parse_args()
root=args.root/"assets/art/units/army/factions"
man=json.loads((Path(__file__).parent/"published-runtime.json").read_text())
args.out.mkdir(parents=True,exist_ok=True)
def sha_bytes(path):
    b=path.read_bytes()
    return hashlib.sha1(f'blob {len(b)}\0'.encode()+b).hexdigest()
def pinned(f,name):
    k='assets/art/units/army/factions/'+f+'/'+name
    target=man[k]['sha']
    paths=[root/f/name]
    if args.backup is not None:paths.append(args.backup/f/name)
    for q in paths:
        if q.exists() and sha_bytes(q)==target:return q
    raise RuntimeError(f'No exact local file {k} ({target})')
def rows_frames(f,role,crop):
    x,y,w,h=crop
    sets=[]
    for view in ('','_front','_back'):
        for attack2 in (False,True):
            stem='unit_'+role+view+('_attack2' if attack2 else '')
            body=np.asarray(Image.open(pinned(f,stem+'_atlas.png')).convert('RGBA'))
            mask=np.asarray(Image.open(pinned(f,stem+'_mask.png')).convert('RGBA'))
            assert np.array_equal(body[...,3],mask[...,3])
            assert np.count_nonzero(mask[...,2])==0
            names=['attack2'] if attack2 else ['idle','walk','ready','attack','reload',*(['hit','death'] if not view else ['climb','hit'])]
            assert body.shape==(144*len(names),6*192,4)
            for r,name in enumerate(names):
                for col in range(6):
                    b=body[r*144:(r+1)*144,col*192:(col+1)*192]
                    m=mask[r*144:(r+1)*144,col*192:(col+1)*192]
                    alpha=b[...,3]
                    assert not alpha[:y].any() and not alpha[y+h:].any() and not alpha[:,:x].any() and not alpha[:,x+w:].any()
                    assert not m[alpha==0,:2].any()
                    bc=b[y:y+h,x:x+w].copy(); mc=m[y:y+h,x:x+w,:2].copy()
                    sets.append((view,name,col,b,m,bc,mc))
    assert len(sets)==144
    return sets
def pack(rects):
    # deterministic first-fit decreasing height shelf pack; no rotation.
    # Candidate texture widths in multiples of 64, actual height from sum rows.
    if not rects: return (0,0,0)
    best=None; ordered=sorted(rects,key=lambda a:(a[1],a[0]),reverse=True)
    # Try 256..2048 width; up to 4096 height, NPOT textures legal, no mipmaps.
    for W in range(math.ceil(max(w for w,h in rects)/64)*64,2049,64):
        shelves=[]; H=0
        for w,h in ordered:
            fits=[i for i,(used,th) in enumerate(shelves) if th>=h and used+w<=W]
            if fits:
                i=min(fits,key=lambda j:shelves[j][1]-h+(W-shelves[j][0]-w)/W)
                used,th=shelves[i]; shelves[i]=(used+w,th)
            else: shelves.append((w,h)); H+=h
        if H>4096: continue
        if best is None or W*H<best[0]:best=(W*H,W,H)
    assert best
    return best
def fmt_bytes(n):return n/1048576
def composite_gray(body):
    bg=np.array([110,120,95],dtype=np.float32)
    a=body[...,3:]/255.
    rgb=np.around(body[...,:3]*a+bg*(1-a)).astype(np.uint8)
    im=Image.fromarray(rgb,'RGB').convert('L').resize((94,71),Image.Resampling.LANCZOS)
    return np.asarray(im,dtype=np.int16)
def alpha_low(body):
    return np.asarray(Image.fromarray(body[...,3],'L').resize((94,71),Image.Resampling.LANCZOS))
def compare(a,b):
    la=composite_gray(a); lb=composite_gray(b)
    ma=alpha_low(a)>32; mb=alpha_low(b)>32
    union=ma|mb
    aa=np.abs(la-lb)
    n=max(int(union.sum()),1)
    return float(aa[union].mean()),float((ma&mb).sum()/n),float((aa[union]>16).sum()/n)
def mean_metric(a,b):
    return np.array([compare(x,y) for x,y in zip(a,b)]).mean(axis=0).tolist()
def metric(a,b):
    return dict(zip(['game_scale_gray_mae_255','alpha_iou','fraction_abs_diff_gt16'],mean_metric(a,b)))

roles=sorted({k.split('/')[-1].removeprefix('unit_').removesuffix('_crop.json') for k in man if k.endswith('_crop.json')})
assert len(roles)==20
result=[]; culture=[]
for role in roles:
    compiled={}
    for f in ('erenwald','sarven'):
        crop=json.loads(pinned(f,'unit_'+role+'_crop.json').read_text()); x,y,w,h=crop
        rows=rows_frames(f,role,crop); ordered={(v,a,c):b for v,a,c,b,*_ in rows}; compiled[f]=ordered
        raw_cells=set()
        # Padded variable sprite rectangles: 4px copied from original full crop around alpha
        # extent (clamp at original crop), plus 2px per edge independent gutter reserve.
        # Geometry/foot shadow stays original full logical quad; body and mask sample 0 outside.
        rects={}
        alpha_boxes={}
        outside_rgb_nonzero=0
        for v,a,c,b,m,bc,mc in rows:
            key=hashlib.sha256(bc.tobytes()+mc.tobytes()).digest()
            raw_cells.add(key)
            yy,xx=np.where(bc[...,3]>0)
            x0=max(0,int(xx.min())-4); y0=max(0,int(yy.min())-4)
            x1=min(w,int(xx.max())+1+4); y1=min(h,int(yy.max())+1+4)
            rr=(x1-x0+4,y1-y0+4)
            rects[key]=rr
            alpha_boxes[key]=(int(xx.max())-int(xx.min())+1,int(yy.max())-int(yy.min())+1)
            outside_rgb_nonzero += sum(int(np.count_nonzero(z[..., :3])) for z in (bc[:y0], bc[y1:], bc[y0:y1,:x0], bc[y0:y1,x1:]))
        unique=len(raw_cells)
        area,packw,packh=pack(list(rects.values()))
        dense=sum(a*b for a,b in rects.values())
        pre_gutter=sum((a-4)*(b-4) for a,b in rects.values())
        alpha_box_area=sum(a*b for a,b in alpha_boxes.values())
        side_width=w*6; side_height=h*24
        blocks=math.ceil(side_width/4)*math.ceil(side_height/4)*16
        # Use same exact dimensions for RGBA and RG planes, no mipmaps.
        cand=dict(role=role,faction=f,crop=crop,side_width=side_width,side_height=side_height,joined_width=side_width*2,
                  current_rgba_mib=fmt_bytes(w*h*144*8),body_rgba_mib=fmt_bytes(w*h*144*4),
                  mask_rg_mib=fmt_bytes(w*h*144*2),split_rg_mib=fmt_bytes(w*h*144*6),
                  attack2_savings_rgba_mib=fmt_bytes(w*h*18*8),attack2_savings_rg_mib=fmt_bytes(w*h*18*6),
                  bc7_or_etc2_color_rg8_mask_mib=fmt_bytes(blocks+w*h*144*2),
                  color_mask_block_compressed_mib=fmt_bytes(blocks*2),
                  exact_unique_cells=unique,exact_dedupe_fixedcell_rg_mib=fmt_bytes(w*h*unique*6),
                  rect_packed_size=[packw,packh],rect_packed_occupancy=dense/area,
                  rect_dense_pixels=dense,rect_gutter_pixels=dense-pre_gutter,rect_alpha_padding_pixels=pre_gutter-alpha_box_area,
                  rect_shelf_padding_pixels=area-dense,rect_alpha_box_pixels=alpha_box_area,discarded_transparent_rgb_nonzero_channels=outside_rgb_nonzero,
                  rect_packed_rg_mib=fmt_bytes(area*6),
                  rect_packed_rgba_mib=fmt_bytes(area*8),
                  attack2_metrics=metric([ordered[(v,'attack',i)] for v in ('','_front','_back') for i in range(6)],
                                         [ordered[(v,'attack2',i)] for v in ('','_front','_back') for i in range(6)]))
        mask_values=set()
        for *_,mc in rows:
            mask_values.update(np.unique(mc[...,0].astype('u2')*256+mc[...,1].astype('u2')).tolist())
        cand['unique_mask_pairs']=len(mask_values)
        result.append(cand)
    k=list(compiled['erenwald'])
    assert set(k)==set(compiled['sarven'])
    # all 144 same logical frames; not compare each crop coordinate, compare originals.
    culture.append(dict(role=role,**metric([compiled['erenwald'][v] for v in k],[compiled['sarven'][v] for v in k]),
                        optional_remove_sarven_rg_mib=next(q['split_rg_mib'] for q in result if q['role']==role and q['faction']=='sarven')))
    print(role,round(sum(q['rect_packed_rg_mib'] for q in result if q['role']==role),2),flush=True)

sums={k:sum(x[k] for x in result) for k in result[0] if k.endswith('_mib')}
summary=dict(appearances=len(result),crops_verified=40,color_and_mask_files_verified=480,
             body_cells=40*144,totals=sums,rows=result,culture_metrics=culture,
             note='All memory estimates exclude driver overhead and engine/other assets. No VRAM or FPS measured.')
(args.out/'results.json').write_text(json.dumps(summary,indent=2)+'\n')
with (args.out/'appearances.csv').open('w',newline='') as f:
    fields=['role','faction','crop','side_width','side_height',*[k for k in result[0] if k.endswith('_mib')],'exact_unique_cells','unique_mask_pairs','rect_packed_size','rect_packed_occupancy','rect_dense_pixels','rect_gutter_pixels','rect_alpha_padding_pixels','rect_shelf_padding_pixels','rect_alpha_box_pixels','discarded_transparent_rgb_nonzero_channels','attack2_metrics']
    wr=csv.DictWriter(f,fieldnames=fields,extrasaction='ignore');wr.writeheader();wr.writerows(result)
print(json.dumps(sums,indent=2))
print('closest attack', sorted([(x['attack2_metrics']['game_scale_gray_mae_255'],x['role'],x['faction'],x['attack2_savings_rg_mib'],x['attack2_metrics']) for x in result])[:8])
print('closest culture',sorted(culture,key=lambda x:x['game_scale_gray_mae_255'])[:6])
