"""Cross-check transparent shader-shadow extent before cropping the rendered quad."""
from argparse import ArgumentParser
from math import ceil, floor, hypot
from pathlib import Path
import json
PIVOT=(64,121)
BASE=(192,144)
SCALE=.49

def cast_bounds():
    # soldiers.gdshader::foot_shadow, foot infantry unit scale=(1,1).
    # The caster ellipse satisfies ((x-7)/18.5)^2+((y-1-.24*x)/5.1)^2<1.
    # Maximum |x| over both mirrored directions includes the +X cast.
    body_max=max(abs(2.5-11.5),abs(2.5+11.5),abs(7-18.5),abs(7+18.5))
    radius=hypot(18.5*.24,5.1)
    y_center=1+.24*7
    low=min(-3.6,y_center-radius)
    high=max(3.6,y_center+radius)
    return [floor(PIVOT[0]-body_max/SCALE),floor(PIVOT[1]+low/SCALE),
            ceil(PIVOT[0]+body_max/SCALE)+1,ceil(PIVOT[1]+high/SCALE)+1]

def expand(rect,pad=0):
    x,y,w,h=rect
    l,t,r,b=cast_bounds()
    l,t=max(0,min(x,l-pad)),max(0,min(y,t-pad))
    r,b=min(BASE[0],max(x+w,r+pad)),min(BASE[1],max(y+h,b+pad))
    return [l,t,r-l,b-t]

if __name__=='__main__':
    p=ArgumentParser(description=__doc__)
    p.add_argument('atlas_audit',type=Path)
    p.add_argument('--pad',type=int,default=0)
    q=p.parse_args()
    data=json.loads(q.atlas_audit.read_text())
    print('Conservative procedural shadow box x0 y0 x1 y1:',cast_bounds())
    for entry in data['appearances']:
        if entry['safe_uniform_crop'] is None: continue
        box=entry['safe_uniform_crop']['rect']
        k=expand(box,q.pad)
        mb=k[2]*k[3]*6*24*8/(2**20)
        print(entry['faction'],entry['kind'],box,'->',k,f'{mb:.2f} MiB')
