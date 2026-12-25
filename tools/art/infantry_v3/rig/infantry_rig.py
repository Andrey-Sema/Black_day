"""Black Day infantry R01 — armature, anatomy and fixed-pivot sprite bake."""
from collections import defaultdict
from math import cos, sin, radians, pi, tau, sqrt
from pathlib import Path
import bpy
from mathutils import Matrix, Quaternion, Vector
from bpy_extras.object_utils import world_to_camera_view

V = Vector
SIDES = ('R', 'L')
SIGNS = {'R': -1, 'L': 1}
WIDTH, HEIGHT, FRAMES = 192, 144, 6
PIVOT = (64, 121)
PIXELS_PER_METER = 46.5
VIEW_ROWS = ('idle', 'walk', 'ready', 'attack', 'reload', 'climb', 'hit')
SIDE_ROWS = ('idle', 'walk', 'ready', 'attack', 'reload', 'hit', 'death')
VIEWS = {'front': (0, -1), 'back': (0, 1), 'side': (-1, -.32)}
# Image-space visible sole calibration, constant across every fighter/pose.
# Not cropping; model origin remains at ground and game pivot is unchanged.
SOLE_BIAS = {'front': 3, 'side': 5, 'back': 1}
GRIP_OFFSET = V((0, -.069, -.018))
IDENTITY = Quaternion()
SCENE_VERSION = 'BD infantry r01'

def lerp(a, b, q):
    return V(a).lerp(V(b), q)

def make_rest():
    bones = {}
    def bone(name, a, b, parent=None):
        bones[name] = (V(a), V(b), parent)
    bone('pelvis', (0, 0, .928), (0, 0, 1.071))
    bone('spine', (0, 0, 1.071), (0, 0, 1.491), 'pelvis')
    bone('head', (0, 0, 1.491), (0, 0, 1.775), 'spine')
    for side in SIDES:
        d = SIGNS[side]
        hip, knee, ankle = (d*.105, 0, .95), (d*.125, -.055, .54), (d*.14, 0, .126)
        toe = (d*.15, -.184, .085)
        shoulder = (d*.209, 0, 1.466)
        elbow = ((-.300, .021, 1.214) if side == 'R' else (.299, .030, 1.218))
        wrist = ((-.28, -.235, 1.23) if side == 'R' else (.27, -.215, 1.23))
        grip = V(wrist) + GRIP_OFFSET
        bone('thigh.'+side, hip, knee, 'pelvis')
        bone('shin.'+side, knee, ankle, 'thigh.'+side)
        bone('foot.'+side, ankle, toe, 'shin.'+side)
        bone('upper_arm.'+side, shoulder, elbow, 'spine')
        bone('forearm.'+side, elbow, wrist, 'upper_arm.'+side)
        bone('hand.'+side, wrist, V(wrist)+V((0,-.125,-.005)), 'forearm.'+side)
        # Detached control for carried / sheathed props.
        bone('prop.'+side, grip, grip+V((0,0,.18)))
    return bones
REST = make_rest()

def pose_matrix(name, anchor, rotation=IDENTITY):
    """Relative rotation of an object drawn in bind world coordinates."""
    initial = REST[name][0]
    return Matrix.Translation(anchor) @ rotation.to_matrix().to_4x4() @ Matrix.Translation(-initial)

def ik(origin, target, pole, n1, n2):
    """Return physical elbow/knee + reached endpoint; lengths remain exact."""
    root, goal, bend = V(origin), V(target), V(pole)
    delta = goal - root
    if delta.length < 1e-7:
        delta = V((0., 0., -.001))
    direction = delta.normalized()
    d = max(abs(n1-n2)+.001, min(n1+n2-.001, delta.length))
    projected = bend-root
    normal = projected-direction*projected.dot(direction)
    if normal.length < .001:
        normal = direction.cross(V((1,0,0)))
        if normal.length < .001:
            normal = direction.cross(V((0,1,0)))
    near = (n1*n1-n2*n2+d*d)/(2*d)
    out = root+direction*near+normal.normalized()*sqrt(max(0.0,n1*n1-near*near))
    return out, root+direction*d

