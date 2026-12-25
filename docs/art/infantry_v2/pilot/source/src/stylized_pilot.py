"""Black Day Stage 1 concept. Common, editable, stocky stylized 3D art baked to 2D.
Original procedural art and fictional decorative props only; no game simulation.
"""
import argparse, json, sys, math, hashlib
from dataclasses import dataclass
from pathlib import Path
from mathutils import Vector as V, Quaternion as Q
import bpy
sys.path.insert(0,str(Path(__file__).resolve().parent))
import infantry_rig as ir
from infantry_body import shell, section, ellipsoid, mesh, strap

@dataclass(frozen=True)
class Morph:
    height:float; hip:float; knee:float
    chest:float; depth:float; hips:float
    shoulder:float; head:float; upper:float; forearm:float; leg:float
    foot:float; weight:float; spread:float; stride:float
PROFILES={
    'swordsman': Morph(.922,.812,.435,.280,.315,.268,.244,1.03,.105,.093,.110,.089,.042,.225,.178),
    'archer':    Morph(.884,.792,.429,.277,.283,.262,.238,1.035,.105,.089,.106,.087,.052,.218,.171),
    'sapper':    Morph(.931,.799,.426,.305,.290,.284,.264,1.04,.114,.094,.115,.093,.054,.229,.160),
}
AXIS=V((0,0,1)); eye=(.4,.6,.8)
VIEWS=('side','front','back')
ACTIONS=('idle','walk','ready','attack','hit')
WIDTH,HEIGHT=192,144
SIDE=ir.SIDES; SGN=ir.SIGNS

def rgb(s):
    q=[int(s[i:i+2],16)/255 for i in (0,2,4)]
    return tuple(v/12.92 if v<=.04045 else ((v+.055)/1.055)**2.4 for v in q)
def mat(name,c,metal=0,rough=.66,team=0,trim=0,hi=None):
    m=bpy.data.materials.new(name); c=rgb(c)
    m.diffuse_color=(*c,1);m.use_nodes=True
    m['team_r']=team;m['team_g']=trim;m['source']='Original stylized Black Day procedural palette, no maps'
    bs=m.node_tree.nodes.get('Principled BSDF')
    bs.inputs['Base Color'].default_value=(*c,1)
    bs.inputs['Metallic'].default_value=metal
    bs.inputs['Roughness'].default_value=rough
    if hi:
        nodes=m.node_tree.nodes;links=m.node_tree.links
        noise=nodes.new('ShaderNodeTexNoise');noise.inputs['Scale'].default_value=3.4;noise.inputs['Detail'].default_value=.15;noise.inputs['Roughness'].default_value=.3
        coord=nodes.new('ShaderNodeTexCoord')
        ramp=nodes.new('ShaderNodeValToRGB');ramp.color_ramp.elements[0].position=.12;ramp.color_ramp.elements[0].color=(*c,1)
        ramp.color_ramp.elements[1].position=.89;ramp.color_ramp.elements[1].color=(*rgb(hi),1)
        links.new(coord.outputs['Object'],noise.inputs['Vector']);links.new(noise.outputs['Fac'],ramp.inputs[0]);links.new(ramp.outputs['Color'],bs.inputs['Base Color'])
    return m

def palette(role):
    m={}
    def add(key,hex,**kw):m[key]=mat(role+'/'+key,hex,**kw)
    add('cloth','9d9d92',team=1,hi='c9cbbf')
    add('cloth_shadow','585e5f',team=1)
    add('cloth_high','aaa89d',team=1)
    add('hem','9b8770',trim=1)
    add('canvas','9c8e70',hi='d0c5a7')
    add('hood','6d777a',team=1,hi='a2aca9')
    add('hood_fold','22282c',team=1)
    add('pants','58594e',team=1,hi='777970')
    add('pants_fold','41443b',team=1)
    add('darksteel','323638',metal=.12,rough=.62,hi='5e5d54')
    add('steel','62574a',metal=.16,rough=.51,hi='908575')
    add('steelbright','8a8980',metal=.30,rough=.43,hi='c5c1b5')
    add('edge','b6b6a5',metal=.22,rough=.37)
    add('leather','39251c',rough=.74,hi='65452b')
    add('hide','684021',rough=.7,hi='a36c3c')
    add('dark','3c3026',rough=.84)
    add('brass','a27e43',metal=.37,rough=.33)
    add('skin','93603f',rough=.75,hi='c88d60')
    add('skinshade','895b3e',rough=.73)
    add('hair','493324',rough=.77)
    add('eyes','30231f',rough=.92)
    add('bone','dfc99d',rough=.72)
    add('wood','79552e',rough=.73,hi='bb9150')
    return m

def rest(m):
    ir.REST.clear()
    def bone(n,a,b,p=None):ir.REST[n]=(V(a),V(b),p)
    h=m.height; hip=m.hip; top=1.415*h; spine=1.035*h
    bone('pelvis',(0,0,hip),(0,0,spine))
    bone('spine',(0,0,spine),(0,0,top),'pelvis')
    bone('head',(0,0,top),(0,0,1.765*h),'spine')
    for side in SIDE:
        s=SGN[side]
        hr=(s*.165,0,hip+.04);kn=(s*.178,-.062,m.knee);an=(s*.184,.0,.119)
        bone('thigh.'+side,hr,kn,'pelvis');bone('shin.'+side,kn,an,'thigh.'+side)
        bone('foot.'+side,an,(s*.184,-.19,.07),'shin.'+side)
        sh=(s*m.shoulder,0,1.389*h)
        el=(s*(m.shoulder+.09),.038,1.109*h)
        wr=(s*(m.shoulder+.065),-.249,1.122*h)
        g=V(wr)+ir.GRIP_OFFSET
        bone('upper_arm.'+side,sh,el,'spine');bone('forearm.'+side,el,wr,'upper_arm.'+side)
        bone('hand.'+side,wr,V(wr)+V((0,-.126,-.008)),'forearm.'+side)
        bone('prop.'+side,g,g+V((0,0,.18)))

def seg(a,b,profile,m,name,rip=0.025):
    return section(name,a,b,profile,m,sides=28,ripple=rip)
def oval(name,c,scale,m):
    return ellipsoid(name,c,scale,m)
def strip(name,points,r,m):
    # Broad sewn edge, rolled cuff or strap. Smooth geometry rather than micro texture.
    verts=[];faces=[];pts=[V(x) for x in points]
    for i,p in enumerate(pts):
        axis=(pts[min(len(pts)-1,i+1)]-pts[max(0,i-1)]).normalized()
        x=axis.cross(V((0,1,0)))
        if x.length<.08:x=axis.cross(V((1,0,0)))
        x.normalize();y=axis.cross(x)
        for j in range(10):
            q=2*math.pi*j/10;verts.append(p+r*(x*math.cos(q)+y*math.sin(q)))
    for i in range(len(pts)-1):
        for j in range(10):
            faces.append((10*i+j,10*i+(j+1)%10,10*(i+1)+(j+1)%10,10*(i+1)+j))
    return mesh(name,verts,faces,m,True)
