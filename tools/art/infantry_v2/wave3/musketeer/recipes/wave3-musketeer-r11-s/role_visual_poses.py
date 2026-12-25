"""Motion of stylized, inert art props for Black Day. No game rules."""
from math import sin,tau
from mathutils import Quaternion,Vector

Z=Vector((0,0,1))
Q=(1.,.82,.60,.39,.18,0.)

def firearm_pose(rig,act,col,alt):
    sar=rig.object["elite_faction"]=="sarven"
    spine=rig.delta("spine")
    if act=="climb":
        axis=Vector((-.52 if sar else .52,.10,.85)).normalized()
        rig.set_prop("R",spine@Vector((-.12 if sar else .11,.182,1.029)),
                     spine.to_quaternion()@Z.rotation_difference(axis))
        return
    t=col*tau/6
    q=Q[col]
    base=Vector((-.254,-.237,1.117 if sar else 1.188))
    casual=Vector((.455,-.842,.29) if sar else (.49,-.71,.39)).normalized()
    aim=casual.copy()
    pos=base.copy()
    r=.31 if sar else .322
    if act=="walk":
        pos+=Vector((.025*sin(t),.026*sin(t+.55),.022*sin(t*2)))
        aim+=Vector((.035*sin(t*.72),0,.055*sin(t)))
    elif act=="ready":
        pos=Vector((-.169 if sar else -.239,-.297,1.348))
        aim=Vector((-.10 if sar else .18,-.98,.092))
    elif act=="attack":
        # Pose the real capped art prop outside the torso line without
        # pointing it sideways in the front view. Faction/variant adjust
        # one body-space aim, never a per-camera sprite replacement.
        x=(-.345 if alt else -.239) if sar else (-.224 if alt else -.321)
        aim=casual.lerp(Vector((x,-.934,.135 if alt else .060)).normalized(),q)
        target=Vector(((-.230 if sar else -.255)+(.031 if alt else 0),-.271,1.405-.026*alt))
        pos=base.lerp(target,q)
    elif act=="reload":
        # A readable fiction-animation handling gesture. No functioning
        # mechanism, no external object or explicit operational sequence.
        k=(.32,.75,1,.78,.39,.06)[col]
        aim=casual.lerp(Vector((-.34 if sar else .43,-.362,.81)).normalized(),k)
        pos=base.lerp(Vector((-.225,-.261,1.026)),k)
        rig.grip("R",pos,Z.rotation_difference(aim.normalized()))
        left=Vector((.202-.181*k,-.111-.242*k,1.116+.031*sin(t)))
        rig.arm("L",left)
        return
    elif act=="hit":
        aim=casual.lerp(Vector((-.42 if sar else .53,-.49,.72)).normalized(),q*.77)
        pos+=Vector((-.030*q,-.06*q,-.18*q))
    rot=Z.rotation_difference(aim.normalized())
    rig.paired_grip("R",pos,rot,r)


def orbital_pose(rig,act,col,alt):
    sar=rig.object["elite_faction"]=="sarven"
    spine=rig.delta("spine")
    pelvis=rig.delta("pelvis")
    t=col*tau/6
    if act=="climb":
        rig.set_prop("R",pelvis@Vector((.235 if sar else -.23,.15,1.079)),
                     pelvis.to_quaternion())
        return
    q=Q[col]
    rest=Vector((-.294 if not sar else -.338,-.243,1.164 if not sar else 1.145))
    guard=Vector((.078,-.255,1.116))
    spin=Z.rotation_difference(Vector((-.40,-.56,.71)).normalized())
    if act=="attack":
        reach=Vector((-.382 if alt else -.282,-.49 if alt else -.56,1.493 if alt else 1.400))
        rest=rest.lerp(reach,q)
        guard=guard.lerp(Vector((.253,-.211,1.221)),q*.69)
        spin=Z.rotation_difference(Vector((-.40,-.82,.41) if alt else (-.12,-.83,.52)).normalized())
        rig.grip("R",rest,spin)
        if col==0:
            # A stylized release frame: the inert art prop is just clear of
            # the hand. It is not repeated in a second, flying sprite here.
            rig.set_prop("R",rig.world("prop.R").translation+Vector((-.012,-.035,.012)),spin)
        elif col in (1,2,3,4):
            rig.set_prop("R",pelvis@Vector((.234 if sar else -.23,.15,1.079)),
                         pelvis.to_quaternion())
    else:
        if act=="walk":
            rest+=Vector((.022*sin(t),.045*sin(t+.72),.023*sin(t)))
            guard+=Vector((.0,-.058*sin(t),.033*sin(t)))
        elif act=="ready":
            rest=Vector((-.278,-.244,1.341))
            guard=Vector((.131,-.25,1.193))
        elif act=="reload":
            k=(.14,.54,.89,1,.68,.22)[col]
            rest=rest.lerp(Vector((-.019,-.319,1.067)),k)
            guard=guard.lerp(Vector((.116,-.238,1.088)),k)
        elif act=="hit":
            rest+=Vector((-.072*q,.04*q,-.137*q))
        rig.grip("R",rest,spin)
    rig.arm("L",guard)
