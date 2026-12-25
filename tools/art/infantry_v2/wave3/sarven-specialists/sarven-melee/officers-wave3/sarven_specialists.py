"""Three Sarven Union original game meshes; role-specific garments and equipment."""
from __future__ import annotations
from math import cos,sin,pi,tau,radians
from mathutils import Matrix,Quaternion,Vector
import bpy
from union_kit import (blade,bind,details,ellipsoid,helmet,loft,mail_panel,materials,
                       mesh,migrate_grip,plate_panel,ribbon,ringpoints,shaft,tone,tube)

ROLES=("shield_captain","routier","saboteur")


def art_materials():
    m=materials()
    m.update({
        "over":tone("TEAM_field_wool","403c36","797164",.78,scale=28,bump=.0013,weave=True,team=1),
        "quilted":tone("TEAM_padded_coat","373832","696451",.74,scale=28,bump=.0013,weave=True,team=1),
        "umber":tone("brown_work_coat","3b2b22","69584a",.81,scale=25,bump=.0016,weave=True),
        "deep":tone("quiet_dark_hood","242826","54524e",.83,scale=24,bump=.0014,weave=True),
        "veil":tone("dust_stained_wool_veil","302f2b","675a4e",.84,scale=38,bump=.0010,weave=True),
        "linen":tone("old_canvas","6b604e","b29a72",.80,scale=31,bump=.0011,weave=True),
        "cuff":tone("woven_cuff_and_ribbon","736d52","c0a779",.75,scale=41,bump=.0010,weave=True,team=2),
        "worn_iron":tone("matted_iron","343938","707878",.45,.63,scale=39,bump=.00057),
        "polished":tone("broached_lip","a1aaa5","d6cdbd",.36,.40,scale=55,bump=.00035),
        "blade_face":tone("weathered fine ground weapon steel","838c8c","b8c2bf",.48,.38,scale=42,bump=.00042),
        "heavywood":tone("weathered_shield_oak","3f3026","86613f",.72,scale=14,bump=.0022),
        "binder":tone("vegetable_tanned_hide","563d2b","927756",.71,scale=26,bump=.0015),
    })
    return m

def solid(o,t=.011,b=0):
    md=o.modifiers.new("Material thickness","SOLIDIFY");md.thickness=t
    if b:
        md=o.modifiers.new("Scuffed rim","BEVEL");md.width=b;md.segments=2
    return o

def link(r,b,o):
    return bind(r,b,o)

def panel_weight(r,o,bone,hem):
    w={v.index:min(.72,max(0.,(1.018-v.co.z)/(1.018-hem)*.72)) for v in o.data.vertices}
    r.add_weighted_mesh(o,{"pelvis":{i:1-value for i,value in w.items()},bone:w})
    return o

