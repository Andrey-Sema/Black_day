"""Sarven senior infantry: original editable geometry, shared Black Day rig."""
from __future__ import annotations
import math
from math import cos, pi, sin, tau
from pathlib import Path
import sys
import bpy
from mathutils import Matrix, Quaternion, Vector

ROOT=Path(__file__).resolve().parent
sys.path[:0]=[str(ROOT.parent),str(ROOT.parent.parent/"rig")]
from union_kit import (blade,bind,details,ellipsoid,helmet,loft,mail_panel,materials,
                       mesh,migrate_grip,plate_panel,ribbon,ringpoints,shaft,tone,tube)

ROLES=("swordmaster","drill_captain","war_captain")


def assets():
    m=materials()
    m.update({
        "cloak":tone("TEAM_officer_drab_wool","363635","6d6861",.76,scale=19,bump=.0014,weave=True,team=1),
        "piping":tone("TRIM_officer_weave","736d54","c1b39a",.71,scale=42,bump=.0011,weave=True,team=2),
        "gunmetal":tone("recessed_darkened_iron","242a2c","5d6464",.53,.51,scale=31,bump=.00059),
        "foldedgold":tone("gilt_and_scuffed_rims","694523","c7a66a",.43,.58,scale=35,bump=.00043),
        "feather":tone("quill_vane","b5a173","e5cda5",.69,scale=40,bump=.0011),
        "darkfeather":tone("dark_plume_vane","49272a","824e40",.67,scale=38,bump=.0012),
        "patch":tone("natural_badge_cotton","746752","c4b88d",.77,scale=36,bump=.0014,weave=True),
        "dress":tone("Fixed_officer_split_livery","302629","655048",.77,scale=29,bump=.0014,weave=True),
        "heritage_sash":tone("Leave_sash_the_house_gold","86713e","ccad71",.73,scale=37,bump=.0011,weave=True),
    })
    return m


def add_solid(obj,thickness=.011,bev=0):
    mod=obj.modifiers.new("Historic layered thickness","SOLIDIFY")
    mod.thickness=thickness
    if bev:
        mod=obj.modifiers.new("Worn lips","BEVEL")
        mod.width=bev
        mod.segments=2
    return obj


def feather(rig,m,start,tip,width,bright=False):
    """Quill and actual feather vane with separate cut barbs."""
    pos=[]
    for i in range(20):
        q=i/19
        x=(1-q)*start[0]+q*tip[0]+.043*sin(q*pi)
        y=(1-q)*start[1]+q*tip[1]+.031*sin(q*pi)
        z=(1-q)*start[2]+q*tip[2]+.091*sin(q*pi)
        pos.append((x,y,z))
    mat=m["feather"] if bright else m["darkfeather"]
    quill=m["patch"] if bright else m["tan"]
    bind(rig,"head",tube("Tapered feather shaft",pos,.0031,quill,5))
    verts=[];f=[]
    for i,p in enumerate(pos):
        t=i/(len(pos)-1)
        r=max(.001,width*(sin(pi*t)**1.1))
        d=1 if i%4 else .80
        verts.extend([(p[0]-r*d,p[1]-.09*r,p[2]-.36*r),
                      (p[0],p[1]-.006,p[2]),
                      (p[0]+.71*r,p[1]+.11*r,p[2]+.24*r)])
    for i in range(len(pos)-1):
        for j in range(2):
            i0=i*3+j
            f.append((i0,i0+1,i0+4,i0+3))
    bind(rig,"head",add_solid(mesh("Segmented vanes",verts,f,mat),.0022))
    for i in range(4,len(pos)-4,3):
        p=pos[i]; side=-1 if i%2 else 1
        r=width*sin(pi*i/(len(pos)-1))
        dest=(p[0]+r*.91*side,p[1]+.001,p[2]+r*.32*side)
        bind(rig,"head",tube("Feather barb seam",[p,dest],.0008,quill,4))


