"""Original mercenary sprite costumes and detached, nonfunctional props for Blender."""
from __future__ import annotations
from math import cos, sin, pi, tau, radians
from random import Random
from mathutils import Vector, Quaternion

import ranged_costume as costume
import ranged_weapons as gear
import ranged_kit as kit
from infantry_materials import palette as anatomy_palette
from ranged_kit import bind_flexible_hem, sleeves, bow_pose, crossbow_pose
from ranged_mesh import MeshBatch, palette, elliptical

V=Vector
Q=Quaternion


def contract_stance(rig,action,col,bow,alternate):
    """Mercenary weight transfer before the shared hand-contact solver runs."""
    from infantry_rig import REST
    if action not in ('ready','attack','reload'):
        return
    amp=1. if action=='ready' else kit.RECOVERY[col] if action=='attack' else .51
    tilt=(.044 if bow else .029)*amp
    drop=(.031 if bow else .045)*amp
    if action=='reload' and not bow: drop+=.023*sin(pi*col/5)
    yy=(-.038 if bow else -.049)*amp
    xx=(.032 if alternate else -.019)*amp
    theta=amp*((-.63 if alternate else -.48) if bow else (-.34 if alternate else -.19))
    rig.anchor('pelvis',(xx,yy,.923-drop),Q((0,0,1),.27*theta))
    pivot=rig.delta('pelvis')@REST['spine'][0]
    rig.anchor('spine',pivot,Q((0,0,1),theta)@Q((1,0,0),tilt))
    pivot=rig.delta('spine')@REST['head'][0]
    rig.anchor('head',pivot,Q((0,0,1),(.026 if bow else -.021)*amp)@Q((1,0,0),.035*amp))
    for side,sgn in (('L',1),('R',-1)):
        ankle=REST['foot.'+side][0].copy()
        ankle.x+=sgn*(.030 if bow else .024)*amp
        ankle.y-=sgn*(.105 if bow else .086)*amp
        rig.leg(side,ankle)


kit.ranged_stance=contract_stance


def long_bow(m, sarven):
    q=MeshBatch('Tapered contract longbow' if sarven else 'Broad stave contract longbow',m)
    if sarven:
        shape=[(-.920,.186),(-.848,.151),(-.681,.092),(-.490,.037),(-.300,.003),
               (-.097,-.016),(0,-.026),(.116,-.019),(.284,.016),(.463,.074),
               (.639,.132),(.781,.16),(.950,.194)]
    else:
        shape=[(-.956,.201),(-.872,.161),(-.723,.109),(-.555,.059),(-.324,.011),
               (-.107,-.023),(0,-.031),(.120,-.023),(.321,.014),(.506,.065),
               (.686,.116),(.836,.162),(.991,.205)]
    coords=[(0,y,z) for z,y in shape]
    r=[.013,.019,.023,.028,.031,.034,.037,.035,.032,.028,.024,.019,.012]
    q.path(coords,r,'wood',.95,n=13)
    q.path([(0,y-.019,z) for z,y in shape[1:-1]],[.63*x for x in r[1:-1]],'bow_edge',.72,n=9)
    for i,s in ((0,1),(-1,-1)):
        p=V(coords[i]);q.path([p,p+V((0,-.017,s*.075))],[.014,.016],'bone',.76,n=9)
    q.path([(0,-.025,-.091),(0,-.007,-.056),(0,0,0),(0,-.007,.065),
            (0,-.025,.097)],[.032,.031,.028,.031,.030],'leather',.80,n=13)
    for k in range(5):
        z=-.065+k*.031;q.donut((0,0,z),(1,0,0),(0,1,0),.027,.006,'cord',14,6)
    return q.obj(),V(coords[0]),V(coords[-1])


