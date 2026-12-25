"""Climbing-only visual carry loops fitted to the original mesh rig.

This is decorative 2D game sprite production. It adds no gameplay parameters,
weapon internals, movement, joints, or source pose changes.
"""
from mathutils import Vector
from mathutils.bvhtree import BVHTree
from ranged_mesh import MeshBatch

V=Vector

PREFIX='Climb-only '

def install_keepers(rig, mats, kind, sarven):
    if kind not in ('pavise','crossbowman'):
        return
    armor=next(o for o in rig.owns if o.name.startswith('Field brigandine'))
    # Armor is rigid on the spine, including the existing two vertical E
    # harnesses or S diagonal leather sash; its mesh uses bind coordinates.
    tree=BVHTree.FromPolygons([v.co for v in armor.data.vertices],
                             [tuple(p.vertices) for p in armor.data.polygons],
                             all_triangles=False)
    def near_armor(point):
        return tree.find_nearest(V(point))[0]
    def on_prop(side,point):
        return rig.delta('spine').inverted() @ (
            rig.prop_delta(side) @ (rig.neutral_grip(side)+V(point)))
    def stitch_path(batch,pts,width,aspect=.35):
        # Shaped flat leather loop, with both ends sewn into existing pieces.
        batch.path(pts,width,'leather',aspect,n=12,ref=(1,0,0))
        # A thin stitched edge is separate geometry on the leather surface.
        trace=[p+V((0,.004,0)) for p in pts]
        batch.path(trace,.0031,'seam',.75,n=7,ref=(0,0,1))
    def bridge(one,two,target,end):
        a,b=map(V,(one,two))
        # A rounded intermediate arc; clips neither body nor weapon by changing
        # transforms. Endpoints remain fixed inside real carry contact meshes.
        mid=b.lerp(target,.48)+V((0,.008,.004))
        return [a,b,mid,target,end]

    def shield_keeper():
        name=PREFIX+'pavise carry tabs'
        q=MeshBatch(name,mats)
        if sarven:
            upper=[(-.086,.185,1.337),(-.060,.186,1.316)]
            lower=[(.027,.189,1.246),(.066,.172,1.206)]
        else:
            upper=[(.139,.167,1.39),(.141,.169,1.34)]
            lower=[(-.146,.171,1.224),(-.143,.161,1.2)]
        stitch_path(q,bridge(*upper,on_prop('L',(-.084,.063,.173)),
                            on_prop('L',(-.044,.042,.157))),.029)
        stitch_path(q,bridge(*lower,on_prop('L',(-.026,.042,-.038)),
                            on_prop('L',(0,.043,0))),.028)
        return q
    def sidearm_keeper():
        # Small hip frog. Two contacts on the armor's actual lower seam; the
        # middle of the leather wraps the existing decorative hilt only.
        q=MeshBatch(PREFIX+'hip carry frog',mats)
        low=near_armor((-.158,.075,1.047)); high=near_armor((-.157,.080,1.104))
        points=[high,high.lerp(on_prop('R',(0,.008,-.005)),.50),
                on_prop('R',(-.015,.012,-.007)),on_prop('R',(0,.020,.015)),
                on_prop('R',(.016,.008,.020)),low]
        stitch_path(q,points,.020,.48)
        return q
    def stock_keeper():
        q=MeshBatch(PREFIX+'contract stock carry loop',mats)
        if sarven:
            a=V((-.086,.185,1.337)); b=V((.027,.189,1.246))
        else:
            a=V((.139,.167,1.39)); b=V((.146,.171,1.224))
        p=lambda x,y,z:on_prop('R',(x,y,z))
        # Broad leather return across the visible exterior stock, joining the
        # two existing harness points. Artwork contact only.
        pts=[a,a.lerp(p(-.035,-.005,.105),.60),p(-.035,-.005,.105),
             p(-.023,.036,.12),p(.013,.040,.132),p(.034,.007,.15),
             b.lerp(p(.034,.007,.15),.52),b]
        stitch_path(q,pts,.026,.35)
        return q
    builders=[shield_keeper,sidearm_keeper] if kind=='pavise' else [stock_keeper]
    keepers=[]
    for make in builders:
        obj=rig.attach(make().obj(),'spine')
        obj.hide_render=True
        obj.hide_viewport=True
        keepers.append((obj,make))
    previous=rig.pose_hook
    def hook(rig,action,col,variant):
        if previous is not None:
            previous(rig,action,col,variant)
        visible=action=='climb'
        for obj,make in keepers:
            if visible:
                mesh=make()
                assert len(obj.data.vertices)==len(mesh.verts)
                for v,p in zip(obj.data.vertices,mesh.verts):
                    v.co=p
                obj.data.update()
            obj.hide_render=not visible
            obj.hide_viewport=not visible
    rig.pose_hook=hook
