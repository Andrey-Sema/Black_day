"""Original physical clothing and independent weapons for two paid-company soldiers."""
from math import cos,sin,pi,tau
import bpy
from erenwald_materials import material
from erenwald_shapes import loft,plate,path,stem,ball,ring,rivets,mesh
from erenwald_kit import head,limbs,along,diamond_blade

IDS=("gallowglass","landsknecht")


def materials(m):
    specs={
      "coal":("Coal-toned iron",("32383c","555d61","7b8181"),.54,.52,48,.11,"steel",0),
      "blade_face":("Satin ground broad steel",("798284","a8b1ac","c9d2c8"),.39,.36,49,.07,"steel",0),
      "blade_edge":("Light ground steel bevel",("9da9a7","d2d8d1","eeeee1"),.34,.31,62,.05,"steel",0),
      "mail_dark":("Interlocking dark mail links",("434947","6f7572","8d8f84"),.59,.46,49,.14,"mail",0),
      "wool":("Dark coarse field wool",("262e3a","4b5a6a","687584"),.91,0.,25,.12,"cloth",1),
      "gores":("Slate blue dress cloth, split gores",("323a50","586484","757d98"),.83,0.,27,.14,"cloth",1),
      "oat":("Umbered undyed sleeves and linen",("746651","a6977c","c9bda1"),.88,0.,29,.14,"cloth",0),
      "rust":("Madder-pattern lining",("4b302b","795246","a4775f"),.87,0.,26,.13,"cloth",0),
      "leather2":("Oiled and dried welt leather",("392e26","6c5540","957453"),.78,0.,37,.14,"cloth",0),
      "quill":("Buff feather fibre",("5c4933","a68a62","d1baa1"),.82,0.,45,.12,"cloth",0),
    }
    for key,spec in specs.items():
        m[key]=material(*spec)
    return m


def helm(role,m):
    g=role=="gallowglass"
    old={o.name for o in bpy.context.collection.objects}
    head("rondashier" if g else "spearman",m,"felt cap",.024 if g else .004)
    for o in list(bpy.context.collection.objects):
        if o.name not in old and o.name.startswith(("Felt cap","Felt seam")):
            bpy.data.objects.remove(o,do_unlink=True)
    if g:
        loft("Plain tall conical iron helmet",[(1.644,0,.017,.105,.109),(1.683,0,.012,.117,.120),
           (1.718,0,.018,.110,.116),(1.768,0,.026,.093,.100),
           (1.838,0,.032,.071,.076),(1.910,0,.036,.036,.041),(1.964,0,.039,.008,.011)],
           m["coal"],"head",n=50,
           deform=lambda x,y,z,a,i:(x,y,z+.062*max(0,-sin(a)) if i<2 else z))
        path("Hammered rolled helmet rim",[(.117*cos(a),.012+.122*sin(a),1.680+.056*max(0,-sin(a)))
             for a in (k*tau/64 for k in range(64))],.0062,m["edge"],"head",True)
        path("Strengthening crease along helmet",[(0,-.085,1.746),(0,-.053,1.801),
             (0,-.021,1.859),(0,.014,1.919),(0,.037,1.964)],.0065,m["steel"],"head")
        loft("Mail hangs under the conical helmet",[(1.472,0,.010,.119,.098),
              (1.535,0,.022,.111,.095),(1.655,0,.024,.104,.107),(1.690,0,.019,.103,.103)],
              m["mail_dark"],"head",n=32,rng=(-.10,pi+.09),cap=False)
    else:
        loft("Broad low brim feather beret",[(1.688,0,.011,.134,.130),(1.714,0,.011,.143,.141),
          (1.750,0,.013,.171,.164),(1.775,.014,.012,.175,.170),
          (1.803,.014,.010,.149,.142),(1.809,.012,.011,.091,.090)],
          m["gores"],"head",n=51,wave=.041)
        ring("Beret brim bearing linen overlap",(0,.011,1.700),.138,.138,.008,m["oat"],"head",.004)
        ring("Raised pieced felt crown seam",(.008,.011,1.772),.174,.167,.0047,m["wool"],"head",.014)
        for q in (0,1):
            points=[]
            for j in range(14):
                t=j/13
                points.append((-.084-.13*t+.026*q,.020+(.14+.05*q)*t*t,
                      1.779+.197*sin(t*pi*.91)-.032*t))
            path("Paired feather quill",points,.0042,m["oat"],"head")
            for sign in (-1,1):
                vv=[]
                for k,(x,y,z) in enumerate(points):
                    w=.029*max(0,sin(pi*(k+.1)/14))**.73
                    vv.extend([(x,y,z),(x+sign*w,y+sign*w*.42,z+.006*(sign-.2))])
                mesh("Separate feather vane",vv,[(i,i+1,i+3,i+2) for i in range(0,len(vv)-2,2)],
                    m["quill" if q==0 else "rust"],"head")


