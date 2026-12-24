"""Pure geometry/scoping smoke; Blender must still render and prove the real asset."""
from gate_deck_cavity import CENTER, MIN_DEPTH, annulus, covered, install


class V:
    def __init__(self,x,y):
        self.x,self.y=x,y

    def __sub__(self,other):
        return V(self.x-other.x,self.y-other.y)


class Builder:
    def __init__(self,x,y):
        self.offset=V(x,y)
        self.calls=[]

    def solid(self, mat, points, faces, variation=None):
        assert len(points)>24
        assert all(max(face)<len(points) and len(set(face))==len(face) for face in faces)
        self.calls.append((mat,len(points),len(faces)))

    def box(self, mat, position, size, rotation=(0.,0.,0.), variation=None):
        self.calls.append((mat,position,size))


class B:
    Builder=Builder

    @staticmethod
    def outline_core(*args,**kwargs):
        pass


class Paint:
    @staticmethod
    def material(name,color,**kw):
        return {'name':name,'color':color}


def vertices(W,D):
    return [(-W/2,-D/2),(W/2,-D/2),(W/2,D/2),(-W/2,D/2)]


def test_scoping():
    env={'B':B,'M':{x:x for x in ('mortar','bed','flag')},'LOOK':{'roof':'slate'},
         'PLAN':{'look':{'dressed':'8f7b65'},'gates':[{'key':'rear16','face':'west','x':-1536,'y':1056}]},
         'BASE':V(0,0),'paint':Paint()}
    finished=[]
    env['done']=lambda b:finished.append(b.calls)

    def normal_gate(e,grade,detail):
        for x in (-1536,0):  # the second gate must not be modified
            b=B.Builder(x,-1056)
            B.outline_core(b,'mortar',vertices(72,84),0,96)
            B.outline_core(b,'bed',vertices(64,76),95,96,inset=0)
            for X in range(-28,29,6):
                for Y in range(-36,37,4):
                    b.box('flag',(X,Y,96.25),(5.7,3.7,.6))
            e['done'](b)

    install(normal_gate,env,2,False)
    assert len(finished)==2
    assert 12<=env['star_rear16_cavity_geometry']['loosened_flags']<=40
    assert all(m=='flag' for m,*_ in finished[1])
    assert len([m for m,*_ in finished[0] if m=='mortar'])==1
    assert len([m for m,*_ in finished[0] if m=='bed'])==1


def test_rim():
    for W,D,inset in ((72,84,.9),(64,76,0.)):
        ring=annulus(vertices(W,D),inset)
        assert len(ring)==28
        for _,(x,y),_,_ in ring:
            assert x<=-7 and abs(x)<W/2-1.55 and abs(y)<D/2-1.55
    assert MIN_DEPTH>20
    assert covered(*CENTER) and not covered(-30,-41)


if __name__=='__main__':
    test_scoping()
    test_rim()
    print('PASS scoped Star gate cavity model, both caps and analog depth; not a render')
