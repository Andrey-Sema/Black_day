"""Canonical visual distinction through construction, not a team-color swap."""
from __future__ import annotations
from math import sin, cos, pi, tau
from random import Random
from ranged_mesh import MeshBatch, elliptical


def _trim(mesh, ring, key="hem", radius=.008):
    mesh.path(ring, radius, key, n=7)


def hooded_head(mats, sarven, variation=0):
    q = MeshBatch("Archer cowl and sewn hems", mats)
    # Open front. Its vertical and angular cut make room for the visible face and neck.
    if sarven:
        sections = ((1.49,.121,.138,.013,.71), (1.568,.118,.129,.013,.80),
                    (1.641,.102,.115,.026,.86), (1.73,.105,.113,.026,.64),
                    (1.798,.098,.103,.024,.20), (1.846,.052,.081,.039,0),
                    (1.853,.013,.043,.051,0))
    else:
        sections = ((1.443,.159,.176,.023,.81), (1.53,.132,.142,.012,.78),
                    (1.62,.113,.119,.009,.71), (1.713,.106,.119,.016,.64),
                    (1.783,.092,.102,.025,.20), (1.813,.053,.069,.028,0),
                    (1.817,.008,.018,.034,0))
    n = 32
    rings = [elliptical(z, rx, ry, cy=cy, n=n, waviness=.033,
             start=-pi/2+op, end=3*pi/2-op) for z,rx,ry,cy,op in sections]
    q.shell(rings, "cloth")
    for j in (0, -1):
        _trim(q, [r[j] for r in rings[:5]], "hem" if sarven else "seam", .009)
    _trim(q, rings[0], "hem", .007)
    if sarven:
        # Coif visible through the opening, and a tied cloth drop against the rear shoulder.
        q.path([(0,.108,1.70),(-.022,.151,1.62),(-.057,.183,1.51),(-.112,.153,1.44)],
               [.023,.043,.039,.014], "cloth", .42)
        q.path([(-.094,-.071,1.561),(-.059,-.103,1.552),(.005,-.119,1.536),
                (.070,-.104,1.522),(.119,-.038,1.523)], .035, "cloth", .53)
        q.path([(-.097,-.074,1.548),(-.036,-.116,1.537),(.025,-.121,1.521),
                (.113,-.066,1.518)], .006, "hem", .58)
        q.path([(0,.104,1.812),(.026,.137,1.766),(.049,.16,1.68),
                (.042,.165,1.61)], .007, "hem", .63)
        # Closed, rolled coif peak and an asymmetric wrapped shoulder drop.
        q.path([(.031,.098,1.835),(.051,.101,1.856),(.076,.08,1.862),
                (.058,.064,1.874),(.003,.053,1.868)],
               [.027,.028,.024,.019,.013],"cloth",.56,n=12)
        flaps=[[(.038,.1,1.52),(.085,.072,1.536),(.105,.020,1.525)],
               [(.096,.155,1.437),(.166,.114,1.433),(.183,.071,1.431)],
               [(.14,.163,1.363),(.208,.132,1.351),(.218,.088,1.385)]]
        q.shell(list(reversed(flaps)), "cloth")
        q.path(flaps[-1],.012,"hem",.74,n=8)
    else:
        q.path([(.014,.112,1.735),(.013,.148,1.65),(.033,.177,1.552),(.063,.188,1.474)],
               [.014,.027,.032,.015], "cloth", .64)
    return q.obj()


