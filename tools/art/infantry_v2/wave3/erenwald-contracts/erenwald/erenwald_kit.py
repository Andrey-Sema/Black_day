"""Original Erenwald melee kits, all dimensions in shared rest-pose meters."""
from math import cos, sin, pi, tau
from mathutils import Vector
import bpy

from erenwald_shapes import loft, path, ring, ball, stem, plate, rivets, mesh


ROLES = ("swordsman", "spearman", "pikeman", "rondashier", "militia")
BODIES = {
    "swordsman": dict(chest=1.0, hips=1.0, chin=0, armor="plate", hood="sallet", skirt="surcoat", weapon="sword"),
    "spearman": dict(chest=.93, hips=.955, chin=.014, armor="quilt", hood="felt cap", skirt="jerkin", weapon="spear"),
    "pikeman": dict(chest=1.01, hips=1.0, chin=-.002, armor="pike plate", hood="kettle", skirt="pike tabard", weapon="pike"),
    "rondashier": dict(chest=1.13, hips=1.07, chin=.016, armor="brigandine", hood="burgonet", skirt="brigandine skirt", weapon="sword"),
    "militia": dict(chest=.917, hips=.97, chin=.010, armor="roughspun", hood="peasant hood", skirt="patched jerkin", weapon="club"),
}


def make_figure(role, m):
    p = BODIES[role]
    head(role, m, p["hood"], p["chin"])
    body(role, m, p)
    limbs(role, m, p)
    blade(role,m,p["weapon"])
    if role == "rondashier":
        buckler(m)


