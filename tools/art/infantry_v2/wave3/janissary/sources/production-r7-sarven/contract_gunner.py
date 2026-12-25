"""Original visual-only janissary, two regional contract kits on the common rig."""
from math import cos
from mathutils import Vector

import ranged_costume as costume
from infantry_materials import palette as anatomy_palette
from ranged_kit import bind_flexible_hem, sleeves
from ranged_mesh import MeshBatch, palette, material, elliptical
from wave2_ranged import gun_pose, load_stick

V=Vector


def felt_cap(m,sarven):
    q=MeshBatch('Tall unwaxed felt cap and attached flap',m)
    if sarven:
        cuts=[(1.662,.111,.119,.030,0),(1.705,.123,.134,.033,.007),
              (1.767,.108,.125,.050,.030),(1.841,.094,.095,.102,.059),
              (1.899,.060,.074,.151,.074),(1.924,.025,.032,.192,.098),
              (1.939,.006,.013,.211,.111)]
    else:
        cuts=[(1.658,.117,.121,.025,0),(1.700,.133,.142,.033,0),
              (1.760,.145,.129,.038,-.009),(1.885,.159,.126,.050,-.028),
              (1.968,.150,.107,.051,-.041),(1.992,.102,.068,.049,-.044),
              (2.007,.011,.014,.046,-.048)]
    rings=[elliptical(z,a,b,cy=y,cx=x,n=40,waviness=.037) for z,a,b,y,x in cuts]
    q.shell(rings,'felt')
    q.path(rings[1],.011,'leather',.76,n=9)
    q.path(rings[0],.010,'seam',.75,n=9)
    fold=[(x*1.036,y*1.04,z-.018+.036*(1-abs(x/.14))) for x,y,z in rings[1]]
    q.shell([rings[0],fold],'felt_seam'); q.path(fold,.006,'felt',.74,n=8)
    for s in (-1,1):
        q.path([(s*.127,-.044,1.719),(s*.122,-.035,1.792),
                (s*.118,-.027,1.879),(s*.092,-.018,1.949)],.0056,'felt_seam',.68,n=7)
    if sarven:
        q.path([(-.072,-.076,1.793),(-.041,-.059,1.863),(.013,.071,1.932),
                (.041,.165,1.970)],.011,'felt_seam',.58,n=9)
    else:
        q.path([(-.093,-.088,1.797),(-.102,-.060,1.876),(-.080,-.020,1.963)],
               .008,'felt_seam',.59,n=9)
    q.ellipsoid((.014,-.108,1.722),(.020,.009,.019),'accent',14,8)
    return q.obj()


def felt_tail(rig,m,sarven):
    q=MeshBatch('Stitched felt tail from cap to back harness',m)
    if sarven:
        curve=[(.074,.198,1.631,.039),(.062,.192,1.708,.058),
               (.055,.189,1.792,.062),(.065,.168,1.891,.065)]
    else:
        curve=[(-.071,.247,1.179,.045),(-.075,.231,1.311,.057),
               (-.064,.208,1.456,.067),(-.049,.192,1.606,.082),
               (-.041,.171,1.743,.089),(-.019,.151,1.917,.093)]
    bands=[]
    for x,y,z,w in curve:
        bands.append([(x+t*w,y+.020*(1-t*t),z+(.037*t if sarven else .026*t))
                      for t in (-1.,-.65,-.23,.19,.63,1.)])
    q.shell(bands,'felt');q.shell([[(x,y-.008,z) for x,y,z in reversed(b)] for b in bands],'felt')
    q.path(bands[0],.008,'felt_seam',.68,n=7)
    for i in (0,2,5):q.path([r[i] for r in bands],.006,'felt_seam',.68,n=7)
    obj=q.obj();weights={'spine':{},'head':{}}
    for vertex in obj.data.vertices:
        a=1. if sarven else max(0.,min(1.,(vertex.co.z-1.41)*2.95))
        if a>1e-5:weights['head'][vertex.index]=a
        if a<.99999:weights['spine'][vertex.index]=1-a
    rig.add_weighted_mesh(obj,weights)