def headgear(r,m,role):
    H=lambda o:bind(r,"head",o)
    if role=="swordmaster":
        helmet(r,m,"swordsman")
        feather(r,m,(-.022,.002,1.831),(-.179,.181,1.754),.064,False)
        feather(r,m,(-.006,.021,1.837),(-.126,.157,1.771),.053,False)
        feather(r,m,(.009,.031,1.825),(-.090,.148,1.739),.035,False)
        H(tube("Swordmaster's raised brass crest channel",
               [(0,-.061,1.792),(0,-.031,1.838),(0,.026,1.846),(.012,.097,1.820)],
               .0081,m["foldedgold"]))
        for i in range(5):
            a=tau*i/5
            H(ellipsoid("Helmet balance screw",(-.108-.002*cos(a),.037+.006*sin(a),1.665+.007*cos(a)),
                        (.0048,.006,.0045),m["brass"],14,7))
    elif role=="drill_captain":
        H(loft("Fulled, creased civic drill hat",[(1.686,.122,.111,.008,0),
               (1.724,.137,.123,.018,-.006),(1.767,.143,.120,.016,-.014),
               (1.801,.112,.096,.013,-.023),(1.817,.023,.029,.003,-.026)],
               m["cloak"],wave=.071))
        points=[(.173*sin(a),.008-.153*cos(a),1.694+.021*cos(a)+.014*sin(a))
                for a in (tau*i/55 for i in range(55))]
        inner=[(x*.70,y*.74,z+.009) for x,y,z in points]
        H(add_solid(mesh("Gently pitched turned hat brim",inner+points,
               [(i,(i+1)%55,55+(i+1)%55,55+i) for i in range(55)],m["cloak"]),.009))
        H(tube("Cloth covered folded hat edge",points+points[:1],.0051,m["piping"]))
        H(tube("Retaining hat band",ringpoints(.135,.119,1.726,(-.005,.017)),.0093,m["dark"]))
        H(ellipsoid("Open wrought plume catch",(.123,.017,1.729),(.012,.017,.024),m["brass"]))
        feather(r,m,(.126,.030,1.735),(.166,.137,1.872),.063,True)
        feather(r,m,(.120,.040,1.742),(.082,.174,1.838),.041,True)
    else:
        helmet(r,m,"rondashier")
        def visor_arc(z,rad,pitch=0):
            return [(rad*sin(a),-.010-(rad*.986)*cos(a),
                     z+pitch*sin(a)*sin(a)) for a in (-1.48+2.96*i/30 for i in range(31))]
        upper=visor_arc(1.684,.118,-.013)
        upperlow=visor_arc(1.665,.119,-.011)
        jawlow=visor_arc(1.587,.103,.038)
        jawhigh=visor_arc(1.646,.121,-.002)
        for name,a,b in [('Helmet eye plate',upperlow,upper),('Lower pierced visor',jawlow,jawhigh)]:
            H(add_solid(mesh(name,a+b,[(i,i+1,31+i+1,31+i) for i in range(30)],m["gunmetal"]),.013,.003))
        H(tube("Ground steel edge round brow",upperlow,.0047,m["edge"]))
        H(tube("Pinned jaw lip",jawlow,.005,m["iron"]))
        # Dark shape dots read as vents, no glowing dots or severe geometry.
        for x,z in [(-.073,1.634),(-.043,1.625),(-.014,1.616),(.019,1.617),(.050,1.627),(.076,1.636)]:
            H(ellipsoid("Recessed visor vent",(x,-.129+.32*x*x,z),(.007,.005,.004),m["charcoal"],16,7))
        H(tube("Hammered broad helm crown seam",
               [(0,-.096,1.756),(0,-.070,1.786),(0,-.041,1.800),
                (0,.027,1.814),(0,.087,1.774)],.0064,m["gunmetal"]))
        H(tube("Dark folding brow rim",visor_arc(1.691,.123,-.015),.0073,m["iron"]))


