"""Erenwald officers: original estoc, sabre and battle axe; editable rested kit."""
from math import sin, cos, tau, pi
from mathutils import Matrix, Quaternion, Vector as V
import bpy

from erenwald_shapes import mesh, loft, path, ring, ball, stem, plate, rivets
from erenwald_kit import head as human_head, limbs, diamond_blade, along
from erenwald_materials import material


IDS=("swordmaster","drill_captain","war_captain")
D={
    'swordmaster':(1.035,1.0,"estoc"),
    'drill_captain':(1.085,1.040,"sabre"),
    'war_captain':(1.16,1.095,"heavy axe"),
}


def materials(m, role):
    m["giltsteel"]=material("Erenwald senior armor · dark gilt steel",
      ("575145","8e8060","b8a67a"),.44,.66,52,.10,"steel")
    m["blacksteel"]=material("War captain · blued and blackened steel",
      ("252728","4d5350","7e8070"),.55,.61,49,.15,"steel")
    m["mantle"]=material("Officers · heavy slate wool, softened weave",
      ("222d3b","3e556c","596e81"),.88,0,21,.16,"cloth",1)
    m["ivory_cape"]=material("Drill · washed shoulder cape, thick closed flax",
      ("615a49","a69f8a","c9c2aa"),.89,0,24,.14,"cloth")
    m["war_mantle"]=material("War · charcoal-smoked dense blue wool",
      ("1f2330","374455","4f5968"),.9,0,24,.16,"cloth",1)
    m["rank_hose"]=material("Swordmaster · layered slate and brown wool hose",
      ("303842","475360","626d75"),.92,0,24,.12,"cloth",1)
    m["dark_hose"]=material("War · bedaubed slate hosen, open seams",
      ("232831","404954","5a605e"),.93,0,21,.12,"cloth",1)
    # Mixed-dye, graphite wool should not become another vivid blue trouser.
    # Still clearly reads as team material, not metal or a postprocess tint.
    m["dark_hose"]["team_r"]=.31
    m["war_mantle"]["team_r"]=.47
    if role=="swordmaster":
        m["estoc_face"]=material("Hardened straight estoc · satin ground flats",
          ("848784","b1b8b6","d4d8d2"),.38,.39,52,.055,"steel")
        m["estoc_edge"]=material("Forged estoc · light honed bevel, not emission",
          ("a4acac","dbdfd9","f3f2e8"),.30,.32,70,.043,"steel")
    m["plume"]=material("Rust red · crosscut quill",
      ("3a201b","783f35","9a5f4e"),.81,0,57,.12,"cloth")
    m["plume_cream"]=material("Oat · light brown feather",
      ("77664b","ae9c77","d6c799"),.82,0,56,.11,"cloth")
    return m


def curved_feather(name, pts, width, mat, part="head", fall=.24):
    path(name+" shaft",pts,.0037,mat,part,resolution=2)
    # The blade of the feather has a visible wide surface and a thinner
    # reversed vane. Each tuft is drawn separately, not a sold cylinder.
    for sign in (-1,1):
        vs=[]
        for k,(x,y,z) in enumerate(pts):
            w=width*sin(pi*(k+.16)/(len(pts)-.693))**.72
            vs.extend([(x,y,z),(x+sign*w*.55,y+sign*w*.44,z+sign*w*.45-w*fall)])
        faces=[(i,i+1,i+3,i+2) for i in range(0,len(vs)-2,2)]
        mesh(name+" inner vane" if sign==1 else name+" outer vane",vs,faces,mat,part)
        for k in range(2,len(pts)-1,2):
            x,y,z=pts[k]
            w=width*sin(pi*(k+.16)/(len(pts)-.693))**.72
            path(name+" split barb",[(x,y,z),(x+sign*w*.42,y+sign*w*.35,z+sign*w*.34-.27*w),
                   (x+sign*w*.64,y+sign*w*.53,z+sign*w*.43-.36*w)],.0016,mat,part,resolution=1)


