"""Exact source registration offline comparison. NOT a game frame."""
import argparse,json
from pathlib import Path
import numpy as np
from PIL import Image,ImageFont,ImageDraw
from outer_damage_qa import cut
import plan as P

def images(folder,stock,heavy=None):
    return {'intact':stock, **{n:Image.open(heavy if n=='heavy' and heavy else folder/f'castle_2_{n}.png').convert('RGBA') for n in ('light','heavy')},**{n:Image.open(folder/f'2_{n}.webp').convert('RGBA') for n in ('even','odd','all')}}

def patch(files,side,k,rect,state,row):
    l,t,r,b=rect
    base=np.array(cut(files['intact'],row,rect))
    X=(np.arange(base.shape[1])+.5)[None,:]/1.5+l
    Y=(np.arange(base.shape[0])+.5)[:,None]/1.5+t
    across=(X>=P.WEST+64)&(X<-32)&((Y<72)|(Y>=P.SPAN*.66-232))
    group=np.where(across,np.floor((X-P.WEST)/64),np.floor((Y+60)/(.66*64))).astype(int)
    wall=np.where(across,np.where(Y<72,'north','south'),np.where(X<-784,'rear','front'))
    if state=='breach': stages=[(k,'odd' if k%2 else 'even')]
    elif state=='double':stages=[(k,'all' if side in ('north','south') else ('odd' if k%2 else 'even')),(k+1,'all')]
    elif state=='intact':stages=[]
    else:stages=[(k,state)]
    for which,key in stages:
        own=(group==which)&(wall==side)
        tex=np.asarray(cut(files[key],row,rect))
        base[own]=tex[own]
    return Image.fromarray(base)

def main():
    a=argparse.ArgumentParser()
    for key in ('source','old','old-heavy','new','out'):
        a.add_argument('--'+key,type=Path,required=True)
    f=a.parse_args();row=json.loads((f.source/'keeps.json').read_text())['2']
    stock=Image.open(f.source/'2_intact.webp').convert('RGBA')
    old=images(f.old,stock,f.old_heavy);new=images(f.new,stock)
    ff='/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf'
    F=ImageFont.truetype(ff,14);H=ImageFont.truetype(ff,19)
    cases=[
      ('E breach 5','front',5,'breach',(-145,124,105,245)),
      ('E double 11+12','front',11,'double',(-115,375,110,522)),
      ('W bastion breach 13','rear',13,'breach',(-1770,413,-1455,610)),
      ('W bastion double 13+14','rear',13,'double',(-1770,413,-1455,610)),
      ('W bastion light 12','rear',12,'light',(-1770,413,-1455,610)),
      ('W bastion heavy 13','rear',13,'heavy',(-1770,413,-1455,610)),
      ('N gate side 13','north',13,'breach',(-1050,-455,-520,-220)),
      ('S comparison 13','south',13,'breach',(-1050,1120,-520,1488)),
    ]
    f.out.mkdir(parents=True,exist_ok=True)
    for z in (.65,1.05):
      for group,rows in (('breaches',cases[:4]),('materials',cases[4:])):
        w=max(round((r[4][2]-r[4][0])*z) for r in rows)+12
        hs=[max(95,round((r[4][3]-r[4][1])*z)+12) for r in rows]
        title=66;spacing=5
        plate=Image.new('RGB',(130+3*w+2*spacing,title+sum(hs)+len(rows)*spacing),(34,39,34));d=ImageDraw.Draw(plate)
        d.text((10,10),f'Star R5 texture projection {z}x · NOT game capture',font=H,fill='#e5dac6')
        for j,name in enumerate(('Intact','R4 observed','R5 physical candidate')):
            d.text((130+j*(w+spacing),42),name,font=F,fill='#e8d1af')
        y=title
        for i,(label,side,k,state,rect) in enumerate(rows):
            h=hs[i];d.text((4,y+8),label,font=F,fill='#e8d1af')
            for j,files in enumerate((old,old,new)):
                q=patch(files,side,k,rect,'intact' if j==0 else state,row)
                q=q.resize((round(q.width*z/1.5),round(q.height*z/1.5)),Image.Resampling.LANCZOS)
                x=130+j*(w+spacing)
                d.rectangle((x,y,x+w-1,y+h-1),fill='#6e785f')
                plate.paste(q,(x+(w-q.width)//2,y+(h-q.height)//2),q)
            y+=h+spacing
        plate.save(f.out/f'star-r5-{group}-{z}.png')
if __name__=='__main__':main()