def head(role, m, helmet, size):
    """Compact plane-based sculpt, not a sphere with floating stick eyes."""
    part="head"; skin=m["skin_brown" if role in ("militia","rondashier") else "skin"]
    skull=[
        (1.548,0,-.007,.050,.055),
        (1.560,0,-.008,.067,.067),
        (1.585,0,-.002,.074+size/6,.075),
        (1.615,0,.001,.081+size/5,.081),
        (1.644,0,.002,.082+size/4,.086),
        (1.676,0,.009,.078,.083),
        (1.710,0,.013,.076,.080),
        (1.735,0,.014,.067,.075),
        (1.759,0,.017,.047,.057),
        (1.770,0,.019,.022,.026),
    ]
    def face(x,y,z,a,i):
        fw=max(0,-sin(a)); Y=y-(.011 if i in (3,4) else .004)*fw**6
        Y-=.007*max(0,1-abs(abs(x)-.05)/.027)*fw if i==3 else 0
        return x,Y,z
    loft("Face · cheek planes and jaw",skull,skin,part,n=44,deform=face)
    loft("Neck · trapezius into padded collar", [(1.46,0,.005,.072,.055),(1.535,0,.009,.055,.053),(1.583,0,.012,.051,.043)],skin,part,n=26)
    loft("Nose · bridge and wings",[(1.618,0,-.085,.013,.009),(1.625,0,-.095,.021,.016),(1.638,0,-.100,.014,.016),(1.661,0,-.080,.011,.010),(1.675,0,-.073,.009,.005)],skin,part,n=20)
    path("Mouth · recessed lip line",[(-.024,-.078,1.597),(-.013,-.087,1.596),(0,-.088,1.598),(.014,-.086,1.597),(.024,-.077,1.598)],.0026,m["lip"],part,resolution=2)
    for side in (-1,1):
        x=side*.032
        ball("Eyesocket", (x,-.075,1.657),(.021,.006,.009),m["ink"],part,n=16,m=8)
        ball("Eye sclera", (x,-.080,1.657),(.013,.003,.0036),m["ivory"],part,n=16,m=8)
        ball("Small iris", (x+side*.003,-.083,1.657),(.004,.002,.004),m["ink"],part,n=12,m=8)
        path("Brow · stern fold",[(x-side*.018,-.075,1.675),(x-side*.009,-.083,1.675),(x,-.081,1.676),(x+side*.018,-.070,1.671)],.005,m["hair"],part)
        ball("Ear", (side*.081,.009,1.626),(.014,.023,.028),skin,part,n=16,m=10)
    if role in ("swordsman","rondashier","militia"):
        beard_len=.028 if role=="swordsman" else .040 if role=="rondashier" else .015
        loft("Beard · cheek stubble and chin taper",[
             (1.560-beard_len,0,-.040,.021,.029),(1.556,0,-.028,.053,.051),
             (1.578,0,-.015,.072,.071),(1.617,0,-.009,.076,.074)],m["hair"],part,
             n=32,rng=(pi,tau),cap=False)
        for side in (-1,1):
            path("Moustache",[(0,-.103,1.614),(side*.013,-.096,1.610),
                (side*.022,-.090,1.610),(side*.034,-.081,1.603)],.0055,m["hair"],part)
    if helmet == "sallet":
        loft("Sallet · asymmetrical forged shell",[
            (1.661,0,.027,.098,.107),(1.718,0,.016,.104,.113),(1.772,0,.022,.09,.096),
            (1.819,0,.018,.052,.061),(1.833,0,.015,.009,.016)],m["steel"],part,n=48,
             deform=lambda x,y,z,a,i:(x,y,z-((.09*max(sin(a),0)) if i==0 else 0)))
        brim=[]
        for j in range(32):
            a=pi+j*pi/31
            brim.append((.103*cos(a),.009+.125*sin(a),1.694+.009*abs(cos(a))))
        loft("Raised sallet brow", [(1.684,0,.010,.100,.112),(1.704,0,.010,.107,.132),(1.716,0,.014,.100,.116)],m["iron"],part,n=48,rng=(pi,tau),cap=False)
        path("Sallet · bright lip",brim,.003,m["edge"],part)
        for sign in (-1,1):
            plate("Cheekpiece · flared lower edge",[(sign*.096,-.033,1.685),(sign*.101,.016,1.678),(sign*.094,.041,1.604),
               (sign*.070,-.006,1.577),(sign*.077,-.035,1.621)],m["steel"],part)
            rivets("Visor pivot",[(sign*.103,-.022,1.690)],.010,m["bronze"],part)
    elif helmet == "kettle":
        loft("Kettle hat · deep brim",[(1.670,0,.008,.153,.137),(1.679,0,.010,.156,.145),(1.705,0,.005,.111,.109),
            (1.747,0,.013,.096,.096),(1.797,0,.017,.071,.073),(1.830,0,.017,.027,.029),(1.838,0,.018,.002,.002)],
            m["steel"],part,n=48,deform=lambda x,y,z,a,i:(x,y,z+(.017*(-sin(a)) if i<3 else 0)))
        path("Kettle brim rolled edge",[(.154*cos(a*tau/64),.008+.143*sin(a*tau/64),
             1.676-.017*sin(a*tau/64)) for a in range(64)],.004,m["edge"],part,True)
        ring("Leather chinstrap helmet seat", (0,.008,1.710),.107,.106,.004,m["iron"],part)
    elif helmet=="burgonet":
        loft("Burgonet · broad guard with comb",[(1.672,0,.021,.111,.125),(1.711,0,.019,.118,.125),
             (1.753,0,.017,.105,.106),(1.793,0,.021,.076,.085),(1.824,0,.024,.033,.061),
             (1.838,0,.031,.003,.040)],m["iron"],part,n=44)
        ring("Embossed bronze brim", (0,.015,1.684),.114,.133,.005,m["bronze"],part)
        path("Burgonet · raised steel comb",[(0,-.097,1.746),(0,-.070,1.801),(0,-.034,1.838),
               (0,.012,1.858),(0,.075,1.826),(0,.119,1.768)],.012,m["steel"],part)
        for q in (-1,1):
            plate("Burgonet · steel ear guard",[(q*.110,-.036,1.690),(q*.113,.054,1.683),
                (q*.097,.055,1.591),(q*.072,-.014,1.576),(q*.089,-.047,1.638)],m["steel"],part)
            path("Brass inlay ∙ front vertical engraving",[(q*.045,-.090,1.784),(q*.064,-.106,1.748),
                 (q*.082,-.103,1.718),(q*.092,-.079,1.707)],.0036,m["bronze"],part)
    elif helmet=="felt cap":
        loft("Felt cap · many-sided crown",[(1.691,0,.016,.105,.109),(1.716,.003,.014,.115,.120),
                (1.750,.006,.012,.089,.091),(1.779,.009,.012,.077,.078),(1.797,.009,.006,.046,.056)],
                m["felt"],part,n=40,wave=.065)
        ring("Felt cap ∙ rolled mended border",(0,.016,1.704),.111,.113,.011,m["leather"],part,.004)
        path("Felt seam",[(.005,-.097,1.721),(.009,-.079,1.747),(.012,-.060,1.776),(.016,-.033,1.793)],
             .0028,m["leather_worn"],part)
    else:
        loft("Hood · doubled wool and falling point",[(1.455,0,.026,.152,.103),(1.513,0,.036,.143,.113),
               (1.575,0,.039,.128,.121),(1.646,0,.032,.111,.129),(1.722,0,.024,.110,.134),
               (1.767,0,.027,.091,.103),(1.790,0,.033,.053,.071)],m["hood"],part,n=46,
             rng=(-.38,pi+.38),wave=.031,cap=False)
        for s in (-1,1):
            path("Hood binding · rolled weathered selvedge",[(s*.096,-.013,1.514),(s*.110,-.032,1.568),
                 (s*.113,-.054,1.636),(s*.097,-.078,1.698),(s*.057,-.090,1.744),(0,-.087,1.758)],
                   .007,m["leather_worn"],part)
        loft("Closed wool hood crown · overlapping its two sewn gores",
             [(1.740,0,.039,.074,.072),(1.775,0,.038,.079,.061),
              (1.799,0,.047,.055,.047),(1.814,0,.058,.026,.025),(1.819,0,.057,.009,.011)],
             m["hood"],part,n=28,wave=.026)
        loft("Hood Brow · bent forward and rolled under",[(1.710,0,-.032,.077,.070),
             (1.740,0,-.023,.092,.084),(1.773,0,-.003,.090,.071),(1.795,0,.022,.060,.053)],
             m["hood"],part,n=31,rng=(3.28,6.13),cap=False)
        path("Front hood brow underfold",[(-.079,-.065,1.722),(-.053,-.091,1.745),
             (-.019,-.102,1.755),(.022,-.104,1.752),(.060,-.091,1.742),(.079,-.064,1.722)],
             .0058,m["leather_worn"],part)
    if helmet not in ("peasant hood","felt cap"):
        for s in (-1,1):
            path("Chinstrap",[(s*.091,-.016,1.659),(s*.071,-.031,1.588),(s*.038,-.059,1.566),
                 (s*.002,-.064,1.558)],.006,m["leather"],part)


