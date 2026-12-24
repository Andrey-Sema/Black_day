"""Physical roof-deck tear for Star's west gate at section 16, heavy only.

Both backing prisms have an actual open rim. The bottom is 24 field px down
in the masonry and the flagged paving cannot cover the cavity. This has no
meaning for the gameplay gate, whose opening, leaves and iron stay at stock.
"""
import math
import random

CENTER = (-20.65, -22.35)
RADIUS = (12.1, 15.4)
N = 24
MIN_DEPTH = 23.8
TARGET = 'rear16'


def profile():
    rng = random.Random(2544)
    bins = []
    for i in range(N):
        bins.append((rng.uniform(.79, 1.04), rng.uniform(0, 1.9), rng.uniform(-1.5, 3.5)))
    return bins


def lip(angle):
    q = (angle % math.tau) * N / math.tau
    i = math.floor(q)
    u = q-i
    v = profile()
    return tuple((1.-u)*p+u*r for p,r in zip(v[i % N],v[(i+1) % N]))


def covered(x, y):
    u, v = (x-CENTER[0])/RADIUS[0], (y-CENTER[1])/RADIUS[1]
    limit, _, _ = lip(math.atan2(v,u))
    return u*u + v*v < (limit + .10) ** 2


def annulus(outline, inset):
    """CCW ring with all four canonical outer corners and one serrated inner rim."""
    xs, ys = zip(*outline)
    L,R,B,T = min(xs)+inset,max(xs)-inset,min(ys)+inset,max(ys)-inset
    cx,cy = CENTER
    assert L < cx-RADIUS[0]*.83 < cx < cx+RADIUS[0]*.83 < R
    assert B < cy-RADIUS[1]*.82 < cy < cy+RADIUS[1]*.82 < T
    bounds = ((L,B),(R,B),(R,T),(L,T))
    angles = [i*math.tau/N for i in range(N)]
    angles.extend(math.atan2(y-cy,x-cx)%math.tau for x,y in bounds)
    angles = sorted(set(round(a,11) for a in angles))
    rim=[]
    for angle in angles:
        dx,dy=math.cos(angle),math.sin(angle)
        scale=min((R-cx)/dx if dx>1e-10 else (L-cx)/dx if dx< -1e-10 else math.inf,
                  (T-cy)/dy if dy>1e-10 else (B-cy)/dy if dy< -1e-10 else math.inf)
        radius, fracture, floor = lip(angle)
        point=(cx+dx*scale,cy+dy*scale)
        # Keep an actual two-pixel lip even at the thinnest edge of the bedding.
        wound=(min(R-1.6,max(L+1.6,cx+RADIUS[0]*dx*radius)),
               min(T-1.6,max(B+1.6,cy+RADIUS[1]*dy*radius)))
        rim.append((point,wound,fracture,floor))
    return rim


def slab(b, mat, inside_mat, outline, z0, z1, inset, mortar):
    rim=annulus(outline,inset)
    n=len(rim)
    if mortar:
        # The large backing prism no longer has a flat upper cap.
        # Its upper wall rim slopes to a faceted, irregularly deeper floor.
        bot=[(*xy,z0) for xy,_,_,_ in rim]
        top=[(*xy,z1) for xy,_,_,_ in rim]
        inner=[(*uv,z1-frac) for _,uv,frac,_ in rim]
        floor=[(CENTER[0]+(uv[0]-CENTER[0])*.73,
                CENTER[1]+(uv[1]-CENTER[1])*.71,z1-MIN_DEPTH-z)
                for _,uv,_,z in rim]
        exterior=[tuple(range(n-1,-1,-1))]
        for i in range(n):
            j=(i+1)%n
            exterior.extend(((i,j,n+j,n+i),(n+i,n+j,2*n+j,2*n+i)))
        b.solid(mat, bot+top+inner, exterior, variation=.5)
        # No coplanar surface overlay: the interior meets the actual open rim.
        vertices=inner+floor+[(*CENTER,z1-MIN_DEPTH-2.2)]
        faces=[]
        for i in range(n):
            j=(i+1)%n
            faces.extend(((i,j,n+j,n+i),(n+i,n+j,2*n)))
        b.solid(inside_mat,vertices,faces,variation=.44)
        return
    bot=[(*xy,z0) for xy,_,_,_ in rim]
    top=[(*xy,z1) for xy,_,_,_ in rim]
    low=[(*uv,z0-frac) for _,uv,frac,_ in rim]
    high=[(*uv,z1-frac) for _,uv,frac,_ in rim]
    faces=[]
    for i in range(n):
        j=(i+1)%n
        faces.extend(((i,j,n+j,n+i),(n+i,n+j,3*n+j,3*n+i),
                      (3*n+i,3*n+j,2*n+j,2*n+i),(2*n+i,2*n+j,j,i)))
    b.solid(mat,bot+top+low+high,faces,variation=.5)


