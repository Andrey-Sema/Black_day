"""Original in-game visual-only shapes for arquebusier and slinger prototypes."""
from __future__ import annotations
from math import sin,cos,pi,radians
from pathlib import Path
import sys

ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/"src"))
sys.path.insert(0,str(ROOT.parent/"rig"))
from mathutils import Vector,Quaternion
from ranged_mesh import MeshBatch,palette,elliptical
from ranged_kit import RECOVERY,bind_flexible_hem,ranged_stance,sleeves
from infantry_materials import palette as anatomy_palette
import ranged_costume as costume

V=Vector
Q=Quaternion


def firearm_form(m,sarven):
    """Stylistic low-poly props are never in-game functional mechanisms."""
    q=MeshBatch("Sarven dark arquebus silhouette" if sarven else "Erenwald long ash arquebus silhouette",m)
    reach=.729 if sarven else .941
    points=[(0,.057,-.35),(0,.077,-.321),(0,.054,-.268),(0,.011,-.151),
            (0,0,-.073),(0,0,.053),(0,.011,.193),(0,.011,.386),
            (0,.011,reach-.031)]
    q.path(points,[.057,.066,.063,.046,.035,.038,.033,.024,.021],
           "leather" if sarven else "wood",.71,n=14)
    q.path([(0,-.034,-.028),(0,-.036,.084),(0,-.035,.246),(0,-.035,reach-.083),
            (0,-.035,reach)], [.025,.025,.021,.020,.031 if sarven else .025],
           "dark" if sarven else "steel",1.03,n=14)
    rim=.032 if sarven else .030
    q.donut((0,-.035,reach+.004),(1,0,0),(0,1,0),rim,.0078,"steel",15,7)
    q.ellipsoid((0,-.035,reach-.002),(.021,.021,.005),"dark",13,7)
    for z in (.172,.359,reach-.102):
        q.donut((0,-.012,z),(1,0,0),(0,1,0),.032,.0045,
                "accent" if sarven else "dark",12,6)
    # Distinct decommissioned-style decoration on canvas presentation only.
    if sarven:
        q.path([(0,.091,-.31),(0,.085,-.289),(0,.053,-.253)], [.047,.048,.035],
               "accent",.35,n=10)
        q.path([(0,.032,.082),(0,.031,.189),(0,.026,.289)], .013,"accent",.81,n=8)
    else:
        q.path([(-.021,.024,-.316),(-.028,-.018,-.203),(-.016,-.006,.025),
                (-.009,.005,.318),(-.008,.015,.614)],.008,"bow_edge",.55,n=8)
    q.path([(-.015,.005,.162),(-.043,.023,.095),(-.041,.059,.037),
            (-.029,.065,-.017),(-.025,.038,-.048)],.007,"steel",.76,n=8)
    return q.obj()


def cartridge_sash(m,sarven):
    q=MeshBatch("Campaign bandolier, caps and pouch",m)
    s=-1 if sarven else 1
    shape=[(s*.16,.037,1.463),(s*.16,-.092,1.435),(s*.108,-.166,1.381),
           (s*.036,-.185,1.28),(-s*.049,-.176,1.189),(-s*.14,-.127,1.093),
           (-s*.169,.04,1.099),(-s*.136,.161,1.175),(s*.022,.183,1.32),(s*.138,.163,1.41),
           (s*.16,.037,1.463)]
    q.path(shape,.032,"leather",.45,n=11,ref=(1,0,0))
    for j,at in enumerate(shape[2:6]):
        x,y,z=at
        d=.007 if j%2 else -.003
        q.path([(x,y-.014,z-.091),(x+d,y-.018,z-.06),(x,y-.026,z-.032),
                (x,y-.023,z-.016)],[.013,.018,.016,.012],"wood",.76,n=10)
        q.donut((x,y-.023,z-.022),(1,0,0),(0,1,0),.016,.0045,"accent",10,5)
    if sarven:
        q.ellipsoid((.184,.071,1.112),(.079,.047,.077),"leather",16,9)
        q.path([(.125,.033,1.122),(.171,.032,1.103),(.213,.035,1.119)],.007,"hem",.6)
    else:
        q.ellipsoid((-.159,.081,1.08),(.065,.07,.081),"cloth",16,9)
        q.path([(-.207,.041,1.091),(-.161,.020,1.084),(-.110,.039,1.09)],.008,"seam",.62)
    return q.obj()