class Rig:
    """A single anatomical armature with independently posed gear sockets."""
    def __init__(self, name='BD_Infantry'):
        data = bpy.data.armatures.new(name)
        self.object = bpy.data.objects.new(name, data)
        bpy.context.collection.objects.link(self.object)
        bpy.context.view_layer.objects.active = self.object
        self.object.select_set(True)
        self.object.show_in_front = True
        self.object['rig_contract'] = SCENE_VERSION
        self.object['rights'] = 'Original Black Day procedural production source'
        bpy.ops.object.mode_set(mode='EDIT')
        for name, (a,b,parent) in REST.items():
            eb = data.edit_bones.new(name)
            eb.head, eb.tail = a,b
            if parent:
                eb.parent = data.edit_bones[parent]
        bpy.ops.object.mode_set(mode='OBJECT')
        self.bind = {bone.name:bone.matrix_local.copy() for bone in data.bones}
        self.goal = dict(self.bind)
        self.base_geom = defaultdict(list)
        self.mounts = defaultdict(list)
        self.profile, self.hand, self.off_grip = 'sword', 'R', 0.
        self.left_is_shield = False
        self.pose_hook = None
        self.action, self.col, self.variant = 'idle', 0, 0
        self.wrist_errors = {}
        self.materials = None
        self.owns = []

    @staticmethod
    def length(name):
        """Length in the authored skeleton; a heroic build keeps its own."""
        a, b, _ = REST[name]
        return (b - a).length

    def attach(self, obj, bone, part=None):
        """Attach existing rest-world object transform at the bone, preserving exact bind pose."""
        if bone not in self.bind:
            raise KeyError(bone)
        before = obj.matrix_world.copy()
        # For new objects the view layer may not yet have evaluated location changes.
        if obj.parent is None:
            before = obj.matrix_basis.copy()
        length = self.object.data.bones[bone].length
        parent_world = self.object.matrix_world @ self.bind[bone] @ Matrix.Translation((0,length,0))
        obj.parent = self.object
        obj.parent_type, obj.parent_bone = 'BONE', bone
        obj.matrix_parent_inverse = parent_world.inverted()
        obj.matrix_basis = before
        self.owns.append(obj)
        if part:
            obj['body_part'] = part
            self.base_geom[part].append(obj)
        return obj

    def attach_prop(self, obj, side='R', grip_local=True):
        """Every prop uses a separate model with local (0,0,0) at grip, longitudinal +Z."""
        name = 'prop.'+side
        if grip_local:
            obj.matrix_basis = Matrix.Translation(REST[name][0]) @ obj.matrix_basis
        self.mounts[side].append(obj)
        return self.attach(obj,name)

    def add_weighted_mesh(self, obj, weights):
        """Optional soft body/garment seam mesh; weights = bone -> {vertex: amount}."""
        for bone, entries in weights.items():
            vg = obj.vertex_groups.new(name=bone)
            for index, amount in entries.items():
                vg.add([index], amount, 'REPLACE')
        modifier = obj.modifiers.new('Anatomical rig deformation', 'ARMATURE')
        modifier.object = self.object
        modifier.use_deform_preserve_volume = True
        self.owns.append(obj)
        return obj

    def configure_weapon(self, profile, hand='R', off_grip=0., shield=False, pose_hook=None):
        self.profile, self.hand, self.off_grip = profile, hand, off_grip
        self.left_is_shield = shield
        if pose_hook is not None:
            self.pose_hook = pose_hook
        return self

    def world(self, name):
        """Current intended Blender bone matrix, with Y as Blender's bone length axis."""
        return self.goal[name].copy()

    def delta(self, name):
        """Maps any global bind point to its current rig point."""
        return self.goal[name] @ self.bind[name].inverted()

    def prop_delta(self, side):
        return self.delta('prop.'+side)

    def wrist(self, side, rest=False):
        k='hand.'+side
        return REST[k][0].copy() if rest else self.goal[k].translation.copy()

    def neutral_grip(self, side):
        return REST['prop.'+side][0].copy()

    def anchor(self, name, point, rotation=IDENTITY):
        self.goal[name] = pose_matrix(name, V(point), rotation) @ self.bind[name]

    def limb(self, name, root, target, rotation=None):
        a,b,_ = REST[name]
        r = rotation if rotation is not None else (b-a).rotation_difference(V(target)-V(root))
        self.anchor(name, root, r)

    def arm(self, side, wrist, pole=None, hand_rotation=None):
        arm, fore, hand = ('upper_arm.'+side,'forearm.'+side,'hand.'+side)
        d = SIGNS[side]
        shp = self.delta('spine') @ REST[arm][0]
        p = V(pole) if pole is not None else shp+V((d*.060,.070,-.325))
        e, w = ik(shp,V(wrist),p,self.length(arm),self.length(fore))
        self.limb(arm,shp,e)
        self.limb(fore,e,w)
        if hand_rotation is None:
            hand_rotation = (REST[fore][1]-REST[fore][0]).rotation_difference(w-e)
        self.anchor(hand,w,hand_rotation)
        self.wrist_errors[side]=(w-V(wrist)).length
        return w

    def leg(self, side, ankle, foot_angle=0.):
        thigh, shin, foot = ('thigh.'+side,'shin.'+side,'foot.'+side)
        d=SIGNS[side]
        h = self.delta('pelvis') @ REST[thigh][0]
        k,a=ik(h,V(ankle),h+V((d*.024,-.50,-.38)),
               self.length(thigh),self.length(shin))
        self.limb(thigh,h,k)
        self.limb(shin,k,a)
        self.anchor(foot,a,Quaternion((1,0,0),foot_angle))
        return a

    def set_prop(self, side, location, rotation=IDENTITY):
        self.anchor('prop.'+side, location, rotation)

    def grip(self, side, location, rotation=IDENTITY, pole=None,
             prop=True, hand_rotation=None):
        hand_rot = rotation if hand_rotation is None else hand_rotation
        wrist = self.arm(side,V(location)-hand_rot@GRIP_OFFSET,pole,hand_rot)
        actual = wrist + hand_rot@GRIP_OFFSET
        if prop:
            self.set_prop(side,actual,rotation)
        return actual

    def paired_grip(self, primary, location, rotation, off_grip):
        """Keep two physical hands on independent sockets of one object."""
        secondary = 'L' if primary == 'R' else 'R'
        rotation = rotation.copy()
        offset=V((0,0,float(off_grip))) if isinstance(off_grip,(int,float)) else V(off_grip)
        centers=[]
        radii=[]
        for side in (primary,secondary):
            centers.append(self.delta('spine') @ REST['upper_arm.'+side][0])
            radii.append(self.length('upper_arm.'+side)
                         +self.length('forearm.'+side)-.012)
        p=V(location)
        def constraints(q):
            w=q@GRIP_OFFSET
            return [centers[0]+w,centers[1]+w-q@offset]
        a,b=constraints(rotation)
        if (b-a).length >= sum(radii)-.004:
            # A fixed grip spacing can be incompatible with an extreme weapon
            # direction. Rotate the independent object toward the shoulder
            # line as little as needed, then keep its real grip spacing.
            vec=rotation@offset
            shoulder_line=centers[1]-centers[0]
            until=vec.rotation_difference(shoulder_line)
            for step in range(1,17):
                rotation=(IDENTITY.slerp(until,step/16))@rotation
                a,b=constraints(rotation)
                if (b-a).length < sum(radii)-.012:
                    break
        for unused in range(24):
            prior=p.copy()
            for c,r in zip((a,b),radii):
                diff=p-c
                if diff.length>r:
                    p=c+diff.normalized()*r
            if (p-prior).length<1e-6:
                break
        # One correct pose, not two independent clamping passes.
        pp=self.grip(primary,p,rotation)
        target=pp+rotation@offset
        ww=self.grip(secondary,target,rotation,prop=False)
        self.wrist_errors['paired']=(ww-target).length
        return pp,rotation

    def _melee(self, action, phase, col, variant):
        d = SIGNS[self.hand]
        off = 'L' if self.hand == 'R' else 'R'
        steady=self.neutral_grip(self.hand)
        recoil=(1.,.77,.50,.26,.10,0.)[col]
        h = self.profile
        pole = h in ('spear','pike','halberd','bill','staff','polearm')
        two = bool(self.off_grip)
        if action=='climb':
            # Motion is authored relative to ground level; the game's ladder
            # traversal supplies the actual world rise. A sheathed prop never
            # hangs from a climbing hand.
            if pole or h in ('bow','crossbow','arquebus','firearm','sling','ranged'):
                angular = V((0,0,1)).rotation_difference(V((d*.32,.19,.91)).normalized())
                self.set_prop(self.hand,(d*.15,.20,1.18),angular)
            else:
                # Sword or club hung by its guard at the hip, pointing down
                # and back instead of floating up in the rung-gripping hand.
                angular = V((0,0,1)).rotation_difference(V((d*.12,.43,-.894)).normalized())
                self.set_prop(self.hand,(d*.20,.084,1.016),angular)
            if self.left_is_shield:
                self.set_prop(off,(-d*.17,.23,1.15),Quaternion((0,0,1),pi))
            for side, b in ((self.hand, 0), (off, pi)):
                s = SIGNS[side]
                w = (s*.174,-.284,1.58+.193*cos(phase+b))
                self.arm(side,w,(s*.246,-.141,1.21),Quaternion((1,0,0),radians(-67)))
            return
        resting = Quaternion((0,1,0),radians(d*(12 if pole else 26))) @ Quaternion((1,0,0),radians(9 if pole else -27))
        axis = resting @ V((0,0,1))
        loc = steady.copy()
        if action == 'walk':
            loc.y += .05*cos(phase)
            loc.z += .018*cos(phase*2)
            axis = Quaternion((1,0,0),.11*cos(phase)) @ axis
        elif action == 'ready':
            if pole:
                loc = V((d*.24,-.335,1.14))
                axis = V((-d*.52,-.84,.13))
            else:
                loc = V((d*.33,-.19,1.42))
                axis = V((d*.65,.20,.73))
        elif action == 'attack':
            k = (1.,.88,.68,.46,.21,0.)[col]
            if pole:
                contact = (d*.22,-.58,1.14)
                forward = V((-d*.40,-.90,-.04 if not variant else .16))
            elif variant:
                contact = (d*.28,-.46,1.18)
                forward = V((-d*.17,-.87,-.46))
            else:
                contact = (d*.34,-.43,1.29)
                forward = V((d*.42,-.85,-.29))
            loc=steady.lerp(V(contact),k)
            axis=axis.lerp(forward,k)
        elif action=='hit':
            loc += V((d*.092,.14,-.102))*recoil
            axis = axis.lerp(V((d*.62,.37,.69)),recoil)
        elif action=='death':
            loc = V((d*.31,-.21,1.12))
            axis = V((d*.68,-.25,.30))
        if two and action in ('idle','walk','hit'):
            # Keep both hands on the pole. The cross-body diagonal brings the
            # upper grip within reach without lengthening the opposite arm.
            loc.x *= .68
            loc.y -= .033
            loc.z -= .08
            axis=axis.lerp(V((-d*.62,-.18,.75)),.78)
        rot = V((0,0,1)).rotation_difference(axis.normalized())
        # Grip alignment and precise follow-through for contact before rendering.
        if two:
            self.paired_grip(self.hand,loc,rot,self.off_grip)
            return
        self.grip(self.hand,loc,rot)
        if self.left_is_shield:
            of = -d
            position = V((of*.24,-.33,1.18))
            if action in ('ready','attack'):
                position += V((-of*.067,-.072,.077))
            if action == 'walk':
                position.z+=.025*sin(phase)
            if action == 'hit':
                position += V((of*.08,.070,-.045))*recoil
            self.grip(off,position,Quaternion((0,0,1),radians(of*13)))
        else:
            swing=.077*cos(phase) if action=='walk' else 0.
            position=(SIGNS[off]*.24,-.12+swing,1.107+(0.012 if action=='attack' else 0.))
            self.arm(off,position)

    def _fall(self, col):
        # Preserve the pose's skeletal coordinate frames, then use one
        # articulated fall. Rest on the shoulder/outer thigh on the final frame.
        # Reuse a less extended animation to start at first impact.
        phase=(.08,.35,.63,.84,.96,1.0)[col]
        self.pose('hit',min(col,3),apply=False)
        base=V((0,0,.86))
        fall=Quaternion((1,0,0),-1.39*phase) @ Quaternion((0,1,0),.16*phase)
        # As the body turns flat, root lowers. The effective height includes
        # layer thickness; this is not a freeze with the soles still upright.
        origin=V((-.23*phase,.05*phase,.91*cos(1.34*phase)-.015*phase))
        relative=Matrix.Translation(origin) @ fall.to_matrix().to_4x4() @ Matrix.Translation(-base)
        self.goal={name:relative@mv for name,mv in self.goal.items()}
        self.action,self.col='death',col

    def pose(self, action='idle', col=0, variant=0, apply=True):
        self.action, self.col, self.variant = action,col,variant
        self.goal = dict(self.bind)
        self.wrist_errors.clear()
        phase = col*tau/FRAMES
        q = (1.,.73,.46,.22,.078,0.)[col]
        idle=.005*cos(phase)
        hip=V((0,0,.903)); lean=0.; twist=0.; lower=0.
        recoil=V((0,0,0))
        if action=='idle':
            lower=-idle
        elif action=='walk':
            lower=.016+.022*abs(sin(phase))
            hip.x=.023*cos(phase)
            lean=.09
            twist=.11*cos(phase)
        elif action=='ready':
            lower, lean, twist=.041,.15,.11*SIGNS[self.hand]
        elif action=='attack':
            k=(1.,.88,.68,.46,.21,0.)[col]
            lower, lean, twist=.060*k,.25*k,(.29 if variant else -.33)*SIGNS[self.hand]*k
            hip.y=-.090*k
        elif action=='hit':
            lower, lean, twist=.160*q,-.34*q,.12*q
            hip.y=.062*q
            recoil=V((0,.015*q,-.034*q))
        elif action=='climb':
            lower, lean, twist=.09+.035*cos(phase*2),.18,.05*cos(phase)
            hip.y=-.06
        elif action=='reload':
            lower, lean, twist=.025,.09,.04
        elif action=='death':
            lower=.76*(col/(FRAMES-1))
            lean=-1.40*(col/(FRAMES-1))
            hip.y=.16*col/(FRAMES-1)
        hip.z-=lower
        hip_q=Quaternion((0,0,1),twist*.30) @ Quaternion((1,0,0),lean*.25)
        self.anchor('pelvis',hip,hip_q)
        spinepos=self.delta('pelvis') @ REST['spine'][0]
        chest_q=Quaternion((0,0,1),twist) @ Quaternion((1,0,0),lean)
        self.anchor('spine',spinepos,chest_q)
        neck=self.delta('spine') @ REST['head'][0]
        self.anchor('head',neck+recoil,Quaternion((0,0,1),twist*.72)@Quaternion((1,0,0),lean*.48))
        for side in SIDES:
            a=REST['foot.'+side][0].copy()
            s=SIGNS[side]
            a.x+=s*.042
            if action not in ('walk','climb'):
                a.y+=s*.025
            f=phase+(pi if side=='L' else 0)
            roll=0.
            if action=='walk':
                a.y += .162*cos(f)
                a.z += .085*max(0.,sin(f))
                roll=.26*max(0.,sin(f))
            elif action=='climb':
                a.y -= .057
                a.z += .114+.114*cos(f)
                roll=-.18*sin(f)
            self.leg(side,a,roll)
        self._melee(action,phase,col,variant)
        if self.pose_hook:
            self.pose_hook(self,action,col,variant)
        if action=='death':
            self._fall(col)
        if apply:
            self.apply()
        return self

    def apply(self):
        """Calculate transforms once per sampled frame, not per geometry piece."""
        # Pose matrices are armature-space. Convert to local basis with the
        # exact parent target, rather than depending on depsgraph update order.
        for bone in self.object.pose.bones:
            parent=bone.parent
            if parent is None:
                bone.matrix_basis=self.bind[bone.name].inverted() @ self.goal[bone.name]
            else:
                rest_local=self.bind[parent.name].inverted() @ self.bind[bone.name]
                bone.matrix_basis=rest_local.inverted() @ self.goal[parent.name].inverted() @ self.goal[bone.name]
        bpy.context.view_layer.update()

    def bake_actions(self, action_names=VIEW_ROWS+('death',), variant=0):
        """Record each six-frame cycle as an editable, detached Blender Action."""
        result={}
        for which in action_names:
            action=bpy.data.actions.new(self.object.name+' / '+which+(' 2' if variant else ''))
            self.object.animation_data_create()
            self.object.animation_data.action=action
            for frame in range(FRAMES):
                # Do not set scene.frame_set: avoid reapplying previous keys during authoring.
                self.pose(which, frame, variant)
                for pb in self.object.pose.bones:
                    for name in ('location','rotation_quaternion','scale'):
                        pb.keyframe_insert(name, frame=frame+1, group=pb.name)
            for fc in action.fcurves:
                for key in fc.keyframe_points:
                    key.interpolation='LINEAR'
            action.use_fake_user=True
            result[which]=action
        self.object.animation_data.action=None
        self.pose()
        return result

    def body(self, materials, omit=()):
        from infantry_body import make_body
        self.materials=materials
        return make_body(self, materials, omit)