def soft_coat(r,m,role):
    S=lambda o:bind(r,"spine",o)
    P=lambda o:bind(r,"pelvis",o)
    # The rear seat is cut as a continuous facing outside the base pelvis.
    # Lateral joints are under overlapping tails rather than painted in.
    S(loft("Layered officer foundation",[(1.012,.174,.111,0,0),(1.114,.179,.119,0,0),
      (1.281,.206,.139,.006,0),(1.418,.216,.115,.008,0),(1.464,.198,.104,0,0),
      (1.518,.083,.067,.003,0)],m["body"],wave=.026))
    P(tube("Wrap belt with dyed welting",ringpoints(.182,.126,1.065),.016,m["dark"]))
    P(tube("Overlapping belt seam",ringpoints(.184,.132,1.076),.0045,m["tan"]))
    P(ellipsoid("Officer bronze fastening",(.051,-.139,1.067),(.034,.015,.021),m["foldedgold"]))
    edge={"swordmaster":.782,"drill_captain":.704,"war_captain":.805}[role]
    rear=[(edge,.217,.177,.020,0),(edge+.059,.224,.185,.022,0),
          (.933,.218,.181,.025,0),(.998,.200,.160,.015,0),(1.076,.174,.124,.0,0)]
    P(add_solid(loft("Continuous rear garment facing",rear,m["dress"] if role!="war_captain" else m["cloak"],
           a0=1.59,a1=4.61,count=33,wave=.029,cap=False),.011))
    P(tube("Rear coat bound hem",ringpoints(.217,.177,edge,(0,.020),1.59,4.61),.0045,m["piping"]))
    for code,a,b in (("L",.194,2.29),("R",3.98,6.09)):
        z=edge-.045 if code=="L" and role=="drill_captain" else edge+.012
        sect=[(z,.207,.145,.011,0),(z+.065,.215,.153,.009,0),
              (.957,.200,.144,.002,0),(1.067,.175,.124,0,0)]
        cape=loft("Vented fitted coat side "+code,sect,m["cloak"],a0=a,a1=b,cap=False,wave=.052)
        for o in [cape,tube("Tailoring stripe at vent hem",
                            ringpoints(.208,.146,z,(0,.010),a,b),.0045,m["piping"])]:
            w={v.index:min(.71,max(0.,(1.007-v.co.z)/(1.007-z)*.71)) for v in o.data.vertices}
            r.add_weighted_mesh(o,{"pelvis":{i:1-v for i,v in w.items()},"thigh."+code:w})
        add_solid(cape,.012)
    if role in ("swordmaster","war_captain"):
        depth=1.17 if role=="war_captain" else 1.02
        # Broad left collar + mantle wrapping behind fixed torso. It does
        # not follow or fuse with the forearm and leaves both armpits open.
        hem=1.380 if role=="war_captain" else 1.035
        layers=[(hem,.235*depth,.146,.013,0)]
        if role=="swordmaster":
            layers.append((1.268,.234,.151,.018,0))
        layers.extend([(1.411,.231*depth,.146,.018,0),
                       (1.468,.179*depth,.109,.008,0),(1.518,.096,.082,.003,0)])
        if role=="war_captain":
            mantle=loft("Short shoulder mantle exposes metal backplate",
                layers,m["cloak"],a0=1.55,a1=4.69,cap=False,count=33,wave=.060)
            S(add_solid(mantle,.014))
            S(tube("Selvedge above independent backplate",ringpoints(.235*depth,.149,hem,
                   (0,.013),1.55,4.69),.005,m["piping"]))
        else:
            # Tailored, left-pinned *half* cloak with an asymmetric cut
            # across the back. No common rectangular dyed torso block.
            v=[(-.187,.066,1.471),(-.132,.162,1.445),(-.005,.170,1.435),
               (.116,.128,1.475),(.162,.166,1.393),(.132,.190,1.275),
               (.103,.207,1.135),(.069,.194,.959),(-.017,.197,.903),
               (-.125,.196,1.009),(-.191,.182,1.160),(-.216,.128,1.334),
               (-.035,.190,1.282),(-.019,.219,1.152),(.025,.221,1.021)]
            f=[(0,1,12,11),(1,2,12),(2,3,4,12),(4,5,12),(5,6,13,12),
               (6,7,14,13),(7,8,14),(8,9,14),(9,10,13,14),(10,11,12,13)]
            cloak=add_solid(mesh("Curve-cut, asymmetric duelist half cloak",v,f,m["dress"]),.017,.004)
            # The upper shoulder piece is separate dyed livery cloth sewn
            # to the darker hanging half; only that true cloth may dye.
            cloak.data.materials.append(m["cloak"])
            for idx in (0,1,2):
                cloak.data.polygons[idx].material_index=1
            hem_obj=tube("Visible curved diagonal brocade hem",v[4:12],.0047,m["piping"],6)
            full_obj=tube("Heavy fold, duelist silk-to-wool lining",
                        [v[1],v[12],v[13],v[14],v[7]],.0082,m["dark"],7)
            for obj in (cloak,hem_obj,full_obj):
                wt={n.index:min(.70,max(0.,(1.383-n.co.z)*1.56)) for n in obj.data.vertices}
                r.add_weighted_mesh(obj,{"spine":{i:1-w for i,w in wt.items()},"pelvis":wt})
            mark=[(-.144,.185,1.356),(-.104,.195,1.317),(-.052,.200,1.336)]
            S(tube("Small woven rank chevron at rear clasp",mark,.008,m["piping"],6))
        outer=[(-.145,-.068,1.466),(-.114,-.132,1.412),(-.057,-.156,1.375),
               (.056,-.157,1.372),(.143,-.133,1.417),(.176,-.071,1.478)]
        S(ribbon("Mantle fold at lower collar",outer,.066 if role=="war_captain" else .038,m["cloak"]))
        S(tube("Couch stitch following cloak",[(x,y-.002,z-.021) for x,y,z in outer],.0038,m["piping"],5))
        S(ellipsoid("Switchback fastener cloak buckle",(.088,-.163,1.392),(.026,.018,.027),m["foldedgold"]))
        if role=="swordmaster":
            # Distinct visible front half-cloak, pinned on the left and
            # drawn short of the active hand, with a formed drape (not a line).
            drape=[(.184,-.074,1.474),(.118,-.132,1.451),(.058,-.163,1.411),
               (-.011,-.174,1.365),(-.101,-.147,1.340),(-.156,-.112,1.337),
               (-.122,-.132,1.403),(-.061,-.149,1.439),(.022,-.133,1.496),
               (.129,-.079,1.505)]
            o=mesh("Diagonal forward shoulder fold",drape,
                [(0,1,9),(1,2,8,9),(2,3,7,8),(3,4,6,7),(4,5,6)],m["cloak"])
            S(add_solid(o,.013))
            S(tube("Continuous cloth seam from clasp",drape[:6],.0052,m["piping"],6))
            S(tube("Pinned under-fold, never through fauld",drape[5:]+drape[:1],.0041,m["cloak"]))
            S(ellipsoid("Bare metal cloak clasp",(.086,-.158,1.437),(.022,.013,.020),m["brass"]))
            for side,sg in (("R",-1),("L",1)):
                zzs=(.975,.934,.893)
                for j,zz in enumerate(zzs):
                    x=sg*(.125+j*.012)
                    ps=[(x-.057,-.123,zz+.014),(x+.051,-.123,zz+.014),
                       (x+.063,-.113,zz-.026),(x+.014,-.144,zz-.043),
                       (x-.042,-.132,zz-.032)]
                    bind(r,"pelvis",add_solid(mesh("Hanging layered duelist hip plate",ps,[(0,1,2,3,4)],m["iron"],False),.008,.004))
                    bind(r,"pelvis",tube("Duelist plate edged border",ps[2:],.0040,m["foldedgold"]))

        if role=="war_captain":
            # Articulated rear cuirass, darker and broader than the lower
            # ranking swordmaster; short mantle intentionally leaves it seen.
            rear_shape=[(-.197,1.400),(-.120,1.444),(.098,1.443),(.207,1.412),
                        (.189,1.271),(.145,1.141),(.016,1.120),(-.131,1.157),(-.179,1.240)]
            rverts=[(x,.148+.027*(1-(x/.216)**2),z) for x,z in rear_shape]
            rp=mesh("Heavy shaped forged backplate",rverts+[(.009,.195,1.300)],
                    [(9,i,(i+1)%9) for i in range(9)],m["gunmetal"])
            S(add_solid(rp,.016,.006))
            S(tube("Exposed turned backplate shoulder lips",rverts+rverts[:1],.0057,m["edge"]))
            for sign in (-1,1):
                S(tube("Load-bearing dark leather rear plate strap",
                    [(sign*.145,.173,1.430),(sign*.112,.182,1.345),
                     (sign*.076,.188,1.253),(sign*.062,.187,1.173)],.013,m["dark"]))
                for i in range(3):
                    S(ellipsoid("Backstrap peen rivet",(sign*(.140-i*.026),.178+i*.006,1.416-i*.093),
                                (.0068,.0055,.0066),m["foldedgold"],12,8))
            S(ellipsoid("Backplate rank clasp, not heraldry",(.005,.202,1.350),(.024,.010,.020),
                       m["foldedgold"],16,8))
            edge=[(-.206,-.069,1.469),(-.156,-.146,1.448),(-.096,-.168,1.389),
                 (.014,-.179,1.351),(.116,-.171,1.361),(.183,-.123,1.425)]
            upper=[(-.183,-.066,1.492),(-.131,-.138,1.475),(-.080,-.163,1.449),
                   (.015,-.176,1.408),(.128,-.169,1.416),(.182,-.119,1.465)]
            cloak=edge+upper
            mm=mesh("Held form of folded storm mantle",cloak,
                     [(i,i+1,7+i,6+i) for i in range(5)],m["cloak"])
            S(add_solid(mm,.017,.003))
            S(tube("Storm mantle piping sewn over torso",edge,.0051,m["piping"]))
            S(ellipsoid("Plate-side heavy mantle pin",(-.075,-.176,1.418),(.022,.013,.019),m["foldedgold"]))
            # Visible wool reinforcement, not painted-over steel: cloth
            # bundles stitched to the harness and pinned above the backplate.
            for sg,side in ((-1,"R"),(1,"L")):
                verts=[(sg*.193,-.088,1.424),(sg*.240,-.100,1.420),(sg*.288,-.079,1.397),
                       (sg*.277,-.059,1.350),(sg*.249,.006,1.338),(sg*.238,.076,1.359),
                       (sg*.207,.090,1.386),(sg*.195,.055,1.421),(sg*.225,-.022,1.435)]
                face=[(8,i,(i+1)%8) for i in range(8)]
                bind(r,"upper_arm."+side,add_solid(mesh("Wool armoured shoulder fold "+side,verts,face,
                     m["cloak"]),.010,.004))
                bind(r,"upper_arm."+side,tube("Shoulder's linen tied selvedge "+side,verts[:5],
                     .0044,m["piping"],6))
            garnish=[(-.112,-.172,1.397),(-.134,-.171,1.350),(-.138,-.167,1.306),
                   (-.100,-.177,1.279),(-.061,-.185,1.301),(-.055,-.188,1.349),
                   (-.059,-.179,1.365)]
            S(add_solid(mesh("Pinned wool officer chest facing over iron",garnish,
                            [(0,1,2,6),(2,3,4,5,6)],m["cloak"]),.013,.003))
            S(tube("Embroidered right mantle drop edging",garnish+garnish[:1],.0036,m["piping"]))
            for j in range(4):
                z=.846+.046*j
                circ=loft("Heavy officer's formed hip lames",[(z,.236-.010*j,.185-.006*j,.024,0),
                  (z+.039,.227-.009*j,.175-.005*j,.019,0)],m["gunmetal"],
                  a0=.179,a1=6.071,cap=False,count=42)
                P(add_solid(circ,.013,.003))
                P(tube("Ground hip lame lip",ringpoints(.236-.010*j,.186-.006*j,z,
                    (0,.024),.179,6.071),.0046,m["edge"]))
    else:
        sash=[(-.169,-.071,1.474),(-.143,-.153,1.414),(-.068,-.178,1.340),
              (.035,-.177,1.238),(.111,-.149,1.157),(.169,-.092,1.078)]
        sash_back=[(-.169,.075,1.474),(-.143,.113,1.422),(-.065,.160,1.344),
                   (.023,.171,1.247),(.106,.157,1.159),(.162,.112,1.078)]
        S(ribbon("Continuous rear cloth sash",sash_back,.074,m["heritage_sash"],facing=(0,1,0),thickness=.009))
        S(tube("Back sash edge running stitches",[(x-.028,y+.006,z-.012) for x,y,z in sash_back],
               .0031,m["tan"],6))
        S(ribbon("Wide merchant-house drill sash",sash,.076,m["heritage_sash"],thickness=.007))
        S(tube("Sash double canvas piping",[(x-.033,y-.002,z-.012) for x,y,z in sash],.0029,m["brass"]))
        badge=[(.035,-.186,1.248),(.091,-.168,1.207),(.099,-.159,1.151),
               (.064,-.176,1.167),(.028,-.190,1.210)]
        S(add_solid(mesh("Weighted and stitched drill badge",badge,[(0,1,2,3,4)],m["patch"],False),.007))
        S(tube("Badge linen stitched edges",badge+badge[:1],.0032,m["tan"]))
        S(ellipsoid("Oval button retaining the drill sash",(-.070,-.187,1.336),(.018,.008,.022),m["brass"]))
        bind(r,"head",loft("Pointed beard beneath drill captain's feather hat",[
             (1.499,.023,.020,-.050,0),(1.528,.044,.038,-.053,0),
             (1.552,.055,.038,-.047,0),(1.577,.069,.029,-.055,0)
            ],m["barbe"],wave=.036))