def body(role, m, p):
    a=p["chest"]; h=p["hips"]; armor=p["armor"]
    torso = [
        (.913,0,.016,.147*h,.110),(.966,0,.010,.151*h,.110),
        (1.037,0,.011,.133*a,.098),(1.108,0,.007,.142*a,.105),
        (1.197,0,0,.158*a,.115),(1.281,0,-.005,.180*a,.129),
        (1.372,0,-.008,.199*a,.140),(1.442,0,.003,.210*a,.112),
        (1.483,0,.005,.173*a,.091),(1.532,0,.008,.073,.069),
    ]
    torso_mat=m["ochre"] if role=="militia" else m["navy"]
    if role=="spearman":
        torso_mat=m["navy_dark"]
    loft("Wool · padded continuous body with hip overlap",torso,torso_mat,"spine",n=40,wave=.027)
    loft("Breeches · pelvic volume before the leg divide",[
        (.825,0,.018,.148*h,.108),(.876,0,.015,.188*h,.132),(.944,0,.016,.188*h,.136),(1.00,0,.014,.157*h,.119),
        (1.067,0,.012,.123*h,.095)],m["pants"],"pelvis",n=36,wave=.028)
    skirtmat={"swordsman":"navy","pikeman":"navy","rondashier":"navy_dark","spearman":"navy_dark","militia":"ochre"}[role]
    hem=.779 if role in ("swordsman","rondashier") else .838 if role=="pikeman" else .831
    skirt=[
        (hem,0,.018,.218*h,.155),(hem+.024,0,.018,.215*h,.150),
        (.929,0,.010,.194*h,.139),(1.025,0,.009,.143*h,.104),
        (1.073,0,.012,.138*h,.100)]
    cuts=[(-1.46,1.42),(1.71,4.62)]
    for i, region in enumerate(cuts):
        ff=.032 if role!="militia" else .057
        loft(("Right" if i else "Left")+" wool skirt · separate sewn fall",skirt,m[skirtmat],"pelvis",n=24,wave=ff,rng=region,cap=False)
        u0,u1=region
        for edge_a in (u0+.035,u1-.035):
            path("Skirt vertical selvedge", [(x+rx*cos(edge_a),y+ry*sin(edge_a),z+.005) for z,x,y,rx,ry in skirt],
                .005 if role!="militia" else .003,m["edging" if role!="militia" else "leather"],"pelvis")
        path("Hem tape along wool drape",[(.219*h*cos(u0+(u1-u0)*i/30),.016+.158*sin(u0+(u1-u0)*i/30),
             hem+.018+.006*cos((u0+(u1-u0)*i/30)*6)) for i in range(31)],.005,m["edging" if role!="militia" else "leather_worn"],"pelvis")
    if armor in ("plate","pike plate"):
        loft("Mail hauberk ∙ lower skirt, visible under laminar plates",[(.832,0,.00,.175,.123),
                (.915,0,.00,.167,.122),(1.040,0,.005,.143,.108),(1.213,0,.00,.158,.119),
                (1.412,0,-.002,.199,.130),(1.482,0,.005,.134,.099)],m["mail"],"spine",n=42)
        loft("Padded collar", [(1.444,0,.005,.144,.086),(1.512,0,.009,.085,.074),(1.537,0,.010,.078,.068)],
             m["linen"],"spine",n=32)
        loft("Mail throat · raised collar over steel and padded linen",
             [(1.470,0,.013,.102,.091),(1.488,0,.007,.101,.086),(1.528,0,.007,.081,.077)],
             m["mail"],"spine",n=34)
        from infantry_body import linked_mail
        for obj in (linked_mail("Interleaved actual iron rings at neck",[
                 (1.485,.100,.088,0,.008),(1.504,.093,.083,0,.008),(1.523,.085,.077,0,.008)],
                 m["iron"],pitch=.019,radius=.009),):
            obj["part"]="spine"
        front=[
           (1.059,0,.014,.137*a,.112),(1.109,0,.009,.136*a,.115),
           (1.205,0,.002,.148*a,.128),(1.327,0,-.006,.183*a,.155),(1.401,0,-.012,.192*a,.136),
           (1.460,0,.001,.160*a,.113),(1.493,0,.005,.085*a,.084)
        ]
        which= "Konrad steel · tapered ribbed breastplate" if role=="swordsman" else "Konrad steel · raised front rib cuirass"
        loft(which,front,m["steel"],"spine",n=42,rng=(pi+.18,tau-.18),cap=False,
              deform=lambda x,y,z,t,i:(x,y-.023*max(0,-sin(t))**12,z))
        path("Breastplate · soft central emboss", [(x,y-r-.019,z) for z,x,y,rx,r in front],
             .004 if role=="swordsman" else .0067,m["steel"],"spine")
        back=[(1.077,0,.013,.136*a,.107),(1.197,0,.006,.152*a,.118),(1.336,0,.00,.190*a,.129),
              (1.426,0,.008,.193*a,.125),(1.484,0,.00,.083*a,.079)]
        loft("Sculpted backplate ∙ articulated waist clearance",back,m["steel"],"spine",n=36,rng=(.18,pi-.18),cap=False)
        for s in (-1,1):
            path("Shoulder-to-chest fastening leather",[(s*.116,.070,1.456),(s*.126,.043,1.491),
                 (s*.123,-.038,1.475),(s*.126,-.099,1.433),(s*.121,-.127,1.389)],
                 .011,m["leather"],"spine")
            rivets("Shoulder strap brass rivet",[(s*.122,-.135,1.394),(s*.124,-.116,1.422)],.006,m["bronze"],"spine")
            if role=="swordsman":
                rng=(5.30,6.51) if s==1 else (2.90,4.12)
                loft("Coat · open front and long vertical tape",[
                  (.806,0,.010,.200,.140),(.913,0,.008,.184,.133),(1.028,0,.008,.152,.117),(1.196,0,.00,.174,.131),
                  (1.353,0,.002,.202,.148),(1.453,0,.004,.211,.118),(1.483,0,.005,.170,.094)],
                  m["navy"],"spine",n=14,rng=rng,cap=False,wave=.038)
                pth=[(s*.116,-.120,.812),(s*.099,-.098,1.030),(s*.108,-.112,1.196),
                     (s*.123,-.137,1.358),(s*.125,-.103,1.454),(s*.103,-.091,1.483)]
                path("Surcoat · visible lower piping",pth,.007,m["edging"],"spine")
        if role=="swordsman":
            # Long blue back panel set over the steel and not over the player's arm.
            loft("Surcoat · falling back and shoulder lines",[
                 (.797,0,.029,.186,.142),(.942,0,.015,.186,.148),(1.070,0,.003,.155,.132),
                 (1.206,0,.006,.180,.142),(1.383,0,.006,.196,.152),(1.447,0,.006,.194,.143),
                 (1.500,0,.006,.085,.089)],
                 m["navy"],"spine",n=26,rng=(.36,pi-.36),cap=False,wave=.037)
            for s in (-1,1):
                path("Coat back reinforced vertical seam",
                     [(s*.066,.133,.830),(s*.055,.136,1.000),(s*.062,.145,1.193),
                      (s*.069,.151,1.371),(s*.065,.125,1.456)],.0045,m["edging"],"spine")
        for i in range(3):
            z=1.043-i*.048
            r=.149+i*.012
            for s in (-1,1):
                reg=(4.84,5.88) if s==1 else (3.53,4.61)
                loft("Separate fauld tongue %s-%s"%(s,i),[(z-.044,0,.014,r,.112+i*.007),(z,0,.014,r-.010,.117+i*.003)],
                     m["steel"],"pelvis",n=16,rng=reg,cap=False)
                path("Fauld rollover",[(r*cos(reg[0]+(reg[1]-reg[0])*j/20),.011+(.112+i*.007)*sin(reg[0]+(reg[1]-reg[0])*j/20),
                      z-.041) for j in range(21)],.0037,m["edge"],"pelvis")
    elif armor=="brigandine":
        loft("Brigandine · indigo shell over chest and scapula", [
             (1.055,0,.009,.143,.11),(1.151,0,0,.165,.123),(1.295,0,-.008,.213,.149),
             (1.390,0,.004,.227,.152),(1.468,0,.011,.186,.122),(1.523,0,.009,.078,.074)],
             m["navy"],"spine",n=44,wave=.023)
        for row in range(5):
            z=1.120+.068*row
            w=.151+.014*min(row,3); d=.121+.008*min(row,3)
            pts=[(w*cos(t*tau/16),.002+d*sin(t*tau/16),z+.004*cos(t*tau/16*3)) for t in range(16)]
            rivets("Closed brigandine rivet courses · %d"%(row+1),pts,.0058,m["bronze"],"spine")
        for z in (1.187,1.307,1.411):
            path("Brigandine buckle leather", [(-.11,-.119,z),(-.046,-.146,z),(.040,-.146,z),(.102,-.122,z)],
                 .011,m["leather"],"spine")
            path("Brigandine brass buckle", [(-.033,-.157,z-.010),(.003,-.157,z-.010),(.003,-.157,z+.010),(-.033,-.157,z+.010)],
                 .004,m["bronze"],"spine",True)
        for z in (1.474,1.489):
            ring("Mail gorget seam",(0,.003,z),.116-(z-1.474)*2,.087,.008,m["mail"],"spine")
    else:
        # Sparse real cloth seams and repairs rather than invented coats of arms.
        for s in (-1,1):
            for t in range(4):
                x=(.021+.028*t)*s
                path("Stitched gambeson channel",
                     [(x*.8,-.102,1.073),(x,-.119+.016*t,1.218),(x*1.13,-.145+.009*t,1.361),
                      (x*1.05,-.106+.007*t,1.447)],.0029,m["leather_worn" if role=="militia" else "navy_dark"],"spine")
        if role=="spearman":
            coords=[(-.056,-.108,1.077),(.060,-.108,1.077),(.066,-.133,1.351),
                    (.096,-.106,1.459),(.068,-.046,1.502),(-.069,-.046,1.502),(-.097,-.106,1.459),(-.067,-.133,1.351)]
            plate("Exposed quilted flax center panel",coords,m["linen"],"spine",.005,.006)
            for i in range(4):
                z=1.212+i*.058
                path("Front lace cross", [(-.028,-.141,z),(.018,-.144,z+.019),(-.018,-.152,z+.034)],.003,m["leather_worn"],"spine")
        else:
            plate("Irregular elbow-less chest repair",[(.068,-.117,1.131),(.132,-.092,1.155),(.133,-.106,1.239),(.081,-.132,1.228)],
                  m["leather_worn"],"spine",.004,.003)
    if role=="militia":
        # Repairs stitched over underlying brown cloth, rather than transparent doodles.
        for s in (-1,1):
            rr=(3.07,4.29) if s<0 else (5.30,6.38)
            loft("Militia wool coat side panels beneath patched body",
                 [(.847,0,.012,.189,.137),(.940,0,.009,.177,.133),(1.088,0,.005,.147,.114),
                  (1.241,0,-.002,.163,.123),(1.378,0,.003,.186,.142)],
                 m["navy"],"spine",n=15,rng=rr,cap=False,wave=.055)
    if role in ("spearman","militia"):
        fab=m["felt"] if role=="spearman" else m["hood"]
        loft("Rolled hood at the shoulders" if role=="spearman" else "Working militia shoulder mantle",
             [(1.411,.0,.024,.192,.106),(1.447,0,.021,.199,.108),
              (1.472,0,.020,.165,.101),(1.511,0,.007,.112,.081),(1.542,0,.007,.078,.072)],
             fab,"spine",n=34,wave=.072,rng=(5.77,8.08),cap=False)
        for q in (-1,1):
            path("Shoulder mantle folded hem",[(q*.055,-.091,1.505),(q*.097,-.086,1.470),
                (q*.145,-.077,1.447),(q*.169,-.061,1.430)],.009,
                 m["edging" if role=="spearman" else "hood"],"spine")
    belt_z=1.063
    loft("Broad belt ∙ layered leather over both foundations",
         [(belt_z-.025,0,.010,.148*h,.116),(belt_z-.021,0,.010,.152*h,.118),
          (belt_z+.027,0,.011,.150*h,.116),(belt_z+.030,0,.012,.145*h,.111)],
         m["leather"],"pelvis",n=40)
    for z in (belt_z-.018,belt_z+.022):
        ring("Worn belt edge",(0,.010,z),.151*h,.117,.0036,m["leather_worn"],"pelvis")
    buckle=[(-.029,-.112,belt_z-.016),(.029,-.112,belt_z-.016),(.029,-.112,belt_z+.021),(-.029,-.112,belt_z+.021)]
    path("Belt buckle · brass rectangular frame",buckle,.0057,m["bronze"],"pelvis",True)
    path("Belt buckle tongue",[(-.017,-.119,belt_z+.005),(.023,-.119,belt_z+.007)],.0037,m["iron"],"pelvis")
    # Scabbard belongs to pelvis, while the actual weapon is separately parented to a grip.
    if role in ("swordsman","rondashier"):
        E=(.207,.048,1.081); T=(.304,.311,.389 if role=="swordsman" else .518)
        stem("Sword scabbard ∙ leather over ash boards",E,T,.039,.022,m["leather"],"pelvis",n=16)
        b=tuple(Vector(E).lerp(Vector(T),.081))
        stem("Scabbard throat ferrule",E,b,.043,.041,m["bronze"],"pelvis",n=18)
        stem("Scabbard chape",tuple(Vector(E).lerp(Vector(T),.94)),T,.027,.021,m["iron"],"pelvis",n=16)
        path("Scabbard slider strap",[(.100,.059,1.073),(.147,.057,1.035),(.208,.062,1.014)],
              .016,m["leather_worn"],"pelvis")
    else:
        ball("Utility pouch · saddle stitched",(.155,.059,1.005),(.062,.060,.068),m["leather"],"pelvis")
        path("Utility pouch folding flap",[(.118,.097,1.034),(.153,.115,1.013),(.190,.095,1.034)],.006,
             m["leather_worn"],"pelvis")
        rivets("Utility pouch latch",[(.154,.119,1.016)],.008,m["bronze"],"pelvis")