def garment(r,m,role):
    S=lambda o:bind(r,"spine",o);P=lambda o:bind(r,"pelvis",o)
    shield=role=="shield_captain"; scout=role=="saboteur"
    width=1.12 if shield else 1.0
    S(loft("Fitted broad woven body, independently articulated",[
       (1.01,.174*width,.111,0,0),(1.11,.180*width,.119,0,0),
       (1.27,.205*width,.136,-.006,0),(1.40,.218,.123,.002,0),(1.48,.160,.092,0,0),
       (1.526,.082,.071,0,0)],m["quilted"] if shield else m["over"],wave=.041))
    # Individual waist lined, material depth, overlap the pelvis before
    # the four vents. No coat is modeled as intersecting upper legs.
    rear_bottom=.785 if shield else .794 if scout else .700
    rear=[(rear_bottom,.214,.179,.018,0),(rear_bottom+.069,.222,.185,.025,0),
          (.940,.215,.179,.022,0),(.988,.195,.154,.017,0),(1.085,.176,.124,.006,0)]
    if scout:
        rear[0]=(.715,.216,.179,.018,0)
        rear_bottom=.715
    rear_m=m["umber"] if scout else m["over"]
    rr=solid(loft("Continuous rear-facing wool beneath the waist belt",rear,rear_m,a0=1.59,a1=4.70,count=32,cap=False,wave=.035),.014)
    P(rr)
    P(tube("Visible turned rear seam",ringpoints(.214,.181,rear_bottom,(0,.017),1.60,4.62),.007,
            m["binder"] if scout else m["cuff"],7))
    for side,a,b in (("L",.15,2.15),("R",4.00,6.17)):
        hem=rear_bottom+(.04 if side=="L" and scout else -.037 if side=="R" and not shield else .017)
        layers=[(hem,.216,.147,.010,0),(hem+.068,.226,.158,.011,0),
                (.966,.205,.143,.006,0),(1.083,.174,.124,0,0)]
        o=loft("Generous separated thigh-following coat vent "+side,layers,m["over"],a0=a,a1=b,count=27,cap=False,wave=.065)
        panel_weight(r,o,"thigh."+side,hem);solid(o,.010)
        trim=tube("Curved hem seam under fabric, not painted leg "+side,
                  ringpoints(.218,.150,hem,(0,.01),a,b,n=25),.0048,m["binder"] if scout else m["cuff"])
        panel_weight(r,trim,"thigh."+side,hem)
    P(loft("Full sewn officer waistbelt",[(1.046,.177*width,.131,.007,0),
       (1.098,.184*width,.136,.007,0),(1.103,.178*width,.132,.006,0)],m["dark"],count=34))
    P(tube("Belt thick worked edge",ringpoints(.182*width,.135,1.094),.0048,m["tan"],7))
    P(ellipsoid("Contoured buckle and keeper",(.022,-.138,1.079),(.032,.015,.022),m["brass"],20,10))
    P(tube("Buckle pin",[(.003,-.151,1.079),(.037,-.151,1.080)],.004,m["iron"]))
    # A natural front overlap and tailored seams.
    if role=="routier":
        for sign in (-1,1):
            S(tube("Front curved tailored coat seam",[(sign*x,y,z) for x,y,z in (
                 (.020,-.149,1.122),(.034,-.156,1.18),(.057,-.160,1.258),
                 (.086,-.144,1.354),(.131,-.113,1.440))],.004,m["binder"],6))
        for sg in (-1,1):
            for i in range(3):
                x=sg*(.056+i*.046)
                path=[(x,-.149+.025*i,1.175),(x+sg*.014,-.155+.020*i,1.268),
                      (x+sg*.027,-.146+.024*i,1.358)]
                S(tube("Worn gambeson stitching",path,.0035,m["binder"],6))
        edge=[(-.166,-.076,1.470),(-.114,-.127,1.449),(-.051,-.156,1.422),
               (.021,-.156,1.365),(.083,-.149,1.410),(.132,-.108,1.469)]
        S(ribbon("Linen backed battered split lapel",edge,.034,m["linen"]))
        for z in (1.20,1.26,1.32,1.38):
            S(ellipsoid("Simple mercenary coat closure",(-.012,-.156,z),
                        (.009,.008,.009),m["brass"],12,7))
    elif scout:
        # A shaped brown outer cape with the livery surcoat still seen on
        # shoulders and below the cinch; distinct from a full hood/robe.
        caped=loft("Weathered waxed split work cape",[
            (1.283,.224,.145,.003,0),(1.385,.239,.156,.005,0),
            (1.462,.188,.122,.003,0),(1.520,.090,.091,.001,0)],
            m["umber"],a0=.34,a1=tau-.44,count=38,cap=False,wave=.085)
        S(solid(caped,.015))
        S(tube("Cape scalloped turned rim",ringpoints(.226,.149,1.283,(0,.004),.34,tau-.44),.0059,m["binder"]))
        for q in (1.05,1.81,2.74,3.52,4.31,5.22):
            S(tube("Fold along work cape",[(.225*sin(q),-.148*cos(q),1.293),
              (.238*sin(q),-.157*cos(q),1.379),(.190*sin(q),-.122*cos(q),1.456)],.0056,m["umber"]))
        edge=[(-.150,-.078,1.472),(-.108,-.137,1.448),(-.057,-.170,1.395),
              (.003,-.168,1.375),(.077,-.159,1.400),(.132,-.122,1.449)]
        S(ribbon("Quiet livery scarf tied over coat's collar",edge,.064,m["over"]))
        S(ellipsoid("Low visible side scarf knot",(.118,-.130,1.410),(.027,.020,.019),m["over"]))
        # Its folded dyed lining comes around over the brown shoulder cape;
        # expose actual cloth on the rear below the dark hood, not paint on
        # iron or change mask values. Uneven asymmetric hanging scarf.
        back=[(-.161,.119,1.458),(-.101,.162,1.439),(-.038,.174,1.407),
              (.032,.180,1.347),(.115,.171,1.302),(.150,.132,1.331),
              (.123,.138,1.413),(.073,.130,1.448),(.006,.112,1.497)]
        f=[(0,1,8),(1,2,7,8),(2,3,6,7),(3,4,5,6)]
        S(solid(mesh("Real scarf fold over rear work cape",back,f,m["over"]),.014))
        S(tube("Visible sewn edge of the rear scarf fold",back[:6],.0053,m["cuff"],6))

    else:
        S(mail_panel("True neck mail exposed beneath brigandine",1.408,1.529,.194,.096,m["mail"],True,-1))
        for side in (-1,1):
            # Actual rectangular leather panels over steel links; staggered
            # rows of peened rivets describe armor without a noisy dot mesh.
            for z in (1.188,1.249,1.309,1.365):
                for k in range(4):
                    x=side*(.036+.048*k)
                    front=-.159+.061*(x/.225)**2
                    rear=.153-.047*(x/.225)**2
                    S(ellipsoid("Small brigandine peen, face", (x,front,z),
                         (.008,.007,.008),m["brass"],12,7))
                    S(ellipsoid("Small brigandine peen, rear", (x,rear,z),
                         (.007,.006,.007),m["brass"],12,7))
            S(tube("Rolled vest side edge "+str(side),[(side*.173,-.080,1.102),
                (side*.211,-.087,1.262),(side*.226,-.072,1.397),(side*.168,-.073,1.461)],.0068,m["binder"]))
        for z in (1.184,1.268):
            S(ribbon("Crosswise real leather brigandine tie",[(-.167,-.103,z),(-.081,-.150,z),
                (.059,-.161,z),(.156,-.126,z)],.028,m["dark"]))
            S(ellipsoid("Iron and brass tie buckle",(.071,-.169,z),(.019,.011,.015),m["brass"]))
        for sg,side in ((-1,"R"),(1,"L")):
            for i in range(3):
                bind(r,"upper_arm."+side,ellipsoid("Independent layered shieldman's shoulder shell",
                    (sg*(.218+.019*i),.004,1.44-i*.043),(.091-i*.007,.095-i*.004,.035),
                    m["worn_iron"],26,10))
                bind(r,"upper_arm."+side,tube("Peened shoulder rolled rim",
                    [(sg*x,y,z-i*.043) for x,y,z in ((.194,-.071,1.435),(.243,-.097,1.425),(.302,-.054,1.413))],
                    .0048,m["polished"],6))


