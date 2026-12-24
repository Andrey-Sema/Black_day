"""Check the exact ray-backed Crown gate underlay; do not erase a QA flag.

An isolated projected stone may be valid ground rubble. A strong inherited
pixel in a fully open cut, without any real ray, stock, or protected support,
is separated from genuine antialiased colour and from an actual stone.
"""
import argparse
import ast
import json
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw
from scipy import ndimage

p=argparse.ArgumentParser(description=__doc__)
for k in ('repo','packer','pilot','raw','packed','prior','owner','support','out'):
    p.add_argument('--'+k,type=Path,required=True)
p.add_argument('--only-state',choices=('even','odd','all'))
a=p.parse_args();a.out.mkdir(parents=True,exist_ok=True)
idx=json.loads((a.repo/'assets/art/fortress/keeps/keeps.json').read_text())
fn=next(n for n in ast.parse(a.packer.read_text()).body if isinstance(n,ast.FunctionDef) and n.name=='patch')
scope={'np':np,'cells':idx['1']['cells'],'d':idx['density']}
exec(compile(ast.Module([fn],[]),str(a.packer),'exec'),scope)
project=scope['patch']


def rgba(path):
    return np.asarray(Image.open(path).convert('RGBA')).copy()


def plane(path):
    L=np.asarray(Image.open(path).convert('L'))
    q=np.zeros((*L.shape,4),np.uint8);q[...,3]=L;return q


def crops(path):
    stem=path/'castle_1_gate_pairs'
    return json.loads(stem.with_suffix('.json').read_text())['gates'],rgba(stem.with_name(stem.name+'_underlay.png'))


def crop(im,r):
    x,y,w,h=r;return im[y:y+h,x:x+w].copy()


def components(mask):
    labels,_=ndimage.label(mask,np.ones((3,3),np.uint8))
    cells=np.bincount(labels.ravel());out=[]
    for i,region in enumerate(ndimage.find_objects(labels),1):
        if region is None:continue
        y,x=region
        out.append({'count':int(cells[i]),'xyxy':[x.start,y.start,x.stop,y.stop]})
    return sorted(out,key=lambda q:q['count'],reverse=True)


new,npic=crops(a.packed);old,opic=crops(a.prior)
owner_native=plane(a.owner);support_native=plane(a.support)
report={};unbacked_total=0
for gate in ('front9','front16','rear9','rear16'):
    row=new[gate];geo=row['world_rect'];dims=row['cells'][0][2:]
    owner=project(owner_native,geo,dims)[...,3]
    support=project(support_native,geo,dims)[...,3]
    for state in ((a.only_state,) if a.only_state else ('even','odd','all')):
        raw=a.raw/gate
        prior=crop(opic,old[gate]['wall_cells'][state]);plate=crop(npic,row['wall_cells'][state])
        native=project(rgba(a.pilot/'export'/f'1_{state}.webp'),geo,dims)
        bank=rgba(raw/f'bank_{state}.png')
        with np.load(raw/f'mask_{state}.npz',allow_pickle=False) as f:
            cut,stock=f['cut'],f['old']
        with np.load(raw/f'physical_zero_rays_{state}.npz',allow_pickle=False) as f:
            selected=np.isfinite(np.where(f['cut_subrays'],f['bank_depth'],f['static_depth'])).any(axis=-1)
        eligible=(cut==255)&(stock==0)&(support==0)&~selected
        no_colour=eligible&(bank[...,3]<=2)
        aa=eligible&(bank[...,3]>2)&(bank[...,3]<112)
        before=(prior[...,3]>=112)&no_colour
        after=(plate[...,3]>=112)&no_colour
        suspect=(plate[...,3]>=112)&(native[...,3]>=112)&aa
        unbacked_total+=int(after.sum())
        report[f'{gate}:{state}']={
            'strong_prior_pixels_with_no_bank_or_selected_ray':int(before.sum()),
            'strong_candidate_pixels_with_no_bank_or_selected_ray':int(after.sum()),
            'inherited_opaque_over_actual_low_aa_candidates':int(suspect.sum()),
            'candidate_stock_owned':int(np.count_nonzero(suspect&(owner>0))),
            'candidate_components':components(suspect),
        }
        # All coloured rectangles are review markers only, never texture edits.
        h,w=plate.shape[:2]
        im=Image.fromarray(plate)
        page=Image.new('RGB',(w*3,h),'#6e785f');d=ImageDraw.Draw(page)
        im0=Image.fromarray(prior);page.paste(im0,(0,0),im0)
        page.paste(im,(w,0),im)
        page.paste(im,(2*w,0),im)
        for q in components(suspect):
            x,y,x1,y1=q['xyxy'];d.rectangle((2*w+x-1,y-1,2*w+x1,y1),outline=(235,90,45))
        page.save(a.out/f'{gate}-{state}-review.png')
summary={'scope':'actual all-cut selected physical rays + independent bank alpha/support; review flags alone are not proof of floating ground stones',
         'strong_unbacked_after':unbacked_total,'pairs':report}
(a.out/'crown-r2-unsupported-source-audit.json').write_text(json.dumps(summary,indent=2)+'\n')
print(json.dumps({'strong_unbacked_after':unbacked_total,'cases':len(report),
                  'actual_low_aa_review_candidates':sum(v['inherited_opaque_over_actual_low_aa_candidates'] for v in report.values())},indent=2))
raise SystemExit(0 if unbacked_total==0 else 1)