def new_scene(samples=24, supersample=2):
    _MASKS.clear()
    bpy.ops.object.select_all(action='SELECT')
    bpy.ops.object.delete(use_global=False)
    for items in (bpy.data.meshes,bpy.data.armatures,bpy.data.materials,bpy.data.cameras,bpy.data.lights):
        for d in tuple(items):
            if d.users==0:
                items.remove(d)
    sc=bpy.context.scene
    sc.render.engine='CYCLES'
    sc.cycles.samples=samples
    sc.cycles.device='CPU'
    sc.cycles.seed=407
    sc.cycles.use_animated_seed=False
    sc.cycles.use_denoising=False
    sc.cycles.use_adaptive_sampling=True
    sc.cycles.adaptive_threshold=.04
    sc.cycles.max_bounces=4
    sc.cycles.diffuse_bounces=2
    sc.cycles.glossy_bounces=2
    sc.render.resolution_x=WIDTH*supersample
    sc.render.resolution_y=HEIGHT*supersample
    sc.render.resolution_percentage=100
    sc.render.film_transparent=True
    sc.render.image_settings.file_format='PNG'
    sc.render.image_settings.color_mode='RGBA'
    sc.render.image_settings.color_depth='8'
    sc.render.image_settings.compression=25
    sc.render.dither_intensity=0
    sc.render.fps=10
    sc.view_settings.view_transform='AgX'
    sc.view_settings.look='AgX - Medium High Contrast'
    sc.world.use_nodes=True
    ground=sc.world.node_tree.nodes.get('Background')
    ground.inputs['Color'].default_value=(.53,.61,.72,1)
    ground.inputs['Strength'].default_value=.35
    sc['sprite_contract']=SCENE_VERSION
    sc['coordinates']='Z up, face -Y, R on -X; meters; continuous proportions'
    return sc