def helmet(mats, sarven, pavise=False, variation=0):
    q = MeshBatch("Brim, crown steel, cheek fittings", mats)
    # Enough rim depth to read on the rear view; no full face visor.
    if sarven:
        levels = [(1.667,.118,.139,.013), (1.696,.12,.141,.021),
                  (1.745,.114,.128,.026), (1.819,.078,.089,.028),
                  ((1.870 if pavise else 1.886),.032,.042,.027),
                  ((1.876 if pavise else 1.912),.006,.009,.029)]
        rings = [elliptical(z, rx, ry, cy=cy, n=40, waviness=.013)
                 for z, rx, ry, cy in levels]
        q.shell(rings, "steel")
        _trim(q, rings[0], "dark", .012)
        for side in (-1,1):
            q.plate([(side*.107,-.043,1.692),(side*.116,.035,1.692),
                     (side*.09,.047,1.588),(side*.077,-.018,1.598)],
                    "dark", .017, (-side,0,0))
            q.path([(side*.101,-.051,1.684),(side*.1,-.024,1.625),
                    (side*.089,-.002,1.59)], .007, "accent")
        q.plate([(-.016,-.127,1.724),(.017,-.13,1.725),(.013,-.135,1.631),
                 (-.013,-.137,1.629)], "steel", .014)
        _trim(q, ellipse_arc(1.671,.12,.142,.022,.24, pi-.24), "accent", .009)
    else:
        flare=0. if pavise else .038
        levels = [(1.665,.154+flare,.173+flare*.32,.013), (1.689,.158+flare,.172+flare*.36,.012),
                  (1.723,.124,.141,.012), (1.745,.105,.111,.016),
                  (1.802,.081,.081,.020), (1.822,.03,.032,.022),
                  (1.825,.005,.007,.022)]
        rings = [elliptical(z, rx, ry, cy=cy, n=44, waviness=.018)
                 for z, rx, ry, cy in levels]
        q.shell(rings, "steel")
        _trim(q, rings[0], "dark", .011)
        q.path([(0,-.097,1.747),(0,-.086,1.79),(0,-.059,1.817),
                (0,.021,1.833),(0,.09,1.81),(0,.134,1.75)], .008, "steel")
        for a in [0., pi*.28, pi*.54, pi*.8, pi, pi*1.23, pi*1.93]:
            q.ellipsoid((.135*cos(a),.014+.152*sin(a),1.71),(.012,.011,.008), "dark", n=8, levels=5)
    # Coif skirt at the open neck. Individual riveted ring glints sit above dark backing.
    if pavise or sarven:
        chain_collar(q, .114 if sarven else .121, .144, .015)
    else:
        for s in (-1.,1.):
            q.path([(s*.106,.05,1.675),(s*.093,-.012,1.601),(s*.075,-.04,1.566)],
                   .013, "leather", .48, 8)
    return q.obj()


def ellipse_arc(z, rx, ry, cy, start, end, n=30):
    return elliptical(z,rx,ry,cy,n=n,start=start,end=end)


def chain_collar(q, rx, ry, cy):
    r1 = ellipse_arc(1.672,rx,ry,cy,-.34,pi+.34)
    r2 = ellipse_arc(1.551,rx*.96,ry*.98,cy,-.29,pi+.29)
    q.shell([r2,r1], "dark")
    for ny in range(7):
        for i in range(27):
            a = -.28 + (pi+.56)*(i+(ny%2)*.5)/27.
            z = 1.56 + .016*ny - .01*abs(cos(a))
            q.donut((rx*cos(a),cy+ry*sin(a),z), (-sin(a),cos(a),.16*(-1)**i),
                    (0,0,.98), .0103,.0024,"mail", 7, 4)


