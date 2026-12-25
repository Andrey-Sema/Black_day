"""Original Blender art: Erenwald shield captain, saboteur and free-company routier."""
from math import cos,sin,pi,tau
import bpy
from erenwald_materials import material
from erenwald_shapes import loft,mesh,path,ring,ball,stem,plate,rivets
from erenwald_kit import head, limbs, along, diamond_blade

IDS=("shield_captain","saboteur","routier")


def materials(m,role=None):
    m["canvas"]=material("Quartermaster work flax",("756652","a99a7b","c7baa0"),.91,0,21,.15,"cloth")
    m["work_hide"]=material("Warm weathered hide",("3c2a20","6b4b35","947257"),.80,0,32,.18,"cloth")
    m["calf_cap"]=material("Smoke-darkened flat flax cap",("514431","80715b","a9977c"),.88,0,22,.13,"cloth")
    m["old_helmet"]=material("Dented salvage kettle patina",("4d514e","6a706c","a0a19a"),.54,.54,39,.09,"steel")
    m["salvaged_hose"]=material("Mercenary mismatched umber hose",("3b362b","6a5c49","8d795c"),.93,0,22,.13,"cloth")
    m["work_hose"]=material("Soot-stained wool, partial dye",("25272a","4b4b46","69685f"),.9,0,20,.12,"cloth",1)
    m["work_hose"]["team_r"]=.32
    m["scarf"]=material("Auburn yarn, matte wrap",("292321","4b3130","684247"),.89,0,22,.12,"cloth")
    m["patch"]=material("Patched, weathered flax",("5e5142","8b7c65","ad9c80"),.90,0,21,.12,"cloth")
    m["found_cloth"]=material("Surplus blue-grey cloth offcuts",("303b43","525e65","777e80"),.89,0,24,.15,"cloth",1)
    m["shield_blue"]=material("Canvas pressed against oaken shield",("2f3c4a","536276","737e88"),.87,0,20,.13,"cloth",1)
    m["forge_face"]=material("Polished working steel",("787d7c","a8afaa","c8cdc3"),.42,.40,39,.07,"steel")
    m["forge_edge"]=material("Light honed steel bevel",("8d9893","c5d1c8","e1e6d9"),.35,.35,63,.05,"steel")
    if role=="saboteur":
        m["coal_cowl"]=material("Deep warm charcoal rough cloak",("26272a","424343","686261"),
            .90,0,25,.14,"cloth")
        m["roll_wool"]=material("Wrapped olive utility canvas",("403c31","71664f","9b8b6d"),
            .90,0,24,.14,"cloth")
    return m