def ring_at(name,c,rx,ry,r,m,zoffset=None):
    x,y,z=c; coords=[]
    for i in range(41):
        q=2*math.pi*i/40
        coords.append((x+rx*math.cos(q),y+ry*math.sin(q),z+(zoffset(q) if zoffset else 0)))
    return strip(name,coords,r,m)
def patch(name,points,m,th=.016):
    o=mesh(name,points,[tuple(range(len(points)))],m,False)
    mod=o.modifiers.new('Bound material thickness','SOLIDIFY');mod.thickness=th;mod.offset=-.2
    bev=o.modifiers.new('Soft worn edge','BEVEL');bev.width=.008;bev.segments=2
    return o
def ring_segment(name,rows,m,begin,end,steps=32):
    v=[];f=[]
    for z,rx,ry,cx,cy in rows:
        for i in range(steps+1):
            a=begin+(end-begin)*i/steps
            v.append((cx+rx*math.cos(a),cy+ry*math.sin(a),z))
    for j in range(len(rows)-1):
        for i in range(steps):
            q=j*(steps+1)+i
            f.append((q,q+1,q+steps+2,q+steps+1))
    o=mesh(name,v,f,m,True)
    so=o.modifiers.new('Thick actual hem','SOLIDIFY');so.thickness=.012
    return o

class ArtistRig(ir.Rig):
    def __init__(self,role,m):
        self.morph=m;self.role=role;self.prop_objects=[]
        super().__init__("BD_S1_"+role)
        self.object['style']='Shared role profile pilot: stocky natural mass, original art'
    def add(self,obj,bone,part=None):
        return self.attach(obj,bone,part)
    def prop(self,obj,bone):
        self.prop_objects.append(obj)
        return self.attach_prop(obj,bone.removeprefix('prop.'))

