"""Registered material and zoom review, not a simulated game scene. Run after packing."""
from pathlib import Path
import argparse, sys, json
import numpy as np
from PIL import Image,ImageDraw,ImageFont
from outer_damage_qa import cut,D,ORIGIN

def main():
    p=argparse.ArgumentParser();p.add_argument('source',type=Path);p.add_argument('work',type=Path);a=p.parse_args()
    work=a.work
    row=json.loads((a.source/'keeps.json').read_text())['2']
    names={'intact':a.source/'2_intact.webp',**{k:work/'export'/f'castle_2_{k}.png' for k in ('light','heavy')},
            **{k:work/'export'/f'2_{k}.webp' for k in ('even','odd','all')}}
    imgs={k:Image.open(v).convert('RGBA') for k,v in names.items()}
    sites=json.loads((work/'star_1.json').read_text())['impact_sites']
    def view(side,k,rect,action):
        l,t,r,b=rect; base=cut(imgs['intact'],row,rect); patch=np.array(base)
        xx=np.arange(base.width)[None,:]/D+l; yy=np.arange(base.height)[:,None]/D+t
        across=(xx>=-1504)&(xx<-32)&((yy<72)|(yy>=1664*.66-232))
        own=np.where(across,np.floor((xx+1568)/64),np.floor((yy+60)/(.66*64))).astype('int32')
        face=np.where(across,np.where(yy<72,'north','south'),np.where(xx<-784,'rear','front'))
        if action=='double':
            keys=[(k,'all' if side in ('north','south') else ('odd' if k%2 else 'even')),(k+1,'all')]
        elif action=='breach':keys=[(k,'odd' if k%2 else 'even')]
        elif action in ('intact','repair'):keys=[]
        else:keys=[(k,action)]
        for which,asset in keys:
            mask=(own==which)&(face==side)
            tex=np.asarray(cut(imgs[asset],row,rect))
            patch[mask]=tex[mask]
        return patch

    stats=[]
    for p in sites:
        side,k=p['side'],p['k']; cx,cy=p['center'];cy=-cy*.66-62
        rect=tuple(map(int,[cx-82,cy-43,cx+82,cy+88]))
        original=view(side,k,rect,'intact')
        item={'side':side,'k':k,'rect':rect}
        for state in ('light','heavy','breach'):
            z=view(side,k,rect,state)
            diff=np.any(np.abs(original.astype('int16')-z.astype('int16'))>=16,axis=-1)
            diff=diff&((original[...,3]>50)|(z[...,3]>50))
            item[state]=int(diff.sum())
        stats.append(item)
    (work/'star-visible-sites.json').write_text(json.dumps(stats,indent=2))
    font='/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf'
    f=ImageFont.truetype(font,15); h=ImageFont.truetype(font,19)
    for zoom in (1.05,.65):
        states=['intact','light','heavy','breach','double','repair']
        choice=[]
        for side in ('north','south','front','rear'):
            matches=sorted([s for s in stats if s['side']==side],key=lambda x:x['light'])
            # Median plus weakest unoccluded and absolute minimum (including gate facing).
            choice.extend((matches[len(matches)//2],matches[0]))
        w,hp=round(164*zoom),round(131*zoom); w=max(w,103); hp=max(hp,86)
        image=Image.new('RGB',(110+len(states)*(w+5),68+len(choice)*(hp+3)),(29,33,32))
        d=ImageDraw.Draw(image)
        d.text((7,4),f'Star: texture projection at {zoom}x • NOT a game capture',font=h,fill='#efdfbb')
        for j,st in enumerate(states):d.text((110+j*(w+5),42),st,font=f,fill='#e0cba3')
        for i,item in enumerate(choice):
            y=68+i*(hp+3); side,k,rect=item['side'],item['k'],item['rect']
            d.text((4,y+12),f'{side} {k}',font=f,fill='#f2dfb5'); d.text((4,y+35),'median' if i%2==0 else 'weakest',font=f,fill='#c2b49f')
            for j,state in enumerate(states):
                x=110+j*(w+5); tile=Image.fromarray(view(side,k,rect,state))
                wh=(round(tile.width*zoom/D),round(tile.height*zoom/D))
                tile=tile.resize(wh,Image.Resampling.LANCZOS)
                d.rectangle((x,y,x+w-1,y+hp-1),fill='#6e785f')
                image.paste(tile,(x+(w-wh[0])//2,y+(hp-wh[1])//2),tile)
        image.save(work/f'star-zoom-{zoom}.png')
    # The historical +/-460 ground bounds cut through the two large Star bastions.
    # Measure actual sprite alpha at those previously uncut lips, not near the court.
    old={s:Image.open(a.source/f'2_{s}.webp').convert('RGBA') for s in ('even','odd','all')}
    lip_report={}
    for side,rect_y in [('north',(-576*.66-89*.75,-460*.66)),('south',(2124*.66-89*.75,2240*.66))]:
        lip_report[side]={}
        for k in range(8,17):
            left=-1568+k*64
            rect=(left+2,int(rect_y[0]),left+62,int(rect_y[1])+1)
            rr={}
            for kind in (('odd' if k%2 else 'even'),'all'):
                before=np.asarray(cut(old[kind],row,rect));after=np.asarray(cut(imgs[kind],row,rect))
                was=(before[...,3]>170);now=(after[...,3]>170)
                rr[kind]={'old_opaque':int(was.sum()),'new_opaque':int(now.sum()),
                          'new_clear':int((was&(after[...,3]<70)).sum()),
                          'changed':int(np.any(before!=after,axis=-1).sum())}
            lip_report[side][k]=rr
    (work/'star-expanded-lips.json').write_text(json.dumps(lip_report,indent=2))
    for side,items in lip_report.items():
        print('expanded',side,'9 named columns; opaque→clear all=sum',sum(v['all']['new_clear'] for v in items.values()))
    for side in ('north','south','front','rear'):
        rows=[s for s in stats if s['side']==side]
        print(side,len(rows),'light min/median/max visible pix',min(s['light'] for s in rows), np.median([s['light'] for s in rows]),max(s['light'] for s in rows),'zero',[(s['side'],s['k']) for s in rows if s['light']==0])
if __name__=='__main__':main()