def helm(role,m):
    if role=="shield_captain":
        head("rondashier",m,"burgonet",.011)
        for s in (-1,1):
            path("Bent brow bevel reinforcing shell",[(s*.094,-.080,1.689),(s*.063,-.114,1.685),
                 (s*.033,-.133,1.691)],.0057,m["edge"],"head")
        return
    before={o.name for o in bpy.context.collection.objects}
    head("militia",m if role=="saboteur" else dict(m,steel=m["old_helmet"]),"felt cap" if role=="saboteur" else "kettle",.012)
    if role=="saboteur":
        for ob in list(bpy.context.collection.objects):
            if ob.name not in before and ob.name.startswith(("Felt cap","Felt seam")):
                bpy.data.objects.remove(ob,do_unlink=True)
        loft("Low round fitted work coif, no loose hood",[
            (1.649,0,.017,.090,.089),(1.708,0,.011,.107,.106),
            (1.745,0,.017,.102,.102),(1.785,0,.013,.059,.069),(1.801,0,.011,.019,.022)],
            m["calf_cap"],"head",n=40,wave=.024,
            deform=lambda x,y,z,a,i:(x,y,z+.042*max(0,-sin(a))**3 if i==0 else z))
        path("Coif ridge hand-sewn seam",[(0,-.088,1.721),(0,-.066,1.765),(0,-.022,1.790),
             (0,.050,1.773),(0,.092,1.713),(.016,.103,1.668)],.0047,m["seam_linen"],"head")
        for i in range(4):
            z=1.548+.022*i
            path("Separate wrap crease of low auburn scarf",
                 [(.090*cos(a),.001+.103*sin(a),z+.005*sin(2*a)) for a in
                      (j*tau/48 for j in range(48))],.015-i*.0008,m["scarf"],"head",True)
        plate("Short scarf end passes under the collar",[(.055,.051,1.562),(.090,.047,1.530),
              (.062,.034,1.468),(.028,.040,1.478),(.042,.063,1.561)],m["scarf"],"head",.008,.003)
        # A genuine asymmetric folded cowl leaves the eyes free.
        loft("Short offset soot-cowl with actual volume, not a repainted cap",[
             (1.465,-.014,.036,.129,.085),(1.515,-.027,.050,.131,.115),
             (1.597,-.019,.049,.117,.126),(1.670,-.014,.040,.110,.129),
             (1.744,-.009,.029,.105,.118),(1.788,-.004,.035,.085,.099),
             (1.805,-.002,.048,.046,.057)],m["coal_cowl"],"head",n=45,
             rng=(-.46,pi+.42),cap=False,wave=.042)
        for side in (-1,1):
            path("Rolled cowl edge leaves eyes readable and encases cheeks",
                 [(side*.111,-.035,1.511),(side*.116,-.067,1.589),(side*.099,-.084,1.665),
                   (side*.071,-.081,1.722),(side*.041,-.076,1.758)],
                 .008,m["coal_cowl"],"head")
        loft("Pressed upper scarf bunched under the nose",[
             (1.589,0,-.002,.083,.095),(1.611,0,-.009,.084,.098),
             (1.633,0,-.008,.076,.098)],m["scarf"],"head",n=37,
             rng=(3.26,6.18),cap=False,wave=.032)
    else:
        for ob in bpy.context.collection.objects:
            if ob.name not in before and ob.name.startswith("Kettle hat"):
                for v in ob.data.vertices:
                    if v.co.x<-.058 and v.co.y>.001 and v.co.z<1.79:
                        v.co.x+=min(.018,(-v.co.x-.058)*.31)
                        v.co.z-=.011*max(0,1-abs(v.co.y-.027)*17)
        for i in range(3):
            path("Repaired dents in the salvage helmet",
                 [(-.119+i*.008,.046,1.680),(-.094+i*.006,.065,1.709),
                  (-.087+i*.005,.057,1.747)],.0025,m["iron"],"head")
        path("Leather repair under dented kettle brim",
             [(-.068,.050,1.675),(-.084,.076,1.648),(-.051,.102,1.624),
              (-.021,.096,1.619)],.009,m["work_hide"],"head")


def banner(m):
    x,y=.150,.162
    stem("Back-mounted mustering crossbar pole",(x,y,1.072),(x+.029,y+.020,2.119),
         .010,.008,m["bone"],"spine",n=16)
    stem("Fixed crossbar behind shoulders",(x-.105,y+.021,2.085),(x+.131,y+.021,2.085),
         .008,.008,m["bone"],"spine",n=14)
    q=[(x-.098,y+.013,2.074),(x+.126,y+.010,2.074),(x+.120,y+.026,1.878),
       (x-.087,y+.029,1.880)]
    plate("Short regimental square in washed flax",q,m["canvas"],"spine",.004,.002)
    path("Blue strip sewn vertically on square",
         [(x+.023,y+.007,2.069),(x+.029,y+.012,1.886)],.017,m["shield_blue"],"spine")
    for z in (1.183,1.437):
        path("Flag strapped around back belt",
             [(x-.094,y-.052,z),(x-.032,y-.008,z-.020),(x+.016,y+.026,z+.010)],
             .012,m["leather"],"spine")