def archer_coat(mats, sarven, variation=0):
    q = MeshBatch("Archer quilted shooting jacket and calf-length panels", mats)
    # Never draw limbs on these torso pieces. The near seam half-overlaps the undershirt.
    if sarven:
        sections = ((1.04,.167,.153), (1.123,.171,.167), (1.29,.213,.164),
                    (1.402,.204,.145), (1.46,.146,.113))
    else:
        sections = ((1.032,.159,.152), (1.116,.174,.168), (1.263,.199,.171),
                    (1.405,.214,.156), (1.467,.147,.13))
    rings = [elliptical(z,rx,ry,cy=.014,n=40,waviness=.021) for z,rx,ry in sections]
    shell = []
    for j,r in enumerate(rings):
        shell.append([(x,y,z+(.018*cos(2*pi*i/40) if sarven and j==0 else 0))
                      for i,(x,y,z) in enumerate(r)])
    q.shell(shell, "cloth")
    # Riveted leather protection is deliberately sparse on the flexible shooting side.
    if sarven:
        wrap = [(-.18,-.055,1.407),(-.12,-.153,1.403),(.15,-.172,1.275),
                (.195,-.087,1.218),(.142,-.156,1.192),(-.169,-.147,1.337)]
        q.plate(wrap, "leather", .014)
        _trim(q,wrap+[wrap[0]], "accent", .008)
        for h in range(5):
            p = (-.113+.057*h,-.17+.006*h,1.365-.029*h)
            q.ellipsoid(p,(.008,.007,.008),"accent",9,6)
    else:
        panels = [(-.118,-.128,1.405),(-.04,-.157,1.408),
                  (-.028,-.166,1.088),(-.11,-.145,1.115)]
        q.plate(panels, "leather", .012)
        _trim(q,panels+[panels[0]],"seam",.006)
        p = [(-x,y,z+.004) for x,y,z in panels]
        q.plate(list(reversed(p)), "leather", .012)
        _trim(q,p+[p[0]],"seam",.006)
        for side in (-1,1):
            q.path([(side*.117,-.137,1.401),(side*.169,-.105,1.318),
                    (side*.148,-.097,1.103)],.009,"seam")
    _trim(q, shell[0], "hem",.009)
    for s in (-1,1):
        for h in range(7):
            a = -.105+.031*h
            x = a + s*.052
            y = .157 - .13*abs(x)
            q.path([(x,y,1.077),(x+.006*s,y+.018,1.24),
                    (x+.038*s,y-.006,1.397)], .0019, "seam", .75, 5)
    return q.obj()


def brigandine(mats, sarven, shield=False, variation=0):
    q = MeshBatch("Field brigandine, rivets and seams", mats)
    sections = ((1.016,.17,.158),(1.106,.188,.171),(1.242,.205,.182),
                (1.365,.218,.176),(1.426,.213,.151),(1.467,.146,.121))
    rings = [elliptical(z, rx, ry, cy=.012,n=40,waviness=.026) for z,rx,ry in sections]
    q.shell(rings, "cloth")
    # Plated over cloth straps, with manufacturable large divisions visible at 0.49.
    if sarven:
        for i, (z0,z1) in enumerate([(1.04,1.115),(1.127,1.206),(1.216,1.294),(1.304,1.385)]):
            x = (-.17 + i*.011)
            pts = [(x,-.054,z0+.018),(x*.67,-.165,z0),(.125,-.148,z0+.006),
                   (.167,-.081,z0+.025),(.172,-.071,z1),
                   (.122,-.156,z1-.005),(x*.65,-.173,z1),(x,-.057,z1)]
            q.plate(pts,"leather" if i%2 else "dark", .022)
            _trim(q,pts[:4],"accent",.006)
            for j in range(5):
                xx = -.121 + j*.059
                q.ellipsoid((xx,-.178+.13*abs(xx),z1-.024),(.009,.007,.008),
                            "accent",9,6)
    else:
        for j in range(3):
            z = 1.043+j*.108
            for side in (-1,1):
                p = [(side*.017,-.184,z),(side*.095,-.171,z-.003),
                     (side*.177,-.094,z+.026),(side*.176,-.089,z+.09),
                     (side*.09,-.181,z+.101),(side*.015,-.188,z+.099)]
                q.plate(p if side==1 else list(reversed(p)),
                        "dark" if shield else "leather", .025)
                _trim(q,p[:3],"seam",.005)
                for a,b in ((.036,-.187),(.093,-.174),(.141,-.138)):
                    q.ellipsoid((side*a,b,z+.08),(.009,.007,.009),"steel",9,6)
    # Back support and a real crossing of harnesses. No floating decorative patches.
    if sarven:
        q.path([(-.159,.102,1.414),(-.086,.185,1.337),(.027,.189,1.246),
                (.143,.137,1.127)], .034, "leather", .43, ref=(1,0,1))
        q.path([(-.168,.116,1.412),(-.086,.205,1.333),(.027,.206,1.241),
                (.148,.144,1.127)], .005,"accent")
    else:
        for s in (-1,1):
            q.path([(s*.13,-.07,1.463),(s*.133,.031,1.472),(s*.13,.119,1.445),
                    (s*.139,.167,1.39),(s*.146,.171,1.224),(s*.131,.142,1.112)],
                   .029, "leather", .47, ref=(1,0,0))
    _trim(q,rings[0], "hem", .009)
    return q.obj()