def torso(role,m):
    g=role=="gallowglass"
    w=1.085 if g else 1.108
    cuts=[(1.007,0,.010,.156*w,.119),(1.081,0,.011,.154*w,.120),
          (1.191,0,.005,.168*w,.129),(1.286,0,.001,.185*w,.144),
          (1.383,0,.007,.201*w,.145),(1.455,0,.012,.187*w,.112),
          (1.517,0,.015,.089,.079)]
    loft("Mail-backed arming garment" if g else "Full quilted jacket",
         cuts,m["mail_dark" if g else "gores"],"spine",n=46,wave=.037)
    loft("Clothed pelvis fitted under layered garment",[
         (.825,0,.020,.135*w,.109),(.901,0,.015,.167*w,.127),(.967,0,.014,.174*w,.130),
         (1.048,0,.010,.157*w,.120),(1.096,0,.010,.149*w,.116)],
         m["wool"],"pelvis",n=40,wave=.025)
    intervals=((.04,1.47),(1.65,3.06),(3.26,4.63),(4.81,6.22))
    for j,(a,b) in enumerate(intervals):
        hem=(.590 if g else .787)+(.024 if j%2==0 else -.018)
        levels=[(hem,0,.016,(.224 if g else .201)*w,.164),(.770 if g else .872,0,.014,.190*w,.148),
                (.918,0,.008,.173*w,.143),(1.057,0,.007,.155*w,.129)]
        mat=m["mail_dark" if g else "gores" if j!=2 else "oat"]
        loft("Independent split garment segment",levels,mat,"pelvis",n=26,rng=(a,b),cap=False,wave=.040)
        path("Handsewn slit border",[(x+rx*cos(a+.052),y+ry*sin(a+.052),z) for z,x,y,rx,ry in levels],
             .0052,m["leather2" if g else "rust"],"pelvis")
        if g and j in (0,2):
            loft("Overhauberk dyed wool tab transfers at belt",[
                 (.658,0,.009,.207*w,.171),(.803,0,.007,.194*w,.163),
                 (.936,0,.007,.174*w,.151),(1.081,0,.004,.155*w,.132)],
                 m["wool"],"pelvis",n=20,rng=(a+.095,b-.087),cap=False,wave=.049)
        elif not g:
            for q in range(3):
                t=a+(.19+.24*q)*(b-a)
                loft("Slashed lower cloth: tinted panel with light folds",[
                     (.844,0,.011,.202*w,.158),(.911,0,.005,.182*w,.147),
                     (.985,0,.005,.161*w,.137)],m["rust" if q==1 else "oat"],"pelvis",
                     n=8,rng=(t,t+.125),cap=False,wave=.037)
    if g:
        loft("Weighted broken wool mantle over mail collar",[
             (1.082,0,.031,.171,.140),(1.249,0,.024,.208,.159),(1.394,0,.018,.231,.141),
             (1.474,0,.019,.212,.101),(1.526,0,.014,.094,.074)],
             m["wool"],"spine",n=39,rng=(.09,3.98),cap=False,wave=.065)
        path("Cross-body leather strap bears gear",[
          (-.164,-.077,1.462),(-.092,-.154,1.391),(-.017,-.167,1.332),
          (.060,-.161,1.265),(.130,-.127,1.182)],.024,m["leather2"],"spine")
    else:
        for j in range(7):
            x=-.15+j*.050
            p=[(x*.79,-.118,1.109),(x*.94,-.143,1.196),(x,-.160,1.304),
               (x*.98,-.148,1.402),(x*.70,-.104,1.467)]
            path("Ribbed quilting of upper jacket",p,.010,m["oat" if j%2==0 else "rust"],"spine")
            if j in (1,4,6):
                path("Narrow stiff jacket bar",[(a,b-.006,c) for a,b,c in p[0:4]],.0055,m["coal"],"spine")
        loft("Asymmerically draped shoulder cloth",[
              (1.116,-.022,.021,.181,.151),(1.295,-.027,.010,.207,.167),
              (1.454,-.015,.010,.222,.120),(1.504,-.013,.014,.124,.079)],
             m["rust"],"spine",n=36,rng=(.94,2.99),cap=False,wave=.059)
    loft("Double leather belt in layered outfit",[
         (1.039,0,.008,.166*w,.137),(1.055,0,.009,.171*w,.142),
         (1.103,0,.010,.159*w,.136),(1.110,0,.010,.155*w,.130)],
         m["leather2"],"pelvis",n=43,wave=.018)
    path("Flat worn clasp",[(-.037,-.143,1.054),(.035,-.145,1.054),(.036,-.145,1.100),
        (-.036,-.142,1.101)],.0075,m["bronze"],"pelvis",True)
    x=.149 if g else -.147
    loft("Hanging tied contract purse",
         [(.847,x,-.052,.037,.027),(.887,x,-.051,.069,.042),(.946,x,-.051,.066,.041),
          (1.001,x,-.042,.042,.024)],m["leather2"],"pelvis",n=29,wave=.040)
    path("Handsewn downturned pouch flap",[(x-.042,-.077,.983),(x,-.086,.978),(x+.040,-.076,.979)],
         .0063,m["oat"],"pelvis")