def body(role,m):
    h=1.11 if role=="shield_captain" else .965 if role=="saboteur" else .995
    v=[(1.001,0,.010,.147*h,.112),(1.087,0,.008,.145*h,.115),
       (1.190,0,.000,.166*h,.126),(1.291,0,.000,.187*h,.145),
       (1.390,0,.003,.203*h,.141),(1.468,0,.006,.169*h,.106),
       (1.527,0,.010,.078,.073)]
    textile=m["shield_blue" if role=="shield_captain" else "work_hide" if role=="saboteur" else "found_cloth"]
    outer=loft("Tailored arming doublet follows actual spine and pelvis",
               v,textile,"spine",n=45,wave=.039)
    bridge=[(.838,0,.021,.131*h,.110),(.900,0,.016,.171*h,.124),
            (.968,0,.015,.174*h,.133),(1.045,0,.009,.157*h,.120),(1.107,0,.006,.145*h,.115)]
    loft("Clothed pelvis lapped on thighs without seams",
         bridge,m["found_cloth" if role!="shield_captain" else "navy_dark"],"pelvis",n=39,wave=.024)
    hem=[(.824 if role=="shield_captain" else .746 if role=="saboteur" else .773,0,.009,.193*h,.151),
         (.884,0,.010,.184*h,.150),(.976,0,.007,.169*h,.145),
         (1.075,0,.006,.152*h,.131)]
    arcs=((.06,1.48),(1.67,3.06),(3.23,4.66),(4.77,6.20))
    for j,arc in enumerate(arcs):
        which="canvas" if role=="routier" and j==2 else "found_cloth" if role=="routier" else None
        loft("Separated split skirt panel",hem,m[which] if which else textile,"pelvis",n=17,rng=arc,
             wave=.048,cap=False,
             deform=lambda x,y,z,a,i:(x,y,z+.032*cos(a*2+j) if i==0 else z))
        t=arc[0]+.024
        path("Coat edge sewing",
             [(x+rx*cos(t),y+ry*sin(t),z) for z,x,y,rx,ry in hem],.0040,m["work_hide"],"pelvis")
    if role=="routier":
        for key,rule in (("canvas",lambda x,y,z:x<-.058 and y<.016),
              ("patch",lambda x,y,z:x>.053 and z<1.301),
              ("work_hide",lambda x,y,z:y>.109 and z>1.233)):
            outer.data.materials.append(m[key])
            for f in outer.data.polygons:
                if rule(*f.center):
                    f.material_index=len(outer.data.materials)-1
        path("Mismatched stitch along salvaged back panel",[(.076,.106,1.084),(.102,.130,1.184),
             (.103,.153,1.278),(.071,.131,1.376),(.034,.088,1.475)],.006,m["leather"],"spine")
        for s in (-1,1):
            for i in range(6):
                z=1.161+i*.044
                x=s*(.122+.003*i)
                path("Sewn repaired padded seam",[(x,-.132,z),(x-.051*s,-.154,z+.007),
                     (x-.078*s,-.146,z+.011)],.0034,m["patch"],"spine")
    elif role=="shield_captain":
        loft("Rounded breast backplate under pavise",
             [(z,x,y-.009,rx*.95,ry+.015) for z,x,y,rx,ry in v[1:-1]],
             m["steel"],"spine",n=32,rng=(3.34,5.95),cap=False)
        for z in (1.096,1.150):
            loft("Overlapping waist frieze",[(z,0,.009,.182,.142),(z+.046,0,.009,.171,.129)],
                 m["steel"],"spine",n=25,rng=(3.23,6.13),cap=False)
        for s in (-1,1):
            pts=[(s*.158,.092,1.459),(s*.074,.171,1.354),(s*.074,.162,1.229),(s*.117,.140,1.091)]
            path("Continuous pavise shoulder harness",pts,.016,m["leather"],"spine")
        banner(m)
    else:
        utility_roll(m)
        for s in (-1,1):
            path("Work half-coat topstitched flap",[(s*.094,-.112,1.109),(s*.079,-.141,1.240),
              (s*.115,-.125,1.365),(s*.131,-.079,1.434)],.0067,m["leather_worn"],"spine")
            for i in range(4):
                ball("Dull work button",(s*(.029+i*.005),-.153,1.208+.049*i),
                     (.008,.006,.009),m["bronze"],"spine",14,9)
    loft("Layered waist harness",
         [(1.039,0,.008,.158*h,.134),(1.055,0,.008,.165*h,.143),
          (1.103,0,.008,.157*h,.139),(1.112,0,.007,.152*h,.130)],
          m["leather"],"pelvis",n=41,wave=.015)
    path("Hammered buckle not heraldry",[(-.030,-.141,1.051),(.030,-.141,1.052),
          (.036,-.141,1.099),(-.033,-.141,1.097)],.0067,m["bronze"],"pelvis",True)
    path("Buckling center pin",[(-.032,-.149,1.071),(.027,-.149,1.077)],
         .0039,m["bronze"],"pelvis")


