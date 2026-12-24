"""Blender entry point for a physical outer-wall bake. Input uses outer_damage_plan.py.
Keep the game's existing camera, hand-painted material palette, masonry and roof model.
"""
import json
import math
import random
import sys
from pathlib import Path

ARGS = dict(a[2:].split('=',1) for a in sys.argv if a.startswith('--') and '=' in a)
source=Path(ARGS.get('source',Path(__file__).with_name('bake.py'))).resolve()
definition,_=source.read_text().rsplit('\nmaterials()\n',1)
env={'__file__':str(source),'__name__':'__main__'}
exec(compile(definition,str(source),'exec'),env)
B,M,scene,V=(env['B'],env['M'],env['stage'].scene,env['Vector'])
plan=env['PLAN']; grade=int(ARGS['grade'])
env['materials']()
old=B._oriented
rng=random.Random(864)
ink=env['paint'].material('Freshly exposed split core',plan['look']['dressed'],vary=.15,cavity=.37,wear=.13)
ink['quiet']=True
locations=plan['impact_sites']
profile=plan.get('debris_profile',{})
chunk=float(profile.get('chip',1))

grid={}
for k in locations:
    x0,y0,x1,y1=k['bounds']
    for ix in range(math.floor(x0/64),math.floor(x1/64)+1):
        for iy in range(math.floor(y0/64),math.floor(y1/64)+1):
            grid.setdefault((ix,iy),[]).append(k)


def hole(x,y):
    for k in grid.get((math.floor(x/64),math.floor(y/64)),()):
        ax,ay,bx,by=k['bounds']
        if not ax<=x<=bx or not ay<=y<=by:
            continue
        q=k['footprint']; inside=False
        for (a,b),(c,d) in zip(q,q[1:]+q[:1]):
            if (b>y)!=(d>y) and x<a+(y-b)*(c-a)/(d-b):
                inside=not inside
        if inside:
            return k
    return None


def fracture(b,mat,center,size,along,up,variation=None):
    x,y,z=center
    k=hole(x,y) if z>31 and mat in (M['body'],M['dressed'],M['flag']) else None
    if not k or z<k['ceiling']-6:
        return old(b,mat,center,size,along,up,variation)
    if z>=k['ceiling']+1.2:
        return None
    r=random.Random(k['seed']+round(x*13)+round(y*9)+round(z*7))
    loc=V(center)-V((*k['outer'],0))*r.uniform(.3,2.1)
    loc.z-=r.uniform(.25,1.7)
    return old(b,ink if r.random()<.36 else mat,loc,tuple(s*r.uniform(.79,.97) for s in size),
               V(along)+V((0,0,r.uniform(-.21,.2))),up,variation)


B._oriented=fracture
# For new families the tufts/shrubs rooted in the missing parapet are physically
# absent, not floating green specks. No changes to Crown's canonical output.
if profile:
    plan['ops']=[o for o in plan['ops'] if not
                (o['op'] in ('tuft','shrub') and hole(*o['at'][:2]) and
                 o['at'][2] >= hole(*o['at'][:2])['ceiling'])]
env['masonry']()
B._oriented=old
# Chunky stones show the core at the cut. A separate ground deposit is small;
# never fill the new notch with rubble to its former height.
rocks=env['builder'](seed=908,bevel=.27)
for k in locations:
    c=V((*k['center'],0));t=V((*k['axis'],0));n=V((*k['outer'],0));r=random.Random(k['seed'])
    for j in range(9 if grade==1 else int(profile.get('cloud',15))):
        u=r.uniform(-.81,.82);v=r.uniform(-.55,-.05)
        pos=c+t*u*k['width']+n*v*k['deep']
        if hole(pos.x,pos.y) is not k:
            continue
        pos.z=k['ceiling']+r.uniform(-1.6,.9)
        old(rocks,ink if j%3==0 else M['body'],pos,
            tuple(w*chunk for w in (r.uniform(3.0,6.8),r.uniform(1.8,4.5),r.uniform(2.0,6.3))),
            t+n*r.uniform(-.66,.63)+V((0,0,r.uniform(-.5,.46))),V((0,0,1)),r.random())
    for j in range(3 if grade==1 else 8):
        pos=c+t*r.uniform(-.76,.88)*k['width']+n*r.uniform(-1,8)
        pos.z=r.uniform(.7,2.3)
        old(rocks,M['body'] if j%3 else ink,pos,tuple(w*chunk for w in (r.uniform(1.8,5.5),r.uniform(.9,3.0),r.uniform(1.6,4.4))),
            t+n*r.uniform(-.96,.93),V((0,0,1)),r.random())
env['done'](rocks)
env['towers']()
# Deform the masonry geometry of each gate before its materials are joined. Upper
# coping and one arch spring chip; no change to the opening, moving leaves or iron.
sys.path.insert(0,str(Path(__file__).resolve().parent))
from outer_damage_gate import install
install(env,grade,detail=ARGS.get('integral-gate-details')=='1')
if profile:
    plan['guns']=[g for g in plan['guns'] if hole(g[0],-g[1]) is None]
env['guns']();env['rocks']()
if profile:
    # Preserve the normal ivy RNG/coverage while culling only leaves on a
    # removed face. B.Builder.solid receives unscaled local XY and Z.
    base_solid=B.Builder.solid
    def keep_leaf(builder,mat,pts,*args,**kwargs):
        x=sum(p[0] for p in pts)/len(pts);y=sum(p[1] for p in pts)/len(pts)
        z=sum(p[2] for p in pts)/len(pts)
        scar=hole(x,y)
        if scar and z>scar['ceiling']: return None
        return base_solid(builder,mat,pts,*args,**kwargs)
    B.Builder.solid=keep_leaf
    try:env['ivy']()
    finally:B.Builder.solid=base_solid
else:env['ivy']()
for catcher in env['stage'].catchers:
    catcher.hide_render=True
s=env['stage'];s.sheet.camera_and_light(scene,samples=int(ARGS.get('samples','12')))
scene.cycles.use_denoising=False
a,b,c,d = map(float,ARGS.get('region','0,0,2320,2240').split(','))
scene.render.use_border=True;scene.render.use_crop_to_border=True
scene.render.border_min_x=a/2320;scene.render.border_max_x=c/2320
scene.render.border_min_y=1-d/2240;scene.render.border_max_y=1-b/2240
out=Path(ARGS['out']);s.sheet.render(scene,str(out))
print('DONE physical Crown render',out)
