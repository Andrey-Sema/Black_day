"""Physical Star ruin end-faces and grounded low rubble at true band width.
Use inside the canonical Blender scene. No flat black marks and no slab
across a double breach. All common pieces sit at ground; tall isolated
pieces adjoin only the known-standing previous module.
"""
import math
import random
from mathutils import Vector

DEPTH=.66
HEIGHT=.75

def at(x,s,z):
    return (x,-(s+HEIGHT*z)/DEPTH,z)

def usable(site,x,width=0):
    if not (site['x0']-7<=x-width/2<=x+width/2<=site['x1']+7):return False
    return not any(x+width/2>l and x-width/2<r for l,r in site['separate_static_tower_ranges'])

def block(b,mat,x0,x1,s0,s1,h0,h1,t0,t1,variation):
    """Grounded irregular raked end mesh. The visible projection has a jagged
    extent s0..s1 while the vertical volume reaches z=0 physically.
    """
    verts=[at(x0,s0,0),at(x1,s0,0),at(x1,s1[1],0),at(x0,s1[0],0),
           at(x0,s0-.5,h0),at(x1,s0-.5,h1),at(x1,t1,h1),at(x0,t0,h0)]
    b.solid(mat,verts,[(3,2,1,0),(4,5,6,7),(0,1,5,4),(1,2,6,5),(2,3,7,6),(3,0,4,7)],variation)

def fragment(b,mat,x,s,z,wx,ws,h,r):
    # Irregular 5/6-sided real angular debris, in the existing projection.
    # Shift mesh XY with world-Z such that its projected shadow/rim belongs
    # to the actual ruined module, not a neighbour's source strip.
    n=r.choice((5,6));yaw=r.uniform(0,math.tau);verts=[]
    jitter=[r.uniform(.79,1.13) for _ in range(n)]
    for zz,scale in ((max(0,z),.80),(z+h*.58,1),(z+h,.59)):
        for j in range(n):
            a=yaw+math.tau*j/n
            xx=x+wx*.5*math.cos(a)*scale*jitter[j]
            ss=s+ws*.5*math.sin(a)*scale*jitter[j]-.13*(zz-z)
            verts.append(at(xx,ss,zz*(1+.035*math.sin(a))))
    faces=[tuple(range(n-1,-1,-1)),tuple(range(2*n,3*n))]
    faces += [(i*n+j,i*n+(j+1)%n,(i+1)*n+(j+1)%n,(i+1)*n+j) for i in range(2) for j in range(n)]
    b.solid(mat,verts,faces,r.random())

def materials(env):
    p=env['paint'];M=env['M']
    fresh=p.material('Star R5 fractured lime brick','c9ad8e',vary=.2,
                      mottle=(.83,1.18),mottle_scale=.04,cavity=.47,wear=.22)
    fresh['quiet']=True
    earth=p.material('Star R5 rough red core','96664a',vary=.18,
                      mottle=(.82,1.12),mottle_scale=.05,cavity=.47,wear=.13)
    earth['quiet']=True
    return M,fresh,earth