def along(bone, fn):
    """Make one or several primitives whose local Z is the segment's physical axis."""
    from infantry_rig import REST
    from mathutils import Matrix
    a,b,_=REST[bone]
    matrix=Matrix.Translation(a)@(b-a).to_track_quat("Z","Y").to_matrix().to_4x4()
    before={o.name for o in bpy.context.collection.objects}
    fn((b-a).length)
    for o in bpy.context.collection.objects:
        if o.name not in before:
            o.matrix_basis=matrix @ o.matrix_basis


def limbs(role, m, p):
    from infantry_rig import REST
    for side in ("R","L"):
        sign=-1 if side=="R" else 1
        thigh="thigh."+side; shin="shin."+side; foot="foot."+side
        upper="upper_arm."+side; lower="forearm."+side
        def clothed_thigh(length):
            if role in ("swordsman",):
                loft("Steel thigh guard · separate leather suspension under skirt",
                     [(.127,0,0,.107,.102),(.233,0,0,.105,.095),(.338,0,0,.086,.082)],
                     m["steel"],thigh,n=15,rng=(3.35,6.12),cap=False,wave=.015)
            elif role=="pikeman":
                for start in (3.7,4.2,4.7,5.2,5.7,6.2):
                    loft("Paned blue-and-linen pike breeches",[(.035,0,0,.113,.100),
                         (.138,0,0,.113,.101),(.221,0,0,.103,.098),(.275,0,0,.094,.090)],
                         m["linen"],thigh,n=5,rng=(start,start+.17),cap=False)
            elif role=="militia":
                # Two tone patch, not a second pair of legs.
                loft("Mended cloth knee",[(length-.12,0,.006,.095,.093),(length-.034,0,.006,.085,.083),
                       (length+.001,0,.005,.083,.082)],m["felt"],thigh,n=18,rng=(.1,1.91),cap=False)
        along(thigh,clothed_thigh)
        def wrapped_shin(length):
            if role in ("swordsman","pikeman"):
                loft("Greave · rolled edges, heel free",
                     [(.050,0,.001,.093,.090),(.108,0,.001,.094,.092),(.182,0,.002,.095,.093),
                      (.289,0,.003,.075,.072),(length-.093,0,.001,.066,.066)],
                     m["steel"],shin,n=20,rng=(3.35,6.12),cap=False)
                ball("Poleyn · joint plate encloses front of knee",(0,-.068,.006),(.071,.034,.060),m["iron"],shin,n=20,m=10)
                path("Greave edge highlight",[(0,-.091,.059),(0,-.096,.141),(0,-.083,.239),(0,-.067,length-.093)],
                     .003,m["edge"],shin)
            else:
                for i in range(4):
                    z=.198+i*.035
                    ring("Leg wrap · overlapping leather braid",(.002,.003,z),.092-(z-.198)*.26,.087-(z-.198)*.24,
                         .009,m["leather_worn" if role!="rondashier" else "leather"],shin,.004,30)
        along(shin,wrapped_shin)
        x=sign*.142
        boot=[
             (.001,x,-.059,.062,.134),(.017,x,-.059,.063,.136),
             (.046,x,-.068,.062,.132),(.080,x,-.067,.057,.119),
             (.115,x,-.034,.044,.089),(.155,x,-.008,.059,.065),
             (.218,x,-.005,.063,.067),(.242,x,-.006,.063,.067),
        ]
        loft("Boot · rounded toe, broad sole, solid heel",boot,m["leather" if role in ("militia","spearman") else "boot_black"],foot,n=32,
             deform=lambda x,y,z,a,i:(x+sign*.008*max(0,-sin(a)) if i<4 else x,y,z),
             wave=.016)
        ring("Boot sole stitching",(x,-.059,.024),.063,.137,.0045,m["leather_worn"],foot,.002)
        ring("Turned boot rim",(x,-.006,.238),.063,.067,.006,m["leather_worn"],foot)
        for t in (-1,1):
            path("Upper boot seam",[(x+t*.033,-.059,.194),(x+t*.038,-.094,.116),
               (x+t*.047,-.127,.078),(x+t*.026,-.206,.056)],.003,m["leather_worn"],foot)
        if role in ("swordsman","rondashier"):
            path("Senior ankle strap",[ (x-.043,-.033,.167),(x-.030,-.068,.163),
                (x+.028,-.068,.163),(x+.044,-.032,.164)], .009,m["leather"],foot)
            rivets("Buckled ankle left pin",[(x+.026,-.079,.165)],.008,m["bronze"],foot)
        def sleeve(length):
            cloth="navy" if role in ("swordsman","pikeman") else "linen" if role=="spearman" else "navy_dark"
            rad=.096 if role=="pikeman" else .071 if role in ("militia","spearman") else .081
            cover=[(-.043,0,0,.060,.059),(.007,0,0,rad,.083),(.060,0,.005,rad*1.045,.088),
                   (.128,0,0,rad*.81,.065),(length-.047,0,-.003,.048,.048),(length+.026,0,0,.043,.043)]
            loft("Upper sleeve · roomy shoulder to bent elbow",cover,m[cloth],upper,n=32,wave=.085 if role=="pikeman" else .051)
            if role=="pikeman":
                for a in (.12,1.06,2.10,3.10,4.07,5.15):
                    loft("Pike sleeve · stitched linen slash",
                         [(.004,0,0,.091,.086),(.061,0,.006,.109,.102),
                          (.109,0,.006,.095,.086),(.147,0,0,.071,.066)],
                         m["linen"],upper,n=7,rng=(a,a+.24),cap=False,wave=.022)
            if role in ("rondashier","swordsman"):
                for a in range(3 if role=="rondashier" else 2):
                    z=-.024+a*.072
                    rx=(.095 if role=="rondashier" else .081)-a*.008
                    loft("Sp articulated shoulder lame · %d"%(a+1),[(z,0,.002,rx*.87,.087),(z+.030,0,.003,rx,.092-a*.006),
                         (z+.086,0,.004,rx*.96,.083-a*.007)],m["steel"],upper,n=23,rng=(-1.2,2.38),cap=False)
                loft("Mail elbow guard over sleeve",[(length-.086,0,-.002,.057,.056),(length-.038,0,0,.052,.051),
                       (length+.022,0,.001,.047,.047)],m["mail"],upper,n=28)
        along(upper,sleeve)
        def bracer(length):
            cm=m["linen"] if role=="spearman" else m["navy_dark"]
            loft("Forearm sleeve · roomy elbow into wrist",
                [(-.026,0,0,.045,.045),(.012,0,.001,.052,.052),(.068,0,.004,.048,.049),(.149,0,.0,.037,.040),
                (length+.008,0,.0,.030,.031)],cm,lower,n=28,wave=.089)
            if role in ("swordsman","rondashier","pikeman"):
                loft("Vambrace · open-ended shaped metal over wool",[(.048,0,.006,.052,.053),(.098,0,.005,.050,.048),
                   (.181,0,.001,.039,.042),(length-.025,0,0,.033,.037)],m["steel"],lower,n=23,rng=(.14,2.84),cap=False)
                ring("Forearm leather wrist strap",(0,0,length-.049),.037,.04,.007,m["leather"],lower,n=28)
            else:
                for z in (.048,.076):
                    # Folded lower sleeve under the joint; trim follows forearm
                    # bone and does not instantiate an imitation second elbow.
                    path("Friction fold on unfinished wool / linen",
                         [(-.035,-.032,z),(-.014,-.047,z-.008),(.009,-.050,z-.011),
                          (.037,-.033,z+.001)],.0027,m["felt" if role=="militia" else "seam_linen"],lower)
                loft("Rolled rough cuff",[(length-.062,0,0,.040,.039),(length-.045,0,0,.042,.041),
                           (length-.017,0,0,.034,.034)],m["leather_worn"],lower,n=26,wave=.031)
        along(lower,bracer)


