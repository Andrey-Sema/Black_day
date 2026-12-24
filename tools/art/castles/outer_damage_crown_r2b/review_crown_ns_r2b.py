"""Source texture projection at exact battle scales, not a real game frame."""
import argparse,json
from pathlib import Path
import numpy as np
from PIL import Image,ImageDraw,ImageFont
from outer_damage_qa import cut
import plan as P

def sample(row,stock,asset,rect,side,modules=None):
    baseline=np.array(cut(stock,row,rect))
    texture=np.asarray(cut(asset,row,rect))
    if modules is None:return Image.fromarray(texture)
    X=(np.arange(baseline.shape[1])+.5)[None,:]/1.5+rect[0]
    Y=(np.arange(baseline.shape[0])+.5)[:,None]/1.5+rect[1]
    own=(X>=P.WEST+64)&(X<-32)&((Y<72) if side=='north' else (Y>=P.SPAN*.66-232))
    k=np.floor((X-P.WEST)/64).astype(int)
    baseline[own&np.isin(k,modules)]=texture[own&np.isin(k,modules)]
    return Image.fromarray(baseline)

def main():
    c=argparse.ArgumentParser()
    for k in ('source','old','new','out'):c.add_argument('--'+k,type=Path,required=True)
    f=c.parse_args();f.out.mkdir(parents=True,exist_ok=True)
    row=json.loads((f.source/'keeps.json').read_text())['1']
    stock=Image.open(f.source/'1_intact.webp').convert('RGBA')
    font='/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf';F=ImageFont.truetype(font,13);H=ImageFont.truetype(font,17)
    tiles=[]
    for key,rect,near,both in [('north',(-848,-382,-688,-228),13,(12,13)),
                            ('south',(-848,1184,-688,1338),11,(11,12))]:
        tiles += [(key,f'{key} heavy both',rect,'castle_1_heavy.png',both),
                  (key,f'{key} heavy {near}',rect,'castle_1_heavy.png',(near,)),
                  (key,f'{key} zero even',rect,'1_even.webp',None),
                  (key,f'{key} zero odd',rect,'1_odd.webp',None),
                  (key,f'{key} zero all',rect,'1_all.webp',None)]
    for z in (.65,1.05):
        W=round(160*z)+8;h=round(154*z)+10
        plate=Image.new('RGB',(145+3*(W+5),55+len(tiles)*(h+7)),'#202623');d=ImageDraw.Draw(plate)
        d.text((8,5),f'Crown R2b {z}× · texture view, NOT game frame',font=H,fill='#e6dcc8')
        for j,t in enumerate(('Intact / repair','R2 preceding','R2b physical')):d.text((145+j*(W+5),33),t,font=F,fill='#e4dacc')
        for i,(side,name,rect,asset,modules) in enumerate(tiles):
            y=55+i*(h+7);d.text((6,y+9),name,font=F,fill='#f3e4ce')
            for j,folder in enumerate((f.source,f.old,f.new)):
                pic=stock if j==0 else Image.open(folder/asset).convert('RGBA')
                im=sample(row,stock,pic,rect,side,modules if j else None)
                im=im.resize((round(im.width*z/1.5),round(im.height*z/1.5)),Image.Resampling.LANCZOS)
                x=145+j*(W+5);d.rectangle((x,y,x+W-1,y+h-1),fill='#6e785f')
                plate.paste(im,(x+(W-im.width)//2,y+(h-im.height)//2),im)
        plate.save(f.out/f'crown-r2b-ns-{z}.png')
        # Separate human-friendly N/S review files retain exact zoom.
        for a,b0,name in ((0,5,'north'),(5,10,'south')):
            section=plate.crop((0,55+a*(h+7),plate.width,55+b0*(h+7)))
            s=Image.new('RGB',(plate.width,55+section.height),'#202623')
            s.paste(plate.crop((0,0,plate.width,55)),(0,0));s.paste(section,(0,55))
            s.save(f.out/f'crown-r2b-{name}-{z}.png')
if __name__=='__main__':main()