def add_bottom_faces(env,sites,variant='all'):
    """Independent grounded lower torn end. Real low irregular polygons
    meet the cut edge; gaps prevent a false cross-wall sill when the next
    band is also ruined. Their silhouette deliberately intrudes 4–8 px
    toward the open lane, never the middle third or healthy neighbour.
    """
    import bpy
    scene=env['stage'].scene
    before=set(scene.objects)
    M,fresh,earth=materials(env)
    parity=None if variant in ('preview','all') else int(variant=='odd')
    for q in sites:
        if parity is not None and q['k']%2!=parity:continue
        rng=random.Random(q['seed']+289123)
        b=env['builder'](seed=q['seed']+32,bevel=.25)
        l,r,s,B=q['x0'],q['x1'],q['screen'],q['band']
        endpoint=s+B
        n=max(5,round((r-l)/8.4))
        step=(r-l)/n
        for j in range(n):
            x=l+(j+.5)*step+rng.uniform(-.8,.8)
            wx=step*rng.uniform(.62,.92)
            if not usable(q,x,wx) or (j not in (0,n-1) and rng.random()<.25):continue
            # Unequal torn stones rooted in low debris beneath a remaining
            # end. Front outline has chips, not a straight rectangular cut.
            depth=rng.uniform(3.8,8.8)
            root=endpoint-rng.uniform(.9,1.8)
            h=rng.uniform(5.2,14.8)
            poly=[(x-wx*.50,root),(x-wx*.48,endpoint-depth*.42),
                  (x-wx*.19,endpoint-depth*.94),(x+wx*.06,endpoint-depth),
                  (x+wx*.26,endpoint-depth*.68),(x+wx*.49,endpoint-depth*.39),
                  (x+wx*.50,root-rng.uniform(.2,1.0))]
            top=[(xx,yy+rng.uniform(.0,.7)) for xx,yy in poly]
            verts=[at(xx,yy,0) for xx,yy in poly]
            verts.extend(at(xx,yy,h*rng.uniform(.76,1.06)) for xx,yy in top)
            m=len(poly)
            faces=[tuple(range(m-1,-1,-1)),tuple(range(m,2*m))]
            faces += [(i,(i+1)%m,(i+1)%m+m,i+m) for i in range(m)]
            b.solid(fresh if j%3==0 else M['body'] if j%3==1 else earth,verts,faces,rng.random())
            # Small physically contiguous fresh chipped corner.
            if j%2:
                fragment(b,fresh,x+rng.uniform(-wx*.18,wx*.18),
                         endpoint-depth*.64,max(1.,h*.76-1),
                         wx*.55,rng.uniform(2,3.4),rng.uniform(1.4,3.5),rng)
        env['done'](b)
    return set(scene.objects)-before


