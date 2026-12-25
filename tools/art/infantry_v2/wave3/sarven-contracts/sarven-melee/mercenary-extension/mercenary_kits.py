"""Original mercenary role meshes: real clothes, linked mail and two-handed equipment."""
from math import sin,cos,pi,tau,radians,atan2
from mathutils import Vector,Matrix,Quaternion
from union_kit import (blade,bind,details,loft,mail_panel,materials,mesh,
    migrate_grip,plate_panel,ribbon,ringpoints,shaft,tone,tube,ellipsoid)
from infantry_body import section
from infantry_rig import REST
ROLES=("gallowglass","landsknecht")

def matset():
    m=materials()
    m.update({
        "coat":tone("TEAM_merc_wool","453a30","8c7466",.78,scale=28,bump=.0013,weave=True,team=1),
        "puff":tone("TEAM_slashed_outer_wool","3b3030","887370",.73,scale=30,bump=.0014,weave=True,team=1),
        "brown":tone("weathered_warm_cloth","4e3c2c","8e7557",.79,scale=20,bump=.0016,weave=True),
        "lining":tone("natural_slashed_linen","8c7c5c","d4c6a0",.81,scale=38,bump=.0011,weave=True),
        "trim2":tone("TRIM_mercenary_band","736449","b8a37a",.75,scale=42,bump=.0011,weave=True,team=2),
        "mail2":tone("old_chain_links","4d4842","8b8c81",.50,.52,scale=68,bump=.0005),
        "iron2":tone("scarred_forged_iron","384140","7c8681",.49,.56,scale=34,bump=.00068),
        "weapon":tone("fine_ground_weapon_steel","849190","c4ceca",.43,.41,scale=59,bump=.00039),
        "lip":tone("forged_edge_glint","aab3b0","dedcc9",.36,.40,scale=81,bump=.00023),
        "quill":tone("darker_feather_vane","665142","ae8a59",.72,scale=35,bump=.0010),
    });return m

def solid(o,t=.012,b=0):
    md=o.modifiers.new("Layer seam depth","SOLIDIFY");md.thickness=t
    if b:
        md=o.modifiers.new("Worn edge","BEVEL");md.width=b;md.segments=2
    return o

def wt(r,o,side,hem,limit=.66):
    w={v.index:min(limit,max(0.,(1.010-v.co.z)/(1.010-hem)*limit))for v in o.data.vertices}
    r.add_weighted_mesh(o,{"pelvis":{i:1-q for i,q in w.items()},"thigh."+side:w})
    return o

def skirt_mail(r,m):
    """Actual ring links on four separately thigh-articulated mail panels."""
    for side,a,b in (("L",.15,1.59),("L",1.66,3.02),("R",3.25,4.62),("R",4.70,6.13)):
        hem=.610 if side=="L" else .635
        rows=[(hem,.228,.169,.021,0),(hem+.08,.239,.177,.020,0),(.88,.233,.172,.015,0),
              (.956,.210,.151,.012,0),(1.072,.180,.129,.006,0)]
        co=loft("Thick lined long mail backing",rows,m["brown"],a0=a,a1=b,count=25,cap=False,wave=.042)
        wt(r,co,side,hem,.79);solid(co,.012)
        vertices=[];faces=[]
        for row in range(14):
            t=row/13;z=hem+.032+t*(1.055-hem-.032)
            rx=.233*(1-t)+.184*t+.018*sin(pi*t)
            ry=.176*(1-t)+.133*t+.010*sin(pi*t)
            for j in range(13):
                ang=a+(b-a)*(j+.35+.38*(row%2))/13
                out=Vector((sin(ang),-cos(ang),0))
                center=Vector((rx*sin(ang),.020-ry*cos(ang),z)) + out*.018
                tan=Vector((cos(ang),sin(ang),0))
                up=(Vector((0,0,.88))+out*(.48 if (row+j)%2 else -.48)).normalized()
                normal=tan.cross(up).normalized();ii=len(vertices)
                for g in range(8):
                    v=tan*cos(tau*g/8)+up*sin(tau*g/8)
                    for h in range(4):
                        t0=tau*h/4;vertices.append(center+v*(.013+.0027*cos(t0))+normal*.0025*sin(t0))
                faces.extend((ii+4*g+h,ii+4*((g+1)%8)+h,ii+4*((g+1)%8)+(h+1)%4,ii+4*g+(h+1)%4)
                    for g in range(8) for h in range(4))
        wt(r,mesh("Individual draped mail links "+side,vertices,faces,m["mail2"]),side,hem,.78)
        wt(r,tube("Sewn mail garment hem",ringpoints(.230,.171,hem,(0,.021),a,b),.007,m["tan"]),side,hem,.78)