def sleeves(role,m):
    g=role=="gallowglass"
    base=dict(m,navy=m["wool"],navy_dark=m["wool"],felt=m["oat"],steel=m["coal"])
    limbs("rondashier" if g else "militia",base,{})
    for side in ("L","R"):
        u="upper_arm."+side
        def elbow(length):
            if g:
                loft("Rounded mail sleeve follows one elbow",
                     [(.007,0,0,.093,.087),(.066,0,0,.107,.110),
                      (.159,0,0,.073,.067),(length-.018,0,0,.049,.048)],
                      m["mail_dark"],u,n=30,rng=(3.05,6.33),cap=False,wave=.038)
                return
            lvl=[(-.018,0,0,.065,.066),(.022,0,.001,.104,.105),(.073,0,.004,.126,.112),
                 (.122,0,.007,.116,.101),(.172,0,.004,.078,.076),
                 (length-.028,0,0,.064,.055)]
            loft("Full rounded linen volume inside slashed sleeve",lvl,m["oat"],u,n=37,wave=.045)
            for j in range(7):
                a=j*tau/7+.038
                loft("Distinct sewn sleeve tongue, lifted over cream lining",
                     [(z,x,y,rx+.006,ry+.006) for z,x,y,rx,ry in lvl[:-1]],
                     m["gores"] if j%3!=1 else m["rust"],u,n=7,rng=(a,a+.37),cap=False,wave=.069)
                path("Stitched raised slit binding",[
                     (x+(rx+.005)*cos(a),y+(ry+.005)*sin(a),z) for z,x,y,rx,ry in lvl[1:-1]],
                     .0034,m["oat"],u)
        along(u,elbow)


def props(role,m):
    t="prop.R"
    if role=="gallowglass":
        stem("Single continuous ash sparth handle", (0,0,-.490),(0,0,.941),
             .026,.024,m["bone"],t,n=19)
        for z in (-.440,.156,.397,.777):
            ring("Dark bound detail on solid haft",(0,0,z),.027,.027,.004,m["leather2"],t,n=24)
        stem("Dark head socket sits around handle",(0,0,.684),(0,0,.902),
             .037,.033,m["coal"],t,n=18)
        crescent=[(-.066,0,.683),(.037,0,.689),(.119,0,.629),(.264,0,.575),
            (.322,0,.659),(.349,0,.750),(.320,0,.864),(.259,0,.933),
            (.135,0,.899),(.020,0,.876),(-.063,0,.875)]
        plate("Broad sparth crescent plate with identifiable moving edge",
             crescent,m["steel"],t,.034,.006)
        path("Continuous light axe bevel",crescent[3:8],.0068,m["blade_edge"],t)
        path("Forging line arch buried in steel",[(x*.84,-.019,z+.007) for x,y,z in crescent[2:9]],
             .0039,m["coal"],t)
        for z in (.743,.835):
            ring("Thin steel cheekband",(0,0,z),.040,.034,.0045,m["edge"],t,n=26)
    else:
        stem("Independent long two-handed leather grip",(0,0,-.376),(0,0,.115),
             .023,.019,m["leather"],t,n=20)
        for i in range(14):
            ring("Hilt spiral relief",(.0,0,-.338+i*.030),.022,.022,.003,m["leather2"],t,n=22)
        path("Curved sword hand guard distinct from both gloves",[
          (-.189,0,.167),(-.167,0,.126),(-.096,0,.102),(-.038,0,.118),
          (0,0,.136),(.048,0,.116),(.111,0,.101),(.168,0,.119),(.194,0,.154)],
          .0124,m["coal"],t,resolution=4)
        path("Bright rolled quillon bead",[
          (-.172,-.008,.142),(-.119,-.011,.111),(-.050,-.009,.121),
          (0,-.010,.134),(.061,-.010,.114),(.132,-.010,.108),(.174,-.009,.128)],
          .005,m["blade_edge"],t)
        ball("Flat-sided counterweighted pommel",(0,0,-.374),(.042,.035,.040),m["coal"],t,26,12)
        edge=dict(m,steel=m["blade_face"],edge=m["blade_edge"])
        diamond_blade("Satin blade, broad spine and working point",
          [(.127,0,.037,.020),(.208,0,.044,.018),(.301,0,.046,.017),
           (.494,0,.041,.016),(.758,0,.034,.012),(1.008,0,.023,.009),
           (1.206,0,.012,.005),(1.306,0,.0007,.0007)],edge,t)
        for s in (-1,1):
            path("Ricasso guard lugs forged in place",[(s*.040,0,.307),(s*.061,0,.352),
                 (s*.077,0,.329)],.0089,m["coal"],t)


def make(role,m):
    helm(role,m)
    torso(role,m)
    sleeves(role,m)
    props(role,m)