def head(r,m,role):
    H=lambda o:bind(r,"head",o)
    if role=="shield_captain":
        # Broad flared kettle-sallet has lower brow and a covered nape.
        helmet(r,m,"rondashier")
        layers=[(1.726,.124,.116,.010,0),(1.774,.107,.110,.018,0),
                (1.806,.080,.081,.020,0),(1.822,.036,.039,.015,0)]
        H(solid(loft("Reinforced fluted helmet exterior",layers,m["worn_iron"],cap=False,wave=.023),.007))
        for a in (.5,1.75,2.9,4.1,5.6):
            pts=[(cx+rx*sin(a),cy-ry*cos(a),z) for z,rx,ry,cy,cx in layers]
            H(tube("Chased narrow armor ribs",pts,.0056,m["polished"],6))
        H(tube("Reinforced eyerim, open slit",ringpoints(.131,.127,1.706,(0,.011),-1.43,1.43),.0059,m["brass"]))
        for i in range(9):
            a=tau*i/9
            H(ellipsoid("Small peened band fitting",(.125*sin(a),.018-.120*cos(a),1.737),
                        (.006,.006,.006),m["brass"],14,8))
    elif role=="routier":
        # Salvaged kettle with bent brim, patch in reused lining and uneven
        # crown side; no rank plume, expensive visor, or officer ornament.
        H(loft("Reused natural padded helmet lining",[
          (1.596,.094,.096,.022,0),(1.636,.105,.096,.015,0),(1.706,.111,.108,.006,0)],
          m["linen"],a0=.75,a1=tau-.70,count=30,cap=False,wave=.05))
        H(loft("Dented hand-me-down kettle crown",[(1.685,.111,.112,.006,0),
          (1.728,.121,.121,.014,0),(1.767,.114,.104,.017,-.007),
          (1.799,.075,.071,.022,-.012),(1.819,.016,.020,.012,-.009)],
          m["worn_iron"],wave=.031))
        inner=[];outer=[]
        for i in range(47):
            a=tau*i/47
            d=.015*sin(3*a+.2)+.006*sin(5*a)+.010*cos(a)
            outer.append((.156*sin(a)+.009*cos(2*a),.009-.153*cos(a),1.684+d))
            inner.append((.111*sin(a),.009-.108*cos(a),1.713+.004*cos(a)))
        H(solid(mesh("Bent flared old iron brim",inner+outer,
          [(i,(i+1)%47,47+(i+1)%47,47+i)for i in range(47)],m["worn_iron"]),.010))
        H(tube("Uneven worn forged brim lip",outer+outer[:1],.0045,m["polished"],6))
        H(tube("Late riveted salvaged kettle crown seam",[(-.085,-.081,1.743),(-.048,-.064,1.784),
            (-.009,-.043,1.808),(.019,.013,1.815),(.043,.079,1.775)],.0051,m["iron"]))
        H(tube("Salvaged leather lining strap",ringpoints(.115,.111,1.702,(0,.008)),.0059,m["binder"]))
        for a in (-.81,1.18,2.9,4.42):
            H(ellipsoid("Mismatched repair rivet",(.119*sin(a),.016-.122*cos(a),1.730),
                (.0067,.006,.007),m["brass"],13,8))
    else:
        H(solid(loft("Compact deep hood, neck to temples, independent face",[
          (1.523,.088,.103,.018,0),(1.580,.107,.123,.033,0),(1.652,.118,.125,.021,0),
          (1.696,.123,.120,.011,0),(1.746,.108,.111,.005,0)],m["deep"],a0=.65,a1=tau-.67,cap=False,count=36,wave=.067),.013))
        H(loft("Fitted hood crown, gathered fabric",[
          (1.694,.122,.120,.013,0),(1.742,.111,.111,.002,0),
          (1.781,.095,.098,.013,0),(1.811,.052,.069,.035,0),(1.827,.008,.032,.044,0)],
          m["deep"],wave=.064))
        for a in (-.65,.65):
            H(tube("Sewn rounded hood face edge",[(rx*sin(a),cy-ry*cos(a),z) for z,rx,ry,cy in (
              (1.53,.089,.111,.020),(1.585,.106,.124,.031),(1.653,.117,.124,.022),
              (1.697,.124,.119,.013),(1.748,.109,.109,.005))],.007,m["binder"]))
        H(tube("Hood central crown join",[(0,-.092,1.744),(0,-.061,1.785),(0,.003,1.816),
             (0,.054,1.825),(0,.110,1.766)],.0048,m["charcoal"]))
        # Real nose-to-chin fabric veil; eye strip remains identifiable.
        H(solid(loft("Dust scarf drawn over lower cheeks and mouth",[
          (1.535,.072,.085,-.009,0),(1.568,.089,.108,-.006,0),
          (1.609,.098,.114,-.004,0),(1.635,.102,.116,-.001,0)],
          m["veil"],a0=-1.49,a1=1.49,cap=False,count=28,wave=.035),.009))
        H(tube("Uneven hem below visible eyes",ringpoints(.102,.116,1.635,(0,-.001),-1.50,1.48),.0048,m["linen"]))


