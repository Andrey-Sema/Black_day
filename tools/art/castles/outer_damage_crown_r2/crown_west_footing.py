"""Grounded, physically fractured Crown west static flank footing.

Call add_crown_west_footing(env) inside the canonical Blender scene. This
adds only masonry under the decorative flank at (-1592,832), not gate
actors, and leaves the actual eastern passage clear.
"""
import math
import random
from mathutils import Vector


def add_crown_west_footing(env):
    M=env['M']
    rr=random.Random(88492);b=env['builder'](-1592,832,seed=1003,bevel=.44)
    def rubble(angle,rad,w,d,h,mat):
        center=(math.cos(angle)*rad,math.sin(angle)*rad)
        n=rr.choice((5,6,7));yaw=rr.uniform(0,math.tau);verts=[]
        jitter=[rr.uniform(.82,1.16) for _ in range(n)]
        for z,sc in ((0.1,.84),(h*.66,1),(h,.58)):
            for j in range(n):
                theta=yaw+j*math.tau/n
                verts.append((center[0]+w*.54*math.cos(theta)*sc*jitter[j],
                              center[1]+d*.54*math.sin(theta)*sc*jitter[j],
                              max(.05,z*(1+.12*math.cos(theta)))))
        faces=[tuple(range(n-1,-1,-1)),tuple(range(2*n,3*n))]
        faces += [(i*n+j,i*n+(j+1)%n,(i+1)*n+(j+1)%n,(i+1)*n+j) for i in range(2) for j in range(n)]
        b.solid(mat,verts,faces,rr.random())
    
    # Broken fragments of the formerly high wall bastion hug the west/south-
    # facing foot. Use real coarse ashlar courses, discontinuous stepped tops and
    # ground contact; the east passage never receives a continuous wall or ring.
    for idx,angle in enumerate([2.20,2.38,2.57,2.76,2.95,3.15,3.34,3.54,3.73,3.93,4.12,4.30,4.49,4.66]):
        top=[9,16,25,30,23,13,8,19,28,32,18,11,14,7][idx]
        for z in range(3,top,6):
            # Taper outward courses; exposed ends of the surviving mass are jagged.
            rad=52.4-z*.17+rr.uniform(-.5,1.0)
            normal=Vector((math.cos(angle),math.sin(angle),0))
            t=Vector((-math.sin(angle),math.cos(angle),0))
            pos=normal*rad;pos.z=z+rr.uniform(-.55,.7)
            env['B']._oriented(b,M['dressed'] if (idx+z//6)%5==0 else M['body'],pos,
                (rr.uniform(9.0,12.3),rr.uniform(5.2,6.2),rr.uniform(8.2,12.0)),
                t+Vector((0,0,rr.uniform(-.14,.14))),Vector((0,0,1)),rr.random())
    # Short, irregular blocks around the outer half of the grounded plinth.
    for j,angle in enumerate([1.8,2.18,2.63,2.98,3.44,3.76,4.10,4.57,4.90]):
        rad=rr.uniform(47.8,53)
        rubble(angle,rad,rr.uniform(10,17),rr.uniform(8,14),rr.uniform(7,13),
               M['dressed'] if j%3==0 else M['body'])
    for j in range(29):
        angle=rr.uniform(1.72,5.03);rad=rr.uniform(51,62)
        if math.cos(angle)*rad>8:continue
        w=rr.uniform(4,10)
        rubble(angle,rad,w,w*rr.uniform(.68,.96),rr.uniform(2.2,5.8),M['body'] if j%4 else M['dressed'])
    env['done'](b)