def puff(r,m,side):
    """Actual split cloth puff strips and visible linen on an intact upper arm."""
    n="upper_arm."+side;A,B=map(Vector,REST[n][:2]);axis=(B-A).normalized()
    vx=axis.cross(Vector((0,1,0))).normalized();vy=axis.cross(vx).normalized()
    profile=[(.01,.073),(.16,.099 if side=="L" else .087),(.36,.108 if side=="L" else .096),
             (.60,.089 if side=="L" else .082),(.78,.067),(.91,.052)]
    bind(r,n,section("Real natural gathered inner sleeve",A,B,[(t,v*.95,v*.92)for t,v in profile],m["lining"],24))
    stripes=5 if side=="L" else 6
    for i in range(stripes):
        start=tau*i/stripes+.13;end=tau*(i+.72)/stripes-.048
        vv=[];ff=[]
        for t,r0 in profile:
            for j in range(7):
                a=start+(end-start)*j/6+.09*sin(pi*t)
                rad=r0+.006*sin(pi*t)+.004*sin(j*pi/6)
                vv.append(A.lerp(B,t)+rad*(vx*cos(a)+vy*sin(a)))
        for k in range(len(profile)-1):
            for j in range(6):
                a=k*7+j;ff.append((a,a+1,a+8,a+7))
        bind(r,n,solid(mesh("Separate rounded slashed outer sleeve strip",vv,ff,m["puff"] if i%3!=1 else m["brown"]),.008))
        bind(r,n,tube("Binding seam on slashed puff",[vv[j*7]for j in range(len(profile))],.0035,m["trim2"],6))
    bind(r,n,section("Gathered round cuff ends before elbow",A,B,
          [(.80,.064,.057),(.87,.060,.056),(.94,.054,.052)],m["trim2"],20))

