"""Black Day R9 rondashier: a climb-only attached shield, same other poses."""
import bpy
import sys
import json
from pathlib import Path
from hashlib import sha256
from math import pi
from mathutils import Vector, Matrix, Quaternion
from mathutils.bvhtree import BVHTree

HERE=Path(__file__).resolve().parent
sys.path.insert(0,str(HERE.parent/"rig"))
from infantry_rig import scene_camera, render_mask

EXPECTED="f9c0baf4cbdd91a069d23bc79be5178bc697239ef46b79e4c806da79aa5a19e2"
MOUNT=Vector((.055,.174,1.263))
ANGLE=Quaternion((0,0,1),pi)

def action_for(rig,name):
    action=next(a for a in bpy.data.actions if a.name.endswith(" / "+name))
    rig.animation_data_create()
    rig.animation_data.action=action
    slots=[s for s in getattr(action,'slots',()) if s.target_id_type=='OBJECT']
    if slots: rig.animation_data.action_slot=slots[0]
    return action

def surface(obj, inverse=None):
    e=obj.evaluated_get(bpy.context.evaluated_depsgraph_get())
    mesh=e.to_mesh()
    matrix=e.matrix_world
    if inverse is not None: matrix=inverse@matrix
    pts=[matrix@v.co for v in mesh.vertices]
    faces=[tuple(p.vertices) for p in mesh.polygons]
    e.to_mesh_clear()
    return pts,faces

def find_body_anchor(outer,x,z):
    p,_,_,_=outer.ray_cast(Vector((x,.70,z)),Vector((0,-1,0)),1.0)
    if p is None: raise ValueError(("no body anchor",x,z))
    # Tiny physical overlap of the sewn strap's underside, not visible through front.
    return Vector((p.x,p.y+.003,p.z))

def sewn_ribbon(rig, points, leather):
    # Volumetric narrow leather fabric with an actual curved fold around the handle.
    verts=[]
    for p in points:
        for x,y in ((-.016,-.006),(.016,-.006),(.016,.006),(-.016,.006)):
            verts.append((p.x+x,p.y+y,p.z))
    faces=[(3,2,1,0)]
    for i in range(len(points)-1):
        for j in range(4):
            faces.append((4*i+j,4*i+(j+1)%4,4*(i+1)+(j+1)%4,4*(i+1)+j))
    faces.append(tuple(range(4*(len(points)-1),4*len(points))))
    me=bpy.data.meshes.new("Leather carry tab with real turned fold")
    me.from_pydata(verts,[],faces); me.update()
    ob=bpy.data.objects.new("Climb shield carry tab stitched to brigandine",me)
    bpy.context.collection.objects.link(ob)
    me.materials.append(leather)
    for p in me.polygons: p.use_smooth=True
    bevel=ob.modifiers.new("Rounded leather hem","BEVEL")
    bevel.width=.0025; bevel.segments=2
    # Mesh vertices are in original bind/world coordinates.
    ob.parent=rig; ob.parent_type='BONE'; ob.parent_bone='spine'
    bone=rig.data.bones['spine']
    ob.matrix_parent_inverse=(rig.matrix_world @ bone.matrix_local @ Matrix.Translation((0,bone.length,0))).inverted()
    ob.matrix_basis=Matrix.Identity(4)
    # Only the extended carry loop is visible on climb. Stowed under coat otherwise.
    for prop in ('hide_render','hide_viewport'):
        drv=ob.driver_add(prop).driver
        drv.type='SCRIPTED';var=drv.variables.new();var.name='stowed'
        var.type='SINGLE_PROP';var.targets[0].id=rig;var.targets[0].data_path='["stow_shield"]'
        drv.expression='stowed < 0.5'
    return ob