def plume(role, m):
    opt="plume_cream" if role=="drill_captain" else "plume"
    if role=="drill_captain":
        origin=(.091,.006,1.766); top=.240; spread=.174
    elif role=="war_captain":
        origin=(.003,.011,1.823);top=.220;spread=.133
    else:
        origin=(-.003,.001,1.834);top=.247;spread=.182
    sx,sy,sz=origin
    stem("Riveted quill holder",(sx,sy,sz-.023),(sx-.006,sy+.008,sz+.062),.014,.013,m["bronze"],"head",16)
    for t in range(8):
        xs=.019*(t-3.5)
        pts=[]
        for i in range(13):
            f=i/12
            dz=(top-.007*abs(t-3.5))*sin(f*.98*pi)-.042*f*f
            pts.append((sx+xs*f+(.08 if opt=="plume_cream" else .025)*f*f,
                        sy+.052*f+spread*f*f+.008*t*f,sz+dz))
        curved_feather(f"{role} plume vane {t+1}",pts,.026+.004*(t%3),m[opt])


def officer_head(role,m):
    before={x.name for x in bpy.context.collection.objects}
    identity="swordsman" if role!="war_captain" else "rondashier"
    human_head(identity,m,"sallet",.013 if role=="war_captain" else .003)
    old=("Sallet","Raised sallet","Cheekpiece","Visor pivot","Chinstrap")
    for ob in list(bpy.context.collection.objects):
        if ob.name not in before and ob.name.startswith(old):
            bpy.data.objects.remove(ob,do_unlink=True)
    if role=="drill_captain":
        loft("Hat · brushed naval broadcloth, pinned back",
            [(1.672,0,.010,.149,.143),(1.685,0,.012,.154,.145),(1.707,0,.014,.120,.122),
             (1.731,0,.014,.106,.102),(1.769,0,.013,.093,.103),(1.786,0,.012,.062,.066)],
             m["mantle"],"head",n=46,wave=.033,
            deform=lambda x,y,z,a,i:(x,y,z+.014*max(0,cos(a))**2 if i<3 else z))
        path("Hat · rolled metallic braid",[(.153*cos(t*tau/54),.012+.144*sin(t*tau/54),
               1.682+.014*max(0,cos(t*tau/54))**2) for t in range(54)],.0058,m["bronze"],"head",True)
        ring("Rope annulus around crown",(0,.012,1.708),.116,.117,.005,m["edging"],"head",n=48)
        ball("Quill cockade (. brass and stitched cloth)",(.105,-.015,1.755),(.014,.036,.034),m["bronze"],"head",24,14)
    else:
        war=role=="war_captain"
        mtl=m["blacksteel"] if war else m["giltsteel"]
        loft("Ridged field helmet, open only around the face",[
             (1.659,0,.025,.112,.121),(1.699,0,.020,.117,.127),(1.750,0,.016,.109,.112),
             (1.798,0,.018,.079,.097),(1.834,0,.020,.045,.061),(1.852,0,.019,.009,.023)],
             mtl,"head",n=48,wave=.009,
             deform=lambda x,y,z,a,i:(x,y,z-(.116*max(0,sin(a)) if i==0 else 0)))
        for s in (-1,1):
            c=[(s*.105,-.050,1.698),(s*.116,.032,1.682),(s*.103,.047,1.593),
               (s*.081,-.011,1.557),(s*.072,-.047,1.587),(s*.091,-.067,1.656)]
            plate("Swept cheek wing",c,mtl,"head",.011,.0034)
            path("Cheek wing lip",c[2:],.0035,m["bronze"],"head")
            rivets("Dome hinge pins",[(s*.114,-.037,1.702),(s*.110,.038,1.680)],.007,m["bronze"],"head")
        a=[(-.110,-.042,1.696),(-.082,-.092,1.703),(-.040,-.122,1.700),(0,-.138,1.681 if war else 1.708),
           (.039,-.123,1.696),(.081,-.091,1.705),(.110,-.040,1.695)]
        path("Raised peak and brow reinforcement",a,.009,mtl,"head",resolution=4)
        path("Brass or burnished peak edge",[(x,y-.006,z-.007) for x,y,z in a],.0031,m["edge"] if war else m["bronze"],"head")
        path("Longitudinal helmet ridge",[(0,-.106,1.733),(0,-.064,1.792),(0,-.025,1.848),
             (0,.036,1.855),(0,.071,1.827),(0,.105,1.775)],.008,mtl,"head")
    plume(role,m)


