"""Contact sheets composed only from exact accepted runtime art."""
from pathlib import Path
from PIL import Image, ImageDraw
import argparse
p=argparse.ArgumentParser(); p.add_argument('root',type=Path);p.add_argument('out',type=Path);args=p.parse_args()
root=args.root; out=args.out; out.mkdir(parents=True,exist_ok=True)
roles=['shield_captain','saboteur','routier','gallowglass','landsknecht','longbowman','arbalester','janissary','grenadier','musketeer']
assert all((root/f/unit).exists() for k in roles for f in ('erenwald','sarven') for unit in [f'unit_{k}_atlas.png']), 'incomplete final wave3'
for scale,name in [(1.45,'lineup-close'),(.49,'lineup-game-scale')]:
 w,h=round(192*scale),round(144*scale); left=122; top=62
 sheet=Image.new('RGB',(left+6*w,top+len(roles)*(h+8)),(36,42,33)); draw=ImageDraw.Draw(sheet)
 draw.text((12,10),'BLACK DAY / INFANTRY V2 — exact Blender sprite atlases',fill='white')
 draw.text((12,28),'Not an in-game screenshot; original neutral material, team mask approximated.',fill=(213,220,203))
 labels=['ERENWALD SIDE','FRONT','BACK','SARVEN SIDE','FRONT','BACK']
 for i,l in enumerate(labels): draw.text((left+i*w+5,top-17),l,fill=(213,220,203))
 for n,k in enumerate(roles):
  y=top+n*(h+8);draw.text((9,y+12),k,fill=(250,245,226))
  for i,f in enumerate(('erenwald','sarven')):
   for v,suffix in enumerate(('','_front','_back')):
    prefix=root/f/f'unit_{k}{suffix}'
    body=Image.open(str(prefix)+'_atlas.png').convert('RGBA').crop((0,0,192,144))
    mask=Image.open(str(prefix)+'_mask.png').convert('RGBA').crop((0,0,192,144))
    # Team mask overlay for comparison only; actual game shader preserves light.
    tint=(53,94,170) if i==0 else (157,55,45)
    pix=body.load();mpx=mask.load()
    for yy in range(144):
     for xx in range(192):
      a=mpx[xx,yy][0]/255*0.82
      r,g,b,alpha=pix[xx,yy]
      light=(r+g+b)/3/140
      pix[xx,yy]=(*[max(0,min(255,round(old*(1-a)+new*light*a))) for old,new in zip((r,g,b),tint)],alpha)
    body=body.resize((w,h),Image.Resampling.LANCZOS)
    tile=Image.new('RGB',(w,h),(110,120,95));tile.paste(body,(0,0),body)
    sheet.paste(tile,(left+(i*3+v)*w,y))
 sheet.save(out/(name+'.png'))
