"""Technical source compositor for the actual Salt Road west mixed case.

These are offline authored texture pixels selected using the runtime's wall
band geometry and paired-actor masks. They are not rendered gameplay frames.
"""
import argparse
import base64
import json
import zlib
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont

p = argparse.ArgumentParser(description=__doc__)
for key in ('before', 'normal', 'corrected', 'out'):
    p.add_argument('--' + key, type=Path, required=True)
a = p.parse_args()
a.out.mkdir(parents=True, exist_ok=True)
stem = 'castle_2_gate_pairs'


def offline_case(folder, split):
    m = json.loads((folder/(stem+'.json')).read_text())['gates']['rear16']
    actor = Image.open(folder/(stem+'.png')).convert('RGBA')
    plates = Image.open(folder/(stem+'_underlay.png')).convert('RGBA')
    def crop(im, r):
        x,y,w,h=r
        return np.asarray(im.crop((x,y,x+w,y+h))).astype(np.int64)
    A = crop(actor,m['cells'][10])
    H,W=A.shape[:2]
    result={}
    for state in ('heavy','even','all'):
        B=crop(plates,m['wall_cells'][state])
        hide=np.frombuffer(zlib.decompress(base64.b64decode(m['visibility'][state])),np.uint8).reshape(16,H,W)[10].astype(np.int64)
        aa=(A[...,3]*(255-hide)+127)//255
        wa=aa*255;wb=B[...,3]*(255-aa);s=wa+wb
        rgb=(A[...,:3]*wa[...,None]+B[...,:3]*wb[...,None]+s[...,None]//2)//np.maximum(s[...,None],1)
        result[state]=np.concatenate((rgb,((s+127)//255)[...,None]),axis=-1).astype(np.uint8)
    Y=m['world_rect'][1]+(np.arange(H)+.5)/1.5
    bands=np.floor((Y+60)/(.66*64)).astype(int)
    out=result['heavy'].copy()
    out[bands==14]=result['even'][bands==14]
    out[bands==15]=result['all'][bands==15]
    if split:
        lower=(bands==14)&(Y>=(14.5)*.66*64-60)
        out[lower]=result['all'][lower]
    return Image.fromarray(out)


panels=[('R4 before: 21 unsupported',offline_case(a.before,False)),
        ('R5 normal: 17 unsupported',offline_case(a.normal,False)),
        ('R5 final: zero unsupported',offline_case(a.corrected,True))]
font=ImageFont.truetype('/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf',14)
small=ImageFont.truetype('/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf',12)
for zoom in (.65,1.05):
    # Native pixels at 1.5 px / world px.
    size=tuple(round(v*zoom/1.5) for v in panels[0][1].size)
    col=250
    page=Image.new('RGB',(col*3,size[1]+96),(41,46,40));d=ImageDraw.Draw(page)
    d.text((12,9),f'OFFLINE SOURCE COMPOSITOR | West gate 2, k14+k15 ruin, pair cell 10 | {zoom}x',font=font,fill='white')
    for i,(label,im) in enumerate(panels):
        px=i*col+(col-size[0])//2
        d.text((i*col+8,35),label,font=small,fill='white')
        d.rectangle((i*col+5,55,i*col+col-5,63+size[1]),fill='#6e785f')
        q=im.resize(size,Image.Resampling.LANCZOS);page.paste(q,(px,59),q)
    d.text((12,size[1]+73),'Technical atlas projection; not a Godot frame. Same 64 actor colors retained.',font=small,fill='white')
    page.save(a.out/f'known-west-mixed-{zoom}.png')

# Pixel inspection of the exact previously documented seam, independently
# labelled as a close crop. Nearest-neighbor 5x reveals the original opacity.
crop=(109,81,140+12,113)
W=(crop[2]-crop[0])*5;H=(crop[3]-crop[1])*5
page=Image.new('RGB',((W+12)*3,H+70),(41,46,40));d=ImageDraw.Draw(page)
d.text((10,8),'Exact mixed-boundary seam / native crop enlarged 5x',font=font,fill='white')
for i,(label,im) in enumerate(panels):
    x=i*(W+12)+6;d.text((x,31),label,font=small,fill='white')
    d.rectangle((x,48,x+W-1,48+H-1),fill='#6e785f')
    cell=im.crop(crop).resize((W,H),Image.Resampling.NEAREST);page.paste(cell,(x,48),cell)
page.save(a.out/'known-west-mixed-seam-5x.png')