def officer_body(role,m):
    g,h,_=D[role]
    mtl=m["blacksteel" if role=="war_captain" else "giltsteel" if role=="drill_captain" else "steel"]
    flex=[
        (.940,0,.018,.163*h,.124),(1.020,0,.014,.147*h,.113),(1.113,0,.004,.152*g,.117),
        (1.204,0,-.003,.171*g,.130),(1.330,0,-.007,.197*g,.147),(1.421,0,.000,.202*g,.139),
        (1.471,0,.003,.159*g,.102),(1.532,0,.012,.076,.073)
    ]
    loft("Tailored officer arming doublet",flex,m["mantle"],"spine",n=40,wave=.034)
    # Two legs still come from the existing weighted pair; this covered pelvis
    # narrows at the lower seam. It is not a bulb or a horizontal torso crop.
    loft("Continuous pelvic cushion / arming hose",[(.847,0,.021,.139*h,.113),(.898,0,.019,.172*h,.129),
          (.973,0,.013,.178*h,.132),(1.05,0,.012,.157*h,.118),(1.102,0,.008,.148*h,.105)],
          m["pants" if role!="drill_captain" else "navy_dark"],"pelvis",n=38,wave=.023)
    alpha=[(1.064,0,.010,.149*g,.127),(1.155,0,.002,.159*g,.134),(1.264,0,-.004,.181*g,.147),
           (1.331,0,-.005,.196*g,.160),(1.411,0,.002,.190*g,.147),(1.464,0,.006,.154*g,.123),
           (1.495,0,.012,.101*g,.089)]
    for mode in ("front","back"):
        r=(pi+.22,tau-.22) if mode=="front" else (.22,pi-.22)
        shift=-1 if mode=="front" else 1
        loft(f"Officer cuirass · worked {mode} plate",alpha,mtl,"spine",n=42,rng=r,cap=False,
             deform=lambda x,y,z,a,i:(x,y+shift*.024*max(0,shift*sin(a))**7,z))
        path(f"Cuirass {mode} vertical emboss",[(0,y+shift*(ry+.023),z) for z,x,y,rx,ry in alpha],
             .0028,m["bronze"] if role!="war_captain" else mtl,"spine")
    for v in (-1,1):
        path("Plate edge and damp-stained band",
            [(v*.059,-.139,1.074),(v*.079,-.161,1.176),(v*.099,-.176,1.285),
             (v*.120,-.156,1.367),(v*.133,-.118,1.432)],.0038,m["bronze"] if role!="war_captain" else m["iron"],"spine")
    for j in range(4):
        z1=1.059-.050*j
        rw=.176*h+.010*j
        for side in (-1,1):
            s=(3.54,4.64) if side<0 else (4.78,5.84)
            loft(f"Lamellar skirt fauld / {side} / {j}",[(z1-.045,0,.010,rw,.140+.008*j),(z1+.005,0,.011,rw-.009,.133+.008*j)],
                 mtl,"pelvis",n=15,rng=s,cap=False)
            path(f"Raised lower tasset rim / {side} / {j}",
                [(rw*cos(s[0]+(s[1]-s[0])*i/18),.009+(.143+.008*j)*sin(s[0]+(s[1]-s[0])*i/18),z1-.040) for i in range(19)],
                .0034,m["bronze"] if j%2==0 else m["edge"],"pelvis")
    collar=(
       (1.463,0,.007,.138,.105),(1.510,0,.007,.104,.089),(1.546,0,.010,.081,.073))
    loft("Raised rolled gorget",collar,mtl,"spine",n=38,wave=.014)
    ring("Gorget cuff trim",(0,.010,1.539),.085,.075,.004,m["bronze"],"spine")
    loft("Heavy waist belt",[(1.032,0,.011,.160*h,.133),(1.040,0,.011,.164*h,.141),
                              (1.094,0,.008,.163*h,.140),(1.102,0,.007,.155*h,.130)],
         m["leather"],"pelvis",n=44,wave=.013)
    b=[(-.037,-.139,1.044),(.034,-.139,1.044),(.034,-.139,1.092),(-.037,-.139,1.092)]
    path("Bent rectangular buckle",b,.0075,m["bronze"],"pelvis",True)
    path("Pin through leather buckle",[(-.034,-.148,1.072),(.037,-.147,1.070)],.005,m["bronze"],"pelvis")
    # Each line drapes over an actually curved body. The cape wraps one
    # shoulder on the swordmaster, the left shoulder and rear on the drill
    # captain, both attachment points on the war captain.
    panels=[
       (.866,0,.018,.196*h,.131),(1.032,0,.011,.183*h,.145),(1.190,0,.008,.192*g,.151),
       (1.318,0,.010,.224*g,.143),(1.424,0,.013,.240*g,.128),(1.486,0,.008,.232*g,.103),
       (1.532,0,.011,.096,.075)
    ]
    arc={
      'swordmaster':(.77,pi+.39),
      'drill_captain':(.09,pi-.12),
      'war_captain':(-.61,pi+.30)
    }[role]
    # Outer mantle runs around the metal volume, never through the backplate.
    panels=[(z,x,y+.022,rx+.009,ry+.023 if i in (2,3,4,5) else ry+.011)
            for i,(z,x,y,rx,ry) in enumerate(panels)]
    if role=="swordmaster":
        panels=[(z+.105 if i<2 else z,x-.023,y+.005,rx*(.81 if i<3 else .96),ry*(.94 if i<2 else 1.0))
                for i,(z,x,y,rx,ry) in enumerate(panels)]
        arc=(1.03,pi+.43)
    if role=="war_captain":
        panels=[(z-.019 if i<2 else z,x-.013,y,rx+.018,ry+.011) for i,(z,x,y,rx,ry) in enumerate(panels)]
    if role=="drill_captain":
        panels=[(z-.113 if i==0 else z-.068 if i==1 else z,x+.024,y+.017,rx+.007,ry)
                for i,(z,x,y,rx,ry) in enumerate(panels)]
    cape=m["ivory_cape" if role=="drill_captain" else "war_mantle" if role=="war_captain" else "mantle"]
    outer=loft("Volumetric hung mantle · asymmetric wool grown from actual sewn shoulders",
            panels,cape,"spine",n=45,rng=arc,wave=.095,cap=False,
            deform=lambda x,y,z,a,i:(x,y,z+.016*sin(4*a) if i<3 else z))
    if role=="drill_captain":
        outer.data.materials.append(m["mantle"])
        for face in outer.data.polygons:
            if -.095 < face.center.x < .113 and face.center.y>.075:
                face.material_index=1
    for edge in arc:
        path("Mantle rolled selvage strip",[(x+rx*cos(edge),y+ry*sin(edge),z) for z,x,y,rx,ry in panels],
               .006,m["edging"] if role!="war_captain" else m["leather_worn"],"spine")
    z,x,y,rx,ry=panels[0]
    path("Low mantle hem",[(x+rx*cos(arc[0]+(arc[1]-arc[0])*t/40),y+ry*sin(arc[0]+(arc[1]-arc[0])*t/40),
         z+.004+.016*sin(4*(arc[0]+(arc[1]-arc[0])*t/40))) for t in range(41)],
         .0055,m["edging"] if role!="war_captain" else m["leather_worn"],"spine")
    control=[(-.172,-.056,1.478),(-.147,-.119,1.444),(-.086,-.160,1.395),(0,-.173,1.357),
             (.073,-.166,1.332),(.142,-.117,1.344),(.192,-.060,1.396)]
    if role!="drill_captain":
        layers=4 if role=="war_captain" else 3
        for j in range(layers):
            s=.015*j
            path("Shoulder drape across cuirass",[(x*1.10 if role=="war_captain" else x,
                  y-.003*j-.007 if role=="war_captain" else y-.003*j,
                  z+s-.024 if role=="war_captain" else z+s) for x,y,z in control],
                  .023 if role=="war_captain" else .019 if j==1 else .017,cape,"spine",resolution=3)
        ball("Stamped duty brooch",(-.147,-.135,1.449),(.032,.013,.031),m["bronze"],"spine",24,12)
        ball("Brooch center, peened rather than glyph",(-.147,-.148,1.447),(.015,.005,.014),mtl,"spine",20,10)
    else:
        for q in (-1,1):
            ball("Gilt mantle button",(q*.141,-.122,1.442),(.024,.009,.024),m["bronze"],"spine",24,12)
            path("Parallel shoulder tie",[(q*.141,-.120,1.445),(q*.131,-.152,1.346),
                 (q*.112,-.138,1.224)],.006,m["edging"],"spine")
    if role!="war_captain":
        add_scabbard(role,m)
    else:
        for z in (1.167,1.412):
            path("Axe back sling: worn leather cross loop",
                 [(-.051,.146,z),(-.127,.172,z-.021),(-.190,.188,z-.020),
                  (-.207,.159,z+.017),(-.189,.136,z+.034)],.012,m["leather"],"spine")
    if role=="drill_captain":
        pennant(m,"linen",False)
    elif role=="war_captain":
        pennant(m,"navy_dark",True)


