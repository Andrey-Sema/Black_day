"""Offline, exact band-clipped CastleArt reproduction of Crown paired E/W cases."""
import argparse,base64,json,zlib
from pathlib import Path
import numpy as np
from PIL import Image,ImageDraw,ImageFont
from scipy import ndimage

p=argparse.ArgumentParser()
p.add_argument("--assets",required=True,type=Path);p.add_argument("--out",required=True,type=Path);p.add_argument("--directional-split",action="store_true")
a=p.parse_args();a.out.mkdir(parents=True,exist_ok=True)
stem=a.assets/"castle_1_gate_pairs"
m=json.loads(stem.with_suffix(".json").read_text())["gates"]
actors=Image.open(stem.with_suffix(".png")).convert("RGBA")
under=Image.open(stem.with_name(stem.name+"_underlay.png")).convert("RGBA")
def crop(img,rect):
    x,y,w,h=rect;return np.asarray(img.crop((x,y,x+w,y+h))).astype(np.int64)
def compose(key,state,n):
    row=m[key];A=crop(actors,row["cells"][n]);B=crop(under,row["wall_cells"][state])
    h,w=A.shape[:2]
    d=np.frombuffer(zlib.decompress(base64.b64decode(row["visibility"][state])),np.uint8).reshape(16,h,w)[n].astype(np.int64)
    alpha=(A[...,3]*(255-d)+127)//255
    x=alpha*255;y=B[...,3]*(255-alpha);tot=x+y
    col=(A[...,:3]*x[...,None]+B[...,:3]*y[...,None]+tot[...,None]//2)//np.maximum(tot[...,None],1)
    return np.concatenate((col,((tot+127)//255)[...,None]),axis=2).astype(np.uint8)
def case(key,ruin,normal,n):
    row=m[key];wx,wy,ww,wh=row["world_rect"];W,H=row["cells"][0][2:]
    band=np.floor((wy+(np.arange(H)+.5)/1.5+60)/(.66*64)).astype(int)
    rel={k:("all" if k-1 in ruin else "odd" if k%2 else "even") for k in ruin}
    layers={v:compose(key,v,n) for v in {normal,"all",*rel.values()}}
    out=layers[normal].copy()
    for k,v in rel.items():
        belongs=band==k
        out[belongs]=layers[v][belongs]
        if a.directional_split and k-1 not in ruin and k+1 in ruin:
            # Candidate directional art source selection only. Preserve top
            # cap from preceding standing part, take actual common grounded
            # bottom fragments from ALL behind the open next module.
            mid=(k+.5)*.66*64-60
            bottom=belongs&(wy+(np.arange(H)+.5)/1.5>=mid)
            out[bottom]=layers["all"][bottom]
    return out
def strips(im):
    b=im[...,3]>=128;lab,n=ndimage.label(b,np.ones((3,3),np.uint8))
    hist=np.bincount(lab.ravel())
    result=[]
    for i,rect in enumerate(ndimage.find_objects(lab),1):
        if rect is None:continue
        yy,xx=rect;w=xx.stop-xx.start;h=yy.stop-yy.start
        if 8<=w and h<=max(8,w*.36) and 8<=hist[i]<=220:
            result.append((int(hist[i]),[xx.start,yy.start,xx.stop,yy.stop]))
    return result
font=ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf",12)
logged={}
for key,centre in (("front9",9),("front16",16),("rear9",9),("rear16",16)):
    variations=[]
    for n in (5,10,11,14,15):
      for normal in ("intact","heavy"):
       for ruin in ((centre-1,),(centre+1,),(centre-2,centre-1),(centre+1,centre+2),(centre-1,centre),(centre,centre+1)):
        im=case(key,set(ruin),normal,n);hits=strips(im)
        logged[f"{key}:{n}:{normal}:{ruin}"]=hits
        if hits:variations.append((sum(c for c,_ in hits),n,normal,ruin,im,hits))
    shortlist=sorted(variations,key=lambda t:t[0],reverse=True)[:12]
    width=4*160;height=max(1,(len(shortlist)+3)//4)*(381+34)
    page=Image.new("RGB",(width,height),(110,120,95));draw=ImageDraw.Draw(page)
    for i,(_,n,normal,ruin,im,hits) in enumerate(shortlist):
        x=i%4*160+6;y=i//4*(381+34)+23
        draw.text((x,y-19),f"{n}/{normal}/{ruin}",font=font,fill='white')
        q=Image.fromarray(im);page.paste(q,(x,y),q)
        for _,(l,t,r,b) in hits:draw.rectangle((x+l-1,y+t-1,x+r+1,y+b+1),outline=(242,111,40),width=1)
    page.save(a.out/f"{key}-band-strip-audit.png")
(a.out/"all-gate-band-strip-audit.json").write_text(json.dumps(logged,indent=2)+"\n")
print("mixed cases",len(logged),"with detached horizontal components",sum(bool(v) for v in logged.values()))
