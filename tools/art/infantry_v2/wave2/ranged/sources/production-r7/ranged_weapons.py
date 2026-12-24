"""Nonfunctional game-art props, each with its own socket and contact geometry."""
from __future__ import annotations
from math import cos, sin, pi, radians
from mathutils import Vector, Quaternion
from ranged_mesh import MeshBatch


def bow(mats, sarven):
    q = MeshBatch("Recurved bow" if sarven else "Wooden hunting bow",mats)
    if sarven:
        coords = [(0,-.078,-.60),(0,.036,-.527),(0,.153,-.435),(0,.147,-.370),
                  (0,.041,-.270),(0,-.015,-.124),(0,-.025,-.048),(0,-.025,0),
                  (0,-.024,.048),(0,-.014,.124),(0,.047,.270),(0,.150,.370),
                  (0,.155,.436),(0,.039,.528),(0,-.077,.601)]
        r=[.014,.022,.028,.029,.033,.036,.035,.032,.035,.036,.033,.029,.028,.022,.014]
        q.path(coords,r,"wood",.89)
        q.path([(a,b-.023,c) for a,b,c in coords[1:-1]], [p*.48 for p in r[1:-1]],
               "bow_edge",.75)
    else:
        coords=[(0,.179,-.773),(0,.164,-.703),(0,.103,-.559),(0,.037,-.399),
                (0,-.010,-.22),(0,-.024,-.11),(0,-.026,0),
                (0,-.025,.123),(0,.003,.28),(0,.062,.453),
                (0,.131,.61),(0,.184,.727),(0,.194,.768)]
        r=[.010,.015,.021,.024,.028,.032,.032,.032,.028,.024,.020,.015,.010]
        q.path(coords,r,"wood",.84)
        q.path([(a,b-.017,c) for a,b,c in coords[1:-1]], [p*.52 for p in r[1:-1]],
               "bow_edge",.76)
    q.path([coords[0],(0,coords[0][1]-.005,coords[0][2]+.047)], .012,"bone",.85)
    q.path([coords[-1],(0,coords[-1][1]-.005,coords[-1][2]-.054)], .012,"bone",.85)
    q.path([(0,-.021,-.097),(0,-.008,-.059),(0,0,0),(0,-.008,.057),(0,-.025,.093)],
           [.024,.025,.027,.025,.023],"leather",.98)
    for z in (-.081,-.062,.057,.076):
        q.donut((0,-.004,z),(1,0,0),(0,1,0),.025,.0047,"cord",13,5)
    return q.obj(),Vector(coords[0]),Vector(coords[-1])


def moving_string(mats, name="Bowstring"):
    mesh = MeshBatch(name,mats)
    points = [(0,0,-.5),(0,.01,0),(0,0,.5)]
    mesh.path(points,.0046,"cord",n=6)
    return mesh.obj()


def set_string(obj,a,k,b,r=.0046):
    for i,p in enumerate((a,k,b)):
        axis=((k-a) if i==0 else (b-k) if i==2 else (b-a)).normalized()
        x=Vector((1,0,0)); x=(x-axis*x.dot(axis)).normalized()
        y=axis.cross(x)
        for j in range(6):
            obj.data.vertices[i*6+j].co=p+r*(x*cos(j*pi/3)+y*sin(j*pi/3))
    obj.data.update()


def arrow(mats, bolt=False):
    q=MeshBatch("Nocked arrow" if not bolt else "Nocked quarrel",mats)
    z=.427 if bolt else .661
    q.path([(0,0,0),(0,0,z)], .007 if bolt else .006,"wood",n=8)
    q.path([(0,0,z-.021),(0,0,z+.027),(0,0,z+.059)],
           [.009,.013,.001], "steel",.72,n=6)
    for i in range(3):
        a=i*2*pi/3
        x,y = cos(a),sin(a)
        q.plate([(0,0,.013),(.019*x,.019*y,.03),(.019*x,.019*y,.096),(0,0,.128)],
                "feather", .0015, (y,-x,0))
    return q.obj()


def crossbow(mats,sarven):
    q=MeshBatch("Compact capped tiller" if sarven else "Heavy ash tiller",mats)
    L=.420 if sarven else .626
    q.path([(0,.030,-.35),(0,.002,-.303),(0,-.004,-.165),(0,-.003,-.04),
            (0,-.008,.09),(0,-.005,.248),(0,-.001,L-.058),(0,0,L)],
           [.032,.049,.043,.041,.041,.034,.03,.019],
           "dark" if sarven else "wood",.71,n=12)
    if not sarven:
        q.path([(0,-.021,-.296),(0,-.044,-.105),(0,-.052,.119),
                (0,-.032,L-.055)], [.010,.012,.012,.009],"bow_edge",.74,n=8)
    q.path([(0,-.028,-.247),(0,-.037,-.065),(0,-.04,.123),
            (0,-.032,.295),(0,-.029,L-.022)], [.009,.009,.012,.012,.008],
           "accent" if sarven else "bone",.68,n=7)
    q.path([(0,.035,-.116),(0,.057,-.074),(0,.061,.02),(0,.036,.091)],
           .009,"dark",.83,n=8)
    q.path([(0,.024,.025),(0,.051,.085),(0,.045,.152)],
           [.012,.016,.009],"steel",.52,n=7)
    if sarven:
        q.path([(0,.008,.111),(0,.007,.212),(0,.009,.354)],
               [.046,.041,.031], "dark",.56,n=12)
        for z in (.149,.236,.319):
            q.donut((0,0,z),(1,0,0),(0,1,0),.038,.0048,"accent",12,5)
    W=.260 if sarven else .375
    for s in (-1.,1.):
        pts=[(0,-.014,L-.045),(s*.093,-.017,L-.038),(s*.162,-.022,L-.056),
             (s*W*.83,-.017,L-.098),(s*W,-.015,L-(.076 if sarven else .147))]
        # A lit, thick spur catches the eye along the axis of view. The visual
        # shot still points in world depth; the transverse arms are not rotated sideways.
        q.path(pts,[.033,.030,.024,.016,.010],"steel" if sarven else "dark",.81)
        q.path([(x,y-.013,z+.007) for x,y,z in pts],[.015,.018,.014,.010,.007],
               "steel",.75,n=8)
        q.path([pts[0],pts[1],pts[2]], [.025,.019,.01],"cord",.78,n=8)
    b=(0,-.031,L-.063)
    q.path([(-.081,.002,L-.028),(-.082,-.002,L+.047),(-.040,-.006,L+.092),
            (.040,-.006,L+.092),(.082,-.002,L+.047),(.079,.002,L-.030)],
           .012,"dark",.70,n=8)
    return q.obj(),Vector((-W,-.021,L-(.076 if sarven else .147))),        Vector((W,-.021,L-(.076 if sarven else .147))), Vector(b)


