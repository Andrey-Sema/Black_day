"""Published R4 vs actual newly packed R5 source crops, at actual battle zoom."""
import argparse,ast,json
from pathlib import Path
import numpy as np
from PIL import Image,ImageDraw,ImageFont
p=argparse.ArgumentParser()
for k in ("repo","packer","before","after","raw","out"):p.add_argument("--"+k,type=Path,required=True)
a=p.parse_args();a.out.mkdir(parents=True,exist_ok=True)
idx=json.loads((a.repo/"assets/art/fortress/keeps/keeps.json").read_text())
f=next(n for n in ast.parse(a.packer.read_text()).body if isinstance(n,ast.FunctionDef) and n.name=="patch")
scope={'np':np,'cells':idx['2']['cells'],'d':1.5};exec(compile(ast.Module([f],[]),str(a.packer),'exec'),scope)
P=scope['patch'];src=[np.asarray(Image.open(v).convert("RGBA")) for v in (a.before,a.after)]
font=ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf",13)
for z in (.65,1.05):
 CW=175;CH=round(171*z/1.5)+40;out=Image.new("RGB",(4*CW,65+2*CH),(31,36,33));draw=ImageDraw.Draw(out)
 draw.text((10,6),f"STAR R5 • published R4 deck / new physically authored source • zoom {z:.2f}",font=font,fill='white')
 draw.text((10,27),"Actual texture sampling with gate HP-band marks, NOT Godot screenshots",font=font,fill=(210,210,199))
 for i,g in enumerate(("front9","front16","rear9","rear16")):
  geo=json.loads((a.raw/g/"full_deck_geometry.json").read_text());wy=geo["world_rect"][1]
  center=(608 if g.endswith("9") else 1056)*.66-60
  for j,arr in enumerate(src):
   im=Image.fromarray(P(arr,geo["world_rect"],geo["pixels"]))
   im=im.resize((round(im.width*z/1.5),round(im.height*z/1.5)),Image.Resampling.LANCZOS)
   x=i*CW+(CW-im.width)//2;y=50+j*CH
   draw.text((x,y),g+(" shipped R4" if j==0 else " physical R5"),font=font,fill="white")
   draw.rectangle((x,y+18,x+im.width,y+18+im.height),fill=(110,120,95))
   out.paste(im,(x,y+18),im)
   for edge in (center-32*.66,center+32*.66):
     yp=y+18+round((edge-wy)*z)
     draw.line((x-6,yp,x-1,yp),fill=(241,149,60),width=2)
 out.save(a.out/f"star-r5-gates-source-ab-{z:.2f}.png")