def chest(r,m,role):
    S=lambda o:bind(r,"spine",o);P=lambda o:bind(r,"pelvis",o)
    g=role=="gallowglass"
    S(loft("Fitted quilted mercenary torso",[(1.041,.171,.114,.006,0),
      (1.117,.179,.124,.003,0),(1.278,.206,.143,.001,0),(1.402,.216,.120,.003,0),
      (1.475,.156,.089,.004,0),(1.527,.081,.069,0,0)],m["coat"],wave=.044))
    if g:
        for face in (-1,1):
            S(mail_panel("Actual worn chain links across chest and rear",1.141,1.443,.345,.157,m["mail2"],False,face))
            S(mail_panel("Upper mail gorget",1.427,1.523,.194,.096,m["mail2"],True,face))
        # Broad, asymmetrical real over-mail wool wrap; visible in gray.
        for face in (-1,1):
            dr=[(-.185,.094,1.453),(-.109,.151,1.436),(-.044,.176,1.365),
              (.05,.177,1.286),(.142,.151,1.249),(.176,.090,1.263),(.162,.130,1.337),
              (.087,.154,1.401),(.014,.132,1.466)]
            dr=[(x,y*face,z)for x,y,z in dr]
            o=mesh("Actual offset wool facing over chain shirt",dr,[(0,1,8),(1,2,7,8),(2,3,6,7),(3,4,5,6)],m["coat"])
            S(solid(o,.014,.002));S(tube("Wool wrap sewn edge",dr[:6],.0052,m["trim2"],7))
        skirt_mail(r,m)
        for side,a,b in (("L",.12,1.04),("R",5.31,6.16)):
            hem=.654 if side=="L" else .724
            rows=[(hem,.239,.186,.015,0),(hem+.07,.248,.196,.017,0),
              (.945,.226,.176,.012,0),(1.08,.184,.132,.006,0)]
            co=loft("Long wool field tab over mail front",rows,m["coat"],a0=a,a1=b,count=23,cap=False,wave=.055)
            wt(r,co,side,hem,.70);solid(co,.015)
            wt(r,tube("Heavy tab bound border",ringpoints(.241,.189,hem,(0,.015),a,b),.006,m["trim2"]),side,hem,.70)
        # Small actual livery panel over upper rear mail, not a mask
        # reclassification. Leave most rear iron rings and lower skirt
        # uncovered for material identity.
        rows=[(.783,.255,.202,.018,0),(.842,.249,.201,.018,0),
              (.954,.221,.176,.011,0),(1.077,.185,.132,.005,0)]
        tab=loft("Separate curved rear livery tail",rows,m["coat"],a0=3.32,a1=4.19,count=22,cap=False,wave=.054)
        wt(r,tab,"R",.783,.65);solid(tab,.014)
        wt(r,tube("Turned rear livery tail hem",ringpoints(.257,.204,.783,(0,.018),3.32,4.19),.006,m["trim2"]),"R",.783,.65)
        details(r,m,"spearman")
    else:
        points=[(-.181,1.406),(-.100,1.457),(.103,1.455),(.182,1.409),
                (.164,1.278),(.123,1.167),(.007,1.144),(-.115,1.158),(-.171,1.267)]
        plate,p=plate_panel("Dark broad shoulder-aperture breast plate",points,m["iron2"],-.151,.070)
        S(plate);S(tube("Plate rim with visible hammered edges",p+p[:1],.005,m["lip"]))
        for side,a,b in (("L",.14,2.96),("R",3.30,6.14)):
            hem=.707 if side=="L" else .793
            rows=[(hem,.236,.175,.015,0),(hem+.062,.245,.182,.014,0),
                   (.946,.219,.163,.012,0),(1.08,.176,.130,.005,0)]
            o=loft("Uneven separate mercenary skirt "+side,rows,m["coat"],a0=a,a1=b,cap=False,wave=.069,count=36)
            wt(r,o,side,hem,.68);solid(o,.012)
            wt(r,tube("Turned cloth skirt hem",ringpoints(.238,.177,hem,(0,.015),a,b),.0055,m["trim2"]),side,hem,.68)
        S(ribbon("Diagonal fixed rear fabric over steel",[(-.188,.088,1.467),(-.093,.160,1.400),
           (.006,.177,1.323),(.095,.168,1.233),(.178,.099,1.156)],.067,m["brown"],facing=(0,1,0)))
        S(ribbon("Left diagonal front harness",[(-.180,-.076,1.478),(-.087,-.145,1.390),
          (.005,-.168,1.306),(.101,-.147,1.202),(.166,-.092,1.110)],.042,m["dark"]))
        for side in ("R","L"):puff(r,m,side)
        details(r,m,"swordsman")
    P(loft("Worn mercenary waist belt",[(1.045,.179,.133,.006,0),(1.099,.184,.136,.006,0),
       (1.106,.177,.131,.006,0)],m["dark"],count=36))
    P(ellipsoid("Old broad purse buckle",(.023,-.144,1.077),(.035,.013,.022),m["brass"]))
    P(loft("Visible stitched mercenary coin purse",[(.884,.034,.027,-.119,-.167),(.922,.058,.041,-.126,-.168),
       (.960,.051,.042,-.121,-.167),(.975,.027,.028,-.119,-.166)],m["brown"],count=18,wave=.076))
    P(tube("Coin purse throat cord",ringpoints(.032,.031,.965,(-.167,-.119),n=20),.0065,m["dark"]))

