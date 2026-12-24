"""Technical full gate plate A/B at actual battle zoom; NOT a Godot frame."""
import argparse,json
from pathlib import Path
from PIL import Image,ImageDraw,ImageFont

p=argparse.ArgumentParser();p.add_argument("--raw",required=True,type=Path);p.add_argument("--out",required=True,type=Path)
a=p.parse_args();a.out.mkdir(parents=True,exist_ok=True)
font=ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf",13)
for z in (.65,1.05):
 s=z/1.5;W=190;H=max(140,round(171*s)+34)
 im=Image.new("RGB",(W*4,H*2+75),(32,36,33));d=ImageDraw.Draw(im)
 d.text((8,8),f"CROWN R2 • physical full gate deck A/B • {z:.2f} zoom",font=font,fill='white')
 d.text((8,29),"Blender crops and actual HP band marks • NOT in-game screenshots",font=font,fill=(200,200,193))
 for i,g in enumerate(("front9","front16","rear9","rear16")):
  q=a.raw/g;meta=json.loads((q/"full_deck_geometry.json").read_text())
  wx,wy,ww,wh=meta["world_rect"]
  y=(608 if g.endswith('9') else 1056)*.66-60
  for j,k in enumerate(("before","after")):
   p=Image.open(q/(f"full_deck_{k}.png")).convert("RGBA");p=p.resize((round(p.width*s),round(p.height*s)),Image.Resampling.LANCZOS)
   X=i*W+20;Y=55+j*H
   d.text((X,Y),f"{g} / {k}",font=font,fill='white')
   d.rectangle((X,Y+18,X+p.width,Y+18+p.height),fill=(110,120,95))
   im.paste(p,(X,Y+18),p)
   # Tick lines sit outside the photo instead of painting a fake crack/shadow.
   for edge in (y-32*.66,y+32*.66):
      e=Y+18+round((edge-wy)*z)
      d.line((X-6,e,X-1,e),fill=(238,151,73),width=2)
 im.save(a.out/f"crown-r2-full-gates-{z:.2f}.png")
