"""A/B of real Blender assets for four tower combinations on the same heavy wall."""
import argparse
import base64
import json
from pathlib import Path
import zlib

from PIL import Image,ImageDraw,ImageFont
import numpy as np

p=argparse.ArgumentParser(description=__doc__)
for key in ('r3','r4','out'):
    p.add_argument(key,type=Path)
a=p.parse_args()
a.out.mkdir(parents=True,exist_ok=True)
stem='castle_2_gate_pairs'
def crop(img, rect):
    x,y,w,h=rect
    return np.asarray(img.crop((x,y,x+w,y+h))).astype(np.int64)
def load(folder):
    m=json.loads((folder/(stem+'.json')).read_text())
    pair=m['gates']['rear16']
    wfile=Image.open(folder/(stem+'_underlay.png')).convert('RGBA')
    actors=Image.open(folder/(stem+'.png')).convert('RGBA')
    layer=crop(wfile,pair['wall_cells']['heavy'])
    h,w = layer.shape[:2]
    cover=np.frombuffer(zlib.decompress(base64.b64decode(pair['visibility']['heavy'])),
                        np.uint8).reshape(16,h,w)
    result=[]
    for index in (0,8,12,15):
        actor=crop(actors,pair['cells'][index])
        front=(actor[...,3]*(255-cover[index])+127)//255
        front_weight=front*255
        back_weight=layer[...,3]*(255-front)
        den=front_weight+back_weight
        rgb=(actor[...,:3]*front_weight[...,None]+layer[...,:3]*back_weight[...,None]+den[...,None]//2)//np.maximum(den[...,None],1)
        rgba=np.concatenate((rgb, ((den+127)//255)[...,None]),axis=2).astype(np.uint8)
        result.append(Image.fromarray(rgba))
    return result+[Image.fromarray(layer.astype(np.uint8))]
R3,R4=load(a.r3),load(a.r4)
font=ImageFont.truetype('/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf',13)
title=ImageFont.truetype('/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf',18)
for z in (0.65,1.05):
    w,h=(round(s*z/1.5) for s in R3[0].size)
    col=w+53; row=h+34
    page=Image.new('RGB',(88+5*col,66+2*row),(39,43,42))
    d=ImageDraw.Draw(page)
    d.text((7,7),f'Star rear16 • same heavy wall • {z:.2f}×',font=title,fill='#e9d4aa')
    d.text((7,34),'A/B physical assets only, not a game screenshot.',font=font,fill='#d9d3c1')
    for i,images in enumerate((R3,R4)):
        y=65+i*row
        d.text((6,y+16),('R3 flat bed' if i==0 else 'R4 cavity'),font=font,fill='#e9d4aa')
        for j,(lab,img) in enumerate(zip(('Both intact','Near heavy','Near ruin','Both ruins','Wall only'),images)):
            x=88+j*col
            d.text((x+3,y),lab,font=font,fill='#e9d4aa')
            d.rectangle((x,y+20,x+col-5,y+row-5),fill='#6e785f')
            pic=img.resize((w,h),Image.Resampling.LANCZOS)
            page.paste(pic,(x+(col-w-5)//2,y+20),pic)
    page.save(a.out/f'rear16-physical-ab-{z}.png',optimize=True)