def build_body(r,m,p):
    H=p.height
    def add(o,b):return r.add(o,b)
    def boxy(name,rows,mt,b,fl=.23):
        return add(shell(name,rows,mt,sides=40,ripple=.017,flat=fl),b)
    # Broad connected pelvic volume, large and soft abdomen/chest, solid silhouette.
    boxy('Rounded pelvis seated above thighs',[(p.hip-.12,.224,.220,0,.018),
      (p.hip-.05,p.hips,p.depth*.89,0,.014),(p.hip+.10,p.hips*.92,p.depth*.89,0,.012),
      (1.018*H,p.hips*.86,p.depth*.83,0,.010),(1.07*H,p.hips*.85,p.depth*.80,0,.004)],m['cloth'],'pelvis')
    boxy('Gambeson with wide ribs, abdomen and relaxed neck',[(.962*H,p.hips*.84,p.depth*.81,0,.008),
      (1.035*H,p.hips*.87,p.depth*.83,0,0),(1.116*H,p.chest*.91,p.depth*.92,0,-.006),
      (1.247*H,p.chest,p.depth*.89,0,-.006),(1.338*H,p.chest*.99,p.depth*.72,0,0),
      (1.388*H,p.chest*.89,p.depth*.59,0,.003),(1.430*H,.205,.145,0,.012),
      (1.465*H,.104,.092,0,.008)],m['cloth'],'spine')
    # Structured coat hem, no belt seam: large readable cloth on pelvis overlaps thigh caps.
    hemz=p.hip-.075
    boxy('Continuous heavy pleated tunic hem',[(hemz,p.hips*1.075,p.depth*.91,0,.016),
      (hemz+.045,p.hips*1.095,p.depth*.98,0,.016),(.910*H,p.hips*.97,p.depth*.93,0,.012),
      (1.005*H,p.hips*.87,p.depth*.82,0,.010)],m['cloth'],'pelvis')
    add(ring_at('Wide contrast bound edge of coat',(0,.016,hemz+.025),p.hips*1.078,p.depth*.925,.014,m['hem']),'pelvis')
    for a in [q*math.tau/10 for q in range(10)]:
        x,y=math.cos(a),math.sin(a)
        add(strip('Deep folded robe seam',[(p.hips*.911*x,p.depth*.88*y+.010,.998*H),
             (p.hips*.982*x,p.depth*.94*y+.016,.902*H),(p.hips*1.080*x,p.depth*.929*y+.016,hemz+.031)],.012,m['cloth_shadow']),'pelvis')
    # Broad sash around waist, separate from skirt.
    boxy('Wide worn leather belt',[(1.005*H,p.hips*.89,p.depth*.86,0,.012),(1.077*H,p.hips*.89,p.depth*.86,0,0)],
       m['leather'],'pelvis')
    add(oval('Rounded brass belt clasp',(0,-p.depth*.96,1.040*H),(.046,.019,.033),m['brass']),'pelvis')
    add(oval('Clasp inner dark surround',(0,-p.depth*.986,1.040*H),(.035,.012,.025),m['dark']),'pelvis')
    # Head and strongly modeled face: pronounced cheek/jaw/neck, not a painted plate.
    hs=p.head; z=H
    boxy('Thick neck under cloth',( [[1.389*z,.100*hs,.094*hs,0,.004],[1.502*z,.113*hs,.103*hs,0,-.002]] ),m['skinshade'],'head')
    boxy('Large expressive jaw and cranium',[(1.454*z,.069*hs,.068*hs,0,-.036),(1.484*z,.101*hs,.093*hs,0,-.035),
      (1.525*z,.129*hs,.107*hs,0,-.020),(1.582*z,.146*hs,.128*hs,0,-.012),
      (1.633*z,.150*hs,.133*hs,0,.002),(1.691*z,.132*hs,.118*hs,0,.013),
      (1.737*z,.087*hs,.087*hs,0,.017),(1.758*z,.018,.037,0,.024)],m['skin'],'head',.34)
    for s in (-1,1):
        add(oval('Modest cheek volume',(s*.081*hs,-.110*hs,1.554*z),(.056*hs,.029,.045*hs),m['skin']),'head')
        add(oval('Natural ear',(s*.147*hs,.007,1.583*z),(.025,.033,.046*hs),m['skinshade']),'head')
        add(oval('Deep eye socket dark mass',(s*.056*hs,-.126*hs,1.621*z),(.038*hs,.018,.017*hs),m['skinshade']),'head')
        add(oval('Small dark eye',(s*.055*hs,-.143*hs,1.622*z),(.024*hs,.012,.008),m['eyes']),'head')
        add(strip('Brow casting shadow',[(s*.018*hs,-.137*hs,1.644*z),(s*.061*hs,-.138*hs,1.646*z),(s*.090*hs,-.120*hs,1.637*z)],.012,m['hair']),'head')
    boxy('Nose with distinct bridge and bulb',[(1.551*z,.024,.015,0,-.142*hs),(1.574*z,.039*hs,.030,0,-.153*hs),(1.608*z,.024*hs,.025,0,-.144*hs),(1.642*z,.017,.013,0,-.136*hs)],m['skin'],'head',.20)
    add(oval('Mouth and chin shadow',(0,-.126*hs,1.515*z),(.055*hs,.019,.012),m['skinshade']),'head')
    add(oval('Short natural moustache',(0,-.140*hs,1.536*z),(.059*hs,.022,.015),m['hair']),'head')
    if r.role=='sapper':
        boxy('Stocky beard in large warm planes',[(1.435*z,.061,.049,0,-.074),(1.478*z,.102,.086,0,-.073),(1.512*z,.123,.060,0,-.056),(1.541*z,.125,.048,0,-.037)],m['hair'],'head')
    for side in SIDE:
        s=SGN[side]; R=ir.REST
        thigh='thigh.'+side; shin='shin.'+side; foot='foot.'+side
        up='upper_arm.'+side; low='forearm.'+side; hand='hand.'+side
        a,b,_=R[thigh]
        add(seg(a,b,[(-.18,p.leg*.91,p.leg*.95),(.05,p.leg*1.16,p.leg*1.08),(.38,p.leg*1.08,p.leg*.99),(.72,p.leg*.95,p.leg*.93),(1.07,p.leg*.80,p.leg*.82)],m['pants'],'Rounded thigh under coat'),'thigh.'+side)
        a,b,_=R[shin]
        add(seg(a,b,[(-.14,p.leg*.81,p.leg*.87),(.079,p.leg*.96,p.leg*.94),(.29,p.leg*1.04,p.leg*1.02),(.48,p.leg*.98,p.leg*.95),(.80,p.leg*.88,p.leg*.94),(1.11,p.leg*.75,p.leg*.80)],m['pants'],'Sturdy curved calf and knee overlap'),'shin.'+side)
        # Real boot shaft above ankle follows shin, broad at calf for old silhouette.
        if r.role=='swordsman':
            add(seg(a,b,[(.14,p.leg*1.07,p.leg*1.055),(.33,p.leg*1.045,p.leg*1.03),(.60,p.leg*.96,p.leg*.97),(.95,p.leg*.82,p.leg*.87),(1.06,p.leg*.80,p.leg*.82)],m['darksteel'],'Full dark greave over padded boot'),shin)
            for end in (.14,.53):
                q=a.lerp(b,end)
                add(seg(q,q+(b-a)*.095,[(0,p.leg*1.06,p.leg*1.045),(1,p.leg*.98,p.leg*.98)],m['steel'],'Curved greave bands'),shin)
            add(strip('Raised greave ridge catching light',[(a.lerp(b,t).x,a.lerp(b,t).y-p.leg*(1.04-.18*t),a.lerp(b,t).z)for t in (.16,.38,.70,.96)],.012,m['steelbright']),shin)
        elif r.role=='archer':
            add(seg(a,b,[(.43,p.leg*1.02,p.leg*1.03),(.61,p.leg*.98,p.leg*.98),(.81,p.leg*.86,p.leg*.88),(1.08,p.leg*.79,p.leg*.81)],m['leather'],'Low laced archer calf boot'),shin)
            for t in (.50,.68,.83):
                q=a.lerp(b,t);w=p.leg*.55
                add(strip('Visible cross-lace leather tie',[(q.x-w,q.y-p.leg*.82,q.z+.018),(q.x+w,q.y-p.leg*.85,q.z-.024)],.008,m['hide']),shin)
        else:
            add(seg(a,b,[(.11,p.leg*1.02,p.leg*1.02),(.34,p.leg*1.05,p.leg*1.04),(.57,p.leg*.98,p.leg*.96),(.78,p.leg*.91,p.leg*.92),(1.08,p.leg*.79,p.leg*.81)],m['hide'],'Tall plain sapper leather boot'),shin)
            add(strip('Sapper long leather boot seam',[(a.lerp(b,t).x,a.lerp(b,t).y-p.leg*.91,a.lerp(b,t).z) for t in (.18,.4,.68,.98)],.009,m['leather']),shin)
        w=p.foot; x=R[foot][0].x
        boxy('Full rounded leather toe, heel and ankle',[(.018,w,.112,x,-.048),(.044,w*1.02,.123,x,-.060),
            (.083,w*.99,.117,x,-.058),(.115,w*.91,.103,x,-.047),(.159,w*.84,.082,x,-.02),(.204,w*.86,.085,x,0)],m['leather'],foot,.35)
        boxy('Dark sole and heel',[(0,w,.112,x,-.048),(.020,w*1.035,.120,x,-.053),(.033,w*.99,.115,x,-.049)],m['dark'],foot,.55)
        add(strip('Warm worn seam across instep',[(x-w*.76,-.120,.069),(x-w*.30,-.174,.083),(x+w*.20,-.18,.08),(x+w*.77,-.123,.066)],.010,m['hide']),foot)
        # Full soft upper sleeve and connected elbow; large light area and dark sewn edge.
        a,b,_=R[up]; rad=p.upper
        material=m['cloth'] if r.role!='archer' else m['canvas']
        add(seg(a,b,[(-.27,rad*.70,rad*.75),(-.06,rad*.94,rad*.99),(.20,rad*1.10,rad*1.04),(.40,rad*1.07,rad*1.01),(.67,rad*.91,rad*.94),(.94,rad*.80,rad*.85),(1.13,rad*.73,rad*.77)],material,'Big rounded sleeve and elbow cap'),up)
        # A few broad cloth-fold arcs follow arm—not grain.
        axis=(b-a).normalized()
        for v in (V((s*.022,-.020,.01)),V((0,.022,-.028))):
            c=a.lerp(b,.35)+v
            add(seg(c,c+axis*.095,[(0,rad*.86,rad*.83),(.44,rad*.92,rad*.88),(1,rad*.85,rad*.82)],material,'Soft bent sleeve crease'),up)
        for frac in (.31,.61):
            center=a.lerp(b,frac);ar=(b-a).normalized()
            vx=ar.cross(V((0,1,0))).normalized();vy=ar.cross(vx)
            pts=[center+rad*.98*(vx*math.cos(q*.21)+vy*math.sin(q*.21)) for q in range(16)]
            add(strip('Sewn curved folds visible on puff sleeve',pts,.008,m['cloth_shadow'] if r.role!='archer' else m['leather']),up)

        a,b,_=R[low]; rad=p.forearm
        add(seg(a,b,[(-.22,rad*.95,rad*.95),(.06,rad*1.055,rad*1.10),(.36,rad,rad*.99),(.69,rad*.89,rad*.89),(1.15,rad*.58,rad*.61)],m['cloth'] if r.role=='sapper' else (m['canvas'] if r.role=='archer' else m['darksteel']),'Sturdy forearm volume with wrist overlap'),low)
        brace=m['steel'] if r.role=='swordsman' else m['hide']
        add(seg(a,b,[(.24,rad*1.055,rad*1.05),(.37,rad*1.065,rad*1.055),(.57,rad*.95,rad*.98),(.84,rad*.78,rad*.79)],brace,'Worn broad bracer'),low)
        add(seg(a,b,[(.23,rad*1.085,rad*1.08),(.30,rad*1.075,rad*1.075)],m['dark'],'Bracer upper edging'),low)
        add(seg(a,b,[(.82,rad*.81,rad*.82),(.90,rad*.77,rad*.78)],m['dark'],'Bracer lower edging'),low)
        # Real curled hand, separate geometry around the independent local grip origin.
        w=R[hand][0];g=R['prop.'+side][0]
        gl=m['darksteel'] if r.role=='swordsman' else m['leather']
        add(seg(w,w+V((s*.041,-.09,-.008)),[(-.18,.044,.052),(.23,.053,.056),(.72,.058,.050),(1.14,.046,.047)],gl,'Actual palm and wrist'),hand)
        for j in range(4):
            zz=g.z+.045-j*.027
            aa=(g.x+s*.042,g.y-.010,zz);kk=(g.x+s*.015,g.y-.052,zz-.005);ee=(g.x-s*.030,g.y-.027,zz-.008)
            add(seg(aa,kk,[(-.14,.015,.017),(.6,.018,.017),(1.12,.013,.013)],gl,'Curled grip finger'),hand)
            add(seg(kk,ee,[(-.16,.013,.013),(.44,.015,.015),(1,.011,.011)],gl,'Separate digit end'),hand)
        add(seg(w+V((-s*.030,-.031,.026)),g+V((-s*.034,-.008,.045)),[(-.12,.019,.021),(.47,.024,.024),(1,.017,.018)],gl,'Opposed thumb'),hand)

