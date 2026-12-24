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
ink=env['paint'].material('Freshly exposed split Crown core',plan['look']['dressed'],vary=.15,cavity=.37,wear=.13)
ink['quiet']=True
spall=env['paint'].material('Riven pale Crown limestone core','e3d5b5',vary=.21,cavity=.42,wear=.18)
spall['quiet']=True
core=env['paint'].material('Raw split Crown masonry','8c7756',vary=.20,cavity=.62,wear=.10)
core['quiet']=True
locations=plan['impact_sites']
profile=plan.get('debris_profile',{})
chunk=float(profile.get('chip',1))

grid={}
for k in locations:
    x0,y0,x1,y1=k['bounds']
    for ix in range(math.floor(x0/64),math.floor(x1/64)+1):
        for iy in range(math.floor(y0/64),math.floor((y1+(88 if k.get('shear') else 0))/64)+1):
            grid.setdefault((ix,iy),[]).append(k)


def hole(x,y,z=80):
    for k in grid.get((math.floor(x/64),math.floor(y/64)),()):
        ax,ay,bx,by=k['bounds']
        local_y=y-max(0,80-z)*(.75/.66) if k.get('shear') else y
        if not ax<=x<=bx or not ay<=local_y<=by:
            continue
        q=k['footprint']; inside=False
        for (a,b),(c,d) in zip(q,q[1:]+q[:1]):
            if (b>local_y)!=(d>local_y) and x<a+(local_y-b)*(c-a)/(d-b):
                inside=not inside
        if inside:
            return k
    return None


def fracture(b,mat,center,size,along,up,variation=None):
    x,y,z=center
    k=hole(x,y,z) if z>12 and mat in (M['body'],M['dressed'],M['flag']) else None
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
        if k.get('shear'):pos.y+=max(0,80-pos.z)*(.75/.66)
        old(rocks,ink if j%3==0 else M['body'],pos,
            tuple(w*chunk for w in (r.uniform(3.0,6.8),r.uniform(1.8,4.5),r.uniform(2.0,6.3))),
            t+n*r.uniform(-.66,.63)+V((0,0,r.uniform(-.5,.46))),V((0,0,1)),r.random())
    for j in range(3 if grade==1 else 8):
        pos=c+t*r.uniform(-.76,.88)*k['width']+n*r.uniform(-1,8)
        pos.z=r.uniform(.7,2.3)
        old(rocks,M['body'] if j%3 else ink,pos,tuple(w*chunk for w in (r.uniform(1.8,5.5),r.uniform(.9,3.0),r.uniform(1.6,4.4))),
            t+n*r.uniform(-.96,.93),V((0,0,1)),r.random())
# Treat the raked excavation edge as authentic broken bed and brick fragments.
# Keep the deeper recess visible: discontinuous broken faces rather than an
# entire clean wall across a hole.
for k in locations:
    t=V((*k['axis'],0));n=V((*k['outer'],0));r=random.Random(k['seed']+386)
    for line in k['core_lines']:
        for aa,bb in zip(line,line[1:]):
            a,b=V((*aa,0)),V((*bb,0))
            length=(b-a).length
            if length<2.5:continue
            along=(b-a).normalized()
            across=V((along.y,-along.x,0))
            for j in range(max(1,int(length/5.6))):
                if r.random() < (.10 if grade==2 else .28):continue
                pos=a+(b-a)*((j+r.uniform(.23,.77))/max(1,int(length/5.6)))
                z=r.uniform(77,83) if grade==1 else r.uniform(71,81)
                pos.z=z-r.uniform(.1,3.2)
                if k.get('shear'):pos.y+=max(0,80-pos.z)*(.75/.66)
                old(rocks,spall if r.random()<.58 else M['body'],pos,
                    (r.uniform(4.5,8.2),r.uniform(3.1,6.0),r.uniform(3.1,5.7)),
                    along+V((0,0,r.uniform(-.28,.29))),V((0,0,1)),r.random())
                if grade==2:
                    # Riven subsurface masonry on the actual sloping stair.
                    for z0 in (58,44):
                        if z0<=k['ceiling']+3 or r.random()<.49:continue
                        below=a+(b-a)*((j+.5)/max(1,int(length/5.6)))
                        below.z=z0+r.uniform(-2.4,1.2)
                        if k.get('shear'):below.y+=max(0,80-below.z)*(.75/.66)
                        old(rocks,core if r.random()<.35 else M['body'],below,
                            (r.uniform(4.2,8.2),r.uniform(3.7,6.7),r.uniform(2.1,4.4)),
                            along,V((0,0,1)),r.random())
env['done'](rocks)