def add_endcaps(env,sites,variant='all',phase='both',include_bottom=True):
    """Generate exact requested physical geometry in canonical scene.
    variant='all' builds only common low ground fragments; odd/even build
    their caps with the previous neighbour known-standing. variant='preview'
    makes both cap/rubble for every site, used in the two source broadcasts.
    Return actual object list for gate raycast integration.
    """
    assert variant in ('all','even','odd','preview')
    assert phase in ('low','tall','both')
    import bpy
    scene=env['stage'].scene;before=set(scene.objects)
    M,fresh,earth=materials(env)
    parity=None if variant in ('all','preview') else int(variant=='odd')
    for q in sites:
        if parity is not None and q['k']%2!=parity:continue
        b=env['builder'](seed=q['seed'],bevel=.34)
        l,r,s,B=q['x0'],q['x1'],q['screen'],q['band'];width=r-l
        # Low common fragments: both torn ends and a sparse small number
        # of individually grounded stones in the lane centre.
        if phase in ('low','both'):
            rng=random.Random(q['seed']+3561)
            for edge in (0,1):
                for j in range(max(7,round(width/9))):
                    x=l+width*(j+.5)/max(7,round(width/9))+rng.uniform(-2,2)
                    wx=rng.uniform(3.8,8.4);ws=rng.uniform(2.8,5.3)
                    if not usable(q,x,wx):continue
                    if rng.random()<.29:continue
                    center=s+(rng.uniform(2.2,7.5) if edge==0 else B-rng.uniform(2.1,7.5))
                    h=rng.uniform(2.9,9.2)
                    fragment(b,fresh if j%5==0 else (M['body'] if j%3 else earth),
                             x,center,0,wx,ws,h,rng)
                # Short irregular lateral teeth, never a full-width sill.
                for side in (0,1):
                    if rng.random()<.18:continue
                    x=l+rng.uniform(2,11) if side==0 else r-rng.uniform(2,11)
                    wx=rng.uniform(5.8,9.6)
                    if not usable(q,x,wx):continue
                    ss=s+(rng.uniform(3,6.0) if edge==0 else B-rng.uniform(3,6.0))
                    fragment(b,M['body'],x,ss,0,wx,rng.uniform(3.4,6.4),rng.uniform(7,15),rng)
            for j in range(3 if width<150 else 5):
                x=rng.uniform(l+8,r-8);wx=rng.uniform(3,6.7)
                if not usable(q,x,wx):continue
                fragment(b,M['body'] if j else fresh,x,s+B*rng.uniform(.3,.72),
                         0,wx,rng.uniform(2.3,4.0),rng.uniform(2,4.7),rng)

        # Tall, torn rear face of the known-intact neighbour. It is physically
        # supported to z=0, and not used in the all state. The leading end of
        # the open lane keeps a ragged thickness but the next end is low only.
        if variant!='all' and phase in ('tall','both'):
            rng=random.Random(q['seed']+6827)
            bins=max(5,round(width/9));step=width/bins
            for j in range(bins):
                x=l+(j+.5)*step;wx=step*rng.uniform(.73,.99)
                if not usable(q,x,wx):continue
                if j not in (0,bins-1) and rng.random()<.18:continue
                # Unlike a perfectly rectangular paint hole, each independent
                # limestone/brick cross-section presents irregular top/depth.
                h0=rng.uniform(46,73);h1=max(25,h0+rng.uniform(-12,11))
                d0=rng.uniform(5.2,12.7);d1=max(3.8,min(13.2,d0+rng.uniform(-3.7,3.8)))
                t0=max(2.5,d0-rng.uniform(2.1,5.0));t1=max(2.5,d1-rng.uniform(2.1,5.0))
                block(b,earth,x-wx/2,x+wx/2,s-.2,(s+d0,s+d1),h0,h1,s+t0,s+t1,rng.random())
                # The actual broken brick face and dressed edges are material,
                # not coloured dots on a transparent layer. Stones remain
                # supported by the core under them.
                for k in range(rng.randint(2,4)):
                    z=rng.uniform(9,min(h0,h1)-6)
                    ss=s+max(2.1,d0*(1-z/max(h0,1))*.55+3)+rng.uniform(-1.2,1.0)
                    fragment(b,M['body'] if k%2 else fresh,x+rng.uniform(-wx*.2,wx*.2),
                             ss,z,rng.uniform(wx*.45,wx*.89),rng.uniform(2.1,4.0),
                             rng.uniform(3.0,5.6),rng)
                fragment(b,fresh if j%3==0 else M['body'],x,s+(t0+t1)*.5,
                         max(18,min(h0,h1)-3),rng.uniform(wx*.59,wx*.93),rng.uniform(2.4,4.8),
                         rng.uniform(2.2,4.8),rng)
        env['done'](b)
    if phase in ('low','both'):
        # The small decorative corbel at x=-1732, y=832 originally rests on
        # the bastion's 80px platform. On a zero-HP strip retain a physically
        # grounded riven pier beneath it, not an unsupported roof/ivy strip.
        # It is far west of the independent large flank footing and E/W gate crops.
        b=env['builder'](-1732,832,seed=9217,bevel=.34)
        env['B'].round_ashlar(b,M['body'],M['mortar'],0,0,14.3,11.5,0,15,course=4.6,long=(1.5,2.3))
        env['B'].round_ashlar(b,M['body'],M['mortar'],0,0,11.5,11.6,15,69,course=4.4,long=(1.5,2.3))
        rng=random.Random(8339)
        for j in range(15):
            a=math.tau*j/15+rng.uniform(-.14,.14);r0=rng.uniform(13,22)
            x=math.cos(a)*r0;y=math.sin(a)*r0
            b.box(fresh if j%4==0 else M['body'],(x,y,rng.uniform(1.3,3.0)),
                  (rng.uniform(4,9),rng.uniform(4,8),rng.uniform(2.3,4.2)),
                  (rng.uniform(-.21,.21),rng.uniform(-.18,.18),a),rng.random())
        env['done'](b)
    if include_bottom and phase in ('low','both'):
        add_bottom_faces(env,sites,variant)
    return set(scene.objects)-before
