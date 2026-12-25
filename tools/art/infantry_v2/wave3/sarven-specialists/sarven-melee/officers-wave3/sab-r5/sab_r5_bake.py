"""Saboteur R5: distinct fictional utility silhouette, hood/cloak and separated axe."""
from pathlib import Path
import sys,bpy
from math import radians
from mathutils import Matrix,Vector
P=Path(__file__).resolve().parent
sys.path[:0]=[str(P.parent/"sab-r4"),str(P.parent)]
import bake_specialists as base
from sab_r4_bake import author as r4_author
from sarven_specialists import art_materials,solid,loft,mesh,tube,tone,ellipsoid,ringpoints,bind,ribbon,migrate_grip

def author(role="saboteur",samples=24,ss=2):
    r=r4_author(role,samples,ss)
    if role!="saboteur":return r
    m=art_materials()
    shadow=tone("TEAM_saboteur_dark_wool","242625","5a5148",.85,scale=26,bump=.0013,weave=True,team=1)
    for o in r.owns:
        for i,ma in enumerate(o.data.materials):
            if ma and (ma.name.startswith("SU_TEAM_field_wool") or
                (str(o.get("body_part","")).startswith(("upper_arm.","forearm.")) and ma.get("team_r",0)>.5)):
                o.data.materials[i]=shadow
    H=lambda o:bind(r,"head",o);S=lambda o:bind(r,"spine",o);P0=lambda o:bind(r,"pelvis",o)
    # Real pointed deep hood, open at the face. Existing visible eye strip
    # and underlying head geometry remain; the new outer hood wraps it.
    hood=tone("Shadowed weatherproof outer hood","211f1e","47413a",.85,scale=25,bump=.0015,weave=True)
    H(solid(loft("Distinct deep and pointed work hood",[(1.470,.104,.114,.049,0),
        (1.536,.111,.131,.046,0),(1.612,.128,.139,.034,0),(1.694,.132,.132,.013,0),
        (1.759,.114,.119,.016,-.004)],hood,a0=.72,a1=6.283185-.72,cap=False,count=36,wave=.072),.012))
    H(loft("Tapered downward swept hood crown",[(1.692,.132,.133,.013,0),(1.747,.121,.120,.017,-.004),
        (1.795,.096,.108,.027,-.008),(1.834,.059,.074,.051,-.016),(1.862,.009,.028,.065,-.012)],
        hood,wave=.06))
    for sign in (-1,1):
        H(tube("Rolled worn hood opening seam",[(sign*.086,-.087,1.55),(sign*.096,-.100,1.61),
           (sign*.104,-.101,1.685),(sign*.091,-.076,1.753),(sign*.049,-.031,1.805)],.007,m["binder"],6))
    H(solid(loft("Larger lowered face scarf, overlapping chin",[(1.527,.077,.104,-.004,0),
        (1.573,.095,.116,-.006,0),(1.608,.108,.123,-.002,0),(1.636,.107,.120,0,0)],
        m["deep"],a0=-1.38,a1=1.38,cap=False,count=27,wave=.042),.010))
    # Heavy charcoal half-mantle from one shoulder only. It hangs around
    # the back/side with a clear asymmetrical silhouette rather than
    # covering both arms. Actual contrasting cloth soffits and seams.
    front=[(.201,-.058,1.473),(.155,-.148,1.460),(.075,-.177,1.398),
           (.084,-.194,1.279),(.141,-.197,1.177),(.215,-.151,1.125),
           (.244,-.039,1.176),(.247,.042,1.317),(.237,.050,1.451)]
    fo=solid(mesh("Dark half cloak over nonweapon shoulder",front,[(0,1,8),(1,2,7,8),
          (2,3,6,7),(3,4,5,6)],hood),.019,.003)
    S(fo);S(tube("Folded heavy front cloak rim",front[:7],.0068,m["binder"]))
    rear=[(.165,.078,1.487),(.106,.176,1.463),(-.003,.190,1.396),(.018,.211,1.276),
          (.074,.235,1.134),(.148,.229,.831),(.241,.181,.965),(.253,.116,1.160),(.238,.085,1.410)]
    cloak=solid(mesh("Asymmetric trailing charcoal rear cloak",rear,[(0,1,8),(1,2,7,8),(2,3,6,7),(3,4,6),(4,5,6)],hood),.021,.004)
    # Lower cloak is genuinely dyed dark wool sewn into the neutral
    # upper charcoal layer, not a mask painted onto a neutral material.
    cloak.data.materials.append(shadow)
    for idx in (2,3,4):
        cloak.data.polygons[idx].material_index=1
    hem=tube("Turned rear cloak's uneven leather edge",rear[3:9],.0065,m["binder"])
    for o in (cloak,hem):
        w={v.index:min(.62,max(0.,(1.361-v.co.z)*1.74))for v in o.data.vertices}
        r.add_weighted_mesh(o,{"spine":{i:1-q for i,q in w.items()},"pelvis":w})
    S(ellipsoid("Worn plain bronze cloak hook",(.118,-.178,1.416),(.026,.013,.020),m["brass"]))
    # Visible darker dyed lining on other side of rear waist. The main
    # charcoal cloak remains uncolored; honest cloth cue is preserved.
    tail=loft("Dark dyed alternate rear coat facing",[(.767,.229,.185,.018,0),
       (.857,.239,.193,.019,0),(.968,.217,.160,.012,0),(1.069,.178,.132,.004,0)],
       shadow,a0=3.27,a1=4.41,count=22,cap=False,wave=.049)
    w={v.index:min(.58,max(0.,(1.005-v.co.z)*2.55))for v in tail.data.vertices}
    r.add_weighted_mesh(tail,{"pelvis":{i:1-q for i,q in w.items()},"thigh.R":w});solid(tail,.012)
    # Nonfunctional fictional work satchel and rolled cloth bundle.
    bag=loft("Clearly readable rounded canvas utility satchel",[(.779,.058,.037,.167,-.181),
       (.808,.086,.058,.184,-.184),(.964,.087,.071,.192,-.184),
       (1.010,.067,.054,.186,-.179)],m["binder"],count=24,wave=.062)
    P0(bag)
    P0(tube("Rolled cloth atop visible satchel",[(-.258,.212,.990),(-.207,.230,1.011),
         (-.166,.230,1.007),(-.119,.205,.990)],.041,m["linen"],14))
    for x in (-.223,-.149):
        P0(tube("Visible broad satchel tie",[(x,.195,1.028),(x,.253,.990),(x,.260,.894),
             (x,.232,.827),(x,.191,.807)],.0075,m["dark"],7))
    P0(ellipsoid("Plain utility satchel leather closure",(-.185,.264,.915),(.019,.012,.018),m["tan"]))
    # Same individual hatchet shaft, hand and animated grip, now with a
    # wider curved game silhouette. Existing mesh object's parent and
    # name stay intact so the frozen R4 motion/visibility hook still works.
    head=next(o for o in r.owns if o.name.startswith("Distinct small hatchet blade"))
    poly=[(-.014,.380),(.056,.459),(.137,.487),(.211,.464),(.238,.408),
          (.214,.333),(.175,.278),(.130,.296),(.123,.344),(.023,.328)]
    vv=[(x,-.017+.008*(x/.24)**2,z)for x,z in poly];back=[(x,-y,z)for x,y,z in vv]
    N=len(poly);me=bpy.data.meshes.new("Original curved compact game hatchet silhouette")
    me.from_pydata(vv+back,[],[tuple(range(N-1,-1,-1)),tuple(range(N,2*N))]
              +[(i,(i+1)%N,N+(i+1)%N,N+i)for i in range(N)]);me.update()
    face=tone("Hatchet aged matte steel face","606c69","a8b1a9",.49,.40,scale=42,bump=.0005)
    me.materials.append(face);me.transform(Matrix.Rotation(radians(-32),4,"Z"))
    head.data=me
    old=next(o for o in r.owns if o.name.startswith("Warm reflected iron cutting silhouette"))
    r.owns.remove(old);bpy.data.objects.remove(old,do_unlink=True)
    edge=tube("Distinct narrow curved ground edge on hatchet",vv[1:8],.0078,m["polished"])
    edge.data.transform(Matrix.Rotation(radians(-32),4,"Z"));migrate_grip(r,[edge],"R")
    return r
if __name__=="__main__":
    base.author=author;base.main()
