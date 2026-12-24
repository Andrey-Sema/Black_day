"""Crown N/S static gate-deck heavy tears, genuinely open mortar and flag bed.

Only the two authored north/south arch roofs are affected. Their original
arch, door opening, tower actors and iron are unmodified. No terrain, no
black scratch or replacement facade. Physical irregular limestone ring,
recessed liner/floor, chips on the true bed below the gate coping.
"""
import math
import random

N=28
H=118.0
W=112.0

def shape_for(gate):
    assert gate['face'] in ('north','south') and gate['w']==W and gate['h']==H
    # Same direction as the already authored R2 deformation.
    sign=1 if random.Random(round(gate['x']*33+gate['y']*7)+123).random()<.5 else -1
    north=gate['face']=='north'
    return dict(sign=sign,center=(sign*(28.4 if north else 29.7),-29.3 if north else -30.4),
                radius=(17.8 if north else 17.0,16.0 if north else 15.2),
                depth=30.5 if north else 28.8,seed=71621 if north else 90418)

def profile(spec):
    rng=random.Random(spec['seed'])
    return [(rng.uniform(.80,1.03),rng.uniform(.25,2.15),rng.uniform(-1.7,3.6)) for _ in range(N)]

def lip(spec,angle):
    q=(angle%math.tau)*N/math.tau;i=int(q);u=q-i
    v=profile(spec)
    return tuple((1-u)*a+u*b for a,b in zip(v[i%N],v[(i+1)%N]))

def covered(spec,x,y):
    cx,cy=spec['center'];rx,ry=spec['radius'];u,v=(x-cx)/rx,(y-cy)/ry
    limit,_,_=lip(spec,math.atan2(v,u))
    return u*u+v*v < (limit+.115)**2

def annulus(spec,outline,inset):
    xs,ys=zip(*outline);L,R,B,T=min(xs)+inset,max(xs)-inset,min(ys)+inset,max(ys)-inset
    cx,cy=spec['center'];rx,ry=spec['radius']
    assert L+2<cx<R-2 and B+2<cy<T-2
    assert L<cx-rx*.8<cx<cx+rx*.8<R and B<cy-ry*.8<cy<cy+ry*.8<T
    bounds=((L,B),(R,B),(R,T),(L,T))
    angles=[i*math.tau/N for i in range(N)]
    angles.extend(math.atan2(y-cy,x-cx)%math.tau for x,y in bounds)
    rim=[]
    for angle in sorted(set(round(a,11) for a in angles)):
        dx,dy=math.cos(angle),math.sin(angle)
        run=min((R-cx)/dx if dx>1e-10 else (L-cx)/dx if dx<-1e-10 else math.inf,
                 (T-cy)/dy if dy>1e-10 else (B-cy)/dy if dy<-1e-10 else math.inf)
        fac,fracture,floor=lip(spec,angle)
        outer=(cx+dx*run,cy+dy*run)
        inner=(min(R-1.65,max(L+1.65,cx+rx*dx*fac)),min(T-1.65,max(B+1.65,cy+ry*dy*fac)))
        rim.append((outer,inner,fracture,floor))
    return rim

