"""Blender pass: sparse, knee-low masonry at each edge-on curtain's opened ground.
The sides of the passage carry most stones. No mortar plate spans the pedestrian lane.
"""
import math
import random
import sys
from pathlib import Path

args=dict(a[2:].split('=',1) for a in sys.argv if a.startswith('--') and '=' in a)
src=Path(args.get('source',Path(__file__).with_name('bake.py'))).resolve()
base,_=src.read_text().rsplit('\nmaterials()\n',1)
env={'__file__':str(src),'__name__':'__main__'}
exec(compile(base,str(src),'exec'),env)
env['materials']()
plan=env['PLAN']; M=env['M']; b=env['builder'](seed=1023,bevel=.3)
prof=plan.get('debris_profile',{})
passages={(v['side'],v['k']):v for v in plan.get('passages',[])}

for s in plan['impact_sites']:
    if s['side'] not in ('front','rear'):continue
    k=s['k'];r=random.Random(s['seed']+961)
    # XY positions at ground; bands are projected from the top of the adjoining
    # full walk. In an open cut the rear-facing abutment is visible below it.
    sgn=1 if s['side']=='front' else -1
    line=0 if sgn==1 else -1536
    foot=(k+.5)*64-60/.66
    for pile in range(3):
        if passages:
            # Follow the real wall cross-section. Piles rest on its two banks,
            # leaving the middle of a wide bastion open instead of laying a sill.
            passage=passages[s['side'],k]
            a0,a1=passage['x0'],passage['x1']
            bank=min(a1-a0,40)*r.uniform(.2,.5)
            x=(a0+bank if pile==0 else a1-bank)
            if pile==2: x+=(a0-a1)*.14
        else:
            x=line+(sgn if pile==0 else -sgn)*r.uniform(13,37)
        y=foot+r.uniform(-18,19)
        count=r.randrange(9,13) if not pile else r.randrange(3,7)
        for num in range(count):
            a=r.uniform(0,math.tau); reach=r.uniform(0,11)*(.6 if pile else 1)
            dx,dy=x+math.cos(a)*reach,y+math.sin(a)*reach
            w=r.uniform(4.5,10.8)*(1.11 if num==0 and pile==0 else .85)*prof.get('chip',1)
            d=w*r.uniform(.61,.94);h=w*r.uniform(.28,.49)
            pts=[];n=r.choice((5,6));yaw=r.uniform(-math.pi,math.pi)
            for z,scale in ((.2,.82),(h*.70,1),(h,.64)):
                for j in range(n):
                    angle=j*math.tau/n+yaw; radius=scale*r.uniform(.85,1)
                    pts.append((dx+w*.55*math.cos(angle)*radius,-dy+d*.55*math.sin(angle)*radius,
                                z*(1+.13*math.sin(angle-yaw))))
            faces=[tuple(range(n-1,-1,-1)),tuple(range(n*2,n*3))]
            faces +=[(q*n+j,q*n+(j+1)%n,(q+1)*n+(j+1)%n,(q+1)*n+j) for q in range(2) for j in range(n)]
            b.solid(M['dressed'] if num%5==0 else (M['mortar'] if num%4==0 else M['body']),pts,faces,r.random())
env['done'](b)
s=env['stage']
for catcher in s.catchers:catcher.hide_render=True
s.sheet.camera_and_light(s.scene,samples=10);s.scene.cycles.use_denoising=False
s.sheet.render(s.scene,args['out']);print('DONE',args['out'])