def outfit(r,m,p):
    h=p.height;hs=p.head
    def add(o,b):return r.add(o,b)
    def shellb(name,rows,material,b,flat=.22):
        return add(shell(name,rows,material,sides=44,ripple=.012,flat=flat),b)
    if r.role=='swordsman':
        # Broad dark breastplate over lighter puffed cloth; edge shapes and a single
        # broad highlight mass deliberately survive 0.49 scale.
        front=[(1.061*h,p.chest*.89,p.depth*1.03,0,-.004),
            (1.154*h,p.chest*1.055,p.depth*1.086,0,-.014),(1.252*h,p.chest*1.068,p.depth*1.025,0,-.018),
            (1.355*h,p.chest*1.014,p.depth*.86,0,-.016),(1.409*h,.257,.192,0,.0),(1.455*h,.112,.095,0,.006)]
        # Worn breastplate is a flat forged panel with a shallow center ridge,
        # faceted border, softened physical beveled edges, not a floating sphere.
        verts=[];faces=[];fracs=(-1,-.87,-.51,0,.51,.87,1)
        for z,rx,ry,cx,cy in front:
            for t in fracs:
                y=cy-ry*(1.095-.32*abs(t)**1.45)
                verts.append((cx+rx*.91*t,y,z))
        for j in range(len(front)-1):
            for i in range(len(fracs)-1):
                k=j*len(fracs)+i
                faces.append((k,k+1,k+len(fracs)+1,k+len(fracs)))
        cuirass=mesh('Tapered forged breastplate with faceted broad ridge',verts,faces,m['steel'],False)
        cuirass.data.materials.append(m['steelbright']);cuirass.data.materials.append(m['darksteel'])
        for face in cuirass.data.polygons:
            face.material_index=1 if face.index%6==0 else (2 if face.index%6==5 else 0)
            face.use_smooth=True
        t=cuirass.modifiers.new('Real armor thickness','SOLIDIFY');t.thickness=.024
        bevel=cuirass.modifiers.new('Worn soft edges','BEVEL');bevel.width=.008;bevel.segments=2
        add(cuirass,'spine')
        back=[(1.075*h,p.chest*.94,p.depth*1.04,0,.01),(1.205*h,p.chest*1.06,p.depth*1.068,0,.010),
            (1.349*h,p.chest*1.035,p.depth*.84,0,.005),(1.416*h,.241,.179,0,.013),(1.449*h,.109,.098,0,.008)]
        add(ring_segment('Padded visible gray back of gambeson',back,m['cloth'],.06,math.pi-.06),'spine')
        add(strip('Raised center breastplate crease',[(0,-p.depth*1.062,1.067*h),(0,-p.depth*1.112,1.164*h),(0,-p.depth*1.055,1.258*h),(0,-p.depth*.87,1.351*h)],.013,m['steelbright']),'spine')
        for edge_ang in (math.pi+.31,math.tau-.31):
            q=[(cx+(rx+.013)*math.cos(edge_ang),cy+(ry+.013)*math.sin(edge_ang),z)for z,rx,ry,cx,cy in front]
            add(strip('Thick exposed worn cuirass rim',q,.014,m['steelbright']),'spine')
        for sign in (-1,1):
            add(strip('Fabric back broad sewn vertical pleat',[(sign*.10,.155,1.41*h),(sign*.126,.236,1.315*h),(sign*.123,.291,1.205*h),(sign*.135,.246,1.082*h)],.013,m['cloth_shadow']),'spine')
        add(ring_at('Sewn lower rounded armor hem',(0,-.004,1.066*h),p.chest*.875,p.depth*1.016,.011,m['darksteel']),'spine')
        for side in (-1,1):
            add(strip('Crossed visible leather baldric on back',[(side*.159,.114,1.417*h),(side*.145,.194,1.329*h),(0,.298,1.178*h),(-side*.18,.174,1.061*h)],.025,m['leather']),'spine')

        add(ring_at('Padded rolled neckline',(0,.005,1.444*h),.141,.115,.022,m['darksteel']),'spine')
        for s in (-1,1):
            add(strip('Raised broad armor border',[(s*.19,-p.depth*.83,1.073*h),
                (s*.229,-p.depth*.80,1.16*h),(s*.244,-p.depth*.61,1.32*h),(s*.161,-.13,1.41*h)],.015,m['steelbright']),'spine')
            add(strip('Leather shoulder fastening',[(s*.16,-.123,1.41*h),(s*.151,.025,1.47*h),
                (s*.143,.116,1.419*h)],.022,m['leather']),'spine')
            for pos in ((s*.22,-.24,1.153*h),(s*.19,-.15,1.353*h)):
                add(oval('Broad worn brass fastener',pos,(.022,.012,.020),m['brass']),'spine')
            # rounded pauldrons above sleeve; shoulders slope rather than shelf.
            sh=ir.REST['upper_arm.'+('R' if s<0 else 'L')][0]
            add(oval('Compact rounded shoulder guard',sh+V((s*.032,0,.025)),
                      (.102,.109,.049),m['darksteel']),'upper_arm.'+('R' if s<0 else 'L'))
            add(oval('Broad bright shoulder face',sh+V((s*.065,-.083,.015)),
                      (.064,.060,.035),m['steel']),'upper_arm.'+('R' if s<0 else 'L'))
        # Closed domed helmet, large natural facial opening, authentic dark brow edge.
        shellb('Round steel skull cap with raised brow',[(1.625*h,.157*hs,.137*hs,0,.002),
          (1.653*h,.167*hs,.148*hs,0,.007),(1.693*h,.157*hs,.134*hs,0,.013),(1.741*h,.130*hs,.116*hs,0,.019),
          (1.783*h,.079,.080,0,.026),(1.815*h,.014,.018,0,.027)],m['steel'],'head')
        add(ring_at('Rolled dark helmet brow',(0,.000,1.655*h),.171*hs,.158*hs,.015,m['darksteel'],
                    lambda a:-.014*max(0,-math.sin(a))),'head')
        add(strip('Narrow raised silver lip',[(-.158,-.082,1.661*h),(-.11,-.137,1.666*h),
                 (0,-.168,1.661*h),(.11,-.137,1.666*h),(.158,-.082,1.661*h)],.008,m['steelbright']),'head')
        add(ring_segment('Domed helmet continuous nape bowl',[(1.49*h,.116,.112,0,.010),(1.55*h,.164,.149,0,.004),(1.63*h,.171,.149,0,.007),(1.665*h,.166,.148,0,.007)],m['darksteel'],.02,math.pi-.02,32),'head')
        for s in (-1,1):
            add(oval('Curved side and neck helmet lobe',(s*.146,.031,1.574*h),(.06,.086,.104),m['darksteel']),'head')
            add(oval('Bright side hinge',(s*.188,-.014,1.624*h),(.012,.027,.022),m['brass']),'head')
    elif r.role=='archer':
        # Dark warm leather jerkin over team cloth, bright sleeves; broad wrapped hood.
        jerkin=[(1.071*h,p.chest*.94,p.depth*1.04,0,.002),(1.153*h,p.chest*1.06,p.depth*1.085,0,-.006),
         (1.247*h,p.chest*1.055,p.depth*1.023,0,-.005),(1.375*h,p.chest*.99,p.depth*.84,0,.005),(1.442*h,.207,.153,0,.008)]
        add(ring_segment('Tailored warm leather archer vest',jerkin,m['hide'],0,math.tau,48),'spine')
        add(ring_segment('Warm leather skirt panels',[(p.hip-.063,p.hips*1.115,p.depth*.98,0,.015),(.948*h,p.hips*1.05,p.depth*1.00,0,.010),(1.013*h,p.hips*.98,p.depth*.94,0,.005)],m['leather'],math.pi+.15,math.tau-.15,36),'pelvis')
        for s in (-1,1):
            add(strip('Wide vest folded lining',[(s*.053,-p.depth*1.027,1.081*h),(s*.059,-p.depth*1.031,1.22*h),
               (s*.053,-p.depth*.80,1.35*h),(s*.105,-.146,1.405*h)],.019,m['leather']),'spine')
        add(strip('Real crossed quiver carrying strap',[(-.223,.104,1.372*h),(-.127,.235,1.263*h),
          (.045,.307,1.145*h),(.237,.147,1.033*h),(.239,-.038,1.018*h),(.089,-p.depth,1.13*h),(-.120,-p.depth*.76,1.34*h)],.031,m['leather']),'spine')
        # Broad hood drape + dark opening. Face is visible through the actual open geometry.
        collar=[(1.326*h,.277,.248,0,.014),(1.369*h,.268,.234,0,.021),
               (1.414*h,.204,.180,0,.013),(1.475*h,.168,.137,0,.010)]
        add(ring_segment('Wrapped thick wool hood mantle',collar,m['hood'],0,math.tau,48),'spine')
        cv=[];cf=[];n=48
        for stage in range(4):
            t=stage/3
            for j in range(n):
                q=j*math.tau/n
                rx=(.153*(1-t)+.335*t); ry=(.138*(1-t)+.355*t)
                z=(1.47*(1-t)+1.316*t)*h - .082*t*max(0,-math.sin(q))-.022*t*max(0,math.sin(q))
                if stage==3: z+=.011*math.cos(5*q)
                cv.append((rx*math.cos(q),.010+ry*math.sin(q),z))
        for k in range(3):
            for j in range(n):cf.append((k*n+j,k*n+(j+1)%n,(k+1)*n+(j+1)%n,(k+1)*n+j))
        cowl=mesh('Scalloped broad actual hood mantle over vest',cv,cf,m['hood'],True)
        so=cowl.modifiers.new('Thick sewn wool','SOLIDIFY');so.thickness=.014;so.offset=.2
        add(cowl,'spine')
        add(strip('Readable dark draped cowl edge',cv[3*n:]+[cv[3*n]],.014,m['hood_fold']),'spine')
        for sign in (-1,1):
            add(strip('Deep layered diagonal cowl fold',[(sign*.135,-.126,1.459*h),(sign*.227,-.190,1.378*h),(sign*.173,-.286,1.310*h),(0,-.330,1.265*h)],.016,m['hood_fold']),'spine')

        add(ring_at('Broad folded mantle shadow',(0,.016,1.359*h),.266,.235,.019,m['hood_fold']),'spine')
        rows=[(1.430*h,.169*hs,.156*hs,0,.024),(1.500*h,.172*hs,.173*hs,0,.019),
          (1.572*h,.171*hs,.175*hs,0,.025),(1.652*h,.173*hs,.173*hs,0,.025),
          (1.715*h,.140*hs,.147*hs,0,.027),(1.768*h,.082,.095,0,.015),(1.812*h,.012,.022,0,-.021)]
        add(ring_segment('Full folded hood with real facial opening',rows,m['hood'],-.36,math.pi+.36,44),'head')
        shellb('Closed crown over cropped hair',[(1.688*h,.121,.124,0,.024),(1.749*h,.103,.111,0,.005),
             (1.787*h,.053,.065,0,-.008),(1.812*h,.012,.022,0,-.021)],m['hood'],'head')
        for s in (-1,1):
            add(strip('Rolled dark hood opening edge',[(s*.142,-.05,1.456*h),(s*.158,-.094,1.525*h),
               (s*.148,-.115,1.622*h),(s*.117,-.139,1.670*h),(s*.069,-.145,1.703*h),(0,-.14,1.766*h)],.016,m['hood_fold']),'head')
            add(strip('Broad angular outer fold of wrapped hood',[(s*.163,.012,1.473*h),(s*.151,-.063,1.584*h),(s*.100,-.115,1.708*h),(0,-.135,1.766*h)],.022,m['hood']),'head')
            add(strip('Raised wool fold along hood side',[(s*.150,.018,1.476*h),(s*.153,.050,1.573*h),
                (s*.125,.059,1.680*h),(s*.072,.055,1.757*h)],.025,m['hood']),'head')
    else:
        # Large shaped work-apron in amber hide; chunky belt kit and shoulder harness.
        rows=[(.795*h,p.hips*1.13,p.depth*1.10,0,.0),(.927*h,p.hips*1.12,p.depth*1.10,0,.0),
              (1.038*h,p.hips*1.02,p.depth*1.075,0,.0)]
        add(ring_segment('Warm leather tool apron skirt',rows,m['hide'],math.pi+.26,math.tau-.26,40),'pelvis')
        chest=[(1.077*h,p.chest*1.01,p.depth*1.10,0,.0),(1.173*h,p.chest*1.035,p.depth*1.10,0,.0),
               (1.31*h,p.chest*1.01,p.depth*.94,0,.0),(1.382*h,.275,.225,0,.0)]
        add(ring_segment('Heavy leather front apron and pocketed chest',chest,m['hide'],math.pi+.32,math.tau-.32,40),'spine')
        for side in (-1,1):
            add(strip('Broad stitched apron binding edge',[(side*.18,-.234,1.36*h),(side*.222,-.227,1.24*h),(side*.247,-.212,1.08*h)],.013,m['leather']),'spine')
            add(strip('Apron hem hanging over leggings',[(side*.234,-.214,1.056*h),(side*.231,-.232,.934*h),(side*.219,-.250,.81*h)],.015,m['leather']),'pelvis')
            add(oval('Large usable apron tool pocket',(side*.108,-p.depth*1.09,.933*h),(.095,.038,.083),m['leather']),'pelvis')
            add(oval('Distinct open stitched pocket lip',(side*.108,-p.depth*1.15,.974*h),(.088,.021,.017),m['hide']),'pelvis')

        for s in (-1,1):
            add(strip('Real work apron braces over padded shoulder',[(s*.184,-.205,1.375*h),(s*.186,-.030,1.435*h),
               (s*.185,.183,1.380*h),(-s*.056,.349,1.207*h),(-s*.196,.275,1.081*h)],.033,m['leather']),'spine')
            add(oval('Apron fastening buckle',(s*.174,-.247,1.352*h),(.039,.019,.028),m['brass']),'spine')
            add(oval('Rounded workshop tool pouch with heavy flap',(s*.298,-.018,1.017*h),(.096,.112,.135),m['leather']),'pelvis')
            add(oval('Warm leather flap catches light',(s*.327,-.074,1.055*h),(.073,.066,.065),m['hide']),'pelvis')
        # Distinct wide-brim hat, head not taller than reference by artificial spike.
        shellb('Sapper rounded kettle helmet',[(1.646*h,.163*hs,.144*hs,0,.014),(1.703*h,.164*hs,.144*hs,0,.014),
              (1.75*h,.132*hs,.119*hs,0,.022),(1.79*h,.072,.078,0,.025),(1.825*h,.013,.023,0,.025)],m['steel'],'head')
        shellb('Kettle helmet broad tilted brim',[(1.637*h,.209,.193,0,.003),(1.656*h,.235,.211,0,.004),(1.68*h,.184,.161,0,.011)],m['darksteel'],'head')
        add(ring_segment('Dark sapper hair and nape',[(1.50*h,.117,.115,0,.015),(1.55*h,.142,.136,0,.012),(1.649*h,.158,.142,0,.010)],m['hair'],.04,math.pi-.04,30),'head')
        add(ring_at('Large bright worn rim',(0,.005,1.656*h),.230,.208,.012,m['steel']),'head')