def morion(m,sarven):
    q=MeshBatch("High Sarven peak" if sarven else "Erenwald swept morion",m)
    z0=1.686
    if sarven:
        data=((z0,.118,.145), (1.721,.134,.134), (1.781,.105,.109),
              (1.854,.065,.064),(1.913,.019,.018),(1.932,.003,.004))
        polygons=[elliptical(z,x,y,cy=.017,n=28,waviness=.025) for z,x,y in data]
        q.shell(polygons,"dark")
        q.path(polygons[0], .012,"accent",n=8)
        q.path([(0,-.138,1.711),(0,-.067,1.8),(0,-.029,1.872),(0,.02,1.931)],
              [.016,.015,.009,.005],"steel",.60,n=9)
        costume.chain_collar(q,.121,.135,.018)
        for s in (-1,1):
            q.plate([(s*.104,-.092,1.715),(s*.125,-.04,1.703),(s*.115,.02,1.63),
                     (s*.091,-.067,1.617)],"steel",.017,(-s,0,0))
    else:
        low=elliptical(z0,.174,.195,cy=.007,n=40,waviness=.031)
        brim=[(x,y,z+.053*((y-.023)/.185)**2) for x,y,z in low]
        q.shell([brim,elliptical(1.733,.123,.142,.008,n=40),
                 elliptical(1.805,.096,.096,.023,n=40),
                 elliptical(1.856,.038,.042,.027,n=40),
                 elliptical(1.862,.007,.009,.032,n=40)],"steel")
        q.path(brim,.009,"dark",.71,n=8)
        crest=[(0,-.127,1.76),(0,-.101,1.815),(0,-.06,1.874),(0,.026,1.916),
               (0,.114,1.863),(0,.151,1.795)]
        q.path(crest,[.015,.018,.022,.029,.022,.014],"steel",.62,n=9)
        for side in (-1,1):
            q.path([(side*.126,.047,1.721),(side*.105,.021,1.649),
                    (side*.076,-.036,1.571)],.014,"leather",.47,n=9)
    return q.obj()



def load_stick(m):
    q=MeshBatch("Painted staging rod",m)
    q.path([(0,0,-.065),(0,0,.0),(0,0,.14),(0,0,.38)],
           [.008,.010,.008,.007],"wood",.71,n=8)
    q.ellipsoid((0,0,.385),(.010,.011,.010),"steel",10,5)
    return q.obj()


def sling_coif(m,sarven):
    q=MeshBatch("City watch rolled cap" if sarven else "Flat huntsman's felt cap",m)
    if sarven:
        lower=elliptical(1.668,.123,.14,.021,n=38,waviness=.027)
        cap=[lower,elliptical(1.721,.128,.131,.019,n=38),
             elliptical(1.799,.117,.112,.046,n=38),
             elliptical(1.867,.063,.068,.064,cx=.014,n=38),
             elliptical(1.913,.010,.019,.076,cx=.032,n=38)]
        q.shell(cap,"cloth")
        q.path(lower,.021,"hem",.76,n=9)
        q.path([(-.095,-.078,1.71),(-.060,-.093,1.762),
                (-.022,-.059,1.844),(.032,.062,1.916)],.009,"seam",.62,n=8)
        scarf=[(-.074,-.105,1.535),(-.031,-.118,1.527),(.063,-.108,1.515),
               (.117,-.041,1.523),(.13,.057,1.527),(.164,.119,1.441),
               (.194,.118,1.349)]
        q.path(scarf,[.025,.033,.044,.036,.034,.038,.021],"cloth",.62,n=12)
        q.path(scarf[-3:],.010,"hem",.64,n=8)
    else:
        pad=[elliptical(1.645,.099,.102,.02,n=38),elliptical(1.692,.137,.133,.026,n=38),
             elliptical(1.731,.152,.137,.026,n=38),
             elliptical(1.776,.113,.110,.037,n=38),elliptical(1.797,.015,.021,.045,n=38)]
        q.shell(pad,"cloth")
        q.path(pad[1],.010,"hem",.74,n=8)
        brim=[(-.121,-.065,1.715),(-.101,-.127,1.709),(-.043,-.181,1.702),
              (.027,-.191,1.704),(.089,-.147,1.711),(.119,-.069,1.715)]
        q.plate(brim,"leather",.010,(0,0,-1))
        q.path(brim,.0055,"seam",.8,n=7)
        q.path([(-.094,-.007,1.683),(-.11,.089,1.646),(-.07,.127,1.611),
                (.063,.129,1.612),(.103,.076,1.641),(.096,-.008,1.683)],.019,"cloth",.5,n=9)
    return q.obj()