def cloth_body(m,sarven):
    q=MeshBatch('Contract kaftan, folded cuffs and leather belt',m)
    levels=[(1.029,.174,.154),(1.122,.184,.169),(1.271,.202,.176),
            (1.384,.221,.161),(1.460,.159,.125),(1.507,.112,.109)]
    rings=[elliptical(z,x,y,.012,n=42,waviness=.038) for z,x,y in levels]
    q.shell(rings,'cloth');q.path(rings[-1],.014,'hem',.74,n=9)
    if sarven:
        front=[(-.171,-.088,1.391),(-.112,-.150,1.419),(.014,-.186,1.396),
               (.109,-.172,1.345),(.169,-.128,1.272),(.190,-.069,1.217)]
        # A separately lapped diagonal canvas band leaves the wool exposed;
        # the region-specific silhouette is the short cut and offset sash.
        q.path(front,[.031,.039,.040,.038,.035,.030],'sailcloth',.63,n=13)
        q.path([(x,y-.005,z+.021) for x,y,z in front],.006,'leather',.65,n=8)
        for j in range(4):
            x=-.076+j*.054
            q.ellipsoid((x,-.176,1.396-j*.034),(.012,.008,.010),'steel',10,6)
    else:
        for s in (-1,1):
            pts=[(s*.126,-.149,1.425),(s*.054,-.165,1.420),(s*.033,-.185,1.304),
                 (s*.039,-.181,1.191),(s*.104,-.151,1.209),(s*.151,-.122,1.346)]
            q.plate(pts,'hem',.013);q.path(pts+[pts[0]],.006,'leather',.7,n=7)
    for j in range(5):
        z=1.14+.048*j
        q.path([(-.081,-.162,z-.009),(-.015,-.192,z),(.071,-.173,z+.012)],
               .009,'seam' if not sarven else 'accent',.68,n=8)
        q.ellipsoid((-.024,-.199,z),(.011,.006,.011),'accent',11,6)
    return q.obj()


def split_coat(m,sarven):
    q=MeshBatch('Wide split travelling skirt',m)
    spans=((-1.125,.26),(.35,1.85),(1.93,3.05),(3.15,4.46),(4.72,5.12))
    for i,(l,r) in enumerate(spans):
        bottom=((.754 if i%2 else .815),.209,.176) if sarven else (
            (.518 if i in (0,3) else .618),.274,.205)
        rings=[elliptical(z,x,y,cy=.019,n=17,start=l,end=r,waviness=.049)
               for z,x,y in (bottom,(.86,.222 if sarven else .239,.179),
                             (.95,.198,.166),(1.062,.177,.154))]
        rings[0]=[(x,y,z+(.058*j/17 if sarven else .021*cos(.38*j)))
                  for j,(x,y,z) in enumerate(rings[0])]
        q.shell(rings,'cloth');q.path(rings[0],.012,'hem',.66,n=9)
        for side in (0,-1):q.path([r[side] for r in rings],.007,'seam',.70,n=8)
    belt=[elliptical(z,a,b,.016,n=40,waviness=.02) for z,a,b in ((1.025,.199,.165),(1.09,.191,.168))]
    q.shell(belt,'leather');q.path(belt[0],.007,'seam',n=8)
    # Belt purse is personal, not a coat of arms or new gameplay equipment.
    x=.186 if sarven else -.184
    q.ellipsoid((x,-.023,1.028),(.076,.059,.101),'leather',20,12)
    q.path([(x-.062,-.058,1.048),(x,-.083,1.025),(x+.061,-.059,1.045)],
           .011,'seam',.74,n=8)
    q.ellipsoid((x,-.093,1.030),(.017,.008,.019),'accent',12,7)
    return q.obj()