def arbalest_prop(m,sarven):
    q=MeshBatch('Damasked contract arbalest' if sarven else 'Long ash arbalest, reinforced stock',m)
    l=.683 if sarven else .756; w=.385 if sarven else .433
    body=[(0,.028,-.418),(0,.020,-.347),(0,.001,-.215),(0,-.004,-.082),(0,0,0),
          (0,-.003,.153),(0,-.016,.335),(0,-.015,.515),(0,-.009,l)]
    q.path(body,[.060,.071,.069,.053,.047,.045,.043,.037,.028],
           'dark' if sarven else 'wood',.70,n=16)
    q.path([(0,-.02,-.400),(0,-.047,-.221),(0,-.049,-.037),(0,-.047,.235),(0,-.036,l-.061)],
           [.022,.026,.028,.021,.017],'steel' if sarven else 'bow_edge',.58,n=10)
    q.path([(0,.033,-.164),(0,.091,-.090),(0,.076,.005),(0,.041,.102)],.011,'dark',.77,n=9)
    for z in (.196,.368,.564):
        q.path([(-.039,-.018,z),(0,-.041,z+.007),(.04,-.018,z)],.011,
               'accent' if sarven else 'dark',.82,n=8)
    pz=l-(.147 if sarven else .132)
    for s in (-1,1):
        a=[(0,-.026,l-.033),(s*.103,-.033,l-.055),(s*.215,-.039,l-.074),
           (s*w*.83,-.041,pz+.012),(s*w,-.045,pz)]
        q.path(a,[.048,.041,.031,.021,.013],'steel',.68,n=14)
        q.path([(x,y-.020,z+.010) for x,y,z in a],[.026,.021,.016,.014,.009],
               'accent' if sarven else 'bone',.66,n=9)
        q.path([a[0],a[1],a[2]], [.030,.026,.013],'cord',.66,n=9)
    q.path([(-.092,-.002,l-.013),(-.086,.010,l+.068),(-.039,.011,l+.103),
            (.041,.011,l+.105),(.089,.007,l+.059),(.094,0,l-.013)],.018,'dark',.69,n=9)
    return q.obj(),V((-w,-.045,pz)),V((w,-.045,pz)),V((0,-.037,l-.053))


def headwear(m,sarven,heavy):
    q=MeshBatch('Travel hood and cap liner' if not heavy else 'Men-at-arms reinforced travelling cap',m)
    if heavy:
        levels=((1.681,.146,.151),(1.725,.140,.142),(1.774,.117,.126),
                (1.824,.092,.081),(1.853,.019,.037))
        hoop=[elliptical(z+(.045*(z-1.681)/.172 if sarven else 0),a,b,cy=.027,
                         cx=.012 if sarven else 0,n=36,waviness=.029) for z,a,b in levels]
        q.shell(hoop,'dark' if sarven else 'steel')
        q.path(hoop[0],.015,'accent' if sarven else 'dark',.77,n=9)
        rim=elliptical(1.687,.190 if sarven else .200,.175 if sarven else .207,
                       cy=.025,n=36,start=pi*.13,end=pi*1.93)
        rim=[(a,b,z-(.029 if sarven else .011)*cos(i*pi/36)) for i,(a,b,z) in enumerate(rim)]
        q.shell([rim,hoop[0][:len(rim)]],'steel')
        q.path(rim,.008,'accent' if sarven else 'steel',n=7)
        costume.chain_collar(q,.124,.132,.025)
        crest=[(0,-.113,1.722),(0,-.082,1.795),(0,-.016,1.869 if sarven else 1.853),
               (0,.078,1.803),(0,.141,1.751)]
        q.path(crest,.011,'accent' if sarven else 'steel',.82,n=8)
    else:
        profile=((1.435,.170,.166,.035,1.05),(1.517,.136,.136,.022,.95),
                 (1.632,.111,.114,.015,.77),(1.724,.121,.128,.02,.43),
                 (1.797,.114,.109,.036,.16),(1.848,.080,.076,.052,0.),
                 (1.871,.022,.022,.070,0.)) if sarven else (
                 (1.407,.184,.191,.035,1.03),(1.495,.159,.157,.029,.92),
                 (1.600,.113,.129,.024,.78),(1.699,.110,.127,.024,.42),
                 (1.764,.109,.118,.024,.1),(1.817,.067,.076,.043,0.),
                 (1.827,.014,.021,.053,0.))
        rings=[elliptical(z,x,y,cy=c,n=36,start=-pi/2+s,end=tau-pi/2-s,waviness=.034)
               for z,x,y,c,s in profile]
        q.shell(rings,'cloth' if sarven else 'leather')
        for end in (0,-1): q.path([ring[end] for ring in rings],.009,'hem',.73,n=9)
        q.path(rings[0],.011,'seam',.7,n=8)
        q.path([(-.089,-.072,1.537),(-.049,-.104,1.510),
                (.014,-.119,1.512),(.073,-.094,1.520)],.019,'cloth',.49,n=10)
    return q.obj()