def gun_pose(stick,sarven):
    def hook(rig,action,col,variant):
        ranged_stance(rig,action,col,False,variant)
        k=RECOVERY[col]
        loc=V((-.132,-.235,1.23))
        axis=V((.59,-.42,.64)) if sarven else V((.59,-.29,.73))
        if action=="climb":
            rig.set_prop("R",(-.035,.214,1.077),Q((0,1,0),radians(27)))
            stick.hide_render=True
            stick.hide_viewport=True
            return
        if action=="walk":
            loc.y+=.045*cos(col*pi/3)
            loc.z+=.021*sin(col*pi/3)
        elif action=="ready":
            loc=V((-.124,-.229,1.468))
            axis=V((.01,-.999,.014))
        elif action=="attack":
            target=(-.173,-.198,1.495) if variant else (-.117,-.216,1.477)
            loc=loc.lerp(V(target),k)
            loc.y+=((0,.108,.069,.036,.008,0) if variant else (0,.071,.039,.016,.008,0))[col]
            axis=axis.lerp(V((.01,-.997,.035 if not variant else .071)),k)
        elif action=="reload":
            loc=V((-.108,-.259,1.205+.024*col))
            axis=V((.21,-.13,1.0)).lerp(V((.09,-.89,.43)),max(0,col-3)/2)
        elif action=="hit":
            loc+=V((-.07,.09,-.10))*k
            axis=axis.lerp(V((.66,-.17,.56)),k)
        elif action=="death":
            k=col/5
            loc+=V((-.075,.075,-.81))*k
            axis=axis.lerp(V((.63,-.18,.28)),k)
        rot=axis.normalized().to_track_quat("Z","Y") @ Q((0,0,1),pi)
        hand=Q((0,0,1),radians(-39))@Q((1,0,0),radians(-1))
        actual=rig.grip("R",loc,rot,pole=(-.361,.071,1.180),hand_rotation=hand)
        off=actual+rot@V((0,.036,.22 if sarven else .25))
        show=action=="reload" and col in (1,2,3)
        if show:
            target=(.252,-.287,1.486+.043*sin(col*pi/3))
            w=rig.grip("L",target,Q((0,0,1),radians(-66)),prop=False)
            d=V((-.28,-.02,-1)).normalized()
            rig.set_prop("L",w,V((0,0,1)).rotation_difference(d))
        else:
            pole=(.39,-.073,1.21) if action=="attack" and variant and col<3 else (.38,-.033,1.09)
            rig.grip("L",off,Q((0,0,1),radians(-67)),pole=pole,prop=False)
        stick.hide_render=not show
        stick.hide_viewport=not show
    return hook


def sling_form(m,sarven):
    q=MeshBatch("Braided split sling and shallow leather pocket",m)
    # A real air gap inside the braid prevents the sleeve/cord from
    # collapsing into a single stick silhouette at game scale.
    h=.676 if sarven else .721
    a=[(0,0,0),(-.035,-.038,.131),(-.087,-.061,.287),(-.085,-.054,.437),
       (-.040,-.016,h-.097),(-.027,.008,h-.039)]
    b=[(0,.035,.005),(.041,.066,.147),(.068,.101,.291),(.066,.091,.464),
       (.050,.064,h-.087),(.032,.037,h-.039)]
    q.path(a,.013,"cord",.79,n=10)
    q.path(b,.012,"seam",.77,n=10)
    q.path([a[-1],(0,.022,h-.012),b[-1]],[.017,.032,.016],"leather",.63,n=13)
    q.path([(-.018,.019,h-.049),(0,.006,h-.016),(.027,.039,h-.038)],
           .006,"bone",.71,n=8)
    q.path([(0,0,-.03),(0,0,.03)],[.016,.016],"leather",.7,n=8)
    return q.obj()