def short_wrap(m):
    q=MeshBatch('Sarven-supplied asymmetrical short wool wrap',m)
    levels=[ [(-.151,-.171,1.155),(-.218,-.134,1.171),(-.257,-.047,1.178),
              (-.254,.034,1.193),(-.234,.116,1.181),(-.184,.152,1.194)],
             [(-.155,-.174,1.062),(-.220,-.129,1.061),(-.262,-.042,1.056),
              (-.254,.043,1.076),(-.230,.121,1.070),(-.184,.157,1.092)],
             [(-.135,-.158,.861),(-.211,-.113,.847),(-.239,-.019,.852),
              (-.229,.058,.854),(-.205,.107,.872),(-.166,.146,.902)] ]
    q.shell(list(reversed(levels)),'cloth')
    q.path(levels[-1],.011,'hem',.68,n=8)
    q.path([s[0] for s in levels],.009,'sailcloth',.61,n=8)
    q.path([s[3] for s in levels],.0045,'seam',.70,n=7)
    return q.obj()


def shoulder_kit(m,sarven):
    q=MeshBatch('Field powder and sash pouches, cosmetic only',m)
    s=1 if sarven else -1
    rope=[(s*.122,.098,1.466),(s*.151,.004,1.482),(s*.141,-.084,1.449),
          (s*.089,-.153,1.321),(-s*.06,-.177,1.185),(-s*.146,-.098,1.087),
          (-s*.181,.078,1.1),(-s*.119,.171,1.191),(s*.034,.196,1.319),(s*.122,.098,1.466)]
    q.path(rope,.028,'leather',.47,n=12)
    q.path([(x,y-.006,z+.008) for x,y,z in rope[2:6]],.006,'seam',.62,n=8)
    p=V((.207,.155,.999) if sarven else (.102,.199,1.245))
    q.ellipsoid(p,(.131,.090,.111) if sarven else (.107,.086,.155),
                'leather' if sarven else 'sailcloth',20,12)
    q.path([p+V((-.086,.041,.058)),p+V((0,.077,.101)),p+V((.077,.047,.052))],
           .011,'seam' if sarven else 'leather',.72,n=8)
    if sarven:
        q.path([(.06,.157,1.278),(.166,.161,1.18),(.21,.129,1.081),(.27,.1,.965)],
               .024,'sailcloth',.52,n=10)
    for j in range(4):
        x,y,z=rope[2+j];q.ellipsoid((x-s*.050,y-.011,z-.037),(.020,.018,.045),
                                   'wood',13,7)
    return q.obj()


def stock_prop(m,sarven):
    # Low-poly fictional decoration. The mesh is completely nonfunctional and
    # contains no working mechanism or internal structure.
    q=MeshBatch('Decorated long contract gun',m)
    end=1.023 if sarven else .978
    stripe=[(0,.083,-.453),(0,.059,-.379),(0,.043,-.269),(0,.019,-.13),
            (0,.005,-.05),(0,.021,.132),(0,.023,.311),(0,.022,.560),(0,.025,end-.033)]
    q.path(stripe,[.072,.074,.063,.049,.039,.034,.030,.028,.024],
           'wood' if sarven else 'leather',.78,n=16)
    q.path([(0,-.042,-.041),(0,-.042,.126),(0,-.041,.388),
            (0,-.040,end-.093),(0,-.041,end)],[.026,.026,.023,.020,.033],
           'dark' if sarven else 'steel',1.03,n=14)
    q.donut((0,-.041,end+.003),(1,0,0),(0,1,0),.033,.0079,'steel',15,7)
    q.ellipsoid((0,-.041,end-.003),(.021,.021,.005),'dark',13,7)
    q.path([(-.014,-.018,-.423),(-.024,-.005,-.248),(-.021,-.008,-.165),
            (-.017,-.008,.22),(-.007,.001,.606)],.013,'accent',.62,n=9)
    for j,z in enumerate((.168,.427,.572,end-.106)):
        q.donut((0,-.013,z),(1,0,0),(0,1,0),.029,.0047,
                'accent' if sarven or j%2 else 'bone',13,6)
    return q.obj()


