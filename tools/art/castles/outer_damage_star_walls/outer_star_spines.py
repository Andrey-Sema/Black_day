"""Remove unsupported narrow vertical prongs from Star's adjacent N/S rubble.
Use actual source Blender transparency; do not repurpose the gate or turret alpha.
"""
from pathlib import Path
import json, numpy as np
from PIL import Image,ImageFilter
from outer_damage_pack import packed,xy_for_cell,D,OR,FULL
from outer_star_shoulder import gate_rects

def spans(a,short,radius):
    out=np.zeros_like(a,bool)
    for y,line in enumerate(a):
        idx=np.flatnonzero(np.r_[False,line,False][1:]!=np.r_[False,line,False][:-1])
        lo,hi=idx[0::2],idx[1::2];span=hi-lo;choose=span<=radius if short else span>=radius
        if not choose.any():continue
        changes=np.zeros(len(line)+1,np.int8); changes[lo[choose]]=1;changes[hi[choose]]=-1
        out[y]=changes[:-1].cumsum(dtype=np.int16)>0
    return out

def spines(work,source,gate,picpath,output):
    cfg=json.loads((source/'keeps.json').read_text());row=cfg['2'];row['size']=(2560,1824)
    raw=Image.open(work/'ruin_all.png').getchannel('A');a=np.asarray(raw)>10
    thin=spans(a,True,20)
    tall=spans(thin.T,False,18).T
    taper=(Image.fromarray(tall).convert('L').filter(ImageFilter.MaxFilter(9)))
    # Preserve the low buttress/root, small stones and caps; eliminate only tall needles.
    where=tall | (thin & (np.asarray(taper)>0))
    pb=np.asarray(packed(Image.fromarray(where).convert('L'),row))>0
    inside=Image.open(source/'2_intact.webp').getchannel('A')
    # A true flagstaff or skinny piece in the intact original is not a fractured seam.
    # Packed islands abut unrelated alpha: eroding them there falsely protects a
    # vertical 8-pixel strip at exactly the render seam. Filter in stage space.
    original=Image.new('L',FULL)
    for x,y,w,h,l,t in row['cells']:
        ll,tt,rr,bb=(round((v+o)*D) for v,o in zip((x,y,x+w,y+h),OR*2))
        original.paste(inside.crop((l,t,l+rr-ll,t+bb-tt)),(ll,tt))
    # Reach up into an edge cap while keeping genuine detached flags outside it.
    solid=np.asarray(packed(original.filter(ImageFilter.MinFilter(9)).filter(
        ImageFilter.MaxFilter(21)),row))>100
    corner=np.asarray(packed(Image.open(work/'corner_only.png').getchannel('A'),row))>0
    protected=(np.asarray((gate if isinstance(gate,Image.Image) else Image.open(gate)).convert('L'))>0)|corner
    can=pb&solid&~protected
    q=np.asarray(Image.open(picpath).convert('RGBA')).copy();n=0
    rects=list(gate_rects(json.loads((work/'star_1.json').read_text()),row))
    for cell in row['cells']:
        x,y,d=xy_for_cell(cell);rect=np.s_[d[1]:d[3],d[0]:d[2]]
        k=(x+1568)/64; side=(x>=-1504)&(x<-32)&((y<72)|(y>=1664*.66-232))
        # All cuts are within the genuine physical cross-module zigzag.
        mask=can[rect]&side&(abs(k-np.rint(k))*64<8)
        for cx,cy,w,h in rects:
            mask&=~((x>cx-1)&(x<cx+w+1)&(y>cy-1)&(y<cy+h+1))
        # The real central N/S gatehouse can quite properly survive in both conditions.
        mask&=~((abs(x+768)<64)&((y<40)|(y>1150)))
        n+=int(((q[rect][...,3]>0)&mask).sum())
        q[rect][mask]=0
    Image.fromarray(q).save(output,lossless=True,quality=82,method=4,exact=True)
    print('Star adjacent N/S: unsupported seam pixels removed',n,flush=True)
if __name__=='__main__':
    import sys
    spines(*[Path(p) for p in sys.argv[1:]])