def scabbard_pose(role):
    mouth=V((.213,.067,1.077))
    axis=(V((.31,.205,.267 if role=="swordmaster" else .367))-mouth).normalized()
    quat=V((0,0,1)).rotation_difference(axis)
    return mouth-axis*.108,quat


def add_scabbard(role,m):
    p,q=scabbard_pose(role)
    t=Matrix.Translation(p) @ q.to_matrix().to_4x4()
    levels=([(0.110,0,0,.030,.017),(.208,.005,0,.033,.020),(.405,.035,0,.034,.021),
             (.594,.079,0,.028,.017),(.767,.151,0,.022,.014),(.849,.186,0,.011,.008)]
             if role=="drill_captain" else [(0.110,0,0,.031,.018),(.224,0,0,.033,.022),
             (.565,0,0,.024,.017),(.821,0,0,.018,.013),(.984,0,0,.006,.007)])
    lofted=loft("Belt suspended to fit the actual work of the blade",levels,m["leather"],"pelvis",n=25)
    lofted.matrix_basis=t @ lofted.matrix_basis
    for z,clr,wide in ((.119,m["bronze"],.029),(.142,m["iron"],.028)):
        ringed=ring("Raised scabbard mouth",(.0,.0,z),wide,.019,.006,clr,"pelvis",n=28)
        ringed.matrix_basis=t @ ringed.matrix_basis
    z,x,y,a,b=levels[-1]
    clipped=loft("Hammered iron scabbard chape",[(z-.038,x,y,a*1.7,b*1.9), (z+.006,x,y,a,b)],
               m["iron"],"pelvis",n=17)
    clipped.matrix_basis=t @ clipped.matrix_basis
    for r0 in (.000,.045):
        path("Scabbard's actual belt suspension",[ (.122,.056+r0,1.054),(.164,.052+r0,1.082),
             (.213,.059+r0,1.050)],.009,m["leather_worn"],"pelvis")


