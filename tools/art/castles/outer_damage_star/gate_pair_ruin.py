"""A standing mass of local stone, slumped toward the same strike that stripped its roof.
Coordinates are the original tower's world pixels in the builder, not a screen-space decal.
"""
def ruin(b,t,name,M,B):
    import math,random
    r=t['r']; shape=t['shape']; seed=193+int(abs(t['x'])*3+abs(t['y'])*7)
    rng=random.Random(seed)
    yaw={'star':-1.1,'wards':-2.,'river':-1.,'forge':-2.15,'bridge':-1.36,'bells':-2.04}[name]
    # Retain square corners on the wooden-roof keep and eight facets under the iron brazier.
    sides={'square':4,'octagon':8,'oct':8}.get(shape,28)
    if shape=='square': outline=[(-r,-r),(r,-r),(r,r),(-r,r)]
    else: outline=[(math.cos(math.tau*j/sides)*r,math.sin(math.tau*j/sides)*r) for j in range(sides)]
    floor={'star':82,'wards':82,'river':82,'forge':82,'bridge':82,'bells':82}[name]  # the real ringwalk/pier caps are at 80; debris cannot lie below their surface.
    if t.get('key')!='corner':
        # The footprint samples of every working gate tower are in front of the wall,
        # unlike the bastion corners. The floor must rest low at this gate, not at height 82.
        floor=max(27.0,min(44.0,t['h']*.285))
    if shape=='round':B.round_ashlar(b,M['body'],M['mortar'],0,0,r,r-.4,0,floor,course=4.6)
    else:B.polygon_tower(b,M['body'],M['mortar'],outline,0,floor,course=5.4)
    def angle(a,b):return abs(math.atan2(math.sin(a-b),math.cos(a-b)))
    def radius(theta):
        if shape=='square': return r/max(abs(math.cos(theta)),abs(math.sin(theta)),.0001)
        if shape=='round':return r
        return r*math.cos(math.pi/sides)/max(.0001,math.cos((theta+math.pi/sides)%(math.tau/sides)-math.pi/sides))
    def xyz(a,db,z): return (math.cos(a)*(radius(a)-db),math.sin(a)*(radius(a)-db),z)
    count=32 if shape=='round' else 40
    seam=math.pi/4 if shape=='square' else 0.
    thickness=max(4.7,r*.19)
    for row in range(13):
        for j in range(count):
            a=seam+math.tau*(j+(row%2)*.5)/count
            a1=a+math.tau/count; mid=(a+a1)/2
            # The narrow upstanding pier is opposite the strike; both returns step down.
            rear=yaw+math.pi+(.22 if name=='star' else -.23)
            h=2.3+4.9*max(0,1-angle(mid,rear)/1.05)+2.2*max(0,1-angle(mid,rear-1.53)/.69)
            h-=3.7*max(0,1-angle(mid,yaw)/1.05)
            h+=.8*math.sin(mid*5.7+1.43)+.34*math.sin(mid*11)
            if row>math.floor(h):continue
            z=floor+5.3*row
            gap=.0038 if name=='star' else .0057
            if row==math.floor(h):
                dz=rng.uniform(-1.8,1.0); inset=rng.uniform(.2,2.1)
            else:dz=0.;inset=.3
            pts=[xyz(q,th,zz) for zz in (z+.18,z+5.01+dz) for q,th in ((a+gap,inset),(a1-gap,inset),(a1-gap,thickness),(a+gap,thickness))]
            b.solid(M['dressed' if row>6 and j%9==2 else 'body'],pts,[(0,3,2,1),(4,5,6,7),(0,1,5,4),(1,2,6,5),(2,3,7,6),(3,0,4,7)])
    def shard(x,y,z,l,w,h,ang,mat):
        bend=rng.uniform(-.21,.21);angle0=ang; dx,dy=math.cos(ang),math.sin(ang)
        p=[(-.52,-.37),(.26,-.52),(.55,-.11),(.35,.48),(-.37,.42),(-.55,.16)]
        pts=[]
        for ht in [0,h]:
            for k,(a,c) in enumerate(p):
                qx=l*(a+(bend if not ht and k==3 else 0));qy=w*c
                zz=ht if not ht else ht*rng.uniform(.68,1.08)
                pts.append((x+qx*dx-qy*dy,y+qx*dy+qy*dx,z+zz))
        b.solid(mat,pts,[(5,4,3,2,1,0),tuple(range(6,12))]+[(i,(i+1)%6,(i+1)%6+6,i+6) for i in range(6)])
    # Structure that fell inwards: an irregular heap with brighter broken surfaces, not a grey circle.
    # The lowest layer and timbers rest on the original stump's solid top.
    for i in range(53):
        a=rng.uniform(0,math.tau);radius0=(rng.random()**.5)*.73*r
        x=math.cos(a)*radius0;y=math.sin(a)*radius0
        z=floor+.9; l=rng.uniform(r*.12,r*.30);w=rng.uniform(.48,.91)*l;hh=l*rng.uniform(.29,.69)
        shard(x,y,z,l,w,hh,a+rng.uniform(-.6,.6),M['dressed' if i%6==1 else 'body'])
    timbers={'star':3,'wards':6,'river':3,'forge':3,'bridge':5,'bells':4}[name]
    for j in range(timbers):
        a=yaw+rng.uniform(-1.28,1.2)
        x=-math.sin(a)*r*(j-(timbers-1)/2)*.14;y=math.cos(a)*r*(j-(timbers-1)/2)*.14
        d=r*rng.uniform(.35,.74)
        q=(x-math.cos(a)*d,y-math.sin(a)*d,floor+5+j*.8)
        e=(x+math.cos(a)*d*rng.uniform(.53,.94),y+math.sin(a)*d*.71,floor+16+rng.uniform(0,11))
        b.beam(M['iron' if name=='forge' else ('dark' if j%3==0 else 'log')],q,e,max(2.4,r*.067),max(2.6,r*.085))
    roofing={'star':'slate','river':'tile','wards':'shingle','bridge':'tile','bells':t.get('roof','copper')}.get(name)
    if name=='forge':
        b.log(M['iron'],(-.45*r,.14*r,floor+8),(.47*r,-.15*r,floor+17),3.4,8)
        for j in range(7):
            a=math.tau*j/7;b.beam(M['iron'],(.19*r,-.1*r,floor+15),(.19*r+math.cos(a)*r*.27,-.1*r+math.sin(a)*r*.16,floor+18+5*math.cos(a)),1.9)
    else:
        key=roofing if roofing in M else t.get('roof',D['roof'])
        for j in range(28 if name!='bells' else 8):
            a=yaw+rng.uniform(-1.18,1.28);rad=r*rng.uniform(.11,.65)
            x=math.cos(a)*rad;y=math.sin(a)*rad
            shard(x,y,floor+5+rng.uniform(0,6),r*rng.uniform(.11,.28) if name!='bells' else r*.38,r*rng.uniform(.085,.22),2.1 if name!='bells' else 3.8,a+rng.uniform(-1,1),M[key])