def sling_pose(pocket,sarven):
    bind=tuple(v.co.copy() for v in pocket.data.vertices)

    def deflect(action,col,variant):
        k=RECOVERY[col]
        phase=col*pi/3
        for vert,p in zip(pocket.data.vertices,bind):
            t=max(0.,min(1.,p.z/.67))
            if action=="climb":
                moved=(p.x*(1+t*.31),p.y+t*.083*cos(3*t),p.z*(1-.64*t)+.09*sin(4.4*t))
            elif action=="attack":
                # The open loop trails the moving attachment. Only the braid
                # and pouch flex; the hand and wrist retain bone lengths.
                # The loose returning tail opens at the finger but stays
                # attached at the pouch. No rigid racket outline on release.
                tail=(1.-t)**2*k if 60<=vert.index<120 else 0.
                moved=(p.x+t*t*(.068 if variant else -.073)*k+.129*tail,
                       p.y+t*t*(.09*cos(phase*.78)-.024)*k-.156*tail,
                       p.z-t*t*(.089+.015*sin(phase))*k+.090*tail)
            else:
                moved=(p.x+t*t*.033*sin(phase),p.y+t*t*.041*cos(phase),p.z)
            vert.co=moved
        pocket.data.update()

    def hook(rig,action,col,variant):
        deflect(action,col,variant)
        k=RECOVERY[col]; phase=col*pi/3
        g=V((-.273,-.282,1.183))
        axis=V((-.53,.13,-.84)) if sarven else V((-.65,.057,-.75))
        if action=="climb":
            rig.set_prop("R",(-.218,.143,1.189),Q((0,1,0),radians(.6)))
            return
        if action=="walk":
            g.y+=.075*cos(phase);g.z+=.045*sin(phase)
        elif action=="ready":
            g=V((-.304,-.233,1.48))
            axis=V((-.68,.17,.68))
        elif action=="attack":
            pos=(-.311,-.448,1.363) if not variant else (-.411,-.322,1.442)
            g=g.lerp(V(pos),k)
            direction=V((-.44,-.91,.06)) if not variant else V((-.72,-.68,.17))
            axis=axis.lerp(direction,k)
        elif action=="reload":
            if col<3:
                g=V((-.232,-.251,1.107+.044*col));axis=V((-.6,.05,-.81))
            else:
                g=V((-.269,-.225,1.224+.092*(col-3)));axis=V((-.44,.00,-.77+.48*(col-3)))
        elif action=="hit":
            g+=V((-.077,.12,-.137))*k
            axis=axis.lerp(V((-.63,.17,.72)),k)
        elif action=="death":
            k=col/5
            g+=V((-.09,.058,-.81))*k
            axis=axis.lerp(V((-.8,-.13,-.63)),k)
        rot=V((0,0,1)).rotation_difference(axis.normalized())
        rig.grip("R",g,rot,pole=(-.392,-.024,1.157))
        if action=="reload":
            off=.117 if col<2 else .08
            loc=V((off,-.221,1.019+.036*col))
        else:
            loc=V((.228,-.126+.064*cos(phase),1.157))
            if action=="idle":
                loc=V((.239,-.025,1.062+ .008*cos(phase)))
            if action in ("ready","attack"):
                loc=loc.lerp(V((.147,-.342,1.394)),k)
        rig.arm("L",loc,pole=(.384,-.011,1.095))
    return hook



def sling_jacket(m,sarven):
    q=MeshBatch("Short split herringbone working doublet",m)
    zs=((1.016,.171,.155),(1.104,.173,.163),(1.244,.198,.164),(1.37,.203,.142),
        (1.461,.153,.112))
    rings=[elliptical(z,x,y,.012,n=33,waviness=.045) for z,x,y in zs]
    q.shell(rings,"cloth")
    q.path(rings[0],.007,"hem",.68,n=8)
    if sarven:
        q.path([(.146,-.093,1.420),(.087,-.146,1.383),(.019,-.177,1.261),
                (-.092,-.183,1.129),(-.153,-.135,1.073)],.033,"leather",.46,n=11)
        q.path([(.151,-.103,1.427),(.083,-.172,1.383),(.021,-.184,1.266),
                (-.102,-.192,1.129),(-.161,-.144,1.074)],.0068,"hem",.76,n=8)
        for j in range(5):
            z=1.125+.053*j
            q.path([(-.15,-.109,z-.017),(-.078,-.162,z),(.0,-.171,z+.013)],
                   .004,"seam",.70,n=7)
    else:
        for z in (1.129,1.215,1.301,1.387):
            q.path([(-.018,-.172,z-.01),(.052,-.167,z+.02),(.117,-.139,z+.02)],
                   .006,"seam",.61,n=8)
            q.ellipsoid((-.022,-.174,z-.010),(.012,.006,.012),"bone",10,6)
        # Rawhide utility panels set low, with a real gap over the hip.
        q.plate([(-.161,-.083,1.242),(-.139,-.125,1.229),(-.102,-.143,1.073),
                 (-.152,-.105,1.066),(-.186,-.073,1.13)],"leather",.02)
    return q.obj()