def utility_roll(m):
    # The short cowl-cloak stays above the waist and clear of both arm paths.
    loft("Short asymmetrical shoulder cloak, folds in back",[
        (1.085,-.017,.041,.201,.166),(1.152,-.025,.032,.207,.169),
        (1.282,-.025,.024,.212,.170),(1.405,-.018,.014,.218,.145),
        (1.475,-.010,.016,.164,.104),(1.514,-.007,.020,.110,.079)],
        m["coal_cowl"],"spine",n=40,rng=(-.17,3.43),cap=False,wave=.065,
        deform=lambda x,y,z,t,i:(x,y,z+.060*cos(t) if i==0 else z))
    seam=[(-.179,.010,1.112),(-.168,.104,1.129),(-.114,.175,1.105),
          (-.040,.201,1.080),(.055,.177,1.098),(.115,.112,1.126),(.170,.032,1.151)]
    path("Rough binding along bottom of short cloak",seam,.0068,m["leather_worn"],"spine")
    # Canvas roll with sewn flaps and visible attachment to two real straps.
    x,y=-.039,.183
    loft("Rounded sewn utility satchel, weight carried below shoulder blades",[
         (1.034,x,y,.075,.041),(1.066,x,y,.130,.056),(1.143,x,y,.140,.070),
         (1.237,x,y,.139,.073),(1.308,x,y,.119,.053),(1.334,x,y,.090,.031)],
         m["roll_wool"],"spine",n=39,wave=.059)
    rail=[(x-.117,y+.006,1.321),(x-.076,y+.061,1.342),(x+.048,y+.065,1.329),
          (x+.113,y+.023,1.306)]
    path("Wrapped pack top visibly separate from body",rail,.022,m["roll_wool"],"spine")
    for sign in (-1,1):
        xx=x+sign*.073
        path("Satchel tie closes around the pack",
             [(xx,y-.014,1.305),(xx,y+.054,1.321),(xx,y+.078,1.254),
              (xx,y+.075,1.171),(xx,y+.055,1.077),(xx,y-.009,1.067)],
             .0095,m["leather"],"spine")
        path("Diagonal shoulder harness continues onto canvas pack",
             [(sign*.168,-.022,1.463),(sign*.149,.069,1.449),
              (xx,.142,1.391),(xx,y+.000,1.309)],.012,m["leather_worn"],"spine")
        for j in range(3):
            ball("Small stitched tab ends on satchel",(xx,y+.079,1.160+j*.037),
                 (.006,.004,.006),m["seam_linen"],"spine",12,8)


def pouch(role,m):
    if role=="shield_captain":
        return
    x=.145 if role=="routier" else -.155
    y=-.087 if role=="routier" else .015
    loft("Sagging coin pouch with rolled flap" if role=="routier" else "Work satchel under left elbow",
         [(.841,x,y,.031,.022),(.873,x,y,.066,.049),(.939,x,y,.071,.052),
          (.974,x,y,.058,.037),(.999,x,y,.043,.028)],m["work_hide"],"pelvis",n=32,wave=.058)
    path("Pouch flap sewn hem",[(x-.047,y-.023,.991),(x,y-.038,.984),(x+.046,y-.025,.988)],
         .008,m["leather_worn"],"pelvis")
    for i in range(5):
        xx=x-.039+i*.018
        path("Pouch binding discrete stitch",[(xx,y-.045,.920-i*.004),(xx+.002,y-.043,.908-i*.004)],
             .0026,m["edging"],"pelvis")
    for s in (-1,1):
        path("Real belt suspension",[(x+s*.030,y,.976),(x+s*.030,y-.005,1.034),
              (x+s*.030,y+.007,1.084)],.008,m["leather"],"pelvis")