def slab(b,mat,lining,fracture,outline,z0,z1,inset,mortar,spec,rough=None):
    rim=annulus(spec,outline,inset);n=len(rim);cx,cy=spec['center']
    bot=[(*xy,z0) for xy,_,_,_ in rim];top=[(*xy,z1) for xy,_,_,_ in rim]
    low=[(*uv,z0-frac) for _,uv,frac,_ in rim]
    high=[(*uv,z1-frac) for _,uv,frac,_ in rim]
    if mortar:
        exterior=[tuple(reversed(range(n)))]
        for i in range(n):
            j=(i+1)%n
            exterior.extend(((i,j,n+j,n+i),(n+i,n+j,2*n+j,2*n+i)))
        b.solid(mat,bot+top+high,exterior,.5)
        # Real, continuous but faceted descending inside surface with the
        # outer rim exactly connected to mortar. More light-colored split
        # limestone at upper lip; lower core earth shadow remains deep.
        if rough is None:
            mid=[(cx+(uv[0]-cx)*.89,cy+(uv[1]-cy)*.88,z1-7.2-frac*1.7) for _,uv,frac,_ in rim]
        else:
            # The first north crop had a continuous bright chevron. Break
            # the actual physical cut face into irregular depth strata,
            # with warm midstone and fresh pale pieces intermixed.
            rng=random.Random(spec['seed']+39301)
            mid=[(cx+(uv[0]-cx)*rng.uniform(.88,.95),
                  cy+(uv[1]-cy)*rng.uniform(.88,.95),
                  z1-rng.uniform(3.8,7.3)-frac*rng.uniform(.9,1.8))
                 for _,uv,frac,_ in rim]
        floor=[(cx+(uv[0]-cx)*.69,cy+(uv[1]-cy)*.72,z1-spec['depth']-f) for _,uv,_,f in rim]
        faces=[]
        for i in range(n):
            j=(i+1)%n;faces.append((i,j,n+j,n+i))
        if rough is None:
            b.solid(fracture,high+mid,faces,.47)
        else:
            # Distinct genuine contiguous faces. Their shared edge vertices
            # remain aligned. No broad uniform bright planar band.
            coords=high+mid
            for i,face in enumerate(faces):
                shader=fracture if (i*7+3)%11 in (0,1,4,7) else rough
                b.solid(shader,[coords[v] for v in face],[(0,1,2,3)],rng.random())
        faces=[]
        for i in range(n):
            j=(i+1)%n
            faces.extend(((i,j,n+j,n+i),(n+i,n+j,2*n)))
        b.solid(lining,mid+floor+[(*spec['center'],z1-spec['depth']-2.4)],faces,.44)
    else:
        faces=[]
        for i in range(n):
            j=(i+1)%n
            faces.extend(((i,j,n+j,n+i),(n+i,n+j,3*n+j,3*n+i),
                          (3*n+i,3*n+j,2*n+j,2*n+i),(2*n+i,2*n+j,j,i)))
        b.solid(mat,bot+top+low+high,faces,.5)

def deform(spec,x,y,z):
    # Exact authored Crown R2 outer_damage_gate.finish for N/S.
    f=1-max(abs(x-spec['sign']*W*.29)/(W*.31),abs(y+45)/32)
    if f<=0 or z<H-13*2.35:return x,y,z
    z-=23*min(1,1.6*f)*max(0,min(1,(z-H+19)/18))
    return x,y+3.2*f,z

