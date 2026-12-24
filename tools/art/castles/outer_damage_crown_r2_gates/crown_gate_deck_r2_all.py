"""Four independent, physical, broken gate decks for Crown R2.

The gate block is 72x84x96, whereas the actor-pair crop begins only at the
exterior tower envelope. Carve the stone and its bedding over the complete
deck, including the inward part of the east gate that was previously missed.
The wound grows in the direction of the existing heavy gate scar.
"""
import math
import random

GATES=("front9","front16","rear9","rear16")
N=30

class Wound:
    def __init__(self,gate):
        self.key=gate["key"]
        self.sign=1 if random.Random(round(gate["x"]*33+gate["y"]*7)+123).random()<.5 else -1
        # Crown limestone is a coarser castellated material than Star brick.
        # Four independent seeded irregular tears, all aligned to the original
        # damaged gate's actual deformation and retained doorway.
        profiles={"front9":(13.8,-23.0,20.5,20.4,31.0),
                  "front16":(15.1,-23.5,20.1,19.5,29.5),
                  "rear9":(13.0,-22.8,21.0,21.2,32.4),
                  "rear16":(15.6,-23.9,20.0,20.7,30.7)}
        cx,cy,rx,ry,self.depth=profiles[self.key]
        self.center=(self.sign*cx,cy)
        self.radius=(rx,ry)
        r=random.Random(88241+int(gate["y"])+int(abs(gate["x"])))
        self.bins=[(r.uniform(.79,1.09),r.uniform(0,3.7),r.uniform(-1.8,4.9)) for _ in range(N)]
    def lip(self,angle):
        q=angle%math.tau*N/math.tau;i=math.floor(q);u=q-i
        return tuple((1-u)*a+u*b for a,b in zip(self.bins[i%N],self.bins[(i+1)%N]))
    def covered(self,x,y):
        u,v=(x-self.center[0])/self.radius[0],(y-self.center[1])/self.radius[1]
        radius,_,_=self.lip(math.atan2(v,u))
        return u*u+v*v<(radius+.13)**2
    def annulus(self,outline,inset):
        xs,ys=zip(*outline);L,R,B,T=min(xs)+inset,max(xs)-inset,min(ys)+inset,max(ys)-inset
        cx,cy=self.center
        assert L<cx<R and B<cy<T
        corners=((L,B),(R,B),(R,T),(L,T))
        angles={round(j*math.tau/N,11) for j in range(N)}
        angles.update(round(math.atan2(y-cy,x-cx)%math.tau,11) for x,y in corners)
        out=[]
        for a in sorted(angles):
            u,v=math.cos(a),math.sin(a)
            t=min((R-cx)/u if u>1e-10 else (L-cx)/u if u< -1e-10 else math.inf,
                  (T-cy)/v if v>1e-10 else (B-cy)/v if v< -1e-10 else math.inf)
            radius,rough,depth=self.lip(a)
            outer=(cx+t*u,cy+t*v)
            inner=(min(R-1.55,max(L+1.55,cx+self.radius[0]*u*radius)),
                   min(T-1.55,max(B+1.55,cy+self.radius[1]*v*radius)))
            out.append((outer,inner,rough,depth))
        return out
    def deform(self,vert):
        # Exactly the original heavy gate's deformation at every shared
        # vertex. It applies to the new liner AND bedding too, unlike R4.
        x,y,z=vert.co
        f=1-max(abs(x-self.sign*72*.29)/(72*.31),abs(y+39)/32)
        if f<=0 or z<96-13*2.35:return
        amt=23*min(1,1.6*f)
        vert.co.z-=amt*max(0,min(1,(z-96+19)/18))
        vert.co.y+=f*3.2

def slab(b,wound,mat,liner,outline,z0,z1,inset,mortar):
    rim=wound.annulus(outline,inset);n=len(rim)
    bottom=[(*xy,z0) for xy,_,_,_ in rim]
    top=[(*xy,z1) for xy,_,_,_ in rim]
    cut=[(*uv,z1-frac) for _,uv,frac,_ in rim]
    if mortar:
        cx,cy=wound.center
        floor=[(cx+(uv[0]-cx)*.70,cy+(uv[1]-cy)*.67,z1-wound.depth-depth) for _,uv,_,depth in rim]
        faces=[tuple(range(n-1,-1,-1))]
        for i in range(n):
            j=(i+1)%n
            faces.extend(((i,j,n+j,n+i),(n+i,n+j,2*n+j,2*n+i)))
        b.solid(mat,bottom+top+cut,faces,variation=.5)
        faces=[]
        for i in range(n):
            j=(i+1)%n
            faces.extend(((i,j,n+j,n+i),(n+i,n+j,2*n)))
        b.solid(liner,cut+floor+[(*wound.center,z1-wound.depth-2.7)],faces,variation=.48)
    else:
        low=[(*uv,z0-frac) for _,uv,frac,_ in rim];faces=[]
        for i in range(n):
            j=(i+1)%n
            faces.extend(((i,j,n+j,n+i),(n+i,n+j,3*n+j,3*n+i),(3*n+i,3*n+j,2*n+j,2*n+i),(2*n+i,2*n+j,j,i)))
        b.solid(mat,bottom+top+low+cut,faces,variation=.50)