def shield(m):
    p="prop.L"
    edge=[(-.248,-.052,-.354),(-.234,-.044,-.431),(-.174,-.051,-.455),
          (.177,-.051,-.455),(.240,-.047,-.413),(.257,-.054,-.329),
          (.257,-.058,.312),(.227,-.054,.368),(.135,-.060,.421),
          (-.138,-.061,.420),(-.231,-.055,.375),(-.254,-.057,.314)]
    plate("Tall chamfered oak pavise, armored edge",edge,m["bone"],p,.047,.010)
    liner=[(x*.816,y-.027,z*.941) for x,y,z in edge]
    plate("Actual canvas-covered shield front",liner,m["shield_blue"],p,.014,.007)
    path("Rolled perimeter steel shield moulding",edge,.016,m["iron"],p,True)
    for k in (-2,-1,1,2):
        x=.098*k
        path("Rear oak plank seams with tool marks",[(x,-.024,-.425),(x,-.020,-.219),
             (x,-.013,.057),(x,-.022,.275),(x,-.022,.370 if abs(k)==2 else .408)],
             .0036,m["leather_worn"],p)
    path("Main raised central spine marked pale",[(0,-.091,-.423),(0,-.110,-.270),
           (0,-.118,.017),(0,-.114,.247),(0,-.089,.402)],
           .018,m["canvas"],p,resolution=3)
    for v in (-1,1):
        for z in (-.373,-.198,.054,.238,.339):
            ball("Visible rolled rim rivet",(v*(.214 if abs(z)<.37 else .190),-.085,z),
                 (.012,.009,.012),m["bronze"],p,18,9)
        path("Fabric strip stitch down to rim",
             [(v*.198,-.084,-.356),(v*.201,-.086,-.215),
              (v*.212,-.088,.082),(v*.192,-.085,.335)],.004,m["edging"],p)
    loft("Shallow central drawn umbo",
         [(-.059,0,-.078,.066,.024),(-.028,0,-.086,.069,.034),(.011,0,-.091,.075,.041),
          (.065,0,-.084,.065,.024)],m["iron"],p,n=28,wave=.024)
    # The independently modeled glove closes around this internal handle.
    path("Real oak shield handgrip behind front plane",
         [(0,-.024,-.106),(0,.003,-.080),(0,.017,-.058),(0,.018,.062),
          (0,.002,.080),(0,-.025,.110)],.019,m["leather"],p)
    for z in (-.231,.237):
        path("Pavise leather rear hanging belt",
             [(-.204,-.023,z),(-.129,.034,z+.018),(.094,.032,z+.016),(.201,-.026,z)],
             .021,m["work_hide"],p)