def sling_wrap(m):
    q=MeshBatch("Union cross-shoulder wrapped linen",m)
    levels=[[(.137,-.079,1.421),(.185,-.057,1.417),(.203,.019,1.422),(.192,.096,1.424)],
            [(.072,-.173,1.353),(.156,-.146,1.367),(.212,-.041,1.391),(.208,.108,1.375)],
            [(.044,-.18,1.242),(.152,-.171,1.293),(.224,-.055,1.329),(.210,.114,1.305)],
            [(.149,-.126,1.196),(.176,-.117,1.226),(.216,.006,1.269),(.200,.123,1.248)]]
    q.shell(list(reversed(levels)),"hem")
    q.path(levels[-1],.008,"seam",.78,n=8)
    q.path([r[0] for r in levels],.006,"seam",.72,n=8)
    q.ellipsoid((.145,-.186,1.318),(.015,.008,.017),"accent",12,7)
    return q.obj()


def sling_backpack(m,sarven):
    q=MeshBatch("Arched slinger's stone satchel" if sarven else "Flat mended stone bag",m)
    if sarven:
        q.ellipsoid((.069,.174,1.212),(.142,.073,.166),"leather",21,14)
        q.path([(-.041,.205,1.351),(.047,.236,1.372),(.120,.230,1.351),
                (.164,.189,1.302)],.009,"seam",.75,n=8)
        q.path([(.142,.224,1.284),(.147,.235,1.233),(.148,.225,1.174)],.014,"leather",n=8)
        q.ellipsoid((.147,.243,1.235),(.020,.008,.014),"accent",12,7)
        straps=[(-.117,.043,1.449),(-.114,.112,1.408),(-.065,.175,1.354),
                (.047,.227,1.209),(.144,.181,1.084)]
    else:
        q.ellipsoid((-.033,.162,1.239),(.147,.067,.133),"leather",21,14)
        q.path([(-.157,.194,1.303),(-.084,.226,1.324),(.021,.227,1.327),
                (.099,.189,1.285)],.009,"seam",.75,n=8)
        straps=[(.145,.026,1.458),(.136,.103,1.408),(.079,.170,1.354),
                (-.054,.221,1.218),(-.132,.164,1.087)]
    q.path(straps,.027,"leather",.56,n=10)
    q.path([(x,y+.012,z+.007) for x,y,z in straps],.005,"seam",.70,n=7)
    for r in range(3):
        x=(-.075 if sarven else -.158)+r*.046
        q.path([(x,.213,1.282+r*.009),(x+.017,.23,1.296+r*.009)],.005,"bone",.64,n=7)
    return q.obj()


def arquebus_wool_vest(m):
    q=MeshBatch("Split siege wool protective sides",m)
    for side in (-1,1):
        layers=[
            [(side*.105,-.151,1.447),(side*.191,-.105,1.437),(side*.221,.008,1.43),
             (side*.199,.079,1.443)],
            [(side*.104,-.195,1.297),(side*.197,-.126,1.283),(side*.222,.005,1.285),
             (side*.199,.093,1.292)],
            [(side*.111,-.176,1.047),(side*.191,-.108,1.046),(side*.213,.019,1.037),
             (side*.182,.123,1.075)]
        ]
        q.shell(list(reversed(layers)),"cloth")
        q.path(layers[-1],.0107,"hem",.57,n=9)
        q.path([row[0] for row in layers],.0083,"seam",.63,n=7)
        for j in range(2):
            z=1.163+.098*j
            q.path([(side*.157,-.132,z),(side*.199,-.086,z+.007),
                    (side*.222,.004,z+.016)],.0038,"seam",.7,n=8)
    return q.obj()