def pack_cape(m,sarven):
    q=MeshBatch('Split oiled travelling mantle',m)
    start=-.39 if sarven else -.82; end=pi+(1.13 if sarven else .82)
    rings=[elliptical(z,a,b,cy=.032,n=37,start=start,end=end,waviness=.044)
           for z,a,b in ((1.015 if sarven else .942,.232,.202),(1.145,.231,.187),
                         (1.344,.231,.179),(1.466,.167,.149),(1.55,.101,.103))]
    cloth=[]
    for j,v in enumerate(rings):
        cloth.append([(x,y,z+(.088*cos(pi*(i/36.0-.1)) if sarven and j==0 else .014*sin(.4*i)))
                      for i,(x,y,z) in enumerate(v)])
    q.shell(cloth,'cloth'); q.path(cloth[0],.009,'leather',.75,n=9)
    for j in (0,-1): q.path([r[j] for r in cloth],.009,'hem',.72,n=8)
    p=V((-.126 if sarven else .132,.155,1.348))
    for i in range(5):
        z=i*.028;q.path([p+V((-.009,0,z)),p+V((.019,.008,z+.009))],.0047,'seam',n=7)
    q.ellipsoid((.119,-.134,1.445),(.026,.013,.029),'accent',13,8)
    return q.obj()


def contract_harness(m,sarven,heavy):
    q=MeshBatch('Contract coats and travel chest harness',m)
    if heavy:
        # Cover only torso. Both sleeves are independent bones, old front arms never copied.
        z0=1.151 if sarven else 1.108
        for i in range(3):
            z=z0+i*.082
            p=[(-.164,-.098,z-.017),(-.106,-.160,z),(.019,-.190,z+.016),
               (.163,-.138,z+.037),(.176,-.091,z+.052),(.177,-.106,z+.121),
               (.022,-.196,z+.095),(-.113,-.169,z+.079),(-.161,-.104,z+.061)]
            face='cloth' if i==0 else ('dark' if sarven and i==1 else 'leather')
            q.plate(p,face,.023)
            q.path(p[:5],.009,'accent' if sarven else 'steel',.64,n=8)
            for j in range(5):
                x=-.124+j*.058;q.ellipsoid((x,-.197+.21*abs(x),z+.068+.055*x),(.010,.009,.011),'steel',11,6)
    sign=1. if sarven else -1.
    lash=[(sign*.154,.130,1.414),(sign*.151,-.041,1.444),(sign*.108,-.136,1.38),
          (sign*.027,-.197,1.286),(-sign*.089,-.173,1.214),(-sign*.152,-.134,1.096),
          (-sign*.177,.018,1.085),(-sign*.131,.137,1.124),(.058,.179,1.281),
          (sign*.154,.130,1.414)]
    q.path(lash,.028,'leather',.48,n=11)
    q.path([(x,y-.006,z+.005) for x,y,z in lash[2:7]],.004,'seam',.73,n=7)
    # Small undecorated clasp shared by both contractor costumes, not a heraldic emblem.
    q.ellipsoid((sign*.087,-.176,1.347),(.022,.010,.025),'accent',12,7)
    return q.obj()