def accessories(r,m,role):
    S=lambda o:bind(r,"spine",o);P=lambda o:bind(r,"pelvis",o)
    if role=="routier":
        # Source mesh carries the satchel and strap. Independent from hands,
        # and asymmetrically placed so it remains visible from back/side.
        front=[(-.165,-.071,1.46),(-.101,-.146,1.364),(.015,-.161,1.247),
               (.129,-.106,1.11),(.174,-.04,1.068)]
        back=[(-.165,.075,1.46),(-.092,.152,1.365),(.018,.179,1.255),
              (.136,.148,1.117),(.174,.08,1.070)]
        for q,face in [(front,(0,-1,0)),(back,(0,1,0))]:
            S(ribbon("Mercenary weathered broad shoulder strap",q,.055,m["dark"],facing=face))
            S(tube("Sewn colored dispatch strap edge",[(x-.017,y,z) for x,y,z in q],.0036,m["binder"],6))
        for sg in (-1,1):
            S(ellipsoid("Shoulder leather loop", (sg*.09,-.151,1.358),
                       (.016,.008,.014),m["brass"],15,8))
        bag=loft("Routier field travel pack, rounded corners",[(.792,.076,.036,.170,.165),
             (.822,.096,.055,.181,.166),(.952,.104,.067,.183,.165),
             (1.003,.086,.060,.184,.166)],m["dark"],count=23,wave=.044)
        P(bag)
        P(solid(loft("Worn leather folio flap",[(.906,.102,.069,.186,.165),
                (1.016,.100,.061,.184,.166)],m["binder"],a0=1.42,a1=4.7,count=20,cap=False),.012))
        P(tube("Full stitched folio outside corner",[(.078,.239,.925),(.127,.254,.887),
            (.194,.252,.898),(.249,.225,.935),(.250,.203,1.003)],.0048,m["linen"]))
        P(ellipsoid("Simple dull leather pack toggle",(.165,.252,.920),(.024,.012,.016),m["dark"]))
        # Mixed used kit, visibly below an officer's uniform.
        S(mail_panel("Worn partial shoulder mail over reused coat",1.275,1.444,.174,.132,m["mail"],False,-1))
        S(tube("Rolled shoulder lining",[(.078,-.149,1.302),(.128,-.149,1.379),(.171,-.097,1.435)],.009,m["binder"]))
        patch=[(-.178,.068,1.375),(-.098,.151,1.376),(-.038,.160,1.314),
               (-.126,.146,1.292),(-.183,.070,1.327)]
        S(solid(mesh("Large mended shoulder cloth",patch,[(0,1,2,3,4)],m["linen"]),.005))
        S(tube("Hand sewn stitching at reused field coat patch",patch+patch[:1],.0039,m["dark"]))
        P(loft("Distinct looped leather coin purse",[(.881,.030,.030,-.115,-.173),
             (.902,.052,.039,-.126,-.172),(.954,.046,.037,-.126,-.171),
             (.975,.027,.027,-.117,-.171)],m["binder"],count=18,wave=.075))
        P(tube("Coin purse throat tie",ringpoints(.030,.029,.966,(-.171,-.118),n=17),.0061,m["dark"]))
        P(tube("Rolled soft bed blanket strapped to equipment",
              [(-.014,.230,.958),(.112,.252,.987),(.194,.243,1.003)],.039,m["umber"],12))
        # Modest mail visible only at collar and the independently bent arm.
        S(mail_panel("Collar of the issued mail shirt",1.458,1.523,.146,.091,m["mail"],True,-1))
        details(r,m,"spearman")
    elif role=="saboteur":
        # Several ordinary narrative cloth and leather pockets, not a
        # mechanism or instructional device. Clearly stay at the hips.
        for x,y,z in [(-.179,.092,.947),(.178,-.066,.949),(-.112,.155,.948)]:
            P(loft("Tied field satchel",[(z-.104,.043,.030,y,x),(z-.08,.064,.047,y,x),
              (z+.027,.063,.048,y,x),(z+.05,.046,.040,y,x)],m["binder"],count=15,wave=.063))
            P(tube("Tied field pouch top",ringpoints(.053,.043,z+.027,(x,y),n=16),.0065,m["tan"]))
        for s,side in ((-1,"R"),(1,"L")):
            from infantry_body import section
            arm="forearm."+side
            a=r.wrist(side,rest=True)
            bind(r,arm,section("Hand-stitched frayed cuff "+side,a+Vector((0,.031,-.005)),
                 a+Vector((s*.005,.129,-.009)),[(0,.038,.040),(.30,.046,.045),(.88,.052,.048),(1,.048,.045)],
                 m["veil"],18,ripple=.05))
            for j in range(3):
                z=.275+j*.036
                bind(r,"shin."+side,tube("Wrapped fabric calf binding",ringpoints(.066,.061,z,(s*.137,-.007)),
                 .010,m["charcoal"],7))
        # Hand-sewn repair patches on rear cape and thigh, far from joints.
        q=[(-.112,.137,1.326),(-.076,.155,1.331),(-.037,.156,1.36),
              (-.063,.141,1.405),(-.115,.140,1.398)]
        S(solid(mesh("Hand-mended irregular cape corner",q,[(0,1,2,3,4)],m["linen"]),.002))
        S(tube("Visible stitches of cape repair",q+q[:1],.0032,m["charcoal"]))
    else:
        # Lower protection and waist visually read beneath the large shield.
        for sign,side in ((-1,"R"),(1,"L")):
            for k in range(2):
                z=.976-k*.064
                x=sign*.118
                v=[(x-.061,-.130,z+.016),(x+.061,-.130,z+.016),
                   (x+.056,-.139,z-.051),(x-.050,-.133,z-.060)]
                o=solid(mesh("Layered textile backed hip defense "+side,v,[(0,1,2,3)],m["worn_iron"],False),.009,.004)
                bind(r,"pelvis",o)
                bind(r,"pelvis",tube("Rolled side tasset edge",v+v[:1],.0044,m["polished"]))
        details(r,m,"rondashier")