def sarven_gun_cord_panel(m):
    q=MeshBatch("Union field doublet, shaped side lacings",m)
    for side in (-1,1):
        top=[(side*.198,-.083,1.294),(side*.224,-.010,1.320),
             (side*.212,.067,1.304),(side*.188,.110,1.311)]
        middle=[(side*.205,-.095,1.225),(side*.228,-.002,1.239),
                (side*.222,.061,1.239),(side*.192,.121,1.257)]
        bottom=[(side*.176,-.104,1.104),(side*.209,-.019,1.119),
                (side*.209,.065,1.115),(side*.185,.136,1.156)]
        q.shell([bottom,middle,top],"cloth")
        q.path(bottom,.0075,"hem",.62,n=8)
        q.path([row[0] for row in (bottom,middle,top)],.005,"seam",.62,n=8)
        for i in range(3):
            z=1.149+i*.036
            q.path([(side*.219,.019,z),(side*.222,.042,z+.013),
                    (side*.223,.061,z+.003)],.0047,"seam",.51,n=8)
    return q.obj()


def sarven_gun_cuffs(rig,m):
    from infantry_rig import REST
    for side in ("R","L"):
        a,b,_=REST["forearm."+side]
        q=MeshBatch("Tied wool oversleeve with folded cuff "+side,m)
        # The loose sleeve covers the near elbow, leaving steel on the wrist.
        q.path([a.lerp(b,.06),a.lerp(b,.17),a.lerp(b,.28),a.lerp(b,.43),a.lerp(b,.50)],
               [.061,.069,.064,.060,.053],"cloth",1.02,n=16)
        q.path([a.lerp(b,.41),a.lerp(b,.455),a.lerp(b,.49)],
               [.057,.061,.054],"hem",.995,n=13)
        s=-1 if side=='R' else 1
        pt=a.lerp(b,.38)+V((.051*s,-.017,.026))
        q.path([pt+V((.006*s,.022,.018)),pt,pt+V((.005*s,-.027,-.019))],.0057,"seam",n=8)
        rig.attach(q.obj(),"forearm."+side)


def sling_waist(m,sarven):
    q=MeshBatch("Stone purse and compact soft coif",m)
    if sarven:
        c=(.156,-.027,1.046)
        q.ellipsoid(c,(.085,.084,.097),"leather")
        q.path([(.095,-.105,1.058),(.154,-.117,1.043),(.218,-.103,1.066)],
               .012,"hem",.73,n=8)
        q.path([(.209,.051,1.009),(.219,.053,1.060),(.188,.060,1.135)],.018,"cord")
    else:
        c=(-.184,-.013,1.041)
        q.ellipsoid(c,(.096,.07,.083),"leather")
        q.path([(-.253,-.075,1.062),(-.183,-.089,1.049),(-.117,-.074,1.069)],
               .009,"seam",.77,n=8)
    return q.obj()


def build(rig,faction,kind,style=0):
    sarven=faction=="sarven"
    m=palette(faction)
    inner=anatomy_palette(faction,style)
    inner["cloth"]=m["cloth"];inner["trim"]=m["hem"]
    m["boot"]=inner["leather"]
    rig.body(inner,omit=("skirt","belt"))
    bind_flexible_hem(rig,costume.coat_tails(m,sarven,False,style))
    if kind=="arquebusier":
        rig.attach(morion(m,sarven),"head")
        rig.attach(costume.brigandine(m,sarven,False,style),"spine")
        rig.attach(cartridge_sash(m,sarven),"spine")
        rig.attach(sarven_gun_cord_panel(m) if sarven else arquebus_wool_vest(m),"spine")
        sleeves(rig,m,sarven,kind)
        if sarven:
            sarven_gun_cuffs(rig,m)
        for bone,part in costume.gaiters(m,sarven,kind,style):
            rig.attach(part,bone)
        stick=load_stick(m)
        rig.attach_prop(firearm_form(m,sarven),"R")
        rig.attach_prop(stick,"L")
        rig.configure_weapon("arquebus","R",pose_hook=gun_pose(stick,sarven))
    else:
        rig.attach(sling_coif(m,sarven),"head")
        rig.attach(sling_jacket(m,sarven),"spine")
        rig.attach(sling_waist(m,sarven),"pelvis")
        rig.attach(sling_backpack(m,sarven),"spine")
        if sarven:
            rig.attach(costume.mantle(m,True,style),"spine")
            rig.attach(sling_wrap(m),"spine")
        pocket=sling_form(m,sarven)
        rig.attach_prop(pocket,"R")
        rig.configure_weapon("sling","R",pose_hook=sling_pose(pocket,sarven))
    rig.object["faction_art"]=faction
    rig.object["unit_art"]=kind
    rig.pose()
    from visual_stow import install
    install(rig,kind,m)
    return rig
