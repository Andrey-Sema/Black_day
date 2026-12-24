"""Diagnostic contact sheet of the packed layers, never a game screenshot."""
import argparse
import base64
import json
from pathlib import Path
import zlib

import numpy as np
from PIL import Image, ImageDraw, ImageFont

p = argparse.ArgumentParser(description=__doc__)
p.add_argument('--assets', type=Path, required=True)
p.add_argument('--castle', type=int, default=1)
p.add_argument('--zoom', type=float, default=0.65)
p.add_argument('--output', type=Path, required=True)
a = p.parse_args()
stem = f'castle_{a.castle}_gate_pairs'
doc = json.loads((a.assets/(stem+'.json')).read_text())
actors = Image.open(a.assets/(stem+'.png')).convert('RGBA')
underlays = Image.open(a.assets/(stem+'_underlay.png')).convert('RGBA')
gates = doc['gates']
density = doc['density']
scale = a.zoom / density
# Wall damage and the two tower stages remain independent.
cases = [
    ('intact', 0, 'Целые'),
    ('light', 1, 'Дальний лёгкий'),
    ('heavy', 8, 'Ближний тяжёлый'),
    ('even', 12, 'Пролом / ближняя руина'),
    ('all', 15, 'Обе руины'),
]
font_path = '/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf'
font = ImageFont.truetype(font_path,14)
title_font = ImageFont.truetype(font_path,18)
small = ImageFont.truetype(font_path,11)
max_w = max(round(g['cells'][0][2]*scale) for g in gates.values())
max_h = max(round(g['cells'][0][3]*scale) for g in gates.values())
cell_w = max(156, max_w+20)
cell_h = max_h+30
width = cell_w*len(cases)+12
height = 90+cell_h*len(gates)
page = Image.new('RGB',(width,height),(29,33,39))
draw=ImageDraw.Draw(page)
draw.text((10,10),f'Крепость {a.castle} • пары ворот • зум {a.zoom:.2f}',font=title_font,fill=(242,242,240))
draw.text((10,37),'Техническая композиция исходных слоёв — НЕ кадр игры',font=font,fill=(199,200,195))
for j,(_,_,label) in enumerate(cases):
    draw.text((6+j*cell_w,65),label,font=small,fill=(232,232,230))

def crop(img, rect):
    x,y,w,h = rect
    return np.asarray(img.crop((x,y,x+w,y+h))).copy()

def compose(g,wall,stage):
    front=crop(actors,g['cells'][stage]).astype(np.int64)
    back=crop(underlays,g['wall_cells'][wall]).astype(np.int64)
    h,w=front.shape[:2]
    depth=np.frombuffer(zlib.decompress(base64.b64decode(g['visibility'][wall])),np.uint8).reshape(16,h,w)[stage].astype(np.int64)
    alpha=(front[:,:,3]*(255-depth)+127)//255
    back_weight=back[:,:,3]*(255-alpha)
    front_weight=alpha*255
    total=front_weight+back_weight
    output=back.copy()
    # Match Godot's straight-alpha composition, including transparent source RGB.
    valid=alpha>0
    den=np.maximum(total,1)
    for channel in range(3):
        result=(front[:,:,channel]*front_weight+back[:,:,channel]*back_weight+den//2)//den
        output[:,:,channel][valid]=result[valid]
    output[:,:,3][valid]=((total+127)//255)[valid]
    return Image.fromarray(output.astype(np.uint8),'RGBA')

for i,(name,g) in enumerate(gates.items()):
    row_y=90+i*cell_h
    draw.text((8,row_y),name,font=font,fill=(230,222,194))
    for j,(wall,stage,_) in enumerate(cases):
        im=compose(g,wall,stage)
        im=im.resize((round(im.width*scale),round(im.height*scale)),Image.Resampling.LANCZOS)
        x=6+j*cell_w+(cell_w-im.width)//2
        y=row_y+22
        draw.rectangle((6+j*cell_w,row_y+22,4+(j+1)*cell_w,row_y+cell_h-4),fill=(112,115,91))
        page.paste(im,(x,y),im)
a.output.parent.mkdir(parents=True,exist_ok=True)
page.save(a.output)