# A south gate's static decorative masonry can occupy an entire N/S
# module. The independent front/rear pair towers and four corner actors
# are never handled by this hook. Carve the genuinely visible cylinder
# core rather than drawing a dark line atop its intact blocks.
facades=plan.get('facade_scars',[])
original_round=B.round_ashlar
def facade_for_builder(b):
    offset=b.offset-env['BASE']
    return [q for q in facades if abs(offset.x-q['tower_x'])<.02 and abs(offset.y+q['tower_y'])<.02]

def metric(q,x,z):
    if not q['x_limits'][0]<x<q['x_limits'][1]:return 99.0
    u=(x-q['x'])/q['half_w'];v=(z-q['z'])/q['half_h']
    return (u*u+v*v)/(1+.07*math.sin(5*u+3*v)+.05*math.sin(7*v-2*u))

def stone_on_tower(b,mat,center,size,along,up,variation=None):
    for q in facade_for_builder(b):
        val=metric(q,center[0]+q['tower_x'],center[2])
        if val<1.24 and center[1]<-q['radius']*.18 and mat in (M['body'],M['dressed']):
            if val<.64:return None
            rr=random.Random(q['seed']+round(center[0]*13)+round(center[2]*7))
            loc=V(center);r=V((loc.x,loc.y,0)).normalized()
            loc-=r*(.6+q['depth']*.42*max(0,1-val))
            return old(b,spall if rr.random()<.57 else M['body'],loc,
                       (size[0]*rr.uniform(.65,.94),size[1]*rr.uniform(.58,.89),size[2]*rr.uniform(.73,.98)),
                       V(along)+V((0,0,rr.uniform(-.22,.22))),up,variation)
    return old(b,mat,center,size,along,up,variation)

def riven_round(b,mat,mortar,cx,cy,r0,r1,z0,z1,course=3.0,gap=.3,long=(1.3,2.2)):
    scars=[q for q in facade_for_builder(b) if q['z']+q['half_h']+4>z0 and q['z']-q['half_h']-4<z1]
    if not scars:
        return original_round(b,mat,mortar,cx,cy,r0,r1,z0,z1,course,gap,long)
    # A recessed radial surface, subdivided along the original 18 sides.
    # Outside the scar inserted points are on the old polygon edges.
    rng=b.rng;bm,layer,_=b._bm(mortar)
    levels={z0,z1}
    for q in scars:
        center=q['z']
        levels.update(z for z in [center+j*3.0 for j in range(-10,11)] if z0<z<z1)
    levels=sorted(levels);rings=[];n=72
    for z in levels:
        rad=r0+(r1-r0)*(z-z0)/(z1-z0)-.9;ring=[]
        for i in range(n):
            seg=i//4;f=(i%4)/4
            a,b0=math.tau*seg/18,math.tau*(seg+1)/18
            xx=rad*((1-f)*math.cos(a)+f*math.cos(b0))
            yy=rad*((1-f)*math.sin(a)+f*math.sin(b0))
            inward=0
            if yy<-.12*rad:
                for q in scars:
                    f0=metric(q,cx+xx+q['tower_x'],z)
                    if f0<1:inward=max(inward,q['depth']*(max(0,1-f0)**.48))
            axis=V((xx,yy,0)).normalized()
            ring.append(bm.verts.new((cx+xx-axis.x*inward,cy+yy-axis.y*inward,z)))
        rings.append(ring)
    def face(verts):
        try:bm.faces.new(verts)
        except ValueError:pass
    face(list(reversed(rings[0])));face(rings[-1])
    for a,b0 in zip(rings,rings[1:]):
        for j in range(n):face((a[j],a[(j+1)%n],b0[(j+1)%n],b0[j]))
    b._tag([v for ring in rings for v in ring],layer,None)
    # Match the canonical stone course and RNG from round_ashlar.
    z=z0;row=0
    while z<z1-.5:
        h=min(course*rng.uniform(.85,1.15),z1-z)
        rad=r0+(r1-r0)*(z+h/2-z0)/(z1-z0)
        a=math.pi*(1.0 if row%2 else 1.04)-.4
        while a<math.tau+.4:
            step=course*rng.uniform(*long)/rad;mid=a+step/2
            if B._seen(mid):
                out=V((math.cos(mid),math.sin(mid),0))
                pos=V((cx,cy,z+h/2))+out*(rad-.9+rng.uniform(-.2,.2))
                B._oriented(b,mat,pos,(step*rad-gap,h-gap,1.8),(-math.sin(mid),math.cos(mid),0),(0,0,1))
            a+=step
        z+=h;row+=1

B.round_ashlar=riven_round
B._oriented=stone_on_tower
env['towers']()
B._oriented=old
B.round_ashlar=original_round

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
        for q in facades:
            if y+q['tower_y']<0 and abs(math.hypot(x-q['tower_x'],y+q['tower_y'])-q['radius'])<6 and metric(q,x,z)<1.13:
                return None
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
print('DONE physical Crown R2 render',out)