def diamond_blade(title, levels, m, part):
    vs=[]; fs=[]
    for row,(z,c,w,d) in enumerate(levels):
        vs += [(c-w,0,z),(c,-d,z),(c+w,0,z),(c,d,z)]
        if row:
            i=4*(row-1)
            fs += [(i+k,i+(k+1)%4,i+4+(k+1)%4,i+4+k) for k in range(4)]
    fs += [(0,3,2,1),tuple(range(len(vs)-4,len(vs)))]
    ob=mesh(title,vs,fs,m["steel"],part,False)
    ob.data.materials.append(m["edge"])
    for p in ob.data.polygons:
        p.material_index=int(p.index%4 in (0,3))
    return ob


def blade(role,m,weap):
    part="prop.R"
    if weap=="sword":
        stem("Sword leather grip · separate weapon socket",(0,0,-.078),(0,0,.102),.015,.013,m["leather"],part,n=16)
        helix=[]
        for j in range(65):
            a=tau*j/8
            helix.append((.014*cos(a),.014*sin(a),-.068+.153*j/64))
        path("Helical leather wrap",helix,.0027,m["leather_worn"],part)
        ball("Counterweighted pommel", (0,0,-.091),(.037,.021,.028),m["iron"],part,n=28,m=14)
        ball("Pommel medal", (0,-.019,-.091),(.020,.005,.017),m["bronze"],part,n=24,m=10)
        path("Hilt crossguard ∙ kept away from the knuckles",[
            (-.124,.012,.125),(-.102,0,.108),(-.071,0,.094),(-.024,0,.098),
            (.024,0,.098),(.073,0,.098),(.099,-.006,.114),(.120,-.006,.128)],
            .010,m["iron"],part,resolution=4)
        for q in (-1,1):
            ball("Quillon flare",(q*.119,0,.128),(.014,.011,.012),m["bronze"],part,n=16,m=8)
        end=.84 if role=="swordsman" else .71
        diamond_blade("Arming sword · tapered diamond section",[(.098,0,.022,.007),(.138,0,.029,.0076),
             (.286,0,.026,.0062),(.589,0,.019,.0051),(end-.085,0,.012,.0041),(end,0,.0004,.0004)],m,part)
        path("Forged fuller",[(0,-.0078,.156),(0,-.0067,.292),(0,-.0057,.475),(0,-.0049,end-.142)],
             .0026,m["iron"],part)
    elif weap in ("pike","spear"):
        low,high=(-.697,1.035) if weap=="pike" else (-.455,.715)
        # The short infantry spear has a practical 32–35 mm visible ash shaft.
        # This remains grain, not an emissive outline or team mask.
        thick = weap=="spear"
        stem("Long tapered ash haft", (0,0,low),(0,0,high),.016 if thick else .0125,
             .0174 if thick else .014,m["sapwood" if thick else "bone"],part,n=18)
        stem("Pole iron buttshoe",(0,0,low-.045),(0,0,low+.004),.0088,
             .017 if thick else .0131,m["iron"],part,n=16)
        stem("Pole head socket and langets",(0,0,high-.118),(0,0,high+.020),
             .0195 if thick else .0162,.024,m["iron"],part,n=18)
        for q in (-1,1):
            path("Polehead strap",[(q*.011,.006,high-.177),(q*.016,.006,high-.098),(q*.018,.007,high)],
                 .0028,m["iron"],part)
        facts=[(high-.007,0,.018,.007),(high+.038,0,.035 if weap=="spear" else .020,.0068),
               (high+.100,0,.036 if weap=="spear" else .019,.0059),
               (high+.16,0,.017 if weap=="spear" else .011,.004),(high+.21,0,.001,.001)]
        diamond_blade("Distinct leaf spearhead" if weap=="spear" else "Long narrow diamond pikehead",facts,m,part)
    elif weap=="club":
        loft("Elm club · weighted faceted knot",[
             (-.090,0,0,.020,.020),(-.035,0,0,.017,.016),(.121,-.01,.003,.023,.020),(.290,-.014,.014,.036,.032),
             (.430,-.031,.021,.050,.049),(.552,-.032,.024,.050,.049),(.591,-.021,.019,.039,.039),(.624,-.024,.009,.021,.021)],m["wood"],part,n=23,wave=.075)
        ball("Outward elm knot",(-.074,.022,.451),(.026,.026,.030),m["leather_worn"],part,n=18,m=11)
        for i in range(3):
            ring("Iron club strengthening band",(-.024,.019,.431+i*.052),.051,.049,.006,m["iron"],part,.004,26)
        stem("Hand-wrapped club handle",(0,0,-.062),(-.005,.002,.081),.022,.021,m["leather"],part,n=16)


