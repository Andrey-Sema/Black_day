"""Compose local stepped brick shoulder of an existing physical heavy cut into Star's light.
Uses genuine projected Blender surfaces (no painted polygon, tint or procedural crack).
Protect retained live gates, corner silhouettes and cross-module boundaries.
"""
import json, math
from pathlib import Path
import numpy as np
from PIL import Image,ImageFilter
from shapely.geometry import Polygon,box
from outer_damage_pack import FULL,packed,own_pixels,draw_polygon,stitch_guard,composite_rgba

def gate_rects(plan,row):
    maxright=max(x+w for x,y,w,h,l,t in row['cells'])
    for key in ('front9','front16','rear9','rear16'):
        near,far=(next(t for t in plan['towers'] if t['key']==k) for k in (key,key+' far'))
        rr=max(near['r'],far['r']); width=round(rr+17)*2
        rise=far['r']*(1.3 if far['shape']=='round' else {'pyramid':.95,'spire':2.3,'cone':1.15}.get(far['top'],.90))
        x=math.floor(near['x']-width/2)
        y=math.floor(far['y']*.66-(far['h']+rise+27)*.75-rr*.14-8); y-=y%2
        end=math.ceil(near['y']*.66+(rr+5.5)*.66+8)
        h=2*math.ceil((end-y)/2)
        yield (x,y,math.floor(min(width,maxright-x)*1.5+1e-6)/1.5,h)

def shoulder(work,source,gate,recipes,original,heavy,target):
    import sys
    sys.path.insert(0,str(recipes.resolve()))
    import plan as P
    proj=json.loads((work/'star_1.json').read_text()); row=json.loads((source/'keeps.json').read_text())['2']
    row['size']=(2560,1824)
    raw=Image.new('L',FULL)
    for v in proj['impact_sites']:
        if v['side'] not in ('front','rear'):continue
        x,y=v['center'];norm=v['outer'][0]; inward=-1 if norm>0 else 1
        # Three receding step changes rather than a uniform transparent stroke.
        cy=-y*.66-71*.75; d=max(11,min(17,v['deep']*.89))
        pts=[(-4,-8),(d*.46,-8),(d*.46,-5),(d*.83,-5),(d*.83,-2),(d,-2),
             (d,5),(d*.60,5),(d*.60,8),(-4,8)]
        poly=Polygon([(x+inward*dx,cy+dy) for dx,dy in pts])
        poly=poly.intersection(own_pixels(P,v['side'],v['k']))
        for l,t,w,h in gate_rects(proj,row):
            poly=poly.difference(box(l-1,t-1,l+w+1,t+h+1))
        draw_polygon(raw,poly)
    mask=np.array(packed(raw.filter(ImageFilter.GaussianBlur(.35)),row))
    corner=Image.open(work/'corner_only.png').convert('RGBA').getchannel('A')
    mask[(np.asarray(packed(corner,row))>0)|(np.asarray((gate if isinstance(gate,Image.Image) else Image.open(gate)).convert('L'))>0)]=0
    stitch_guard(mask,row,P)
    # Only carry a surface while the next stage is still at least as damaged.
    base=Image.open(original).convert('RGBA');deep=Image.open(heavy).convert('RGBA')
    out=composite_rgba(deep,base,Image.fromarray(mask))
    out.save(target,compress_level=6)
if __name__=='__main__':
    import argparse
    cli=argparse.ArgumentParser()
    for key in ('work','source','gate','recipes','original','heavy','output'):
        cli.add_argument(key,type=Path)
    a=cli.parse_args();shoulder(a.work,a.source,a.gate,a.recipes,a.original,a.heavy,a.output)