def local_mesh(name,pts,faces,m,r,side):
    o=mesh(name,pts,faces,m,False);return r.prop(o,'prop.'+side)
def flat_blade(r,m):
    # Thick readable decorative shape. Separate ridge, edge highlight and guard.
    # The proportions are purely stylized for this fictional sprite.
    rows=[(.105,.048),(.185,.051),(.770,.041),(.945,.002)]
    coords=[];faces=[]
    for z,w in rows:coords.extend([(-w,0,z),(0,-.020,z),(w,0,z),(0,.020,z)])
    for i in range(len(rows)-1):
        for j in range(4):faces.append((i*4+j,i*4+(j+1)%4,(i+1)*4+(j+1)%4,(i+1)*4+j))
    faces.extend([(0,3,2,1),(12,13,14,15)])
    blade=mat('swordsman/cool honed blade','47515b',metal=.20,rough=.45,hi='677784')
    bright=mat('swordsman/worn light blade ridge','9ba9b3',metal=.25,rough=.42)
    b=mesh('Stylized large sword clean diamond edges',coords,faces,blade,False)
    b.data.materials.append(bright);b.data.materials.append(m['darksteel'])
    for i,f in enumerate(b.data.polygons):f.material_index=(1,0,0,2)[i%4]
    r.prop(b,'prop.R')
    r.prop(shell('Wrapped short sword grip',[(-.108,.025,.029,0,0),(.10,.029,.031,0,0)],m['leather'],24),'prop.R')
    r.prop(oval('Large sword pommel',(0,0,-.135),(.052,.038,.042),m['brass']),'prop.R')
    r.prop(strip('Curved crossguard',[(-.136,0,.105),(-.082,0,.080),(0,0,.084),(.082,0,.080),(.136,0,.105)],.022,m['brass']),'prop.R')
