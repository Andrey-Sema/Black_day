"""Small physical-mesh contract smoke; the Blender pass remains essential."""
from crown_gate_deck_r2_all import Wound, install

class V:
    def __init__(self,x,y,z=0):self.x,self.y,self.z=x,y,z
    def __sub__(self,other):return V(self.x-other.x,self.y-other.y,self.z-other.z)
    def __iter__(self):return iter((self.x,self.y,self.z))
class Vertex:
    def __init__(self,xyz):self.co=V(*xyz)
class Mesh:
    def __init__(self):self.verts=[]
class Builder:
    def __init__(self,x,y):self.offset=V(x,y);self.calls=[];self._meshes={};self.solids=[]
    def solid(self,mat,points,faces,variation=None):
        assert len(points)>24
        assert all(max(face)<len(points) and len(set(face))==len(face) for face in faces)
        mesh=self._meshes.setdefault(id(mat),(Mesh(),None,mat))[0]
        vs=[Vertex(x) for x in points];mesh.verts.extend(vs)
        self.solids.append((mat,vs));self.calls.append((mat,len(points),len(faces)))
    def box(self,mat,position,size,rotation=(0.,0.,0.),variation=None):
        self.calls.append((mat,position,size))
class B:
    Builder=Builder
    @staticmethod
    def outline_core(*args,**kwargs):pass
class Paint:
    @staticmethod
    def material(name,color,**kw):return {"name":name,"color":color}
def vertices(W,D):return [(-W/2,-D/2),(W/2,-D/2),(W/2,D/2),(-W/2,D/2)]
def xyz(v):return tuple(round(x,8) for x in v.co)

def original_deform(builder,g):
    w=Wound(g)
    for bm,_,mat in builder._meshes.values():
        if mat not in ("mortar","flag"):continue
        for v in bm.verts:w.deform(v)

def test():
    gates=[{'key':k,'face':f,'x':x,'y':y} for k,f,x,y in (
      ('front9','east',0,608),('front16','east',0,1056),
      ('rear9','west',-1536,608),('rear16','west',-1536,1056))]
    dummy={'key':'north','face':'north','x':-768,'y':-352}
    env={'B':B,'M':{x:x for x in ('mortar','bed','flag')},'LOOK':{'roof':'slate'},
         'PLAN':{'look':{'dressed':'ded2b2'},'gates':gates+[dummy]},
         'BASE':V(0,0),'paint':Paint()}
    finished=[];env["done"]=finished.append
    def normal_gate(e,grade,detail):
        for g in gates+[dummy]:
            b=B.Builder(g['x'],-g['y'])
            B.outline_core(b,'mortar',vertices(72,84),0,96)
            B.outline_core(b,'bed',vertices(64,76),95,96,inset=0)
            for X in range(-28,29,6):
                for Y in range(-36,37,4):
                    b.box('flag',(X,Y,96.25),(5.7,3.7,.6))
            if g in gates:original_deform(b,g)
            e['done'](b)
    install(normal_gate,env,2,False)
    assert len(finished)==5
    assert all(m=='flag' for m,*_ in finished[-1].calls)
    for g,b in zip(gates,finished):
        body,liner,bed=b.solids
        n=len(body[1])//3
        assert body[0]=='mortar' and bed[0]=='bed' and len(liner[1])==2*n+1
        assert [xyz(v) for v in body[1][-n:]]==[xyz(v) for v in liner[1][:n]],g
        assert max(v.co.z for v in liner[1][:n])-min(v.co.z for v in liner[1][n:])>20
        w=Wound(g);assert w.covered(*w.center) and w.depth>26 and w.radius[0]*2>=36
        for W,D,i in ((72,84,.9),(64,76,0.)):
            ring=w.annulus(vertices(W,D),i)
            assert len(ring)==34
            assert all(abs(x)<W/2-1.5 and abs(y)<D/2-1.5 for _,(x,y),_,_ in ring)
    print('Crown all four physical deck caps, beds, joined liners; north unchanged.')
if __name__=='__main__':test()