def pavise(m):
    poly=[(-.205,-.326),(-.221,.23),(-.183,.331),(-.072,.365),
          (.116,.353),(.210,.295),(.223,-.122),(.182,-.286),(.010,-.371)]
    center=(.006,-.081,-.006)
    def depth(x,z):
        return -.026-.062*(max(0,1-abs(x)/.23))-.012*(1-abs(z)/.4)
    a=[(x,depth(x,z),z) for x,z in poly];b=[(x,.006,z)for x,z in poly]
    f=[(len(a)*2,i,(i+1)%len(a))for i in range(len(a))]
    f += [(i,len(a)+i,len(a)+(i+1)%len(a),(i+1)%len(a))for i in range(len(a))]
    backside=[(len(a)*2+1,len(a)+(i+1)%len(a),len(a)+i)for i in range(len(a))]
    s=solid(mesh("Tall faceted wood shield from original geometry",a+b+[center,(0,.014,0)],f+backside,m["heavywood"]),0,.003)
    o=[s,tube("Sewn thick rawhide shield rim",a+a[:1],.011,m["binder"]),
        tube("Hammered longitudinal shield backbone",[(0,-.108,z)for z in (-.347,-.19,0,.2,.34)],.016,m["worn_iron"]),
        tube("Rear grip with space for the opposed thumb",
             [(-.089,.018,.014),(-.058,.052,.005),(0,.069,0),(.054,.052,-.002),(.079,.020,-.01)],.012,m["dark"])]
    # Two diagonally cut actual textile facing patches. They include
    # curved center vertices following the convex shield, so no triangle
    # cuts through the wooden shell. The central iron rib stays exposed.
    for sign in (-1,1):
        if sign<0:
            shape=[(-.193,.261),(-.110,.320),(-.030,.237),(-.026,.003),
                   (-.108,.050),(-.181,.119)]
        else:
            shape=[(.026,.222),(.158,.131),(.205,.068),(.199,-.137),
                   (.122,-.120),(.026,-.043)]
        c=(sum(x for x,z in shape)/len(shape),sum(z for x,z in shape)/len(shape))
        verts=[(x,depth(x,z)-.021,z)for x,z in shape+[c]]
        f=[(len(shape),i,(i+1)%len(shape))for i in range(len(shape))]
        o.append(solid(mesh("Fitted angular dyed canvas on shield",verts,f,m["over"]),.005))
        o.append(tube("Handstitched canvas shield border",verts[:-1]+verts[:1],.005,m["cuff"]))
    for xx in (-.145,-.078,.071,.145):
        lim=.305-abs(xx)*.15
        p=[(xx,depth(xx,z)-.002,z)for z in (-lim,-lim*.5,0,lim*.5,lim)]
        o.append(tube("Worn wood board join",p,.0037,m["dark"],6))
        o.append(tube("Wood rear stave seam",[(xx,.010,z)for z in (-lim,-lim*.5,0,lim*.5,lim)],.003,m["binder"],6))
    for zz in (-.232,.218):
        o.append(tube("Leather rear reinforcement strap",[(-.168,.025,zz),(-.084,.045,zz+.012),
                 (.071,.043,zz+.012),(.175,.021,zz)],.015,m["dark"]))
    for i,(x,y,z) in enumerate(a):
        o.append(ellipsoid("Rim rivet",(.91*x,y-.009,.91*z),(.009,.007,.009),m["brass"],12,7))
    for q in o:
        q.data.transform(Matrix.Translation((0,-.069,0)))
    return o