def build(original, target):
    assert sha256(original.read_bytes()).hexdigest()==EXPECTED,"source mismatch"
    bpy.ops.wm.open_mainfile(filepath=str(original),load_ui=False)
    scene=bpy.context.scene
    rig=next(o for o in scene.objects if o.type=='ARMATURE')
    rest={b.name:b.matrix_local.copy() for b in rig.data.bones}
    saved={b.name:b.matrix_basis.copy() for b in rig.pose.bones}
    action_for(rig,'climb')
    scene.frame_set(1)
    delta=rig.matrix_world @ rig.pose.bones['spine'].matrix @ rest['spine'].inverted()
    armor=next(o for o in scene.objects if o.name.startswith('Brigandine · indigo shell'))
    vs,fs=surface(armor,delta.inverted())
    outer=BVHTree.FromPolygons(vs,fs)
    top=find_body_anchor(outer,-.032,1.445)
    bottom=find_body_anchor(outer,.078,1.143)
    points=[top,Vector((-.006,.157,1.385)),Vector((.025,.162,1.325)),
            Vector((.04,.163,1.300)),Vector((.04,.188,1.286)),
            Vector((.04,.188,1.262)),Vector((.044,.163,1.244)),
            Vector((.061,.154,1.198)),bottom]
    leather=next(m for m in bpy.data.materials if m.name.startswith('Buff leather'))
    rig['stow_shield']=1
    sewn_ribbon(rig,points,leather)
    # Change only the six off-hand shield transforms in the climb Action.
    for name in ('idle','walk','ready','attack','reload','climb','hit','death','attack 2'):
        a=action_for(rig,name)
        for i in range(1,7):
            scene.frame_set(i)
            if name=='climb':
                spine=rig.pose.bones['spine'].matrix @ rest['spine'].inverted()
                # Unparented prop bone, so use same bind convention as shared Rig.
                new=spine@Matrix.Translation(MOUNT)@ANGLE.to_matrix().to_4x4()@Matrix.Translation(-rest['prop.L'].translation)@rest['prop.L']
                bone=rig.pose.bones['prop.L']
                bone.matrix_basis=rest['prop.L'].inverted()@new
                for k in ('location','rotation_quaternion','scale'):
                    bone.keyframe_insert(k,frame=i,group=bone.name)
            rig['stow_shield']=1 if name=='climb' else 0
            rig.keyframe_insert(data_path='["stow_shield"]',frame=i,group='Climb tab visibility')
        for channel in a.fcurves:
            if channel.data_path=='["stow_shield"]':
                for key in channel.keyframe_points: key.interpolation='CONSTANT'
            elif name=='climb' and channel.data_path.startswith('pose.bones["prop.L"]'):
                for key in channel.keyframe_points: key.interpolation='LINEAR'
    rig.animation_data.action=None
    rig['stow_shield']=0
    for bone in rig.pose.bones: bone.matrix_basis=saved[bone.name]
    bpy.context.view_layer.update()
    bpy.context.preferences.filepaths.save_version=0
    target.parent.mkdir(parents=True,exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=str(target),compress=True)

def bake(src, folder, cols):
    bpy.ops.wm.open_mainfile(filepath=str(src),load_ui=False)
    scene=bpy.context.scene; scene.render.threads_mode='FIXED';scene.render.threads=2
    rig=next(o for o in scene.objects if o.type=='ARMATURE')
    action_for(rig,'climb')
    owns=[o for o in scene.objects if o.type in ('MESH','CURVE','SURFACE')]
    from types import SimpleNamespace
    dummy=SimpleNamespace(owns=owns)
    folder.mkdir(parents=True,exist_ok=True)
    for view in ('front','back'):
        scene_camera(view)
        for col in cols:
            scene.frame_set(col+1)
            assert rig['stow_shield']==1
            assert not bpy.data.objects['Climb shield carry tab stitched to brigandine'].hide_render
            scene.render.filepath=str(folder/f"{view}-climb-{col}.png")
            bpy.ops.render.render(write_still=True)
            render_mask(dummy,folder/f"{view}-climb-{col}_mask.png")

if __name__=='__main__':
    args=sys.argv[sys.argv.index('--')+1:]
    if args[0]=='patch':
        build(Path(args[1]).resolve(),Path(args[2]).resolve())
    elif args[0]=='bake':
        bake(Path(args[1]).resolve(),Path(args[2]).resolve(),[int(c) for c in args[3].split(',')] if len(args)>3 else range(6))