def workhammer(r,m):
    r.prop(shell('Fictional broad ash handle',[(-.228,.033,.038,0,0),(.606,.032,.035,0,0)],m['wood'],24),'prop.R')
    r.prop(shell('Dark lower wrapped handle',[(-.12,.041,.042,0,0),(.160,.041,.042,0,0)],m['leather'],22),'prop.R')
    # Stylized pick-shaped black iron head, readable visual silhouette.
    outline=[(-.27,.624),(-.146,.665),(-.040,.689),(.06,.690),(.178,.646),(.30,.54),
             (.227,.570),(.117,.603),(.039,.608),(-.055,.610),(-.124,.578),(-.208,.562)]
    pts=[(x,y,z) for y in (-.043,.043) for x,z in outline]
    n=len(outline);faces=[tuple(range(n-1,-1,-1)),tuple(range(n,2*n))]
    faces.extend((i,(i+1)%n,(i+1)%n+n,i+n)for i in range(n))
    o=mesh('Broad fictional pickhammer head',pts,faces,m['darksteel'],False);o.data.materials.append(m['steelbright'])
    for i,poly in enumerate(o.data.polygons):poly.material_index=1 if i%3==0 else 0
    r.prop(o,'prop.R')
    r.prop(oval('Large central square hammer cheek',(0,0,.637),(.073,.061,.074),m['steel']),'prop.R')

def bowgear(r,m):
    coords=[(0,.126,-.63),(0,.112,-.525),(0,.047,-.395),(0,-.010,-.205),(0,-.020,-.092),(0,0,0),
            (0,-.020,.092),(0,-.010,.205),(0,.047,.395),(0,.112,.525),(0,.126,.63)]
    r.prop(strip('Large warm rounded bow silhouette',coords,.036,m['wood']),'prop.L')
    r.prop(strip('Broad bright bow facing line',[(x-.019,y-.018,z) for x,y,z in coords],.013,m['hide']),'prop.L')
    r.prop(shell('Dark handle at hand contact',[(-.10,.040,.040,0,0),(.105,.040,.040,0,0)],m['leather'],24),'prop.L')
    # Drawn string is a real curve mesh in world coordinates, continuously tracking pose.
    data=bpy.data.curves.new('Bowstring artwork curve','CURVE');data.dimensions='3D';data.resolution_u=9;data.bevel_depth=.009;data.bevel_resolution=2
    sp=data.splines.new('POLY');sp.points.add(2);data.materials.append(m['dark'])
    o=bpy.data.objects.new('Attached bowstring through tips',data);bpy.context.collection.objects.link(o)
    r.owns.append(o);r.prop_objects.append(o);r.string=o
    # A real cloth and leather quiver attached back, separate from hand equipment.
    r.add(seg((.045,.268,.795),(.211,.296,1.281),[(0,.083,.088),(.12,.095,.097),(.89,.103,.099),(1,.108,.104)],m['hide'],'Worn quiver body with shoulder support'),'spine')
    r.add(seg((.179,.291,1.190),(.215,.300,1.294),[(0,.111,.106),(1,.112,.109)],m['leather'],'Hooded quiver rim'),'spine')
    for i in range(3):
        x=.151+i*.045; y=.31+(i%2)*.025
        r.add(seg((x-.03,y,1.183),(x+.072,y,1.447),[(0,.012,.012),(1,.012,.012)],m['wood'],'Visible sculpted arrow bundle'),'spine')
        r.add(oval('Folded arrow feather silhouette',(x+.067,y,1.412),(.028,.015,.078),m['canvas']),'spine')