def coat_tails(mats, sarven, shield=False, variation=0):
    q = MeshBatch("Overlapping coat panels from waist to thigh", mats)
    stripes = ((-.92,.84),(.90,1.76),(1.81,2.78),(2.85,4.61),(4.82,5.42))
    if sarven:
        stripes=((-1.06,.71),(.77,1.70),(1.80,2.81),(2.89,4.57),(4.69,5.32))
    for i,(a,b) in enumerate(stripes):
        # A short rounded Erenwald hem vs longer split, diagonally cut Sarven overlap.
        bottom = (.769 if i%2 else .742) if not sarven else (.771 if i%3==0 else .715)
        n=15
        mid=(a+b)*.5
        tops=ellipse_arc(1.036,.174,.160,.017,a,b,n)
        hips=ellipse_arc(.94,.193,.161,.018,a-.03,b+.03,n)
        hem=ellipse_arc(bottom,.204,.166,.021,a-.078,b+.071,n)
        hem=[(x,y,z+(.060*k/n if sarven and i%2 else .027*((k-n/2)/(n/2))**2)
              +.013*cos(8*(k/n+mid)),) for k,(x,y,z) in enumerate(hem)]
        q.shell([hem,hips,tops],"cloth")
        _trim(q,hem,"hem",.008)
        for k in (0,-1):
            _trim(q,[hem[k],hips[k],tops[k]],"seam",.006)
    belt0=ellipse_arc(1.022,.194,.162,.015,0,tau,42)
    belt1=ellipse_arc(1.066,.186,.163,.015,0,tau,42)
    q.shell([belt0,belt1],"leather")
    _trim(q,belt0,"seam",.003)
    x = -.067 if sarven else 0.
    buckle = [(x-.028,-.163,1.028),(x+.027,-.163,1.028),
              (x+.027,-.165,1.061),(x-.028,-.165,1.061),(x-.028,-.163,1.028)]
    _trim(q,buckle,"accent",.008)
    q.path([(x-.02,-.17,1.046),(x+.021,-.171,1.046)],.006,"steel")
    for side in (-1,1):
        if variation and side==1:
            continue
        c=(side*(.174 if side==1 else .16),-.05,1.001)
        q.ellipsoid(c,(.054,.042,.063),"leather")
        q.path([(c[0]-.038,c[1]-.033,1.011),(c[0],c[1]-.049,.997),
                (c[0]+.037,c[1]-.033,1.012)], .006,"seam")
    return q.obj()




