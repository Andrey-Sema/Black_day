"""Two anatomically reachable grips and distinct role silhouettes."""

from mathutils import Quaternion, Vector


def carry_anchor(faction_direction, greatsword):
    d=faction_direction
    return (Vector((-d*.12,.179,1.017 if greatsword else .974)),
            Vector((d*.81,.14,.57)).normalized())


def paired_melee(rig, action, frame, alternative):
    if action == "climb":
        # Diagonal harness behind the body; not aligned with either raised
        # forearm or connected to the hand by an apparent straight stripe.
        side = rig.hand
        is_sword = rig.object.get("elite_role") == "greatsword"
        d = -1 if rig.object.get("elite_faction") == "sarven" else 1
        origin, axis = carry_anchor(d, is_sword)
        body = rig.delta("spine")
        orient = body.to_quaternion() @ Vector((0.0,0.0,1.0)).rotation_difference(axis)
        harness = body @ origin
        rig.set_prop(side,harness,orient)
        return
    if not rig.off_grip:
        return
    side = rig.hand
    prop = "prop." + side
    orient = rig.delta(prop).to_quaternion()
    handle = rig.world(prop).translation
    axis = orient @ Vector((0.0, 0.0, 1.0))
    sarven = rig.object.get("elite_faction") == "sarven"
    pose = rig.object.get("elite_role","")
    if action in {"idle","walk","hit","ready"}:
        is_sword = pose == "greatsword"
        bob = handle - rig.neutral_grip(side)
        blend = {"idle":.94,"walk":.74,"hit":.44,"ready":.57}[action]
        if is_sword and not sarven:
            reference = Vector((-.60,-.27,.74))
            pose_handle = Vector((-.135,-.316,1.352))
        elif is_sword:
            reference = Vector((.45,-.33,.83))
            pose_handle = Vector((-.030,-.327,1.298))
        elif pose=="billman":
            # Workman's bill held lower and outboard, not the halberd guard.
            if sarven:
                reference=Vector((-.355,-.49,.796))
                pose_handle=Vector((-.235,-.263,1.115))
            else:
                reference=Vector((.68,-.41,.606))
                pose_handle=Vector((-.194,-.243,1.013))
        elif not sarven:
            reference = Vector((.10,-.156,.98))
            pose_handle = Vector((-.289,-.245,1.189))
        else:
            reference = Vector((.76,-.29,.64))
            pose_handle = Vector((-.222,-.301,1.174))
        axis = axis.lerp(reference.normalized(),blend).normalized()
        handle = handle.lerp(pose_handle+Vector((.0,bob.y*.22,bob.z*.28)),blend)
    elif action == "attack":
        # Pose 0 is the actual contact. Differ both silhouette and stroke without
        # inserting an anticipation frame into the attack row.
        q = (1.0, .88, .68, .46, .21, 0)[frame]
        if pose=="billman":
            if sarven and alternative:
                direction = Vector((.72,-.691,.18))
            else:
                x = (-.47 if sarven else (.46 if alternative else .74)) * (-1 if alternative else 1)
                direction = Vector((x, -.84 if sarven or alternative else -.68,
                                    .18 if alternative else -.095))
        elif rig.profile == "polearm":
            direction = Vector((.54, -.84, .17 if alternative else -.055))
        else:
            direction = Vector((.45 if alternative else -.35, -.83 if alternative else -.93,
                                -.32 if alternative else .12))
        axis = axis.lerp(direction.normalized(),q).normalized()
        if frame == 5:
            # Finish exactly at the authored grounded rest pose.
            paired_melee(rig, "idle", frame, alternative)
            return
    z_axis=Vector((0.0, 0.0, 1.0))
    orient=z_axis.rotation_difference(axis)
    if pose=="billman" and action=="attack" and (sarven == bool(alternative)):
        # Preserve a visible leading hook away from both body and glove
        # in axial views. Shorter projection along travel still aims at the target.
        orient=orient @ Quaternion(z_axis, (-.22 if sarven else .71)*(1.0,.88,.68,.46,.21,0)[frame])
    rig.paired_grip(side, handle, orient, rig.off_grip)


def drummer(rig, action, frame, alternative):
    """Two distinct hands/sticks, alternating at the real drum surface."""
    from math import cos, pi, sin, tau
    from mathutils import Quaternion

    phases=(1.0,.76,.54,.32,.13,0.0)
    pos=frame*tau/6
    for index,side in enumerate(("R","L")):
        d=-1 if side=="R" else 1
        if action=="climb":
            # Each stick remains a separate prop under the cross-back strap.
            rig.set_prop(side,(d*.074,.189,1.091),Quaternion((0,1,0),pi*.42*d))
            continue
        beat=0.0
        if action=="attack":
            beat=phases[frame]*(.99 if (index==alternative) else -.33)
        elif action=="ready":
            beat=-.45
        elif action=="walk":
            beat=.20*sin(pos+pi*index)
        elif action=="hit":
            beat=-.28*phases[frame]
        p=rig.delta("pelvis") @ Vector((d*.134-.049,-.243,1.284-.108*beat))
        down=Vector((-d*.16, -.37+.21*beat,-.90+.12*cos(pos)))
        rot=Vector((0,0,1)).rotation_difference(down.normalized())
        rig.grip(side,p,rot)


def banner(rig, action, frame, alternative):
    """Support standard keeps a true pole grip while rally/fire events resolve."""
    from math import sin, cos, tau

    if action=="climb":
        return
    a=frame*tau/6
    bump=(1.0,.73,.45,.26,.09,0.0)[frame]
    lift = (.12*bump if action in {"ready","attack"} else -.10*bump if action=="hit" else 0)
    wave = .075*sin(a) if action in {"walk","attack"} else 0
    toward = -1 if alternative else 1
    h=rig.delta("pelvis") @ Vector((-.246,-.236-wave,1.276+lift))
    aim=Vector((.19+.09*toward*bump, -.22+wave, .96)).normalized()
    r=Vector((0,0,1)).rotation_difference(aim)
    rig.paired_grip("R",h,r,.264)


def medic(rig, action, frame, alternative):
    """Item-handling service pose; no dummy weapon attack animation."""
    from math import sin, tau

    if action=="climb":
        return
    q=(1.0,.77,.54,.33,.11,0.0)[frame]
    for side in ("R","L"):
        d=-1 if side=="R" else 1
        if action=="attack":
            k=q if ((side=="L")==bool(alternative)) else q*.55
            w=Vector((d*(.21-.06*k),-.208-.29*k,1.21-.22*k))
        elif action=="walk":
            w=Vector((d*.29,-.13+.073*d*sin(frame*tau/6),1.13))
        elif action=="ready":
            w=Vector((d*.156,-.311,1.135))
        elif action=="hit":
            w=Vector((d*.23,-.14+.050*q,1.15-.111*q))
        else:
            w=Vector((d*.242,-.155,1.14))
        rig.arm(side,w)
