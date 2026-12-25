"""Exact straight-alpha 2x downsample and diagnostic pilot sheets."""
from pathlib import Path
import argparse, json, hashlib, numpy as np
from PIL import Image, ImageDraw
ROOT=Path(__file__).resolve().parent.parent
ROLES=('swordsman','archer','sapper'); VIEWS=('side','front','back')
def reduce(p):
    im=Image.open(p).convert('RGBA')
    if im.size!=(384,288):raise ValueError((str(p),im.size))
    return np.array(im.resize((192,144),Image.Resampling.LANCZOS))
def save(a,p):
    a=a.copy();a[a[:,:,3]==0,:3]=0
    p.parent.mkdir(parents=True,exist_ok=True);Image.fromarray(a).save(p)
def measure(a,rows=(.5,.78),bounds=None):
    ys,xs=np.where(a[:,:,3]>100)
    if not len(ys):return {}
    ymin,ymax=(int(ys.min()),int(ys.max())) if bounds is None else bounds
    return {'y':[int(ys.min()),int(ys.max())], 'x':[int(xs.min()),int(xs.max())], 'rows': {str(q):[i:=round(ymin+q*(ymax-ymin)),int(np.count_nonzero(a[i,:,3]>100))] for q in rows}}
def do_pack(src,dst):
    checks={}
    for u in ROLES:
        checks[u]={}
        for p in sorted((src/u).glob('*.png')):
            if p.stem.endswith(('_mask','_body')):continue
            a=reduce(p);m=reduce(p.with_name(p.stem+'_mask.png'));m[:,:,2]=0;m[:,:,3]=a[:,:,3]
            save(a,dst/u/p.name);save(m,dst/u/(p.stem+'_mask.png'))
            body=p.with_name(p.stem+'_body.png')
            if body.exists():
                b=reduce(body);save(b,dst/u/(p.stem+'_body.png'))
                if p.stem.endswith('idle-0'):
                    d=measure(a);d['body']=measure(b,bounds=d['y']);d['body_self']=measure(b)
                    view=p.name.split('-')[0]
                    old=np.array(Image.open(ROOT/'references'/f'{u}-{view}.png').convert('RGBA'))
                    d['old']=measure(old);checks[u][view]=d
        proof=src/u/'pose-proof.json'
        if proof.exists():(dst/u/'pose-proof.json').write_bytes(proof.read_bytes())
    (dst/'idle-metrics.json').write_text(json.dumps(checks,indent=2)+'\n')
    return checks
def tint(im,mask):
    a=np.asarray(im).copy();m=np.array(mask,dtype=np.float32)/255
    # Keep same simple blue material response for visual structural proof; not runtime shader.
    rgb=a[:,:,:3].astype(float);lum=rgb@np.array([.2126,.7152,.0722]);blue=np.stack([lum*.61,lum*.83,lum*1.20],axis=-1)
    t=m[:,:,0,None];rgb=rgb*(1-t)+blue*t
    a[:,:,:3]=np.clip(rgb,0,255).astype(np.uint8)
    return Image.fromarray(a)
def board(dst):
    cellw,cellh=204,270;board=Image.new('RGB',(cellw*6,cellh*3+45),'#302f2b');dr=ImageDraw.Draw(board)
    for i,v in enumerate(VIEWS):
        dr.text((2*i*cellw+16,12),f'{v.upper()} / OLD',fill='#fff0ce');dr.text(((2*i+1)*cellw+16,12),'BLENDER / V3',fill='#fff0ce')
    for row,u in enumerate(ROLES):
        for i,v in enumerate(VIEWS):
            old=Image.open(ROOT/'references'/f'{u}-{v}.png').convert('RGBA')
            new=Image.open(dst/u/f'{v}-idle-0.png').convert('RGBA')
            for j,im in enumerate((old,new)):
                x=(2*i+j)*cellw;y=row*cellh+45
                dr.rectangle((x+4,y+1,x+cellw-4,y+cellh-6),fill='#6e785f')
                im=im.crop((14,26,114,127)).resize((200,202),Image.Resampling.NEAREST)
                board.paste(im,(x+2,y+26),im)
                dr.text((x+8,y+5),u,fill='white')
    board.save(dst/'idle-old-new.png')
if __name__=='__main__':
    ap=argparse.ArgumentParser();ap.add_argument('src',type=Path);ap.add_argument('dst',type=Path);a=ap.parse_args()
    print(json.dumps(do_pack(a.src,a.dst),indent=2));board(a.dst)