def weapon(role,m):
    b="prop.R"
    m=dict(m,steel=m["forge_face"],edge=m["forge_edge"])
    stem("Dark leather weapon grip, separate from fingers",(0,0,-.082),(0,0,.105),
         .019,.017,m["leather"],b,n=18)
    for j in range(6):
        ring("Grip binding wraps", (0,0,-.061+j*.024),.020-j*.0006,.019-j*.0005,
             .0026,m["leather_worn"],b,n=24)
    if role=="shield_captain":
        path("Working quilloned short sword guard",[(-.102,0,.136),(-.073,0,.109),
            (0,0,.104),(.074,0,.110),(.104,0,.137)],.009,m["iron"],b)
        diamond_blade("Straight broad defensive sword",[(.106,0,.023,.011),
            (.196,0,.028,.010),(.430,0,.025,.009),(.613,0,.021,.006),(.795,0,.0008,.0007)],m,b)
        ball("Working sword disc pommel",(0,0,-.087),(.028,.022,.026),m["iron"],b,24,12)
        return
    if role=="routier":
        path("Mismatched falchion guard, short returned quillons",[(.061,0,.133),(0,0,.111),
             (-.056,0,.111),(-.075,0,.130)],.009,m["iron"],b)
        diamond_blade("Salvaged wide single-edged falchion",[
            (.106,.005,.026,.011),(.162,.013,.032,.011),(.328,.030,.039,.009),
            (.504,.061,.048,.007),(.617,.081,.051,.0046),(.706,.054,.034,.004),
            (.772,.012,.0008,.0006)],m,b)
        ball("Weight from repurposed pommel",(0,0,-.088),(.027,.021,.025),m["bronze"],b,24,12)
        return
    stem("Short working ash handle",(0,0,.068),(0,0,.492),.025,.022,m["bone"],b,n=18)
    stem("Dull ferrule",(0,0,.364),(0,0,.496),.032,.028,m["iron"],b,n=14)
    coords=[(-.039,0,.436),(.035,0,.438),(.082,0,.400),(.149,0,.369),(.199,0,.401),
            (.201,0,.454),(.177,0,.514),(.134,0,.558),(.065,0,.546),(-.034,0,.514)]
    plate("Compact independently held bent-edge field hatchet",coords,m["forge_face"],b,.035,.005)
    path("Honed outer bevel remains visible edge on",coords[3:8],.0065,m["forge_edge"],b)
    path("Face break at dull iron core",coords[0:3],.0045,m["coal_cowl"],b)
    ball("Handle-end iron band",(0,0,-.084),(.026,.022,.021),m["iron"],b,20,12)


def extra_sleeves(role,m):
    for s in ("L","R"):
        u="upper_arm."+s
        f="forearm."+s
        if role=="shield_captain":
            def lame(_):
                for j in range(4):
                    z=-.030+j*.048
                    w=.124-j*.009
                    loft("Ranked curved shoulder lames",[(z,0,0,w*.80,.094),
                          (z+.026,0,0,w,.107-j*.009),(z+.064,0,0,w*.89,.091-j*.008)],
                          m["steel"],u,n=24,rng=(.08,3.63) if s=="L" else (2.68,6.13),cap=False)
            along(u,lame)
            t="thigh."+s
            def pendant(_):
                for i in range(3):
                    z=.029+.072*i
                    loft("Field plate overlapping the thigh, separated knee",
                         [(z,0,.002,.109,.100),(z+.023,0,.002,.113,.104),
                          (z+.073,0,.002,.102,.093)],m["steel"],t,n=18,
                          rng=(3.34,5.96),cap=False)
            along(t,pendant)
        elif role=="saboteur":
            def work(length):
                loft("Hide upper sleeve, raised upper arm joint protected",
                    [(.004,0,.001,.079,.071),(.055,0,.004,.094,.081),(.125,0,0,.076,.066),
                     (.194,0,0,.057,.052),(length-.052,0,0,.050,.047)],
                     m["work_hide"],u,n=22,rng=(2.93,6.15) if s=="R" else (.04,3.08),cap=False)
            along(u,work)
        else:
            def cloth(length):
                loft("Packed surplus shoulder panel sewn onto jack",
                     [(.016,0,0,.079,.077),(.086,0,.004,.094,.086),(.143,0,0,.078,.069),
                      (.203,0,0,.057,.054)],m["canvas" if s=="L" else "patch"],u,n=23,
                     rng=(3.79,6.15) if s=="L" else (.09,2.99),cap=False)
            along(u,cloth)
            if s=="R":
                def bracer(length):
                    loft("Found bracer fitted over one elbow",
                         [(.076,0,0,.057,.056),(.153,0,0,.047,.051),
                          (length-.028,0,0,.036,.041)],m["iron"],f,n=20,rng=(.02,2.85),cap=False)
                along(f,bracer)


def make(role,m):
    helm(role,m)
    body(role,m)
    pouch(role,m)
    limb_role="rondashier" if role=="shield_captain" else "militia"
    limbs(limb_role,m,{})
    extra_sleeves(role,m)
    weapon(role,m)
    if role=="shield_captain":
        shield(m)