def crossbow_mantle(mats,sarven):
    """Two traditions of wearing the same military role, visible undyed."""
    q=MeshBatch("Eastern stepped shoulder wrap" if sarven else "Broad pale-faced watch mantle",mats)
    n=44
    if sarven:
        # Close scarf on the right gives way to stacked scales on the left.
        arc=[-.81+(pi+1.62)*k/n for k in range(n+1)]
        top=[(.111*cos(a),.011+.105*sin(a),1.528+.012*cos(a)) for a in arc]
        mid=[(.178*cos(a),.021+.145*sin(a),1.449+.034*cos(a)) for a in arc]
        hem=[(.209*cos(a),.023+.161*sin(a),1.405+.058*cos(a)) for a in arc]
        q.shell([hem,mid,top],"dark")
        q.path(hem,.010,"accent",.73,n=8)
        for j in range(3):
            p=[(.193*cos(a),.019+.152*sin(a),1.466-.026*j+.057*cos(a))
               for a in arc if cos(a)<.28]
            q.path(p,.014,"accent" if j==0 else "dark",.69,n=8)
        # Small standing corner on the left shoulder, not big spherical armor.
        q.plate([(.156,-.108,1.377),(.211,-.068,1.397),(.235,-.031,1.417),
                 (.195,-.073,1.481),(.143,-.114,1.468)],"dark",.014)
        q.path([(.154,-.109,1.378),(.211,-.075,1.400),(.234,-.038,1.420)],.010,"accent")
    else:
        # Broad woven travel mantle follows the upper back down to the blade.
        # Stepped slots keep the shoulder and free elbows real.
        arc=[-.91+(pi+1.81)*k/n for k in range(n+1)]
        top=[(.106*cos(a),.008+.105*sin(a),1.537) for a in arc]
        mid=[(.219*cos(a),.012+.156*sin(a),1.461+.013*cos(6*a)) for a in arc]
        hem=[(.267*cos(a),.023+.178*sin(a),1.337-.103*max(0,sin(a))+
              .016*cos(7*a)) for a in arc]
        q.shell([hem,mid,top],"cloth")
        q.path(hem,.018,"hem",.69,n=9)
        center=[(.252*cos(a),.017+.171*sin(a),z+.023) for a,(_,_,z) in zip(arc,hem)]
        q.path(center,.005,"seam",.74,n=7)
        for j in (0,-1):
            q.path([hem[j],mid[j],top[j]],.0128,"hem",.79,n=8)
        # Short front ties are genuine dyed wool, not a mask on metal.
        for side in (-1,1):
            panel=[(side*.066,-.106,1.511),(side*.107,-.128,1.499),
                   (side*.136,-.154,1.405),(side*.132,-.173,1.342),
                   (side*.092,-.182,1.367),(side*.076,-.163,1.456)]
            q.plate(panel if side>0 else list(reversed(panel)),"cloth",.015)
            q.path(panel[2:5],.006,"hem",.72,n=8)
    return q.obj()

def armored_surcoat(mats,sarven,pavise=False):
    q=MeshBatch("Two overlapping side vents in heavy dyed wool",mats)
    for side in (-1,1):
        # Ends beside the hip and follows the near thigh in a stride. It is a
        # visible cloth side slit over the coat, not paint on the armor.
        xb=.142 if side==1 else .155
        z=.756 if pavise else .795
        panels=[
            [(side*xb,-.118,1.092),(side*.172,-.035,1.093),(side*.187,.067,1.083),
             (side*.163,.118,1.092)],
            [(side*.204,-.131,.932),(side*.216,-.034,.918),(side*.222,.069,.924),
             (side*.194,.136,.945)],
            [(side*.199,-.122,z+.018),(side*.227,-.033,z),(side*.225,.066,z+.019),
             (side*.218,.141,z+.051 if sarven else z+.008)]
        ]
        q.shell(list(reversed(panels)),"cloth")
        q.path(panels[-1],.0075,"hem",.89,n=8)
        for j in (0,-1):
            q.path([r[j] for r in panels],.0054,"seam",.82,n=8)
    return q.obj()

def mail_fald(mats,sarven,role):
    q=MeshBatch("Flexible mail hem beneath segmented plates",mats)
    z0=.836 if role=="pavise" else .895
    z1=.993
    start,end=(-1.06,3.78) if sarven else (-1.23,4.38)
    rings=[ellipse_arc(z,.179,.159,.014,start,end,37)
           for z in (z0,z0+.043,z1)]
    q.shell(rings,"dark")
    for k in range(round((z1-z0)/.018)):
        z=z0+.013+.018*k
        for i in range(32):
            a=start+(end-start)*(i+.5*(k%2)+.5)/32
            q.donut((.182*cos(a),.014+.164*sin(a),z),
                    (-sin(a),cos(a),.16*(-1)**i),(0,0,.98),
                    .0114,.0026,"mail",8,4)
    return q.obj()