def contract_short_sleeves(rig,m):
    from infantry_rig import REST
    for side in ('R','L'):
        a,b,_=REST['forearm.'+side]
        q=MeshBatch('Padded cuff under rolled contract forearm '+side,m)
        q.path([a.lerp(b,t) for t in (.12,.26,.43,.57)],
               [.059,.071,.066,.049],'cloth',.91,n=16)
        q.path([a.lerp(b,t) for t in (.46,.53,.595)],[.061,.061,.047],'hem',.96,n=13)
        s=-1 if side=='R' else 1
        p=a.lerp(b,.32)+V((s*.056,-.018,.024))
        q.path([p+V((s*.007,-.022,.016)),p+V((s*.003,.008,.011)),
                p+V((0,.031,-.009))],.0058,'sailcloth',.58,n=7)
        rig.attach(q.obj(),'forearm.'+side)



def rear_keeper(rig,m):
    """Visual-only leather carry tab linking the existing rear sash and prop.

    The sampled climb geometry is fitted in spine bind space, so the body's
    fixed lengths and the existing prop animation need not be moved.  This
    item is visible only on the two hands-free ladder views.
    """
    def geometry():
        p=MeshBatch('Climb-only leather keeper',m)
        carry=rig.delta('spine')
        cloth_back=carry.inverted()
        delta=rig.prop_delta('R')
        grip=rig.neutral_grip('R')
        def stock(x,y,z):
            return cloth_back@(delta@(grip+V((x,y,z))))
        # Ends are stitched into the original diagonal shoulder_kit path
        # (rear lower and upper sash junctions, not new floating points).
        points=[V((-.119,.171,1.191)),
                stock(-.047,.010,.119),stock(-.031,.045,.136),
                stock(-.004,.052,.140),stock(.027,.045,.145),
                stock(.043,.008,.155),V((.034,.196,1.319))]
        p.path(points,.020,'leather',.24,n=12,ref=(0,0,1))
        for sign in (-1,1):
            trim=[q+V((0,.002,sign*.014)) for q in points]
            p.path(trim,.0028,'seam',.9,n=7,ref=(0,0,1))
        return p
    initial=geometry()
    obj=rig.attach(initial.obj(),'spine')
    obj.hide_render=True;obj.hide_viewport=True
    def update(action):
        shown=action=='climb'
        if shown:
            data=geometry()
            assert len(obj.data.vertices)==len(data.verts)
            for vertex,position in zip(obj.data.vertices,data.verts):
                vertex.co=position
            obj.data.update()
        obj.hide_render=not shown;obj.hide_viewport=not shown
    return update

def build(rig,faction,kind,style=0):
    sarven=faction=='sarven';m=palette(faction); base=anatomy_palette(faction,style)
    m['felt']=material('Contract unbleached ivory felt','8f8064','e5dcc5',112,.16,.89)
    m['felt_seam']=material('Seams on undyed contract felt','6f6753','b6a88d',118,.09,.92)
    m['sailcloth']=material('Guild canvas and light saddle straps','6a5a3e','c3af84',132,.12,.86)
    m['boot']=base['leather'];base['cloth']=m['cloth'];base['trim']=m['hem']
    rig.body(base,omit=('skirt','belt'))
    rig.attach(felt_cap(m,sarven),'head')
    felt_tail(rig,m,sarven)
    rig.attach(cloth_body(m,sarven),'spine');rig.attach(shoulder_kit(m,sarven),'spine')
    bind_flexible_hem(rig,split_coat(m,sarven))
    if sarven:bind_flexible_hem(rig,short_wrap(m))
    sleeves(rig,m,sarven,'archer')
    if sarven:contract_short_sleeves(rig,m)
    for bone,obj in costume.gaiters(m,sarven,'archer',style):rig.attach(obj,bone)
    stick=load_stick(m);rig.attach_prop(stock_prop(m,sarven),'R');rig.attach_prop(stick,'L')
    pose=gun_pose(stick,sarven)
    if sarven:
        update_keeper=rear_keeper(rig,m)
        original_pose=pose
        def pose(rig,action,col,variant):
            original_pose(rig,action,col,variant)
            update_keeper(action)
    rig.configure_weapon('arquebus','R',pose_hook=pose)
    rig.object['faction_art']=faction;rig.object['unit_art']=kind
    rig.pose();return rig