def shield(mats,sarven,variation=0):
    q=MeshBatch("Stepped Sarven mantlet" if sarven else "Tall rounded Erenwald pavise",mats)
    w=.228 if sarven else .245
    height=.597 if sarven else .622
    if sarven:
        # Chamfered shoulder, slight V at the sole; two broad structural color fields.
        outline=[(-w,.028,-.44),(-w,-.004,.405),(-.19,-.027,.53),(-.076,-.07,height),
                 (.076,-.07,height),(.19,-.027,.53),(w,-.004,.405),(w,.028,-.44),
                 (.109,-.045,-.535),(0,-.075,-.579),(-.109,-.045,-.535)]
    else:
        outline=[(-.108,-.039,-.57),(-.213,.009,-.505),(-w,.044,-.363),(-w,.013,.38),
                 (-.213,-.014,.493),(-.134,-.041,.579),(-.052,-.071,height),
                 (.052,-.071,height),(.134,-.041,.579),(.213,-.014,.493),
                 (w,.013,.38),(w,.044,-.363),(.213,.009,-.505),(.108,-.039,-.57)]
    center=(0,-.129,.025)
    q.add([center]+outline,[(0,i+1,(i+1)%len(outline)+1) for i in range(len(outline))],
          "shield", False)
    q.plate(outline,"wood",.034,(0,1,0))
    q.path(outline+[outline[0]],.018,"leather",.77,n=8)
    # Long raised structural boss that reads more clearly than paint alone.
    q.path([(0,-.078,-.555),(0,-.113,-.323),(0,-.137,.036),
            (0,-.117,.356),(0,-.083,.596)], [.022,.04,.063,.049,.019],
           "accent" if sarven else "dark",.87,n=10)
    if sarven:
        for s in (-1,1):
            pts=[(s*.033,-.119,.336),(s*.087,-.096,.245),
                 (s*.168,-.052,.153),(s*.202,-.028,.041),(s*.162,-.063,-.199)]
            # Canvas appliqué seated on the front face, broad enough to read at
            # .49. Its own cloth material, never a color flag on wood or steel.
            rib=[(s*.064,-.114,.395),(s*.091,-.111,.281),
                 (s*.154,-.073,.167),(s*.199,-.043,.051),(s*.151,-.075,-.22)]
            q.path(rib,.058,"cloth",.44,n=12)
            q.path([(x,y-.016,z+.024) for x,y,z in pts], .0055, "accent",n=8)
    else:
        for s in (-1,1):
            q.path([(s*.101,-.071,.547),(s*.112,-.095,.297),(s*.113,-.095,.028),
                    (s*.104,-.087,-.267),(s*.083,-.062,-.521)],
                   .045,"cloth",.42,n=10)
    for i,p in enumerate(outline):
        if i%2==variation%2:
            q.ellipsoid((p[0]*.891,p[1]-.012,p[2]*.935),(.014,.008,.012),"accent",9,6)
    q.path([(-.078,.012,-.052),(-.026,.042,-.038),(0,.043,0),
            (.024,.039,.040),(.062,.018,.044)], .022,"leather",.8)
    q.path([(-.126,-.032,.229),(-.119,.047,.211),(-.084,.063,.173),
            (-.044,.042,.157),(.018,.021,.153)], .025,"leather",.58)
    return q.obj()


def pavise_sword(mats,sarven):
    q=MeshBatch("Pavise short sidearm",mats)
    q.path([(0,0,-.101),(0,0,-.077),(0,0,.061)], [.019,.025,.023],"leather",.88)
    q.ellipsoid((0,0,-.111),(.039,.016,.028),"accent")
    cross=[(-.100,0,.075),(-.053,0,.064),(0,0,.061),(.053,0,.063),(.100,0,.085)]
    q.path(cross,.012,"steel",.68,n=7)
    c=.57 if sarven else .62
    bow=.037 if sarven else .008
    rings=[[(a,b,z) for a,b in ((-w+x,0),(x,-.013),(w+x,0),(x,.013),(-w+x,0))]
           for x,z,w in ((0,.075,.038),(0,.115,.043),(bow*.22,c*.49,.039),
                         (bow,c*.91,.025),(bow*1.8,c,.002))]
    q.shell(rings,"steel",False)
    q.path([(0,-.014,.122),(bow*.22,-.014,c*.49),(bow,-.013,c*.87)],
           .0048,"dark",.88,n=6)
    return q.obj()