def equipment(r,m,role):
    shield=role=="shield_captain"
    scout=role=="saboteur"
    if scout:
        head=[(-.015,.381),(.090,.446),(.164,.418),(.172,.355),(.147,.267),(.079,.261),(.009,.303)]
        vv=[(x,-.013-.006*(x/.18)**2,z)for x,z in head]
        vv2=[(x,-y,z)for x,y,z in vv]
        steel=solid(mesh("Distinct small hatchet blade, game prop",vv+vv2,
               [tuple(range(6,-1,-1)),tuple(range(7,14))]+[(i,(i+1)%7,7+(i+1)%7,7+i)for i in range(7)],
               m["worn_iron"],False),0,.003)
        gear=[shaft("Wrapped hatchet grip and wooden shaft",.391,.014,m["ash"]),
              loft("Independent hatchet leather wrap",[(-.081,.020,.019,0,0),(.070,.018,.019,0,0)],m["dark"],count=16),
              steel,tube("Warm reflected iron cutting silhouette",vv[1:6],.0062,m["polished"])]
        for o in gear:
            o.data.transform(Matrix.Rotation(radians(-32),4,'Z'))
        sheath=None
    else:
        length=.740 if shield else .640
        # Mercenary uses a short broad swept blade instead of the narrower
        # cuirass officer sword. Finely ground steel has genuine contrast
        # across world cameras; no camera-specific stretch or light hack.
        steel=blade("Independent field blade blank",.100,length,.077 if shield else .107,
                    m["blade_face"],m["polished"],.009 if shield else .116)
        gear=[steel,
          loft("Physical wrapped sword hilt",[(-.111,.019,.016,0,0),(-.07,.016,.016,0,0),(.06,.016,.016,0,0),
               (.078,.019,.018,0,0)],m["dark"],count=16),
          tube("Hilt crossguard, between hand and blade",
               [(-.111,0,.081),(-.071,0,.103),(0,0,.093),(.074,0,.103),(.100,0,.079)],.010,m["worn_iron"]),
          ellipsoid("Worked weapon pommel",(0,0,-.113),(.028,.026,.027),m["brass"],20,10)]
        for z in (-.076,-.046,-.016,.014,.044):
            gear.append(tube("Real grip wrapping seam",ringpoints(.017,.017,z,n=16),.0018,m["tan"],6))
        sheath=[(.183,.037,1.031),(.191,.069,.866),(.208,.150,.645),(.233,.211,.355)]
        if role=="routier":
            sheath=[(-.178,.100,1.016),(-.192,.129,.867),(-.215,.182,.634),(-.239,.237,.401)]
        bind(r,"pelvis",tube("Curved strapped blade sheath",sheath,.032,m["dark"]))
        bind(r,"pelvis",tube("Leather scabbard throat",sheath[:2],.035,m["binder"]))
        bind(r,"pelvis",tube("Forged scabbard throat toe",
             [Vector(sheath[-2]).lerp(Vector(sheath[-1]),.83),Vector(sheath[-1])],.030,m["brass"]))
    migrate_grip(r,gear,"R")
    if shield:
        migrate_grip(r,pavise(m),"L")
    def movement(r,action,col,var):
        stow=action=="climb"
        if shield:
            if stow:
                # Broad shield secured close to the back, not occupying hand.
                t=r.delta("spine")
                r.set_prop("L",t@Vector((.13,.26,1.17)),Quaternion((0,0,1),pi-.18))
            else:
                center=r.prop_delta("L")@r.neutral_grip("L")
                center.y-=.018
                yaw=-33 if action in ("idle","walk") else -29 if action in ("ready","attack") else -32
                r.grip("L",center,Quaternion((0,0,1),radians(yaw)))
        steel.hide_render=bool(stow and sheath)
        steel.hide_viewport=bool(stow and sheath)
        if stow:
            t=r.delta("pelvis")
            if sheath:
                start=t@Vector(sheath[0]);end=t@Vector(sheath[-1])
                rotation=Vector((0,0,1)).rotation_difference((end-start).normalized())
                r.set_prop("R",start-rotation@Vector((0,0,.104)),rotation)
            else:
                v=Vector((-.34,.40,-.85)).normalized()
                r.set_prop("R",t@Vector((-.195,.188,.983)),Vector((0,0,1)).rotation_difference(v))
            return
        base=r.prop_delta("R");center=base@r.neutral_grip("R")
        axis=base.to_3x3()@Vector((0,0,1))
        k=(1,.87,.71,.46,.20,0)[col]
        if action in ("idle","walk","ready","hit"):
            center.y-=.062 if scout else .088
            h=(1,.77,.50,.26,.10,0)[col] if action=="hit" else 0
            v=Vector((-.43,-.42+.37*h,.79)) if not scout else Vector((-.34,-.36+.37*h,.865))
            if action=="ready":
                v=Vector((-.44,-.60,.65))
                center.z-=.034
        elif action=="attack":
            axes={"shield_captain":((-.47,-.82,-.30),(-.50,-.70,.44)),
              "routier":((-.44,-.88,-.15),(-.66,-.72,.21)),
              "saboteur":((-.57,-.73,-.51),(-.47,-.64,.60))}
            v=axis.lerp(Vector(axes[role][bool(var)]),k*.89)
            center.x-=.035*k if var else .016*k
            center.y-=.03*k
            center.z+=(.066 if scout else .053)*k if var else 0
        else:
            return
        aim=Vector((0,0,1)).rotation_difference(v.normalized())
        if not scout:
            aim=Quaternion(v.normalized(),.41)@aim
        r.grip("R",center,aim)
    r.pose_hook=movement


def build(r,role):
    if role not in ROLES: raise ValueError(role)
    m=art_materials()
    garment(r,m,role)
    accessories(r,m,role)
    head(r,m,role)
    equipment(r,m,role)
    return m
