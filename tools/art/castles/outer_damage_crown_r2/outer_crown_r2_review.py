"""Registered Crown R1→R2 texture projections at actual review zooms.
This script is not a game-renderer capture.
"""
import argparse,json
from pathlib import Path
import numpy as np
from PIL import Image,ImageDraw,ImageFont
from outer_damage_qa import cut,D

def main():
    arg=argparse.ArgumentParser()
    for k in ('source','old','work'):arg.add_argument(k,type=Path)
    a=arg.parse_args();row=json.loads((a.source/'keeps.json').read_text())['1']
    im=Image.open(a.source/'1_intact.webp').convert('RGBA')
    files={}
    for label,folder in [('R1',a.old/'export'),('R2',a.work/'export')]:
        files[label]={'intact':im,**{k:Image.open(folder/f'castle_1_{k}.png').convert('RGBA') for k in ('light','heavy')},
           **{k:Image.open(folder/f'1_{k}.webp').convert('RGBA') for k in ('even','odd','all')}}
    loc=json.loads((a.work/'crown_2.json').read_text())['impact_sites'];groups={}
    for v in loc:groups.setdefault((v['side'],v['k']),[]).append(v)
    def owner_patch(assets,side,k,rect,state):
        arr=np.array(cut(im,row,rect));l,t,r,b=rect
        X=np.arange(arr.shape[1])[None,:]/D+l
        Y=np.arange(arr.shape[0])[:,None]/D+t
        across=(X>=-1504)&(X<-32)&((Y<72)|(Y>=1664*.66-232))
        owner=np.where(across,np.floor((X+1568)/64),np.floor((Y+60)/(.66*64))).astype('int32')
        wall=np.where(across,np.where(Y<72,'north','south'),np.where(X<-784,'rear','front'))
        if state in ('intact','repair'):seq=[]
        elif state=='breach':seq=[(k,'odd' if k%2 else 'even')]
        elif state=='double':seq=[(k,'all' if side in ('north','south') else ('odd' if k%2 else 'even')),(k+1,'all')]
        else:seq=[(k,state)]
        for idx,resource in seq:
            m=(owner==idx)&(wall==side)
            t=np.asarray(cut(assets[resource],row,rect))
            arr[m]=t[m]
        return arr
    records={}
    for (side,k),sites in groups.items():
        x=[s['center'][0] for s in sites];y=[-s['center'][1]*.66-60 for s in sites]
        if side in ('front','rear'):
            v=sites[0];x.append(v['center'][0]-v['outer'][0]*v['span'])
            rect=(int(min(x)-16),int(k*64*.66-80),int(max(x)+16),int((k+1)*64*.66-40))
        else:
            for v in sites:y.append(-(v['center'][1]-v['outer'][1]*v['span'])*.66-60)
            # Include the face to the foot of both lips, plus a little context.
            rect=(int(min(x)-58),int(min(y)-105),int(max(x)+58),int(max(y)+87))
        intact=owner_patch(files['R1'],side,k,rect,'intact')
        stat={'rect':rect}
        for label in files:
            stat[label]={}
            for state in ('light','heavy','breach'):
                q=owner_patch(files[label],side,k,rect,state)
                changed=(np.max(np.abs(q.astype('int16')-intact.astype('int16')),axis=2)>=19)&((q[...,3]>60)|(intact[...,3]>60))
                stat[label][state]=int(changed.sum())
        records[f'{side}{k}']=stat
    (a.work/'crown-r2-module-comparison.json').write_text(json.dumps(records,indent=2)+'\n')
    for side in ('north','south','front','rear'):
        subset=[r for k,r in records.items() if k.startswith(side)]
        print(side,[(q,int(np.median([r['R1'][q] for r in subset])),int(np.median([r['R2'][q] for r in subset]))) for q in ('light','heavy')],flush=True)
    font='/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf';h=ImageFont.truetype(font,18);f=ImageFont.truetype(font,13)
    selected={
        'east-west':[('front',11),('front',8),('rear',7),('rear',16)],
        'north-south':[('north',11),('north',13),('south',11),('south',13)]}
    columns=[('intact','R1','intact'),('R1 light','R1','light'),('R2 light','R2','light'),
               ('R1 heavy','R1','heavy'),('R2 heavy','R2','heavy'),('R2 zero','R2','breach')]
    def grid(name,chosen,columns,zoom):
        w=max(90,round(max(records[f'{s}{k}']['rect'][2]-records[f'{s}{k}']['rect'][0] for s,k in chosen)*zoom)+5)
        hp=max(76,round(max(records[f'{s}{k}']['rect'][3]-records[f'{s}{k}']['rect'][1] for s,k in chosen)*zoom)+6)
        sheet=Image.new('RGB',(100+len(columns)*(w+4),62+len(chosen)*(hp+5)),(29,34,30));d=ImageDraw.Draw(sheet)
        d.text((5,5),f'Crown · texture projection {zoom}× — NOT a game capture',font=h,fill='#efdfbb')
        for i,(name_,_,_) in enumerate(columns):d.text((100+i*(w+4),40),name_,font=f,fill='#dfc8ac')
        for j,(s,k) in enumerate(chosen):
            y=62+j*(hp+5);rect=records[f'{s}{k}']['rect'];d.text((4,y+11),f'{s} {k}',font=f,fill='#e9ddca')
            for i,(_,label,state) in enumerate(columns):
                x=100+i*(w+4);d.rectangle((x,y,x+w-1,y+hp-1),fill='#6e785f')
                tile=Image.fromarray(owner_patch(files[label],s,k,rect,state))
                sz=(round(tile.width*zoom/D),round(tile.height*zoom/D));tile=tile.resize(sz,Image.Resampling.LANCZOS)
                sheet.paste(tile,(x+(w-sz[0])//2,y+(hp-sz[1])//2),tile)
        sheet.save(a.work/f'{name}-{zoom}.png')
    for zoom in (.65,1.05):
        for name,chosen in selected.items():grid(f'crown-r2-{name}',chosen,columns,zoom)
        grid('crown-r2-mixed-repair',[('front',11),('rear',12),('north',10),('south',13)],
             [('100%','R2','intact'),('light','R2','light'),('heavy','R2','heavy'),('zero','R2','breach'),('double zero','R2','double'),('repair 100%','R2','repair')],zoom)
        # Wider west tower crop: parity cases, all and exact repair.
        rect=(-1714,350,-1468,615);w=round((rect[2]-rect[0])*zoom);hp=round((rect[3]-rect[1])*zoom)
        sheet=Image.new('RGB',(115+3*(w+6),63+3*(hp+7)),(29,34,30));d=ImageDraw.Draw(sheet)
        d.text((7,4),f'Crown west tower · {zoom}× — registered textures, NOT a game capture',font=h,fill='#efdfbb')
        for j,state in enumerate(('even','odd','all')):
            y=63+j*(hp+7);d.text((5,y+9),state,font=f,fill='#e9ddca')
            for i,(label,texture) in enumerate([('intact',im),('R1 zero',files['R1'][state]),('R2 zero',files['R2'][state])]):
                x=115+i*(w+6);d.text((x,41),label,font=f,fill='#efdfbb')
                d.rectangle((x,y,x+w-1,y+hp-1),fill='#6e785f')
                tile=cut(texture,row,rect).resize((w,hp),Image.Resampling.LANCZOS);sheet.paste(tile,(x,y),tile)
        sheet.save(a.work/f'crown-r2-west-support-{zoom}.png')
if __name__=='__main__':main()
