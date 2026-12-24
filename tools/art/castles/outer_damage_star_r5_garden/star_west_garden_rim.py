"""Physical local torn garden edge on Star's west bastion (not field shader)."""
import json
import math
import random
import struct
import sys
from pathlib import Path

RECT=(-1592,484,56,50)
TOP=13*42.24-60
BOTTOM=14*42.24-60


def add_star_west_garden_rim(env,variant):
    assert variant in ('odd','even','all','proof')
    if variant=='even':
        return set()
    assert env['LOOK']['brick'] and any(t['key']=='flank' and (t['x'],t['y'])==(-1638,832) for t in env['PLAN']['towers'])
    scene=env['stage'].scene;before=set(scene.objects)
    material=env['M'];paint=env['paint'];rng=random.Random(931367)
    root=paint.material('Star torn garden soil','856343',vary=.16,mottle=(.77,1.11),mottle_scale=.045,cavity=.48,wear=.17)
    root['quiet']=True
    b=env['builder'](seed=93411,bevel=.26)
    def at(x,s,z):
        return x,-(s+.75*z)/.66,z
    def solid(bottom,top,mat):
        n=len(bottom)
        faces=[tuple(range(n-1,-1,-1)),tuple(range(n,2*n))]
        faces.extend((i,(i+1)%n,(i+1)%n+n,i+n) for i in range(n))
        b.solid(mat,bottom+top,faces,rng.random())
    if variant in ('odd','proof'):
        # The upper edge is valid only when preceding k12 stands. Wedges lean
        # back into that actual bastion: ground roots north of the opening;
        # their visible torn ends at z~80 advance by unequal screen distances.
        bounds=(-1591,-1583,-1575,-1567,-1558,-1548,-1538.7)
        depths=(3.2,8.4,6.0,10.3,4.5,7.4)
        for i,(l,r) in enumerate(zip(bounds,bounds[1:])):
            l+=rng.uniform(.12,.55);r-=rng.uniform(.10,.43);mid=(l+r)/2
            tip=TOP+depths[i]
            D=[(l,TOP-1.8,79.1),(r,TOP-1.8,79.1),
               (r,tip-rng.uniform(1.0,2.1),77.5),
               (mid,tip,77.0+rng.uniform(-.5,1.2)),
               (l,tip-rng.uniform(.8,2.3),78.1)]
            core=[at(x,TOP-4.0 if j<2 else TOP-1.0+rng.uniform(.0,.8),0) for j,(x,s,z) in enumerate(D)]
            solid(core,[at(x,s,z) for x,s,z in D],root if i%3!=1 else material['body'])
            # Roots under the cap, and remnants of the exact canonical turf.
            # No turf spans the entire edge; fresh soil and broken ashlar show.
            if i not in (1,3):
                dh=2.7 if i%2==0 else 3.7
                turf=[(x,s if j<2 else s-dh,z+.8) for j,(x,s,z) in enumerate(D)]
                solid([at(x,s,z-.65) for x,s,z in turf],[at(x,s,z) for x,s,z in turf],material['turf'])
            for j in range(2):
                x=mid+rng.uniform(-1.7,1.7);s=tip-rng.uniform(1.4,2.8);z=76.0+rng.uniform(-.9,.8)
                xx=rng.uniform(1.05,1.7);ss=rng.uniform(.75,1.35)
                lower=[at(x-xx,s-ss,z),at(x+xx,s-ss,z),at(x+xx,s+ss,z),at(x-xx,s+ss,z)]
                upper=[at(x-xx*.8,s-ss*.82,z+1.9),at(x+xx*.7,s-ss*.8,z+1.6),at(x+xx*.84,s+ss*.7,z+1.5),at(x-xx*.72,s+ss*.81,z+2.2)]
                solid(lower,upper,material['dressed'] if (i+j)%4==0 else material['body'])
    # Low fallen clods along the other end. No tall ring or platform survives
    # at this edge when k14 is also breached; each individual clod rests z0.
    rng=random.Random(931918)
    for i,(x,advance) in enumerate(((-1588,6.5),(-1580,4.6),(-1571,7.4),(-1562,2.1),(-1553,6.2),(-1543,2.35))):
        s=BOTTOM-advance;w=rng.uniform(3.6,6.3);rad=rng.uniform(1.1,2.0);h=rng.uniform(3.0,6.2)
        n=rng.choice((5,6,7));spin=rng.uniform(0,math.tau)
        verts=[(w*.5*math.cos(spin+j*math.tau/n)*rng.uniform(.78,1.16),rad*math.sin(spin+j*math.tau/n)) for j in range(n)]
        solid([at(x+dx,s+dy,0) for dx,dy in verts],
              [at(x+dx*.68,s+dy*.65-.36,h*(1+.08*dx)) for dx,dy in verts],
              root if i not in (2,4) else material['body'])
        xx=x+.8;ss=s-.18
        solid([at(xx-1.1,ss-.55,h-.4),at(xx+1.1,ss-.42,h-.4),at(xx+1.2,ss+.48,h-.4),at(xx-.9,ss+.52,h-.4)],
              [at(xx-1.0,ss-.37,h+.65),at(xx+.8,ss-.35,h+1),at(xx+.8,ss+.40,h+.58),at(xx-.75,ss+.46,h+.75)],
              material['turf'] if i%3 else material['dressed'])
    env['done'](b)
    return {o for o in set(scene.objects)-before if o.type=='MESH'}


def render():
    args=dict(v[2:].split('=',1) for v in sys.argv if v.startswith('--') and '=' in v)
    assert float(args.get('density',0))==1.5
    source=Path(args['source']).resolve()
    code=source.read_text().rsplit('\nmaterials()\n',1)[0]
    env={'__file__':str(source),'__name__':'__main__'}
    exec(compile(code,str(source),'exec'),env)
    env['materials']();add_star_west_garden_rim(env,'proof')
    stage=env['stage'];scene=stage.scene
    for o in stage.catchers:o.hide_render=True
    stage.sheet.camera_and_light(scene,samples=int(args.get('samples',14)))
    scene.cycles.use_denoising=False
    x,y,w,h=RECT;ox,oy=env['ORIGIN'];rr=scene.render;ww,hh=rr.resolution_x,rr.resolution_y
    q=lambda a: round(a*1.5)
    x0,y0,x1,y1=q(x+ox),q(y+oy),q(x+ox+w),q(y+oy+h)
    # 0.001 raster px guards float32 floor on exact integer ROI edges.
    rr.use_border=rr.use_crop_to_border=True
    rr.border_min_x=(x0+.001)/ww;rr.border_max_x=(x1+.001)/ww
    rr.border_min_y=(hh-y1+.001)/hh;rr.border_max_y=(hh-y0+.001)/hh
    out=Path(args['out']);out.mkdir(parents=True,exist_ok=True)
    png=out/'west_garden_rim.png'
    stage.sheet.render(scene,str(png));env['look'].finish(png,png,contrast=1.2,saturation=1.05)
    with png.open('rb') as fd:header=fd.read(24)
    assert struct.unpack('>II',header[16:24])==(x1-x0,y1-y0)
    (out/'west_garden_rim_rect.json').write_text(json.dumps({'world_rect':RECT,'pixels':(x1-x0,y1-y0),'atlas_origin':(x0,y0),'owner':13})+'\n')


if __name__=='__main__':render()
