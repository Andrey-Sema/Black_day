"""Sparse genuine Blender debris and interior core layers for W Star bastion.

Only existing R3 physical incision footprints k11..14 are sampled. These
angular sloping pieces meet the actual raked core floor; neither light nor
heavy gets a painted black or brown rectangle. Both source layers share
the existing camera and are rendered from physical mesh geometry.
"""
import json,math,random,sys
from pathlib import Path
import bpy

a=dict(w[2:].split('=',1) for w in sys.argv if w.startswith('--') and '=' in w)
source=Path(a['source']).resolve()
base,_=source.read_text().rsplit('\nmaterials()\n',1)
env={'__file__':str(source),'__name__':'__main__'}
exec(compile(base,str(source),'exec'),env)
env['materials']()
M=env['M'];paint=env['paint'];scene=env['stage'].scene;stage=env['stage']
# Riven brick, ochre earth behind the ashlar, and fresh lighter lime fragments.
mid=paint.material('Star R5 exposed ochre-red core','9c7056',vary=.19,mottle=(.86,1.16),
                  mottle_scale=.04,cavity=.39,wear=.17);mid['quiet']=True
dark=paint.material('Star R5 weathered inner brick','85573f',vary=.19,mottle=(.85,1.12),
                   mottle_scale=.045,cavity=.46,wear=.13);dark['quiet']=True
pale=paint.material('Star R5 fractured limestone and joint','c9b294',vary=.18,mottle=(.87,1.15),
                   mottle_scale=.05,cavity=.41,wear=.20);pale['quiet']=True

def inside(poly,x,y):
    result=False
    for (ax,ay),(bx,by) in zip(poly,poly[1:]+poly[:1]):
        if (ay>y)!=(by>y) and x<ax+(y-ay)*(bx-ax)/(by-ay):
            result=not result
    return result

def wedge(b,mat,x,y,floor,top,wx,wy,rng):
    # Shape follows the true R3 raked void, a solid anchored volume, not
    # floating tile decals. World projection remains the same at each height.
    n=rng.choice((5,6,7));jitter=[rng.uniform(.78,1.13) for _ in range(n)]
    yaw=rng.uniform(0,math.tau);verts=[]
    for z,k in ((floor,.84),(floor+.54*(top-floor),1.0),(top,.59)):
        for i in range(n):
            theta=yaw+math.tau*i/n
            xx=x+wx*.5*math.cos(theta)*jitter[i]*k
            yy=y+wy*.5*math.sin(theta)*jitter[i]*k+max(0,80-z)*(.75/.66)
            zz=z+(top-floor)*.055*math.sin(theta)
            verts.append((xx,yy,zz))
    faces=[tuple(range(n-1,-1,-1)),tuple(range(2*n,3*n))]
    faces += [(i*n+j,i*n+(j+1)%n,(i+1)*n+(j+1)%n,(i+1)*n+j) for i in range(2) for j in range(n)]
    b.solid(mat,verts,faces,rng.random())

def build(grade):
    p=json.loads(Path(a['plan'+str(grade)]).read_text())
    sites=[v for v in p['impact_sites'] if v['side']=='rear' and 11<=v['k']<=14 and v['span']>100]
    assert len(sites)==8,len(sites)
    before=set(scene.objects)
    b=env['builder'](seed=22519,bevel=.33)
    count=0
    for q in sites:
        rng=random.Random(q['seed']+12771);poly=q['footprint'];floor=q['ceiling']
        center=q['center'];axis=q['axis'];normal=q['outer']
        n=27 if grade==2 else 16
        for j in range(n*4):
            if j>=n*4:break
            u=rng.uniform(-.87,.87)*q['width'];v=rng.uniform(.24,.95)*q['deep']
            x=center[0]+axis[0]*u-normal[0]*v
            y=center[1]+axis[1]*u-normal[1]*v
            if not inside(poly,x,y):continue
            # More light brick and ochre-red interior is actually exposed
            # near the true broken edge; the central depth remains visible.
            if rng.random() < (.42 if .45<v/q['deep']<.77 else .18):continue
            if grade==1:
                above=rng.uniform(3.8,12.8)
                wx=rng.uniform(4.7,9.3);wy=rng.uniform(4.1,7.7)
            else:
                above=rng.uniform(11,31)
                wx=rng.uniform(5.1,13.0);wy=rng.uniform(4.2,11.0)
            top=min(74,floor+above)
            mat=pale if j%6==0 else (M['body'] if j%4==0 else mid if j%3 else dark)
            wedge(b,mat,x,y,floor+.1,top,wx,wy,rng);count+=1
            if count%5==0 and grade==2 and top<66:
                # A fractured exposed brick is supported by the same actual
                # wedge underneath, not suspended above the black opening.
                wedge(b,pale,x+rng.uniform(-1,1),y+rng.uniform(-1,1),top-1,
                      top+rng.uniform(2.4,4.8),wx*.43,wy*.47,rng)
    env['done'](b)
    print('Star W physical anchored interior layer',grade,'wedge meshes',count,flush=True)
    return set(scene.objects)-before

for o in stage.catchers:o.hide_render=True
stage.sheet.camera_and_light(scene,samples=int(a.get('samples','12')))
scene.cycles.use_denoising=False
# Crop exactly the western central garden. No E/N/S and no full fortress bake.
rect=(-1756,384,276,210)
x,y,w,h=rect;x+=1860;y+=680
scene.render.use_border=True;scene.render.use_crop_to_border=True
scene.render.border_min_x=x/2320;scene.render.border_max_x=(x+w)/2320
scene.render.border_min_y=1-(y+h)/2240;scene.render.border_max_y=1-y/2240
out=Path(a['out']);out.mkdir(parents=True,exist_ok=True)
for grade in (1,2):
    objects=build(grade)
    stage.sheet.render(scene,str(out/f'west_live_fill_{grade}.png'))
    for obj in objects:bpy.data.objects.remove(obj,do_unlink=True)
(out/'west_live_fill_rect.json').write_text(json.dumps({'world_rect':rect,'pixels':[414,315]},indent=2)+'\n')
print('Two sparse true-west interior layers rendered',flush=True)