def contract_heavy_sleeves(rig,m,sarven):
    """Padded textile under the separate thick crossbowman's arm plates."""
    from infantry_rig import REST
    for side in ('R','L'):
        s=-1 if side=='R' else 1
        a,b,_=REST['upper_arm.'+side]
        lo=.37 if sarven else .31
        q=MeshBatch('Asymmetric contract wool arm layers '+side,m)
        q.path([a.lerp(b,t) for t in (lo,.46,.58,.69,.82,.96)],
               [.063,.074,.078,.072,.065,.056], 'cloth',.96,n=17)
        for j,t in enumerate((.51,.69,.87)):
            pt=a.lerp(b,t)+V((.064*s,-.021,.02))
            q.path([pt+V((-.009*s,-.032,.013)),pt+V((.010*s,.005,.007)),
                    pt+V((-.006*s,.043,-.014))],.0055,'hem' if j==2 else 'seam',n=8)
        rig.attach(q.obj(),'upper_arm.'+side)


def quilt_panels(m,sarven):
    q=MeshBatch('Quilt side panels below separate arbalester plates',m)
    for s in (-1,1):
        old=.019 if sarven and s<0 else -.041 if not sarven else -.025
        upper=[(s*.144,-.161,1.363),(s*.210,-.111,1.379),(s*.241,-.015,1.388),
               (s*.233,.074,1.377),(s*.185,.121,1.393)]
        mid=[(s*.144,-.162,1.252),(s*.218,-.113,1.256),(s*.249,-.014,1.262),
             (s*.236,.087,1.267),(s*.182,.142,1.278)]
        bottom=[(s*.137,-.165,1.108+old),(s*.218,-.118,1.104+old),(s*.241,-.024,1.113+old),
                (s*.230,.071,1.112+old),(s*.177,.136,1.134+old)]
        q.shell([bottom,mid,upper],'cloth')
        q.path(bottom,.008,'hem',.70,n=8)
        for j,t in enumerate((.21,.43,.65,.86)):
            k=[V(x).lerp(V(y),t)+V((.0011*s,0,(.009*j if sarven else 0))) for x,y in zip(bottom,upper)]
            q.path(k,.0044,'seam',.62,n=7)
    return q.obj()


def heavy_reload(cord,bolt,a,b,center,sarven):
    standard=crossbow_pose(cord,bolt,a,b,center,sarven)

    def pose(rig,action,col,variant):
        standard(rig,action,col,variant)
        if action!='reload' or col not in (2,3):
            return
        # The heavier art profile has a longer separation between hands. Use
        # one solve for the visual stock and the drawn cord, not two misaligned
        # wrist clamps. This repositioning happens only while reloading.
        nock=center.copy();nock.z-=(.171 if col==2 else .242)
        old=rig.world('prop.R').translation
        rot=rig.prop_delta('R').to_quaternion()
        rig.paired_grip('R',old+V((-.023,.041,.021)),rot,(0,-.025,nock.z+.028))
        gear.set_string(cord,a,nock,b,.0048)
    return pose


def contract_longbow_pose(cord,arrow,a,b,sarven):
    standard=bow_pose(cord,arrow,a,b,sarven)

    def pose(rig,action,col,variant):
        standard(rig,action,col,variant)
        if not sarven and action=='attack' and variant:
            # The tall bow is kept by the hand, not cropped to fit. Its
            # lower second release follows the elbow through recovery.
            old=rig.world('prop.L').translation
            rot=rig.prop_delta('L').to_quaternion()
            k=kit.RECOVERY[col]
            rig.grip('L',old+V((0,.010*k,-.065*k)),rot,pole=(.34,-.05,1.14))
    return pose


