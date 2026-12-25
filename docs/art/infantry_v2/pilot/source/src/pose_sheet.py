"""Actual canonical selected action frames, no painted corrections."""
from pathlib import Path
from PIL import Image,ImageDraw
dst=Path(__file__).resolve().parent.parent/'pilot-canonical'
roles=('swordsman','archer','sapper');views=('side','front','back');seq=[('idle',0),('walk',1),('walk',4),('ready',0),('attack',0),('attack',2),('attack',5),('hit',0)]
cell=(122,128);im=Image.new('RGB',(cell[0]*len(seq),cell[1]*9+30),'#292c25');d=ImageDraw.Draw(im)
for i,(a,n) in enumerate(seq):d.text((i*cell[0]+4,8),a+' '+str(n),fill='white')
for j,(role,view) in enumerate((u,v)for u in roles for v in views):
 for i,(a,n) in enumerate(seq):
  x=i*cell[0];y=j*cell[1]+30
  d.rectangle((x+1,y+1,x+cell[0]-2,y+cell[1]-2),fill='#6e785f')
  if i==0:d.text((x+4,y+3),role+' '+view,fill='white')
  p=Image.open(dst/role/f'{view}-{a}-{n}.png').convert('RGBA')
  p=p.crop((10,15,132,143));im.paste(p,(x,y),p)
im.save(dst/'actual-poses.png')