def install(original,env,grade,detail=True,refine_north=False):
    assert grade==2 and env['LOOK']['roof']=='slate'
    B,M=env['B'],env['M']
    gates={g['key']:g for g in env['PLAN']['gates'] if g['face'] in ('north','south')}
    assert set(gates)=={'north','south'}
    shapes={k:shape_for(g) for k,g in gates.items()}
    stats={k:dict(mortar_caps=0,bed_caps=0,flags_removed=0,anchored_fragments=0,**shapes[k])
           for k in gates}
    old_core=B.outline_core;old_box=B.Builder.box;old_done=env['done']
    source=env['PLAN']['look']['dressed']
    def shade(scale):
        return ''.join(f'{round(scale*int(source[i:i+2],16)):02x}' for i in (0,2,4))
    liners={};splits={};roughs={}
    for k in gates:
        liner=env['paint'].material(f'Crown R2b {k} recessed masonry',shade(.61),vary=.18,mottle=(.76,1.17),mottle_scale=.05,cavity=.62,wear=.13)
        pale=env['paint'].material(f'Crown R2b {k} fractured limestone',shade(.94),vary=.19,mottle=(.83,1.16),mottle_scale=.05,cavity=.41,wear=.24)
        liner['quiet']=pale['quiet']=True
        liners[k]=liner;splits[k]=pale
        if k=='north' and refine_north:
            rough=env['paint'].material('Crown R2b north irregular limerock',shade(.79),vary=.22,
                 mottle=(.77,1.18),mottle_scale=.055,cavity=.51,wear=.24)
            rough['quiet']=True;roughs[k]=rough
            stats[k]['irregular_face_fragments']=8
    def target(b):
        loc=b.offset-env['BASE']
        return next((k for k,g in gates.items() if abs(loc.x-g['x'])<.01 and abs(loc.y+g['y'])<.01),None)
    def core(b,mat,outline,z0,z1,inset=.9,top=None):
        k=target(b)
        if k is None or len(outline)!=4 or abs(z1-H)>1e-6:
            return old_core(b,mat,outline,z0,z1,inset=inset,top=top)
        mortar=mat==M['mortar'] and abs(z0)<.001
        bed=mat==M['bed'] and abs(z0-(H-1))<.001
        if not (mortar or bed):return old_core(b,mat,outline,z0,z1,inset=inset,top=top)
        stats[k]['mortar_caps' if mortar else 'bed_caps']+=1
        return slab(b,mat,liners[k],splits[k],outline,z0,z1,inset,mortar,shapes[k],roughs.get(k))
    def flags(b,mat,pos,size,rot=(0.,0.,0.),variation=None):
        k=target(b)
        if k is not None and mat==M['flag'] and abs(pos[2]-(H+.25))<.01 and covered(shapes[k],*pos[:2]):
            stats[k]['flags_removed']+=1
            return None
        return old_box(b,mat,pos,size,rot,variation)
    def done(b):
        k=target(b)
        if k is not None:
            spec=shapes[k]
            for bm,_,mat in b._meshes.values():
                if mat not in (M['bed'],liners[k],splits[k],roughs.get(k)):continue
                for v in bm.verts:v.co=deform(spec,*v.co)
            # Small broken fragments seated on actual deep interior or
            # contiguous lip. Not a second opaque plate and not arbitrary dots.
            rng=random.Random(spec['seed']+831);cx,cy=spec['center'];rx,ry=spec['radius']
            for j in range(26):
                ang=math.tau*j/26+rng.uniform(-.11,.11)
                rad=rng.uniform(.26,.70) if j%6 else rng.uniform(.73,.89)
                px=cx+math.cos(ang)*rx*rad;py=cy+math.sin(ang)*ry*rad
                # The central floor and annular slope above it. Seat bottom
                # into actual volume, never suspend above the fracture opening.
                flat=H-spec['depth']-2
                if rad>.69:flat+=(rad-.69)*max(0, (spec['depth']-7)/.20)
                h=rng.uniform(2.7,5.1);w=rng.uniform(3.4,6.8)
                pos=deform(spec,px,py,flat+h*.08)
                old_box(b,splits[k] if j%3 else M['body'],pos,
                     (w,w*rng.uniform(.57,.91),h),
                     (rng.uniform(-.40,.40),rng.uniform(-.34,.34),ang),rng.random())
                stats[k]['anchored_fragments']+=1
            if k in roughs:
                # Eight chunky, individually fractured stones sit directly
                # on the visible upper slope, not on a new plate. Each
                # mesh receives exact authored R2 gate deformation.
                rng=random.Random(spec['seed']+59417)
                for j,ang in enumerate((-2.91,-2.38,-1.98,-1.44,-.94,-.37,.28,1.73)):
                    ang+=rng.uniform(-.10,.10)
                    r=rng.uniform(.76,.90)
                    x=cx+math.cos(ang)*rx*r;y=cy+math.sin(ang)*ry*r
                    w=rng.uniform(3.6,6.5);depth=rng.uniform(2.4,4.3);tall=rng.uniform(3.4,6.0)
                    z=H-spec['depth']-2.3+max(0,min(1,(r-.69)/.21))*(spec['depth']-7.2)
                    sides=5+(j%2);a0=rng.uniform(0,math.tau);vertices=[]
                    for dz,scale in ((-1.8,.86),(tall*.53,1.0),(tall,.58)):
                        for n in range(sides):
                            q=a0+math.tau*n/sides
                            vertices.append(deform(spec,x+math.cos(q)*w*.5*scale*rng.uniform(.8,1.1),
                                y+math.sin(q)*depth*.5*scale*rng.uniform(.84,1.12),z+dz+rng.uniform(-.43,.42)))
                    faces=[tuple(reversed(range(sides))),tuple(range(2*sides,3*sides))]
                    faces.extend((i*sides+n,i*sides+(n+1)%sides,(i+1)*sides+(n+1)%sides,(i+1)*sides+n)
                        for i in range(2) for n in range(sides))
                    b.solid(splits[k] if j%3==0 else roughs[k],vertices,faces,rng.random())
        return old_done(b)
    B.outline_core=core;B.Builder.box=flags;env['done']=done
    try:original(env,grade,detail=detail)
    finally:B.outline_core=old_core;B.Builder.box=old_box;env['done']=old_done
    for k,s in stats.items():
        assert s['mortar_caps']==s['bed_caps']==1 and s['flags_removed']>=18 and s['anchored_fragments']==26,(k,s)
    env['crown_r2b_ns_geometry']=stats
    print('CROWN R2b actual N/S mortar/bed cavities',stats,flush=True)