def aim(obj, target):
    obj.rotation_euler=(V(target)-obj.location).to_track_quat('-Z','Y').to_euler()

def scene_camera(view='front'):
    sc=bpy.context.scene
    cam=sc.camera
    if cam is None:
        camera_data=bpy.data.cameras.new('Sprite orthographic camera')
        cam=bpy.data.objects.new('Sprite camera',camera_data)
        bpy.context.collection.objects.link(cam)
        sc.camera=cam
    d=cam.data
    d.type='ORTHO'
    d.ortho_scale=WIDTH/PIXELS_PER_METER
    d.clip_end=100
    d.shift_x=(WIDTH*.5-PIVOT[0])/WIDTH
    d.shift_y=(PIVOT[1]-SOLE_BIAS[view]-HEIGHT*.5)/WIDTH
    uv=V((*VIEWS[view],0)).normalized()
    origin=V((0,0,0))
    cam.location=uv*7+V((0,0,7*.466307658))
    aim(cam,origin)
    bpy.context.view_layer.update()
    xyz=world_to_camera_view(sc,cam,origin)
    if abs(xyz.x*WIDTH-PIVOT[0]) > .003 or abs((1-xyz.y)*HEIGHT-(PIVOT[1]-SOLE_BIAS[view])) > .003:
        raise RuntimeError(f'Orthographic origin is not on sprite pivot: {xyz!r}')
    r=cam.rotation_euler.to_matrix()@V((1,0,0))
    for name, loc, power, size, color in (
        ('Key', -3*r+uv*3+V((0,0,4.5)), 480, 3.2, (1.,.861,.710)),
        ('Fill', 2.5*r+uv*2+V((0,0,2.7)), 145, 4.0, (.794,.862,1.)),
        ('Edge', .6*r-uv*2+V((0,0,3.7)), 240, 2.6, (.86,.935,1.)),
    ):
        light=bpy.data.objects.get(name)
        if light is None:
            data=bpy.data.lights.new(name,'AREA')
            light=bpy.data.objects.new(name,data)
            bpy.context.collection.objects.link(light)
        light.location=loc
        light.data.energy=power
        light.data.shape='DISK'
        light.data.size=size
        light.data.color=color
        aim(light,(0,0,1.05))
    return cam