def armour(r,m,role):
    S=lambda o:bind(r,"spine",o)
    heavy=role=="war_captain"
    metal=m["gunmetal"] if heavy else m["iron"]
    cut=.197 if heavy else .162
    gy=-.144
    points=[(-cut,1.393),(-.110,1.455),(.092,1.465),(cut,1.414),
            (cut-.007,1.314),(.133,1.222),(.022,1.174),(-.112,1.196),(-cut+.027,1.275)]
    plate,pts=plate_panel("Deep formed officer's breastplate",points,metal,gy,curve=.078,
                          thickness=.017 if heavy else .011)
    S(plate)
    S(tube("Burnished faceted breastplate rim",pts+pts[:1],.0052,
           m["edge"] if heavy else m["foldedgold"],6))
    for side in (-1,1):
        path=[(side*x,y,z) for x,y,z in [(.021,-.152,1.422),(.065,-.155,1.369),
                (.083,-.150,1.307),(.064,-.151,1.239),(.031,-.153,1.208)]]
        S(tube("Breast stress fold",path,.0081,m["steel"] if heavy else m["edge"]))
    S(mail_panel("Officer mail high gorget",1.447,1.533,.151,.091,m["mail"],True,-1))
    for side in (-1,1):
        S(mail_panel("Layered exposed mail under moving arm",1.115,1.245,.193,.115,m["mail"],False,side))
    for j in range(3 if heavy else 2):
        z=1.144+j*.035
        S(tube("Overlapping officer torso lame",[(x,gy+.040*(x/.179)**2,z+.037*(x/.179)**2)
              for x in (-.174,-.121,-.072,0,.081,.131,.173)],.012,
              m["gunmetal"] if heavy else m["steel"]))
    shoulders=((-1,"R"),(1,"L")) if heavy else ((-1,"R"),)
    for sg,side in shoulders:
        bo="upper_arm."+side
        for i in range(3 if heavy else 2):
            o=ellipsoid("Officer arm-hinged segmented pauldron",
                         (sg*(.224+.018*i),.001,1.435-.042*i),
                         (.081-i*.006,.088-i*.001,.039),metal,26,11)
            bind(r,bo,o)
            bind(r,bo,tube("Folded steel pauldron rim",[(sg*x,y,z-.042*i) for x,y,z in
                [(.193,-.061,1.433),(.236,-.084,1.426),(.281,-.052,1.415)]],.0048,m["edge"],6))
            bind(r,bo,ellipsoid("Officer armor articulation peen",
                 (sg*(.236+.018*i),-.083,1.435-.042*i),(.007,.006,.008),m["foldedgold"],14,8))
    details(r,m,"rondashier" if heavy else "swordsman")


