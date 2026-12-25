#!/usr/bin/env python3
"""Equal-scale original and pilot movement frame comparison, no in-game capture."""
from pathlib import Path
from PIL import Image,ImageDraw
from pilot_compare import dye,tile,first

BASE=Path(__file__).resolve().parent
ASSETS=BASE.parents[3]/"assets/art/units/army"
VIEWS=("side","front","back")
ROLES=("swordsman","archer","sapper")
ACTIONS=("idle","walk","ready","attack","hit")

def main():
 for role in ROLES:
  w,h=94,71
  l,t,gap=112,52,3
  out=Image.new('RGB',(l+12*w+gap,t+15*(h+gap)),(35,42,34))
  d=ImageDraw.Draw(out)
  d.text((8,7),f'BLACK DAY / {role} / exact original and pilot at 0.49x / team dye preview',fill='white')
  d.text((l+3,t-17),'Original game art: frames 0–5',fill='white')
  d.text((l+6*w+gap+3,t-17),'New pilot: frames 0–5',fill='white')
  for vi,v in enumerate(VIEWS):
   op=(ASSETS/f'unit_{role}') if v=='side' else (ASSETS/f'views/unit_{role}_{v}')
   np=BASE/f'frames/{role}-{v}'
   for ai,a in enumerate(ACTIONS):
    row=(5 if v=='side' else 6) if a=='hit' else ai
    y=t+(vi*5+ai)*(h+gap)
    d.text((8,y+10),v+'\n'+a,fill='white')
    for before,pre in enumerate((op,np)):
     for j in range(1 if a=='hit' else 6):
      c=first(Path(str(pre)+'_atlas.png'),row,j);m=first(Path(str(pre)+'_mask.png'),row,j)
      img=tile(dye(c,m),.49);b=Image.new('RGB',(w,h),'#6e785f');b.paste(img,(0,0),img)
      out.paste(b,(l+(before*6+j)*w+before*gap,y))
  out.save(BASE/f'motion-{role}-049.png',optimize=True)
if __name__=='__main__':
 main()