def quiver(mats, sarven, bolts=False, variation=0):
    q = MeshBatch("Covered bolt case" if bolts else "Quiver with fletched arrows", mats)
    rng=Random(704+int(sarven)*100+int(bolts)*10+variation)
    if sarven:
        bottom=(.191,.168,.966 if bolts else 1.019)
        mouth=(.235,.141,1.313 if bolts else 1.573)
    else:
        bottom=(-.102,.183,1.019)
        mouth=(.202,.182,1.454 if bolts else 1.606)
    from mathutils import Vector
    b,t=Vector(bottom),Vector(mouth)
    z=(t-b).normalized()
    x=Vector((1,0,0)); x=(x-z*x.dot(z)).normalized()
    y=z.cross(x)
    ring0=[b + .058*x*cos(tau*i/28)+.045*y*sin(tau*i/28) for i in range(29)]
    ring1=[t + .065*x*cos(tau*i/28)+.049*y*sin(tau*i/28) for i in range(29)]
    lip=[v-.028*z for v in ring1]
    q.shell([ring0,[v+.042*z for v in ring0],lip,ring1],"leather")
    q.path(ring1,.007,"accent" if sarven else "seam",n=7)
    q.path(lip,.006,"dark",n=7)
    q.path(ring0,.006,"seam",n=7)
    q.plate(ring1[:-1],"dark",.012,tuple(-z))
    for j in range(4 if bolts else 7):
        head=t + x*rng.uniform(-.037,.04)+y*rng.uniform(-.027,.025)
        tail=head + z*rng.uniform(.116,.161)
        q.path([head,tail],.0048,"wood",n=7)
        for k in (0,1,2):
            w=x*cos(tau*k/3)+y*sin(tau*k/3)
            q.plate([tail,tail-z*.066,tail-z*.045+w*.018,tail-z*.014+w*.015],
                    "feather",.0018,tuple(y))
    if sarven and bolts:
        q.path([b+.005*z,t-.013*z], [.062,.066], "leather", .51, 14)
        _trim(q, [t+.033*y-.026*z,t+.043*y+.008*z,t+.005*y+.032*z], "accent", .007)
    if not bolts:
        # This pouch is physically strapped against the lower quiver. It keeps
        # whole rear views from becoming an oversized team-color field.
        c=b+z*.192
        q.ellipsoid((c.x-.117,c.y+.005,c.z+.027),(.067,.044,.091),"leather")
        q.path([(c.x-.174,c.y+.041,c.z+.061),(c.x-.12,c.y+.052,c.z+.05),
                (c.x-.062,c.y+.039,c.z+.065)],.007,"seam",.74,n=7)
    # Anatomical shoulder belt wraps, as opposed to a flat floating diagonal.
    s=1 if sarven else -1
    q.path([(s*.155,.028,1.477),(s*.139,-.084,1.454),(s*.099,-.154,1.39),
            (s*.02,-.176,1.284),(-s*.084,-.151,1.151),(-s*.143,-.075,1.076),
            (-s*.168,.059,1.087),(-s*.129,.151,1.135),(b.x,b.y,b.z+.083)],
           .027, "leather", .39, ref=(1,0,0))
    return q.obj()


def mantle(mats,sarven,variation=0):
    q=MeshBatch("Asymmetric archers' shoulder cowl" if sarven else "Folded hunter's pelerine",mats)
    # Shoulder cape is a cloth surface, not a second pair of upper arms.
    angles=[-pi/2+.38 + (tau-.76)*i/42 for i in range(43)]
    if sarven:
        top=[(.108*cos(a),.015+.109*sin(a),1.515) for a in angles]
        middle=[(.154*cos(a),.013+.128*sin(a),1.472+.022*cos(a)) for a in angles]
        hem=[(.188*cos(a),.019+.149*sin(a),1.413+.034*cos(a)+.011*cos(5*a))
             for a in angles]
    else:
        top=[(.11*cos(a),.012+.104*sin(a),1.532) for a in angles]
        middle=[(.166*cos(a),.022+.137*sin(a),1.478+.013*cos(6*a)) for a in angles]
        hem=[(.247*cos(a),.029+.177*sin(a),1.377-.042*max(0,sin(a))+.017*cos(7*a)+.018*cos(3*a))
             for a in angles]
    q.shell([hem,middle,top],"cloth")
    _trim(q,hem,"hem",.010)
    for j in (0,-1):
        _trim(q,[hem[j],middle[j],top[j]],"seam",.005)
    return q.obj()


