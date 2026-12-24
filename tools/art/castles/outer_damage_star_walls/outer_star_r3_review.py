"""Review actual texture projection/registration and compare R2 → R3.
Not real game captures. Group the two lips within each module, never choose
the best wound only and hide the weaker edge.
"""
import argparse,json
from pathlib import Path
from PIL import Image,ImageDraw,ImageFont
import numpy as np
from outer_damage_qa import cut,D

def main():
    p=argparse.ArgumentParser()
    for k in ['source','work','previous']:p.add_argument(k,type=Path)
    a=p.parse_args();row=json.loads((a.source/'keeps.json').read_text())['2']
    images={}
    for name,folder in [('previous',a.previous),('new',a.work/'export')]:
        images[name]={'intact':Image.open(a.source/'2_intact.webp').convert('RGBA'),
           **{k:Image.open(folder/f'castle_2_{k}.png').convert('RGBA') for k in ('light','heavy')},
           **{k:Image.open(folder/f'2_{k}.webp').convert('RGBA') for k in ('even','odd','all')}}
    loc=json.loads((a.work/'star_2.json').read_text())['impact_sites'];group={}
    for site in loc:group.setdefault((site['side'],site['k']),[]).append(site)
    records=[]
    def patch(files,side,k,rect,state):
        base=np.array(cut(files['intact'],row,rect));l,t,r,b=rect
        X=np.arange(base.shape[1])[None,:]/D+l;Y=np.arange(base.shape[0])[:,None]/D+t
        across=(X>=-1504)&(X<-32)&((Y<72)|(Y>=1664*.66-232))
        group=np.where(across,np.floor((X+1568)/64),np.floor((Y+60)/(.66*64))).astype('int32')
        wall=np.where(across,np.where(Y<72,'north','south'),np.where(X<-784,'rear','front'))
        if state=='breach': patch=[(k,'odd' if k%2 else 'even')]
        elif state=='double':patch=[(k,'all' if side in ('north','south') else ('odd' if k%2 else 'even')),(k+1,'all')]
        elif state in ('intact','repair'):patch=[]
        else:patch=[(k,state)]
        for which,key in patch:
            own=(group==which)&(wall==side)
            tex=np.asarray(cut(files[key],row,rect))
            base[own]=tex[own]
        return base
    for (side,k),sites in group.items():
        vert=side in ('front','rear')
        x=[v['center'][0] for v in sites];y=[-v['center'][1]*.66-60 for v in sites]
        # The opposite edge must remain visible on this review even if the
        # selected strike origin is the inner lip only.
        if vert:
            primary=sites[0];cx=primary['center'][0];inward=-primary['outer'][0]
            x.extend((cx+inward*primary['span'],cx-inward*8))
            rect=(int(min(x)-13),int(k*64*.66-60-20),int(max(x)+13),int((k+1)*64*.66-60+20))
        else:
            # Both masonry lips + complete lower facade even if the primary
            # visible cut lies at the inner lip (S13).
            for v in sites:
                yy=v['center'][1]-v['outer'][1]*v['span']
                y.append(-yy*.66-60)
            rect=(int(min(x)-55),int(min(y)-35),int(max(x)+55),int(max(y)+86))
        sample=patch(images['new'],side,k,rect,'intact');entry={'side':side,'k':k,'rect':rect,'lips':len(sites),'new':{},'previous':{}}
        for folder in ('previous','new'):
            for state in ('light','heavy','breach'):
                z=patch(images[folder],side,k,rect,state)
                changed=(np.max(np.abs(z.astype('int16')-sample.astype('int16')),axis=2)>=19)&((z[...,3]>60)|(sample[...,3]>60))
                entry[folder][state]=int(changed.sum())
        records.append(entry)
    report=a.work/'star-module-comparison.json'
    report.write_text(json.dumps(records,indent=2)+'\n')
    selected=[]
    # Include the actual user-flagged sites plus the weakest of exactly 94.
    forced={'front':11,'rear':16,'north':11,'south':13}
    for side in ('north','south','front','rear'):
        candidates=[r for r in records if r['side']==side]
        fixed=next(r for r in candidates if r['k']==forced[side])
        worst=min(candidates,key=lambda r:r['new']['light'])
        if worst==fixed:worst=min((r for r in candidates if r!=fixed),key=lambda r:r['new']['light'])
        selected.extend((fixed,worst))
        print(side,'light R2/new changed pixels',round(np.median([r['previous']['light'] for r in candidates])),round(np.median([r['new']['light'] for r in candidates])),
              'heavy R2/new',round(np.median([r['previous']['heavy'] for r in candidates])),round(np.median([r['new']['heavy'] for r in candidates])),
              'minimum',min(r['new']['light'] for r in candidates),flush=True)
    ff='/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf'
    H=ImageFont.truetype(ff,18);F=ImageFont.truetype(ff,13)
    compare=[('intact','new','intact'),('R2 light','previous','light'),('R3 light','new','light'),
             ('R2 heavy','previous','heavy'),('R3 heavy','new','heavy'),('rupture','new','breach')]
    for zoom in (.65,1.05):
        w=int(max(r['rect'][2]-r['rect'][0] for r in selected)*zoom)+5
        h=int(max(r['rect'][3]-r['rect'][1] for r in selected)*zoom)+5
        w=max(w,110);h=max(h,90)
        canvas=Image.new('RGB',(110+len(compare)*(w+4),65+len(selected)*(h+5)),(28,34,30));d=ImageDraw.Draw(canvas)
        d.text((9,6),f'Star · texture projection {zoom}x — NOT a game capture',font=H,fill='#e5dcca')
        for j,(name,_,_) in enumerate(compare):d.text((110+j*(w+4),42),name,font=F,fill='#dfc8ac')
        for i,r in enumerate(selected):
            y0=65+i*(h+5);d.text((5,y0+12),f"{r['side']} {r['k']}",font=F,fill='#dfc8ac')
            d.text((5,y0+32),'flagged' if i%2==0 else 'weakest',font=F,fill='#e4dcca')
            for j,(_,src,state) in enumerate(compare):
                x0=110+j*(w+4);d.rectangle((x0,y0,x0+w-1,y0+h-1),fill='#6e785f')
                tile=Image.fromarray(patch(images[src],r['side'],r['k'],r['rect'],state));dim=(round(tile.width*zoom/1.5),round(tile.height*zoom/1.5))
                tile=tile.resize(dim,Image.Resampling.LANCZOS)
                canvas.paste(tile,(x0+(w-dim[0])//2,y0+(h-dim[1])//2),tile)
        canvas.save(a.work/f'star-r3-zoom-{zoom}.png')
        for section,range_ in [('north-south',range(4)),('east-west',range(4,8))]:
            # Preserve exact requested zoom; crop only unused margins.
            crop=canvas.crop((0,65+(range_.start)*(h+5),canvas.width,65+range_.stop*(h+5)))
            part=Image.new('RGB',(canvas.width,65+crop.height),(28,34,30))
            part.paste(canvas.crop((0,0,canvas.width,65)),(0,0));part.paste(crop,(0,65))
            part.save(a.work/f'star-r3-{section}-{zoom}.png')
if __name__=='__main__':main()