def buckler(m):
    """Steel rondache, laminated interior, bar and a separate wrist through the back grip."""
    from mathutils import Matrix
    part="prop.L"
    transform=Matrix.Translation((.015,-.076,.025)) @ Matrix.Rotation(pi/2,4,"X")
    before={ob.name for ob in bpy.context.collection.objects}
    A=.231
    loft("Rondache · bowl-curved hard leather and steel face",
         [(0,0,0,A,A*.977),(.011,0,0,A,A*.977),(.025,0,0,.211,.208),
          (.038,0,0,.175,.175),(.059,0,0,.100,.100),(.076,0,0,.018,.017)],
         m["steel"],part,n=64,wave=.009)
    ring("Rondache · turned and peened steel edge",(0,0,.012),A,A*.977,.009,m["edge"],part,n=64)
    ring("Ring of steel relief",(0,0,.041),.174,.173,.0033,m["iron"],part,n=52)
    rivets("Peened shield seam rivets",[(.207*cos(i*tau/20),.205*sin(i*tau/20),.028) for i in range(20)],.0055,m["bronze"],part)
    loft("Forged shield boss · rounded riveted dome",[(.057,0,0,.089,.089),(.063,0,0,.096,.095),
        (.080,0,0,.078,.078),(.104,0,0,.069,.069),(.130,0,0,.039,.039),(.139,0,0,.007,.007)],m["iron"],part,n=48)
    ring("Boss trim",(0,0,.068),.089,.089,.0049,m["bronze"],part)
    loft("Oak lining behind metal face",[(-.012,0,0,.215,.211),(-.006,0,0,.221,.217),(.002,0,0,.221,.217)],m["wood"],part,n=48)
    for x in (-.138,-.070,.0,.070,.138):
        L=(.202**2-x**2)**.5
        path("Oak lining board seam",[(x,-L,-.013),(x,L,-.013)],.003,m["iron"],part)
    path("Rondache leather handle ∙ spaced from back",[(-.065,-.015,-.014),(-.051,-.014,-.074),
         (0,-.015,-.074),(.052,-.015,-.074),(.069,-.015,-.014)],.010,m["leather"],part)
    path("Shield secondary loop",[(.105,-.066,-.015),(.120,-.041,-.051),(.117,.041,-.051),(.104,.064,-.016)],
           .017,m["leather_worn"],part)
    for ob in bpy.context.collection.objects:
        if ob.name not in before:
            ob.matrix_basis=transform @ ob.matrix_basis