def rot_to(d):
    return AXIS.rotation_difference(V(d).normalized())
def pose(r,action,col):
    p=r.morph; phase=math.tau*col/6; h=p.height
    recovery=(1,.80,.59,.35,.16,0)[col]
    fall=(1,.73,.47,.24,.08,0)[col]
    sway=.010*math.cos(phase)
    hip=V((-p.weight, -.026,p.hip-.032+sway))
    lean=.05; twist=.04; drop=0; roll=.08
    if action=='walk':
        hip.x=-.034*math.cos(phase);hip.y=-.015;drop=.018+.021*abs(math.sin(phase));lean=.14;twist=.17*math.cos(phase);roll=.07*math.cos(phase)
    elif action=='ready':
        hip.y-=.038;drop=.041;lean=.15;twist=-.12 if r.role!='archer' else .25
    elif action=='attack':
        hip.y-=.075*recovery;hip.x-=.028*recovery;drop=.075*recovery;lean=.06+.20*recovery;twist=(-.29 if r.role!='archer' else .27)*recovery
    elif action=='hit':
        hip.y+=.065*fall;hip.x+=.038*fall;drop=.165*fall;lean=.05-.36*fall;twist=.18*fall;roll=-.08*fall
    hip.z-=drop
    hiprot=Q((0,1,0),roll*.6)@Q((0,0,1),twist*.25)@Q((1,0,0),lean*.2)
    r.anchor('pelvis',hip,hiprot)
    spinepos=r.delta('pelvis')@ir.REST['spine'][0]
    chest=Q((0,0,1),twist)@Q((1,0,0),lean)@Q((0,1,0),roll)
    r.anchor('spine',spinepos,chest)
    neck=r.delta('spine')@ir.REST['head'][0]
    r.anchor('head',neck,Q((0,0,1),twist*.48)@Q((1,0,0),lean*.28)@Q((0,1,0),-roll*.32))
    for side in SIDE:
        s=SGN[side];f=phase+(math.pi if side=='L' else 0)
        target=V((s*p.spread,s*.122,.119))
        foot_angle=0
        if action=='walk':
            target.y=.183*math.cos(f);target.z+=.090*max(0,math.sin(f));foot_angle=.24*max(0,math.sin(f))
        r.leg(side,target,foot_angle)
    # Try a low elbow, body weight in the supported leg. Movement only from actual rig.
    if r.role=='swordsman':
        loc=V((-.39,-.50,.977*h));axis=V((-.22,-.36,.905))
        if action=='walk':
            loc.y+=.10*math.cos(phase);axis=Q((1,0,0),.10*math.cos(phase))@axis
        elif action=='ready':
            loc=V((-.37,-.22,1.365*h));axis=V((-.38,.30,.87))
        elif action=='attack':
            loc=loc.lerp(V((-.36,-.57,1.187*h)),recovery);axis=axis.lerp(V((-.25,-.962,-.10)),recovery)
        elif action=='hit':
            loc+=V((-.095,.155,-.13))*fall;axis=axis.lerp(V((-.34,.24,.84)),fall)
        r.grip('R',loc,rot_to(axis)@Q((0,0,1),.68))
        left=V((.38,-.38,.969*h))
        if action=='walk':left.y+=.07*math.sin(phase)
        if action=='ready':left+=V((-.057,-.135,.077))
        if action=='attack':left+=V((-.06,-.12,.10))*recovery
        if action=='hit':left+=V((.085,.13,-.12))*fall
        rr=Q((1,0,0),-.20)
        r.arm('L',left-rr@ir.GRIP_OFFSET,hand_rotation=rr)
    elif r.role=='sapper':
        loc=V((-.086,-.43,.983*h)); axis=V((.72,-.50,.47))
        if action=='walk':loc+=V((0,.075*math.cos(phase),.025*math.cos(phase*2)))
        if action=='ready':loc=V((-.26,-.317,1.117*h));axis=V((.45,.18,.92))
        if action=='attack':
            loc=loc.lerp(V((-.14,-.52,1.06*h)),recovery);axis=axis.lerp(V((.45,-.83,-.24)),recovery)
        if action=='hit':loc+=V((-.06,.13,-.10))*fall;axis=axis.lerp(V((.78,.15,.68)),fall)
        r.paired_grip('R',loc,rot_to(axis)@Q((0,0,1),-.48),.34)
    else:
        loc=V((.36,-.49,.878*h)); axis=V((.25,-.26,.936))
        if action=='walk':loc.y+=.085*math.cos(phase);axis=Q((0,1,0),.12*math.cos(phase))@axis
        if action=='ready':loc=V((.28,-.575,1.29*h));axis=V((.12,0,1))
        if action=='attack':loc=loc.lerp(V((.26,-.62,1.28*h)),recovery);axis=axis.lerp(V((.08,-.04,1)),recovery)
        if action=='hit':loc+=V((.065,.15,-.14))*fall;axis=axis.lerp(V((.31,.17,.89)),fall)
        rotation=rot_to(axis); bow=r.grip('L',loc,rotation)
        tip1=bow+rotation@V((0,.126,-.63)); tip2=bow+rotation@V((0,.126,.63))
        middle=(tip1+tip2)/2
        hand=V((-.25,-.419,1.008*h))
        if action=='ready':
            hand=V((-.162,-.267,1.372*h))
        if action=='attack':hand=hand.lerp(V((-.17,-.16,1.373*h)),recovery)
        if action=='hit':hand+=V((-.075,.18,-.10))*fall
        rr=Q((0,0,1),.14)
        actual=r.grip('R',hand,rr,prop=False)
        if action=='ready':
            middle=actual
        for j,pos in enumerate((tip1,middle,tip2)):r.string.data.splines[0].points[j].co=(*pos,1)
    r.apply()

def setup(role,samples=16):
    ir.new_scene(samples=samples,supersample=2)
    sc=bpy.context.scene
    sc.view_settings.view_transform='AgX'
    sc.view_settings.look='AgX - Medium High Contrast'
    sc.view_settings.exposure=-.23
    sc.world.node_tree.nodes.get('Background').inputs['Strength'].default_value=.32
    m=PROFILES[role];rest(m); pal=palette(role)
    rig=ArtistRig(role,m);build_body(rig,pal,m);outfit(rig,pal,m)
    if role=='swordsman':flat_blade(rig,pal)
    elif role=='archer':bowgear(rig,pal)
    else:workhammer(rig,pal)
    # Attach role profile as exact source metadata.
    rig.object['morphology']=json.dumps(m.__dict__,sort_keys=True)
    return rig