def headgear(r,m,role):
    H=lambda o:bind(r,"head",o)
    if role=="gallowglass":
        layers=[(1.676,.115,.113,.010,0),(1.719,.122,.124,.018,0),(1.776,.104,.109,.022,-.009),
              (1.829,.064,.070,.026,-.012),(1.859,.015,.022,.032,-.010)]
        H(loft("Low faceted conical forged helmet",layers,m["iron2"],count=22,wave=.018))
        H(tube("Forged running helm base rim",ringpoints(.119,.118,1.704,(0,.016)),.0078,m["lip"]))
        for a in (0.,1.14,2.23,3.29,4.59,5.32):
            H(tube("Faceted helm seam",[(cx+rx*sin(a),cy-ry*cos(a),z)for z,rx,ry,cy,cx in layers],.0049,m["lip"],6))
        H(solid(loft("Flexible nape and cheek mail lining",[(1.539,.085,.108,.023,0),
           (1.610,.113,.121,.025,0),(1.684,.119,.119,.016,0)],m["mail2"],a0=.62,a1=tau-.62,count=28,cap=False),.012))
        H(tube("Bound nape lining edge",ringpoints(.086,.112,1.553,(0,.023),.62,tau-.62),.006,m["iron"]))
    else:
        H(loft("Tilted felt slashed-regiment hat",[(1.681,.110,.106,.006,0),(1.721,.138,.119,.014,.011),
          (1.778,.128,.116,.023,.017),(1.812,.101,.085,.031,.015),(1.835,.026,.034,.035,.013)],m["coat"],wave=.067))
        H(tube("Asymmetric folded hat binding",ringpoints(.128,.111,1.704,(.007,.010)),.010,m["tan"]))
        for tip,w in (((-.21,.127,1.989),.051),((-.154,.159,1.941),.033)):
            start=Vector((-.092,.019,1.743));end=Vector(tip)
            line=[start.lerp(end,i/17)+Vector((-.025*sin(pi*i/17),.014*sin(pi*i/17),.049*sin(pi*i/17)))for i in range(18)]
            H(tube("Actual separate plume quill",line,.0038,m["lining"],6))
            vv=[]
            for i,p in enumerate(line):
                t=i/17;rad=max(.002,w*sin(pi*t)*(1. if i%3 else .79))
                vv.extend((p+Vector((-rad,.002,-.33*rad)),p+Vector((0,-.004,0)),p+Vector((rad*.80,.007,.15*rad))))
            ff=[(i*3+j,i*3+j+1,(i+1)*3+j+1,(i+1)*3+j)for i in range(17)for j in range(2)]
            H(solid(mesh("Shaped irregular plume vane",vv,ff,m["quill"]),.0022))
        H(ellipsoid("Worn simple plume claw",(-.103,-.001,1.757),(.022,.014,.027),m["brass"]))

