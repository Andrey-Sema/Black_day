"""Review the trailing edge of a true adjacent-ruin pair in Crown.

Screening only: a parity atlas can still include the wall of a hypothetical
standing next module in its final projected texel row. A candidate is strong
opacity without a bank/actor at that row, with no actual bank in the ALL
alternative. Do not confuse a physically supported standing tower with this
screen, and never opt a whole castle into another source without further proof.
"""
import argparse,base64,json,zlib
from pathlib import Path
import numpy as np
from PIL import Image,ImageDraw

p=argparse.ArgumentParser(description=__doc__)
for k in ('packed','raw','out'):p.add_argument('--'+k,type=Path,required=True)
a=p.parse_args();a.out.mkdir(parents=True,exist_ok=True)
stem=a.packed/'castle_1_gate_pairs';meta=json.loads(stem.with_suffix('.json').read_text())['gates']
actors=Image.open(stem.with_suffix('.png')).convert('RGBA');under=Image.open(stem.with_name(stem.name+'_underlay.png')).convert('RGBA')

def crop(im,r):
    x,y,w,h=r;return np.asarray(im.crop((x,y,x+w,y+h))).astype(np.int64)

def composite(key,state,index):
    m=meta[key];A=crop(actors,m['cells'][index]);B=crop(under,m['wall_cells'][state]);h,w=A.shape[:2]
    hide=np.frombuffer(zlib.decompress(base64.b64decode(m['visibility'][state])),np.uint8).reshape(16,h,w)[index]
    av=(A[...,3]*(255-hide.astype(np.int64))+127)//255
    wa=av*255;wb=B[...,3]*(255-av);tot=wa+wb
    rgb=(A[...,:3]*wa[...,None]+B[...,:3]*wb[...,None]+tot[...,None]//2)//np.maximum(tot[...,None],1)
    return np.concatenate((rgb,((tot+127)//255)[...,None]),axis=-1).astype(np.uint8),av

def bank(key,state):
    r=a.raw/key
    im=np.asarray(Image.open(r/f'bank_{state}.png').convert('RGBA'))
    with np.load(r/f'physical_zero_rays_{state}.npz',allow_pickle=False) as f:
        hit=(f['cut_subrays']&np.isfinite(f['bank_depth'])).any(axis=-1)
        cut=f['cut_subrays'].sum(axis=-1)
    return (hit&(im[...,3]>=16)),cut

def runs(row):
    q=np.pad(row.astype(np.int8),(1,1));starts=np.where(np.diff(q)==1)[0];ends=np.where(np.diff(q)==-1)[0]
    return [(int(x),int(y)) for x,y in zip(starts,ends) if y-x>=8]

report={}
for key,c in (('front9',9),('front16',16),('rear9',9),('rear16',16)):
    m=meta[key];w,h=m['cells'][0][2:];Y=m['world_rect'][1]+(np.arange(h)+.5)/1.5
    bands=np.floor((Y+60)/(.66*64)).astype(int)
    actual={s:bank(key,s) for s in ('even','odd','all')}
    for i in (5,10,11,14,15):
        sources={s:composite(key,s,i) for s in ('intact','heavy','even','odd','all')}
        for normal in ('intact','heavy'):
            for pair in ((c-2,c-1),(c+1,c+2),(c-1,c),(c,c+1)):
                k=pair[0];state='odd' if k%2 else 'even'
                if not np.any(bands==k):continue
                im=sources[normal][0].copy();im[bands==k]=sources[state][0][bands==k];im[bands==k+1]=sources['all'][0][bands==k+1]
                end=np.flatnonzero(bands==k)[-1]
                A,av=sources[state];B,bv=sources['all'];phys,cut=actual[state];other,_=actual['all']
                # Exclude all genuine bank/actor coverage. ALL must remove
                # the screened opacity, not merely recolour a real surface.
                candidate=(A[end,:,3]>=112)&(B[end,:,3]<40)&(av[end]<16)&(bv[end]<16)&~phys[end]&~other[end]&(cut[end]>0)
                spans=runs(candidate)
                if spans:
                    name=f'{key}_{i}_{normal}_{k}_{k+1}'
                    report[name]={'gate':key,'pair_slot':i,'normal':normal,'ruined_modules':list(pair),
                                  'row':int(end),'source':state,'long_groups':spans,'total_long':sum(y-x for x,y in spans)}
                    q=Image.fromarray(im);page=Image.new('RGB',(w,h),'#6e785f');page.paste(q,(0,0),q);d=ImageDraw.Draw(page)
                    for l,r in spans:d.rectangle((l-1,end-1,r,end+1),outline='#e3a150')
                    page.save(a.out/f'{name}.png')
out={'scope':'actual selected bank rays and visible actor plus alternate source; screen only, not acceptance or auto edit','cases_with_long_screened_runs':len(report),'cases':report}
(a.out/'crown-r2-mixed-boundary-screen.json').write_text(json.dumps(out,indent=2)+'\n')
print('Crown mixed adjacent trailing-row long-screen cases',len(report))