def camera(view):
    ir.SOLE_BIAS.update({'front':5,'side':6,'back':3})
    ir.scene_camera(view)
    bpy.data.objects['Key'].data.energy=425;bpy.data.objects['Key'].data.size=2.0
    bpy.data.objects['Fill'].data.energy=55;bpy.data.objects['Edge'].data.energy=85

def action_schedule():
    return [(act,c)for act in ACTIONS for c in range(1 if act=='hit' else 6)]

def mesh_bvh(objects):
    from mathutils.bvhtree import BVHTree
    dg=bpy.context.evaluated_depsgraph_get();verts=[];tris=[]
    for obj in objects:
        if obj.type!='MESH':continue
        obj=obj.evaluated_get(dg);me=obj.to_mesh();me.calc_loop_triangles()
        i=len(verts);verts.extend(obj.matrix_world@v.co for v in me.vertices)
        tris.extend(tuple(i+v for v in tri.vertices) for tri in me.loop_triangles)
        obj.to_mesh_clear()
    return BVHTree.FromPolygons(verts,tris,all_triangles=True),verts

def evaluated_pose_report(r,action,index):
    # Actual mesh triangle intersections and evaluated, not requested, bone transforms.
    from mathutils import Matrix
    dg=bpy.context.evaluated_depsgraph_get()
    obj=r.object.evaluated_get(dg)
    bones={n:obj.matrix_world@b.matrix for n,b in obj.pose.bones.items()}
    def local_delta(n):return bones[n]@r.bind[n].inverted()
    def hand_grip(n):return local_delta('hand.'+n)@ir.REST['prop.'+n][0]
    def prop_grip(n,offset=0):return local_delta('prop.'+n)@(ir.REST['prop.'+n][0]+V((0,0,offset)))
    grips=[]
    primary='L' if r.role=='archer' else 'R'
    handles=[o for o in r.prop_objects if o.type=='MESH' and any(t in o.name for t in ('Wrapped short sword grip','Fictional broad ash handle','Dark lower wrapped handle','Dark handle at hand contact'))]
    ht,hv=mesh_bvh(handles)
    hands=[(primary,0.)]+([('L',.34)] if r.role=='sapper' else [])
    for hand,offset in hands:
        handobjs=[o for o in r.owns if o.type=='MESH' and o.parent_bone=='hand.'+hand]
        bt,bv=mesh_bvh(handobjs)
        # Triangles of the decorative local grip and actual curled digit meshes.
        pairs=bt.overlap(ht)
        distances=[hit[3] for v in bv if (hit:=ht.find_nearest(v)) and hit[0] is not None]
        hg=hand_grip(hand);pg=prop_grip(primary,offset)
        grips.append(dict(hand=hand,primary=primary,offset=offset,actual_alignment_mm=(hg-pg).length*1000,triangle_overlaps=len(pairs),nearest_hand_vertex_mm=min(distances)*1000 if distances else None))
    soles={}
    for side in SIDE:
        _,vs=mesh_bvh([o for o in r.owns if o.type=='MESH' and o.parent_bone=='foot.'+side and o.name.startswith('Dark sole and heel')])
        soles[side]={'min_z_mm':min(v.z for v in vs)*1000,'bone_origin':list(bones['foot.'+side].translation)}
    out={'action':action,'frame':index,'bones':{n:[list(row)for row in m]for n,m in bones.items()},
         'mesh_grips':grips,'soles':soles,'pelvis':list(bones['pelvis'].translation),'head':list(bones['head'].translation)}
    if r.role=='archer':
        pts=[V(r.string.data.splines[0].points[i].co[:3])for i in range(3)]
        delta=local_delta('prop.L');anchor=ir.REST['prop.L'][0]
        tips=[delta@(anchor+V((0,.126,z)))for z in (-.63,.63)]
        out['bowstring']={'tip_alignment_mm':[1000*(x-y).length for x,y in zip((pts[0],pts[2]),tips)],
          'center_draw_mm':1000*(pts[1]-(pts[0]+pts[2])/2).length,
          'right_hand_center_mm':1000*(pts[1]-hand_grip('R')).length}
    return out

def bake_source(r,role,out):
    # Single aligned 25-frame editable timeline; armature and bowstring keys share
    # frame time. Action markers preserve exact per-row boundaries.
    sc=bpy.context.scene;ac=bpy.data.actions.new(r.object.name+' / Stage1 editable timeline')
    r.object.animation_data_create();r.object.animation_data.action=ac
    ac.use_fake_user=True
    sc.frame_start=1;sc.frame_end=25
    for i,(action,n) in enumerate(action_schedule(),1):
        pose(r,action,n)
        if n==0:sc.timeline_markers.new(action.upper(),frame=i)
        for b in r.object.pose.bones:
            for path in ('location','rotation_quaternion','scale'):
                b.keyframe_insert(path,frame=i,group=b.name)
        if role=='archer':
            for j in range(3):r.string.data.keyframe_insert(data_path=f'splines[0].points[{j}].co',frame=i)
    for action in bpy.data.actions:
        for fc in action.fcurves:
            for key in fc.keyframe_points:key.interpolation='LINEAR'
    sc.frame_set(1);camera('front')
    sc['stage1_only']='Idle1–6 / walk7–12 / ready13–18 / attack19–24 / hit25'
    sc['render_contract']='Original 384x288 render; canonical 192x144 alpha-correct downsample; fixed (64,121) pivot'
    out.parent.mkdir(parents=True,exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=str(out.resolve()),compress=True)

def run():
    parser=argparse.ArgumentParser()
    parser.add_argument('role',choices=PROFILES)
    parser.add_argument('--out',type=Path,required=True);parser.add_argument('--mode',choices=('idle','pilot','source'),default='idle')
    parser.add_argument('--samples',type=int,default=20)
    parser.add_argument('--skip-render',action='store_true',help='Evaluate all pose mesh contact/proof without rendering')
    a=parser.parse_args(sys.argv[sys.argv.index('--')+1:])
    r=setup(a.role,a.samples);out=a.out/a.role;out.mkdir(parents=True,exist_ok=True)
    if a.mode=='source': bake_source(r,a.role,out/f'{a.role}.blend');return
    sc=bpy.context.scene
    schedule=[('idle',0)] if a.mode=='idle' else action_schedule()
    proofs=[]
    for act,c in schedule:
        pose(r,act,c);proofs.append(evaluated_pose_report(r,act,c))
        if a.skip_render:continue
        for view in VIEWS:
            camera(view)
            stem=out/f'{view}-{act}-{c}'
            sc.render.filepath=str(stem)+'.png';bpy.ops.render.render(write_still=True)
            expo=sc.view_settings.exposure;sc.view_settings.exposure=0
            ir.render_mask(r,str(stem)+'_mask.png');sc.view_settings.exposure=expo
            if act=='idle' and c==0:
                for obj in r.prop_objects:obj.hide_render=True
                sc.render.filepath=str(stem)+'_body.png';bpy.ops.render.render(write_still=True)
                for obj in r.prop_objects:obj.hide_render=False
    (out/'pose-proof.json').write_text(json.dumps(proofs,indent=2)+'\n')
if __name__=='__main__':run()