def render_frame(rig, view, row, col, path, variant=0):
    sc=bpy.context.scene
    scene_camera(view)
    rows=SIDE_ROWS if view=='side' else VIEW_ROWS
    action=rows[row] if isinstance(row,int) else row
    if action=='reload' and rig.profile not in ('bow','crossbow','arquebus','sling','firearm','ranged'):
        action='idle'
    rig.pose(action,col,variant)
    sc.render.filepath=str(Path(path).resolve())
    bpy.ops.render.render(write_still=True)

_MASKS={}
def _mask_material(r,g):
    key=r,g
    m=_MASKS.get(key)
    if m and m.name in bpy.data.materials:
        return m
    m=bpy.data.materials.new('Semantics '+str(key))
    m.use_nodes=True
    m.node_tree.nodes.clear()
    e=m.node_tree.nodes.new('ShaderNodeEmission')
    e.inputs['Color'].default_value=(r,g,0,1)
    o=m.node_tree.nodes.new('ShaderNodeOutputMaterial')
    m.node_tree.links.new(e.outputs[0],o.inputs[0])
    _MASKS[key]=m
    return m

def render_mask(rig, path):
    """Same geometry and sample position as the beauty render, emissive R/G classes."""
    sc=bpy.context.scene
    original=[]
    view=sc.view_settings.view_transform
    look=sc.view_settings.look
    samples=sc.cycles.samples
    film=sc.cycles.use_adaptive_sampling
    try:
        visited=set()
        for obj in rig.owns:
            if obj.data.as_pointer() in visited:
                continue
            visited.add(obj.data.as_pointer())
            for i,mat in enumerate(obj.data.materials):
                if mat is None:
                    continue
                original.append((obj,i,mat))
                obj.data.materials[i]=_mask_material(float(mat.get('team_r',0)),float(mat.get('team_g',0)))
        sc.view_settings.view_transform='Standard'
        sc.view_settings.look='None'
        sc.cycles.samples=4
        sc.cycles.use_adaptive_sampling=False
        sc.render.filepath=str(Path(path).resolve())
        bpy.ops.render.render(write_still=True)
    finally:
        for obj,i,mat in reversed(original):
            obj.data.materials[i]=mat
        sc.view_settings.view_transform=view
        sc.view_settings.look=look
        sc.cycles.samples=samples
        sc.cycles.use_adaptive_sampling=film