def ammunition_pack(m,sarven,heavy):
    q=MeshBatch('Portable contract-shot case' if heavy else 'Deep long-arrow quiver',m)
    if heavy:
        x=.137 if sarven else -.115
        q.ellipsoid((x,.179,1.171),(.098,.066,.174),'leather',21,15)
        q.ellipsoid((x-.023,.204,1.253),(.102,.088,.104),'wood',18,11)
        q.path([(x-.091,.232,1.294),(x-.030,.281,1.326),(x+.042,.265,1.316),
                (x+.087,.214,1.288)],.009,'hem',.70,n=8)
        q.path([(x-.008,.267,1.238),(x+.009,.278,1.329),(x+.016,.255,1.344)],
               .018,'leather',.43,n=9)
    else:
        x=-.205 if sarven else .208; basin=V((x*.4,.196,.935)); cap=V((x,.196,1.590))
        q.path([basin,basin.lerp(cap,.16),basin.lerp(cap,.67),cap],
               [.051,.063,.068,.077],'leather',.67,n=19)
        axis=(cap-basin).normalized(); side=V((0,1,0)); cross=axis.cross(side).normalized()
        for j,t in enumerate((.126,.48,.87,.998)):
            c=basin.lerp(cap,t); q.donut(c,cross,side,.059+j*.004,.009,
                                             'hem' if j%2 else 'wood',19,7)
        rng=Random(1682+int(sarven))
        for i in range(9):
            start=cap+cross*rng.uniform(-.05,.05)+side*rng.uniform(-.034,.034)
            end=start+axis*(.10+rng.uniform(.02,.115))
            q.path([start,end],.005,'wood',n=8)
            for k in range(3):
                w=side*cos(k*tau/3)+cross*sin(k*tau/3)
                q.plate([end-axis*.07,end-axis*.047+w*.019,end-axis*.012+w*.022,end],
                        'feather',.002,tuple(side))
    return q.obj()


def build(rig,faction,kind,style=0):
    sarven=faction=='sarven'; heavy=kind=='arbalester'
    m=palette(faction); spec=anatomy_palette(faction,style); m['boot']=spec['leather']
    spec['cloth']=m['cloth']; spec['trim']=m['hem']
    rig.body(spec,omit=('skirt','belt'))
    rig.attach(headwear(m,sarven,heavy),'head')
    rig.attach(costume.brigandine(m,sarven,False,style) if heavy else costume.archer_coat(m,sarven,style),'spine')
    rig.attach(contract_harness(m,sarven,heavy),'spine')
    if not heavy: rig.attach(pack_cape(m,sarven),'spine')
    rig.attach(ammunition_pack(m,sarven,heavy),'spine')
    bind_flexible_hem(rig,costume.coat_tails(m,sarven,heavy,style))
    if heavy:
        bind_flexible_hem(rig,costume.mail_fald(m,sarven,'crossbowman'))
        bind_flexible_hem(rig,costume.armored_surcoat(m,sarven,False))
    sleeves(rig,m,sarven,'crossbowman' if heavy else 'archer')
    if heavy:
        contract_heavy_sleeves(rig,m,sarven)
        rig.attach(quilt_panels(m,sarven),'spine')
    for bone,obj in costume.gaiters(m,sarven,'crossbowman' if heavy else 'archer',style):
        rig.attach(obj,bone)
    if heavy:
        body,a,b,nock=arbalest_prop(m,sarven); cord=gear.moving_string(m,'Crossbow string')
        bolt=gear.arrow(m,True); rig.attach_prop(body,'R');rig.attach_prop(cord,'R');rig.attach_prop(bolt,'L')
        rig.configure_weapon('crossbow','R',pose_hook=heavy_reload(cord,bolt,a,b,nock,sarven))
    else:
        body,a,b=long_bow(m,sarven);cord=gear.moving_string(m);arrow=gear.arrow(m)
        rig.attach_prop(body,'L');rig.attach_prop(cord,'L');rig.attach_prop(arrow,'R')
        rig.configure_weapon('bow','L',pose_hook=contract_longbow_pose(cord,arrow,a,b,sarven))
    rig.object['faction_art']=faction;rig.object['unit_art']=kind;rig.object['variant']=style
    rig.pose(); return rig