def pennant(m, cloth, trophy):
    x,y=.165,.170
    apex=2.13 if trophy else 2.185
    stem("Laced back standard · close to shoulder cross-brace", (x,y,1.007),(x+.06,y+.03,apex),
         .010,.009,m["bone"],"spine",14)
    for z in (1.104,1.429):
        path("Back-standard leather binding",[(x-.056,y-.063,z),(x-.021,y-.008,z-.014),(x+.018,y+.018,z+.007),
                   (x+.029,y-.058,z+.027)],.012,m["leather"],"spine")
    if trophy:
        ball("Scrolled finial: pale wood carved horse head",(x+.060,y+.025,apex+.022),(.032,.034,.046),m["bronze"],"spine",24,12)
    else:
        stem("Pinned flag gilded horn", (x+.060,y+.03,apex),(x+.064,y+.03,apex+.064),.011,.001,m["bronze"],"spine",11)
    for i in range(2 if trophy else 1):
        dx=(-.026 if trophy else -.101)+i*.08
        zz=apex-.007-.051*i
        flag=[(x+.05,y,zz),(x+.04+dx*.35,y+.006,zz+.014),(x+dx,y+.037,zz-.006),
             (x+dx+.025,y+.043,zz-.046),(x+dx-.012,y+.046,zz-.061),(x+.051,y-.011,zz-.079)]
        plate("Narrow regimental pennant sewn to back pole",flag,m[cloth],"spine",.002,.002)


