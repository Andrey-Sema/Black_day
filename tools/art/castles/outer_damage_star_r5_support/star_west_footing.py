"""Isolate Star's original west flank and bake a grounded fractured brick footing."""
import json
import math
import random
import struct
import sys
from pathlib import Path

CX, CY = -1638, 832
RECT = (-1712, 372, 148, 238)
DENSITY = 1.5


def add_star_west_footing(env):
    from mathutils import Vector
    assert env['LOOK']['brick'] and any(
        t['key']=='flank' and (t['x'],t['y'],t['r'])==(CX,CY,40)
        for t in env['PLAN']['towers'])
    mat=env['M']; builder=env['builder'](CX,CY,seed=2302,bevel=.38)
    rng=random.Random(477102)

    def block(angle, radius, z, w, depth, height, skin=False):
        n=Vector((math.cos(angle),math.sin(angle),0))
        tangent=Vector((-n.y,n.x,rng.uniform(-.15,.15)))
        pos=n*radius
        pos.z=z
        env['B']._oriented(builder,mat['dressed' if skin else 'body'],pos,
            (w,height,depth),tangent,Vector((0,0,1)),rng.random())

    # Canonical plinth spans z=0..15, radius 45.5..40.6. Radial depth
    # intersects it and the upper drum; no hovering masonry. No east ring.
    crowns=(8,14,19,26,21,13,9,16,23,28,19,11,8,5)
    for i,top in enumerate(crowns):
        angle=2.14+i*.185
        for level in range(math.ceil(top/4.6)):
            bottom=level*4.6
            height=min(4.55,top-bottom)
            if height<1.0:
                continue
            block(angle+(level%2)*.027+rng.uniform(-.027,.027),
                  45.5-bottom*.09+rng.uniform(-.7,.8),bottom+height/2,
                  rng.uniform(8.7,11.3),rng.uniform(9.4,12.4),height,
                  skin=(i+level*3)%8==0)

    # Two deliberately unequal abutment tongues, broken brick tips from
    # the Star bastion rather than Crown ashlar. Each course underpins next.
    for angle,heights in ((2.83,(13.6,9.2,4.6)),(3.83,(17.9,12.5,7.4,3.8))):
        for i,top in enumerate(heights):
            for level in range(math.ceil(top/4.6)):
                bottom=4.6*level
                height=min(4.55,top-bottom)
                if height>=1:
                    block(angle+rng.uniform(-.04,.04),45+i*5.65+rng.uniform(-.45,.45),
                          bottom+height/2,rng.uniform(9,12),rng.uniform(7.1,9.1),height,
                          skin=(i+level)%6==2)

    # Low chips and a handful of large fallen blocks rest on z=0. No baked
    # terrain, gradients or floating vegetation; real sculpted fragments.
    for i in range(28):
        angle=rng.uniform(1.87,4.72); radius=rng.uniform(47.8,62.3)
        cx,cy=math.cos(angle)*radius,math.sin(angle)*radius
        if cx>2.4:
            continue
        w=rng.uniform(3.2,8.4)+(2.5 if i%7==0 else 0)
        h=rng.uniform(1.7,4.8)+(2.8 if i%7==0 else 0)
        n=rng.choice((5,6,7)); yaw=rng.uniform(0,math.tau)
        skew=[rng.uniform(.84,1.12) for _ in range(n)]
        verts=[]
        for z,s in ((0,.86),(h*.65,1),(h,.57)):
            for j in range(n):
                q=yaw+j*math.tau/n
                verts.append((cx+w*.55*math.cos(q)*s*skew[j],
                              cy+w*.43*math.sin(q)*s*skew[j],z*(1+.11*math.cos(q))))
        faces=[tuple(range(n-1,-1,-1)),tuple(range(2*n,3*n))]
        faces += [(k*n+j,k*n+(j+1)%n,(k+1)*n+(j+1)%n,(k+1)*n+j)
                  for k in range(2) for j in range(n)]
        builder.solid(mat['dressed' if i%6==0 else 'body'],verts,faces,rng.random())
    env['done'](builder)