def gaiters(mats,sarven,role,variation=0):
    from infantry_rig import REST
    from mathutils import Vector
    for side,sign in (("L",1),("R",-1)):
        q=MeshBatch(f"{side} fitted boot extension",mats)
        a,b,_=REST["shin."+side]
        steel=(role=="pavise")
        if sarven:
            t0,t1,t2=.28,.63,.85
            q.path([a.lerp(b,t0),a.lerp(b,t1),a.lerp(b,t2),b+Vector((.002,0,-.015))],
                   [.090,.076,.063,.052],"boot",.95,14)
            for j in range(3):
                t=t0+.105+.145*j
                c=a.lerp(b,t)
                p=[(c.x+.063*cos(k*tau/28),c.y+.066*sin(k*tau/28),
                    c.z+.017*cos(k*tau/28)*(1 if j%2==0 else -1)) for k in range(29)]
                q.path(p,.008,"seam",.78,n=7)
        else:
            t0=.274 if role=="archer" else .24
            q.path([a.lerp(b,t0),a.lerp(b,.66),a.lerp(b,.85),b+Vector((.002,0,-.011))],
                   [.093,.075,.059,.053],"boot",.95,16)
            center=a.lerp(b,t0+.016)
            ring=[(center.x+.093*cos(k*tau/28),center.y+.081*sin(k*tau/28),center.z)
                   for k in range(29)]
            q.path(ring,.009,"leather",.75,n=8)
            for j in range(3):
                c=a.lerp(b,t0+.086+j*.084);x,y,z=c
                q.path([(x-.017,y-.061,z-.014),(x+.018,y-.065,z+.012)],
                       .0033,"seam",.77,6)
                q.path([(x+.018,y-.064,z-.013),(x-.017,y-.061,z+.012)],
                       .0033,"seam",.77,6)
        if role != "archer":
            # Narrow cloth garter laid around real leather boot shaft.
            c=a.lerp(b,.630)
            p=[(c.x+.076*cos(k*tau/28),c.y+.073*sin(k*tau/28),
                c.z+.008*cos(k*tau/28)) for k in range(29)]
            q.path(p,.014,"cloth",.82,n=7)
        if steel:
            w=.049 if sarven else .058
            c=a.lerp(b,.21)
            s=a.lerp(b,.72)
            pts=[(c.x-w,c.y-.069,c.z-.038),(c.x,c.y-.085,c.z+.014),
                  (c.x+w,c.y-.069,c.z-.038),(s.x+w*.73,s.y-.058,s.z),
                  (s.x,s.y-.065,s.z-.016),(s.x-w*.73,s.y-.058,s.z)]
            q.plate(pts,"dark" if sarven else "steel",.024)
            q.path([(c.x,c.y-.091,c.z-.011),(s.x,s.y-.073,s.z)],.0075,
                   "steel" if sarven else "dark")
        yield ("shin."+side,q.obj())


def facial_hair(mats,sarven,role):
    q=MeshBatch("Sculpted individual beard and moustache",mats)
    if role=="archer" and not sarven:
        return None
    if role=="pavise":
        w,z=.056,1.545 if sarven else 1.536
    else:
        w,z=.046,1.556
    q.ellipsoid((0,-.065,z), (w,.047,.047 if sarven else .033), "leather")
    for s in (-1,1):
        q.path([(s*.015,-.106,1.583),(s*.039,-.101,1.584),
                (s*.058,-.085,1.566)], [.014,.017,.008], "dark",.65,n=8)
    for j in range(7):
        x=(j-3)*.012
        q.path([(x,-.107,z+.012),(x*.83,-.108,z-.009),(x*.67,-.09,z-.024)],
               .0019,"dark",.8,7)
    return q.obj()