def weapons(r,m,role):
    g=role=="gallowglass"
    if g:
        o=[shaft("Long separate two-hand pole shaft",1.191,.016,m["ash"]),
           loft("Forged socket artwork",[(1.075,.019,.018,0,0),(1.243,.027,.023,0,0),
                     (1.319,.019,.019,0,0)],m["iron2"],count=15)]
        poly=[(-.018,1.270),(.079,1.360),(.164,1.342),(.244,1.290),(.287,1.192),
              (.268,1.112),(.200,1.039),(.098,1.076),(.015,1.127)]
        f=[(x,-.017+.014*(x/.29)**2,z)for x,z in poly];b=[(x,-y,z)for x,y,z in f]
        axe=solid(mesh("Broad authored asymmetric axe face",f+b,
             [tuple(range(8,-1,-1)),tuple(range(9,18))]+[(j,(j+1)%9,9+(j+1)%9,9+j)for j in range(9)],
             m["weapon"],False),0,.004)
        o.extend((axe,tube("Bright visible crescent axe silhouette",f[1:8],.0071,m["lip"]),
                  tube("Sculpted face raised ridge",[(.01,-.025,1.21),(.110,-.029,1.216),
                       (.181,-.023,1.193),(.216,-.020,1.165)],.007,m["iron2"])))
        for a in o:a.data.transform(Matrix.Rotation(radians(-37),4,"Z"))
    else:
        o=[loft("Independent long two-hand sword grip",[(-.135,.019,.016,0,0),(-.092,.021,.016,0,0),
            (.168,.021,.016,0,0),(.259,.020,.017,0,0)],m["dark"],count=17),
           ellipsoid("Distinct drop sword pommel",(0,0,-.146),(.034,.025,.032),m["brass"]),
           tube("Swept independent sword crossguard",[(-.160,0,.250),(-.101,0,.282),(0,0,.283),
                 (.094,0,.282),(.161,0,.238)],.011,m["iron2"]),
           blade("Independent long twohander with central ridge",.280,1.317,.095,m["weapon"],m["lip"],.002)]
        for sg in (-1,1):
            o.append(tube("Separated decorative sword side branch",[(sg*.080,-.01,.31),(sg*.106,-.021,.352),
                         (sg*.103,-.019,.387)],.0075,m["iron2"]))
        for z in (-.102,-.052,.002,.052,.102,.152,.203):
            o.append(tube("Real winding seam of the long hilt",ringpoints(.021,.017,z,n=15),.0018,m["tan"],6))
    migrate_grip(r,o,"R")
    for face in (-1,1):
        bind(r,"spine",ribbon("Load-bearing visual leather equipment sling",
             [(-.176,.093*face,1.445),(-.097,.156*face,1.383),(.028,.168*face,1.263),
              (.167,.127*face,1.132)],.037,m["dark"],facing=(0,face,0)))
    def movement(r,action,i,alt):
        if action=="climb":
            # Full prop held by body sling; both hands are free for rungs.
            b=r.delta("spine");p=b@Vector((-.165,.234,1.045))
            axis=Vector((.55,.23,.803)) if g else Vector((-.57,.22,.791))
            r.set_prop("R",p,Vector((0,0,1)).rotation_difference(axis.normalized()))
            return
        if action=="death":return
        d=r.prop_delta("R");p=d@r.neutral_grip("R");axis=d.to_3x3()@Vector((0,0,1))
        k=(1,.88,.72,.46,.20,0)[i]
        if action in ("idle","walk","hit","ready"):
            h=(1,.72,.46,.22,.07,0)[i] if action=="hit" else 0
            v=Vector((.63,-.19+.25*h,.76)) if g else Vector((.61,-.22+.25*h,.77))
            if action=="ready":v=Vector((.49,-.52,.70))
            p.y-=.030
        elif action=="attack":
            goals=((.60,-.75,-.28),(.67,-.58,.47)) if g else ((.66,-.63,.38),(.75,-.57,-.35))
            v=axis.lerp(Vector(goals[bool(alt)]),k*.89)
            p.y-=.016*k;p.x+=.035*k;p.z+=(.050 if g else .014)*k if alt else 0
        else:return
        v=v.normalized();q=Vector((0,0,1)).rotation_difference(v)
        if g:
            n=q@Vector((-.6018,-.7986,0));want=Vector((-.52,-.57,.64))
            f=(want-v*want.dot(v)).normalized()
            twist=atan2(v.dot(n.cross(f)),n.dot(f))
            q=Quaternion(v,max(-.58,min(.58,twist))+.45)@q
        else:q=Quaternion(v,-.41)@q
        r.paired_grip("R",p,q,r.off_grip)
    r.pose_hook=movement

def build(r,role):
    if role not in ROLES:raise ValueError(role)
    m=matset();chest(r,m,role);headgear(r,m,role);weapons(r,m,role);return m