def install(original, env, grade, detail):
    assert grade == 2 and env['LOOK']['roof'] == 'slate'
    B,M=env['B'],env['M']
    gate=next(q for q in env['PLAN']['gates'] if q['key']==TARGET)
    assert gate['face']=='west'
    original_core=B.outline_core
    original_box=B.Builder.box
    original_done=env['done']
    geometry={'mortar_caps_replaced':0,'paving_beds_replaced':0,'loosened_flags':0,
              'stones_recessed':0,'descent_field_px':MIN_DEPTH,'layer':TARGET}
    stone=env['PLAN']['look']['dressed']
    shade=lambda scale: ''.join(f'{round(scale*int(stone[i:i+2],16)):02x}' for i in (0,2,4))
    liner=env['paint'].material('Star rear16 broken core',shade(.61),vary=.13,
                               mottle=(.79,1.16),mottle_scale=.05,cavity=.7,wear=.1)
    liner['quiet']=True
    fracture=env['paint'].material('Star rear16 broken fragments',shade(.89),vary=.22,
                                  mottle=(.82,1.13),mottle_scale=.05,cavity=.55,wear=.3)
    fracture['quiet']=True
    def target(b):
        p=b.offset-env['BASE']
        return abs(p.x-gate['x'])<.01 and abs(p.y+gate['y'])<.01
    def core(b, mat, outline, z0, z1, inset=.9, top=None):
        if not target(b) or len(outline)!=4 or abs(z1-96)>1e-6:
            return original_core(b,mat,outline,z0,z1,inset=inset,top=top)
        mortar=mat==M['mortar'] and abs(z0)<.001
        bed=mat==M['bed'] and abs(z0-95)<.001
        if not mortar and not bed:
            return original_core(b,mat,outline,z0,z1,inset=inset,top=top)
        geometry['mortar_caps_replaced' if mortar else 'paving_beds_replaced']+=1
        return slab(b,mat,liner,outline,z0,z1,inset,mortar)
    def flags(b,mat,pos,size,rot=(0.,0.,0.),variation=None):
        if mat==M['flag'] and target(b) and abs(pos[2]-96.25)<.01 and covered(*pos[:2]):
            geometry['loosened_flags']+=1
            return None
        return original_box(b,mat,pos,size,rot,variation)
    def done(b):
        if target(b):
            rng=random.Random(28091)
            for j in range(23):
                a=math.tau*j/23+rng.uniform(-.13,.13)
                # Deep seated fractured aggregate, not a pile of floating dots.
                rat=rng.uniform(.29,.85)
                x=CENTER[0]+math.cos(a)*RADIUS[0]*rat
                y=CENTER[1]+math.sin(a)*RADIUS[1]*rat
                ledge=96.-MIN_DEPTH+max(0.,rat-.56)*20
                if j%7==0:
                    ledge+=8.1  # broken protruding bed stone under the lip
                    rat=.92
                    x=CENTER[0]+math.cos(a)*RADIUS[0]*rat
                    y=CENTER[1]+math.sin(a)*RADIUS[1]*rat
                h=rng.uniform(2.,4.7)
                s=rng.uniform(3.4,6.9)
                original_box(b,fracture,(x,y,ledge+h*.15),(s,s*rng.uniform(.6,.95),h),
                             (rng.uniform(-.5,.5),rng.uniform(-.42,.42),a),rng.random())
                geometry['stones_recessed']+=1
        return original_done(b)
    B.outline_core=core
    B.Builder.box=flags
    env['done']=done
    try:
        original(env,grade,detail=detail)
    finally:
        B.outline_core=original_core
        B.Builder.box=original_box
        env['done']=original_done
    assert geometry['mortar_caps_replaced']==geometry['paving_beds_replaced']==1, geometry
    assert geometry['loosened_flags']>=12,geometry
    env['star_rear16_cavity_geometry']=geometry
    print('STAR rear16 gate-only cavity',geometry,flush=True)