def gear(r,m,role):
    def handle(length,curve,hilt_width):
        o=[loft("Wire stitched separate hilt",[(-.115,.018,.017,0,0),
           (-.076,.017,.015,0,0),(.060,.016,.015,0,0),(.086,.019,.017,0,0)],
           m["dark"],count=17),
           ellipsoid("Rounded counterweight brass pommel",(0,0,-.117),(.028,.024,.029),m["foldedgold"]),
           tube("Forged curved crossguard",[(-.111,0,.089),(-hilt_width*.51,0,.104),(0,0,.091),
                 (hilt_width*.61,0,.111),(.114,0,.094)],.0098,m["iron"]),
           blade("Original blade blank outline",.092,length,.053 if role=="swordmaster" else .071,
                 m["steel"],m["edge"],sweep=curve)]
        if role=="swordmaster":
            o.append(tube("Swept duelist knuckle basket",[(.056,0,.098),(.071,-.013,.033),
                  (.063,-.018,-.050),(.040,-.016,-.104)],.0071,m["foldedgold"]))
        for i in range(6):
            z=-.081+.026*i
            o.append(tube("Leather spiral seam",ringpoints(.018,.016,z,n=14),.0017,m["tan"],6))
        return o
    if role=="war_captain":
        pieces=[shaft("Heavy field axe haft",.544,.019,m["ash"]),
                loft("Iron upper staff socket",[(.465,.025,.025,0,0),(.557,.030,.027,0,0),
                     (.669,.025,.024,0,0)],m["gunmetal"],count=14)]
        # Original sculpted perspective silhouette: convex outer edge and
        # reinforced darker cheek; known shape from the game's reference.
        cross=[(-.017,.669),(.094,.715),(.164,.705),(.225,.674),(.236,.613),
               (.228,.543),(.198,.468),(.153,.438),(.073,.474),(-.014,.522)]
        front=[(x,-.026+.014*(x/.24)**2,z) for x,z in cross]
        rear=[(x,-y,z) for x,y,z in front]
        p=mesh("War captain bearded axe geometry",front+rear,
               [tuple(range(9,-1,-1)),tuple(range(10,20))]
                +[(i,(i+1)%10,10+(i+1)%10,10+i) for i in range(10)],m["gunmetal"],False)
        add_solid(p,0,.007)
        pieces.extend([p,tube("Drawn edge face",front[3:8],.0089,m["edge"]),
           tube("Forged ridge above the haft",[(-.006,-.025,.550),(.072,-.032,.566),
                 (.144,-.029,.555),(.192,-.017,.520)],.007,m["steel"]),
           tube("Short rear driving beak",[(.004,0,.627),(-.071,0,.636),(-.109,0,.614),
                    (-.112,0,.566)],.028,m["iron"]),
           loft("Wrapped axe hilt",[(-.086,.023,.023,0,0),(.053,.023,.023,0,0)],m["dark"],count=16)])
        # Rotate the axe's broad face around its own shaft, not the arm.
        # Side and front both see the role marker without the grip swivelling.
        for obj in pieces:
            obj.data.transform(Matrix.Rotation(math.radians(-36),4,'Z'))
        stow_center=(-.181,.137,.953)
    else:
        pieces=handle(.846 if role=="swordmaster" else .747,.005 if role=="swordmaster" else .087,.131)
        path=[(.181,.018,1.018),(.189,.064,.844),(.213,.152,.633),
              (.239,.221,.298 if role=="swordmaster" else .385)]
        bind(r,"pelvis",tube("Suspended senior blade sheath",path,.034,m["dark"]))
        bind(r,"pelvis",tube("Sheath collar",path[:2],.037,m["foldedgold"]))
        tip=Vector(path[-1]);q=Vector(path[-2]).lerp(tip,.8)
        bind(r,"pelvis",tube("Worked sheath endpiece",[q,tip],.035,m["brass"]))
    migrate_grip(r,pieces,"R")
    hidden=[o for o in pieces if o.name.startswith("Original blade blank")]
    def axe_rotation(v):
        aim=Vector((0,0,1)).rotation_difference(v)
        # Real haft roll under a single hand. Keep the axe blade's working
        # edge visible, rather than a profile exactly behind the face.
        n=aim@Vector((-.5878,-.8090,0))
        desired=Vector((-.47,-.58,.67))
        along=(desired-v*desired.dot(v)).normalized()
        a=math.atan2(v.dot(n.cross(along)),n.dot(along))
        a=max(-.74,min(.74,a))
        return Quaternion(v,a)@aim

    def sword_rotation(v):
        aim=Vector((0,0,1)).rotation_difference(v)
        # Turn the blade flat partly toward the oblique flank camera.
        # The grip and hand rotate together; blade thickness is unchanged.
        return Quaternion(v,-.57)@aim

    def movement(r,action,col,variant):
        stow=action=="climb"
        for o in hidden:
            o.hide_render=stow
            o.hide_viewport=stow
        if stow:
            rel=r.delta("pelvis")
            if role=="war_captain":
                q=Vector((0,0,1)).rotation_difference(Vector((.27,.40,-.87)).normalized())
                r.set_prop("R",rel@Vector(stow_center),q)
            else:
                start=rel@Vector(path[0]); finish=rel@Vector(path[-1])
                q=Vector((0,0,1)).rotation_difference((finish-start).normalized())
                r.set_prop("R",start-q@Vector((0,0,.093)),q)
        elif role=="war_captain" and action in ("idle","walk","ready","hit"):
            center=r.prop_delta("R")@r.neutral_grip("R")
            recoil=(1,.77,.50,.26,.10,0)[col] if action=="hit" else 0.
            center.y-=.088
            if action=="ready":
                center.z-=.044
            v=Vector((-.30,-.32+.33*recoil,.895)).normalized()
            r.grip("R",center,axe_rotation(v))
        elif role=="swordmaster" and action in ("idle","walk","ready","hit"):
            center=r.prop_delta("R")@r.neutral_grip("R")
            center.y-=.092
            hit=(1,.77,.50,.26,.10,0)[col] if action=="hit" else 0.
            v=Vector((-.35,-.42+hit*.38,.84))
            if action=="ready":
                v=Vector((-.21,-.69,.63))
                center.z-=.039
            r.grip("R",center,sword_rotation(v.normalized()))
        elif action=="attack":
            k=(1,.87,.71,.46,.20,0)[col]
            d=r.prop_delta("R")
            point=d@r.neutral_grip("R")
            axis=d.to_3x3()@Vector((0,0,1))
            aims={
                "swordmaster":((-.24,-.94,-.05),(-.51,-.70,.46)),
                "drill_captain":((-.39,-.80,-.30),(-.71,-.70,.08)),
                "war_captain":((-.31,-.74,-.56),(-.58,-.63,.50)),
            }
            target=Vector(aims[role][bool(variant)])
            v=axis.lerp(target,k*.86).normalized()
            q=axe_rotation(v) if role=="war_captain" else sword_rotation(v) if role=="swordmaster" else Vector((0,0,1)).rotation_difference(v)
            point.x-=.041*k if variant else .017*k
            if variant:
                # A2 follows a distinct path, not a lateral wiggle of A1.
                # Target remains in the forward hemisphere and the elbow
                # is solved again for the authentic equipped wrist.
                point.z+=({"swordmaster":.073,"drill_captain":.034,"war_captain":.112}[role])*k
            if role=="swordmaster":
                point.y-=.051*k
            r.grip("R",point,q)
    r.pose_hook=movement


def build(r,role):
    if role not in ROLES:
        raise ValueError(role)
    m=assets()
    headgear(r,m,role)
    armour(r,m,role)
    # Cloak and sash visibly lie outside plate, not in it.
    soft_coat(r,m,role)
    gear(r,m,role)