def add_star_west_bank(env):
    """Bank-only depth group: exact original isolated flank, plus true new footing."""
    scene=env['stage'].scene
    before=set(scene.objects)
    i,t=next((i,t) for i,t in enumerate(env['PLAN']['towers'])
             if t['key']=='flank' and (t['x'],t['y'])==(CX,CY))
    b=env['builder'](CX,CY,seed=200+i,bevel=.35)
    spec={k:t[k] for k in ('shape','r','h','top')}
    design=dict(env['D'],roof=t.get('roof',env['D']['roof']))
    tip=env['C']['tower'](b,env['M'],design,spec,(0,1),True,False)
    env['pennon'](b,tip[2]-env['C']['POLE'],1.0)
    env['done'](b)
    prior=env['FACES'][:]
    try:
        env['FACES'][:]=[((CX,-CY,t['r']),None,0,t['h']-14)]
        env['ivy']()
    finally:
        env['FACES'][:]=prior
    add_star_west_footing(env)
    return {o for o in set(scene.objects)-before if o.type=='MESH'}


def render():
    args=dict(v[2:].split('=',1) for v in sys.argv if v.startswith('--') and '=' in v)
    assert float(args.get('density',DENSITY))==DENSITY
    source=Path(args['source']).resolve()
    definition,_=source.read_text().rsplit('\nmaterials()\n',1)
    loop='    for i, t in enumerate(PLAN["towers"]):'
    assert definition.count(loop)==1
    definition=definition.replace(loop,loop+f"\n        if not (t['key']=='flank' and (t['x'],t['y'])==({CX},{CY})):\n            continue")
    env={'__file__':str(source),'__name__':'__main__'}
    exec(compile(definition,str(source),'exec'),env)
    env['materials']();env['towers']();env['ivy']()
    stage=env['stage'];scene=stage.scene
    for catcher in stage.catchers:
        catcher.hide_render=True
    stage.sheet.camera_and_light(scene,samples=int(args.get('samples',12)))
    scene.cycles.use_denoising=False
    x,y,w,h=RECT;ox,oy=env['ORIGIN'];ww,hh=env['WIDTH'],env['HEIGHT']
    scene.render.use_border=True
    scene.render.use_crop_to_border=True
    scene.render.border_min_x=(x+ox)/ww
    scene.render.border_max_x=(x+ox+w)/ww
    scene.render.border_min_y=1-(y+oy+h)/hh
    scene.render.border_max_y=1-(y+oy)/hh
    out=Path(args['out']);out.mkdir(parents=True,exist_ok=True)
    for suffix in ('actor','support'):
        if suffix=='support':
            add_star_west_footing(env)
        name=out/f'west_{suffix}.png'
        stage.sheet.render(scene,str(name))
        env['look'].finish(name,name,contrast=1.2,saturation=1.05)
    def f32(v):
        return struct.unpack('<f',struct.pack('<f',v))[0]
    def floor_product(v, bound):
        return math.floor(f32(f32(v)*bound))
    rr=scene.render
    assert rr.resolution_percentage==100
    rx,ry=rr.resolution_x,rr.resolution_y
    bx=floor_product(rr.border_min_x,rx)
    ex=floor_product(rr.border_max_x,rx)
    by=ry-floor_product(rr.border_max_y,ry)
    ey=ry-floor_product(rr.border_min_y,ry)
    raw_pixels=(ex-bx,ey-by)
    for suffix in ('actor','support'):
        with (out/f'west_{suffix}.png').open('rb') as png:
            header=png.read(24)
        assert header[:8]==b'\x89PNG\r\n\x1a\n' and struct.unpack('>II',header[16:24])==raw_pixels
    actual_crop_offset=(bx-round((x+ox)*DENSITY),by-round((y+oy)*DENSITY))
    (out/'west_support_rect.json').write_text(json.dumps({
        'world_rect':RECT,'pixels':(222,357),'tower_center':(CX,CY),
        'projection_density':DENSITY,'cutaway_owners':(10,11,12,13,14,15),
        'raw_pixels':raw_pixels,'actual_crop_offset':actual_crop_offset,
    })+'\n')


if __name__=='__main__':
    render()