def weapon(role,m):
    part="prop.R"; w=D[role][2]
    stem("Individual weapon hilt / leather wrapped", (0,0,-.087),(0,0,.109),.019,.015,m["leather"],part,n=20)
    for j in range(7):
        ring("Grip marrow overwrap",(0,0,-.059+j*.022),.020-j*.0006,.020-j*.0006,.0025,m["leather_worn"],part,n=22)
    if w=="heavy axe":
        stem("Wide heavy axe haft",(0,0,-.14),(0,0,.744),.028,.028,m["leather"],part,n=18)
        stem("Erenwald ash hardwood shaft",(0,0,.085),(0,0,.744),.026,.024,m["bone"],part,n=16)
        stem("Axe metal sleeve",(0,0,.563),(0,0,.769),.034,.029,m["blacksteel"],part,n=18)
        coords=[(-.025,0,.602),(.058,0,.604),(.131,0,.551),(.214,0,.604),(.234,0,.678),
           (.198,0,.786),(.121,0,.825),(.073,0,.777),(-.020,0,.760)]
        plate("Real crescent axe blade and deep dropped beard",coords,m["steel"],part,.034,.004)
        path("Forged sharpened axe edge",coords[2:8],.005,m["edge"],part)
        plate("Counterweight on heavy axe head",[(-.017,0,.614),(-.080,0,.613),(-.119,0,.660),
             (-.111,0,.714),(-.067,0,.731),(-.019,0,.738)],m["blacksteel"],part,.026,.006)
        stem("Boot-end axe ferrule",(0,0,-.145),(0,0,-.105),.023,.027,m["iron"],part,n=18)
    elif w=="estoc":
        path("Straight estoc crossguard, tall lever arms",[(-.128,0,.146),(-.104,0,.106),(-.039,0,.092),
             (0,0,.100),(.042,0,.095),(.104,0,.110),(.127,0,.143)],.010,m["bronze"],part,resolution=4)
        edge=dict(m,steel=m["estoc_face"],edge=m["estoc_edge"])
        diamond_blade("Stiff, slender estoc triangular steel with open point",[(.101,0,.020,.013),
             (.155,0,.026,.012),(.399,0,.023,.010),(.629,0,.018,.008),(.855,0,.012,.004),
             (.968,0,.0008,.0007)],edge,part)
        ball("Estoc compact gilded pommel",(0,0,-.097),(.033,.024,.030),m["bronze"],part,n=30,m=14)
    else:
        path("Sabre guard wraps clear of the knuckles",[(-.069,-.014,.108),(-.048,-.001,.055),(-.044,.011,.019),
             (-.041,.007,-.029),(-.021,.006,-.078),(.007,.004,-.090)],.0078,m["bronze"],part,resolution=4)
        path("Short cross guard",[(-.066,-.012,.107),(0,-.002,.097),(.059,.004,.112)],.0095,m["bronze"],part)
        diamond_blade("Sabre · curved single-edge blade",[(.095,0,.022,.009),(.163,.004,.026,.009),
             (.337,.025,.027,.007),(.515,.062,.022,.006),(.670,.106,.018,.005),(.776,.150,.011,.004),
             (.829,.185,.0007,.0007)],m,part)
        ball("Faceted sabre pommel",(0,0,-.097),(.025,.018,.018),m["bronze"],part,24,14)


