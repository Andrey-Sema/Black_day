"""Two focused Crown source-review sheets: physical heavy and real zero underlays.

This is an offline exact texture projection, not screenshots from the game.
"""
import argparse,base64,json,zlib
from pathlib import Path
import numpy as np
from PIL import Image,ImageDraw,ImageFont

p=argparse.ArgumentParser(description=__doc__)
for k in ('heavy-review','old','new','out'):p.add_argument('--'+k,type=Path,required=True)
a=p.parse_args();a.out.mkdir(parents=True,exist_ok=True)

def read(folder):
    stem=folder/'castle_1_gate_pairs'
    m=json.loads(stem.with_suffix('.json').read_text())['gates']
    actor=Image.open(stem.with_suffix('.png')).convert('RGBA')
    wall=Image.open(stem.with_name(stem.name+'_underlay.png')).convert('RGBA')
    return m,actor,wall

def crop(im,r):
    x,y,w,h=r;return np.asarray(im.crop((x,y,x+w,y+h))).astype(np.int64)

def compose(pack,key,state,slot):
    m,actor,wall=pack;row=m[key];A=crop(actor,row['cells'][slot]);B=crop(wall,row['wall_cells'][state]);h,w=A.shape[:2]
    hide=np.frombuffer(zlib.decompress(base64.b64decode(row['visibility'][state])),np.uint8).reshape(16,h,w)[slot].astype(np.int64)
    alpha=(A[...,3]*(255-hide)+127)//255
    f=alpha*255;b=B[...,3]*(255-alpha);s=f+b
    rgb=(A[...,:3]*f[...,None]+B[...,:3]*b[...,None]+s[...,None]//2)//np.maximum(s[...,None],1)
    return Image.fromarray(np.concatenate((rgb,((s+127)//255)[...,None]),axis=-1).astype(np.uint8))

old,new=read(a.old),read(a.new)
font=ImageFont.truetype('/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf',13)
for zoom in (.65,1.05):
    top=Image.open(a.heavy_review/f'crown-r2-gates-source-ab-{zoom:.2f}.png').convert('RGB')
    factor=zoom/1.5;h=round(390*factor);w=top.width
    page=Image.new('RGB',(w,top.height+2*(h+35)+52),'#292e28');page.paste(top,(0,0));d=ImageDraw.Draw(page)
    d.text((10,top.height+9),'Both gate towers ruined / actual ALL underlay: old R1 vs R2',font=font,fill='white')
    for j,pack in enumerate((old,new)):
        for i,key in enumerate(('front9','front16','rear9','rear16')):
            im=compose(pack,key,'all',15)
            im=im.resize((round(im.width*factor),round(im.height*factor)),Image.Resampling.LANCZOS)
            col=w//4;x=i*col+(col-im.width)//2;y=top.height+38+j*(h+35)
            d.text((i*col+9,y-18),f'{key} / '+('R1' if j==0 else 'R2'),font=font,fill='white')
            d.rectangle((i*col+6,y,i*col+col-6,y+h),fill='#6e785f');page.paste(im,(x,y),im)
    d.text((10,page.height-18),'Actual physical source/masks only; game-renderer visual approval still required.',font=font,fill='white')
    page.save(a.out/f'crown-r2-final-gates-{zoom:.2f}.png')