def install(original,env,grade,detail):
    assert grade==2 and env["LOOK"]["roof"]=="slate"
    B,M=env["B"],env["M"]
    gates={g["key"]:g for g in env["PLAN"]["gates"] if g["key"] in GATES}
    assert set(gates)==set(GATES)
    wounds={key:Wound(gate) for key,gate in gates.items()}
    core0,box0,done0=B.outline_core,B.Builder.box,env["done"]
    stone=env["PLAN"]["look"]["dressed"]
    shade=lambda t: "".join(f"{round(t*int(stone[i:i+2],16)):02x}" for i in (0,2,4))
    materials={};report={}
    for key,w in wounds.items():
        liner=env["paint"].material(f"Crown R2 {key} fractured liner",shade(.65),vary=.13,mottle=(.79,1.18),mottle_scale=.05,cavity=.66,wear=.20)
        debris=env["paint"].material(f"Crown R2 {key} anchored stone",shade(.91),vary=.21,mottle=(.81,1.14),mottle_scale=.052,cavity=.46,wear=.33)
        liner["quiet"]=debris["quiet"]=True
        materials[key]=(liner,debris)
        report[key]={"mortar_caps":0,"bed_caps":0,"flags_removed":0,"anchored_stones":0,
                     "depth":w.depth,"centre":w.center,"radius":w.radius}
    def which(b):
        c=b.offset-env["BASE"]
        return next((key for key,q in gates.items() if abs(c.x-q["x"])<.01 and abs(c.y+q["y"])<.01),None)
    def core(b,mat,outline,z0,z1,inset=.9,top=None):
        key=which(b)
        if not key or len(outline)!=4 or abs(z1-96)>1e-6:
            return core0(b,mat,outline,z0,z1,inset=inset,top=top)
        mortar=mat==M["mortar"] and abs(z0)<.001
        bed=mat==M["bed"] and abs(z0-95)<.001
        if not mortar and not bed:
            return core0(b,mat,outline,z0,z1,inset=inset,top=top)
        report[key]["mortar_caps" if mortar else "bed_caps"]+=1
        return slab(b,wounds[key],mat,materials[key][0],outline,z0,z1,inset,mortar)
    def boxes(b,mat,pos,size,rot=(0.,0.,0.),variation=None):
        key=which(b)
        if key and mat==M["flag"] and abs(pos[2]-96.25)<.001 and wounds[key].covered(*pos[:2]):
            report[key]["flags_removed"]+=1
            return None
        return box0(b,mat,pos,size,rot,variation)
    def done(b):
        key=which(b)
        if key:
            w=wounds[key];liner,rock=materials[key];cx,cy=w.center
            for bm,_,mat in b._meshes.values():
                if mat in (liner,M["bed"]):
                    for vert in bm.verts:w.deform(vert)
            r=random.Random(28091+int(gates[key]["y"])+int(abs(gates[key]["x"])))
            for j in range(25):
                a=math.tau*j/25+r.uniform(-.16,.16)
                t=r.uniform(.29,.78)
                x=cx+math.cos(a)*w.radius[0]*t
                y=cy+math.sin(a)*w.radius[1]*t
                floor=96.-w.depth+max(0,t-.52)*22.
                # Recessed under the lip; no transparent/floating peak.
                h=r.uniform(2.4,5.5)
                span=r.uniform(4.5,9.0)
                box0(b,rock,(x,y,floor+h*.16),(span,span*r.uniform(.57,.99),h),
                     (r.uniform(-.55,.55),r.uniform(-.39,.39),a),r.random())
                report[key]["anchored_stones"]+=1
        return done0(b)
    B.outline_core=core;B.Builder.box=boxes;env["done"]=done
    try:
        original(env,grade,detail=detail)
    finally:
        B.outline_core=core0;B.Builder.box=box0;env["done"]=done0
    for key,r in report.items():
        assert r["mortar_caps"]==r["bed_caps"]==1 and r["flags_removed"]>=18,(key,r)
    env["crown_gate_full_geometry"]=report
    print("CROWN R2 physical gate geometry",report,flush=True)