def officer_silhouette(role,m):
    if role=="drill_captain":
        # Pale cloth defines the leader at distance, before the modest pennant.
        for s in (-1,1):
            sidearc=(3.40,4.59) if s<0 else (4.84,6.01)
            hem=(.667 if s<0 else .709)
            zplanes=[(hem,s*.023,.026,.217,.146),(.755,s*.008,.012,.214,.142),
                     (.876,s*.009,.008,.190,.134),(.988,s*.006,.012,.162,.130),
                     (1.081,0,.011,.151,.127)]
            coat=loft("Long double-vent drill coat lower panels",
                 zplanes,m["navy"],"pelvis",n=27,rng=sidearc,wave=.046,cap=False)
            hem_coords=[(x+rx*cos(sidearc[0]+.06),y+ry*sin(sidearc[0]+.06),z+.008) for z,x,y,rx,ry in zplanes]
            path("Long coat pale stitch line",hem_coords,.0054,m["ivory_cape"],"pelvis")
            path("Offset cloth sash with thin visible selvedge",[(s*.062,-.155,1.364),(s*.084,-.145,1.249),
                   (s*.095,-.142,1.128)],.013,m["ivory_cape"],"spine")
            path("Sash double tail under belt",
                  [(s*.111,-.140,1.044),(s*.142,-.132,1.005),(s*.125,-.140,.934),
                   (s*.160,-.132,.851)],.018,m["edging"],"pelvis")
        return
    is_war=role=="war_captain"
    metals=m["blacksteel"] if is_war else m["steel"]
    edge=m["iron"] if is_war else m["edge"]
    for side in ("L","R"):
        s=1 if side=="L" else -1
        u="upper_arm."+side
        def plate_stack(length):
            for i in range(4):
                z=-.036+i*.053
                r0=(.129 if is_war else .116)-i*.010
                ry=(.120 if is_war else .108)-i*.013
                s0=(.18,3.59) if s>0 else (2.74,6.00)
                loft("Large articulated pauldrons · staggered plate "+str(i+1),[
                    (z,0,.001,r0*.75,ry*.83),(z+.017,0,.004,r0*.96,ry*.96),
                    (z+.050,0,.006,r0,ry),(z+.078,0,.004,r0*.91,ry*.87)],
                    metals,u,n=25,rng=s0,cap=False)
                path("Pauldron rolled light break",
                     [(.93*r0*cos(s0[0]+(s0[1]-s0[0])*j/22),.004+ry*.92*sin(s0[0]+(s0[1]-s0[0])*j/22),z+.063) for j in range(23)],
                     .004,edge,u)
                a=(s0[0]+s0[1])*.5
                rivets("Pauldron fastening heads",[(r0*cos(a+d),.006+ry*sin(a+d),z+.048) for d in (-.49,.49)],
                       .0056,m["bronze"] if not is_war else m["iron"],u)
        along(u,plate_stack)
        t="thigh."+side
        def thigh_shell(length):
            for i in range(3):
                z=.056+i*.081
                r0=.123-.006*i
                ry=(.112 if is_war else .105)-.003*i
                a0,b0=(3.44,6.09)
                loft("Overlapping thigh pendant plate",[(z,0,0,r0*.94,ry*.93),
                     (z+.018,0,0,r0,ry),(z+.081,0,.002,r0*.96,ry*.96)],metals,t,n=17,rng=(a0,b0),cap=False)
                path("Visibly turned edge above the knee",[(r0*cos(a0+(b0-a0)*j/15),ry*sin(a0+(b0-a0)*j/15),
                     z+.020) for j in range(16)],.004,m["bronze"] if is_war else edge,t)
        along(t,thigh_shell)
    if is_war:
        # Three separated overlapping plackart layers break the body into
        # weighty dark steel. Contact at the bottom has a visible warm edge.
        for i in range(3):
            z=1.113+.072*i
            rx=.177+i*.015
            ry=.151+i*.012
            arc=(3.51,5.91)
            loft("Dark plackart overlap / "+str(i),[(z-.029,0,.003,rx*.96,ry*.96),(z,0,.003,rx,ry),
                     (z+.077,0,.004,rx*.98,ry*.98)],m["blacksteel"],"spine",n=26,rng=arc,cap=False)
            path("Worn plackart break",[(rx*.98*cos(arc[0]+(arc[1]-arc[0])*j/20),
                  .003+ry*.97*sin(arc[0]+(arc[1]-arc[0])*j/20),z-.010) for j in range(21)],
                 .0037,m["bronze"],"spine")


def make(role,m):
    officer_head(role,m)
    officer_body(role,m)
    cfg={"hips":D[role][1]}
    trail=dict(m)
    if role=="war_captain":
        trail["steel"]=m["blacksteel"]
        trail["edge"]=m["iron"]
    elif role=="drill_captain":
        trail["steel"]=m["giltsteel"]
    limbs("swordsman" if role=="swordmaster" else "spearman" if role=="drill_captain" else "rondashier",trail,cfg)
    officer_silhouette(role,m)
    weapon(role,m)
