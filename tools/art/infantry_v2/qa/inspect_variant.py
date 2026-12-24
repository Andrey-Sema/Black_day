"""Independent close-stage board for a single completed atlas, before the opposing variant."""
from argparse import ArgumentParser
from pathlib import Path
from PIL import Image, ImageDraw
from atlas_audit import Audit, _shader, _font, VIEWS, FACTIONS

def inspect(a,out):
    poses=[('idle',0),('ready',0),('attack',0),('attack2',0),
           ('reload',3),('hit',0),('climb',1)]
    step=228
    row=312
    img=Image.new('RGB',(len(poses)*step,len(VIEWS)*row+30),'#262a21')
    d=ImageDraw.Draw(img)
    font=_font(13)
    d.text((7,5),f'{a.faction} / {a.kind} / physical sprite crop 3×, re-dyed from exact atlases',font=font,fill='#eee7d7')
    for i,v in enumerate(VIEWS):
        for j,(phase,c) in enumerate(poses):
            if (v,phase) not in a.images:
                continue
            body,mask=a.images[v,phase][c]
            color=_shader(body,mask,a.faction)
            box=color.getchannel('A').getbbox()
            if box is None:
                continue
            color=color.crop((box[0],0,box[2],136))
            color=color.resize((color.width*3,color.height*3),Image.Resampling.LANCZOS)
            color.thumbnail((step-12,row-27),Image.Resampling.LANCZOS)
            x,y=j*step,30+i*row
            d.rectangle((x+2,y+22,x+step-3,y+row-3),fill='#6e785f')
            img.paste(color,(x+(step-color.width)//2,y+row-13-color.height),color)
            d.text((x+8,y+5),f'{v}/{phase}/{c}',font=font,fill='#eee7d7')
    img.save(out,optimize=True)

if __name__=='__main__':
    p=ArgumentParser(description=__doc__)
    p.add_argument('faction',choices=FACTIONS)
    p.add_argument('role')
    p.add_argument('atlasses',type=Path)
    p.add_argument('out',type=Path)
    v=p.parse_args()
    a=Audit(v.faction,v.role,v.atlasses)
    a.run()
    inspect(a,v.out)
