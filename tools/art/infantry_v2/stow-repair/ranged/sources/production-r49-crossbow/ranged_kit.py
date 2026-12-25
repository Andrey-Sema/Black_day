"""Six editable models on the shared Black Day anatomy rig."""
from __future__ import annotations
from math import cos,sin,pi,radians
from mathutils import Quaternion, Vector
from ranged_mesh import MeshBatch, palette
import ranged_costume as costume
import ranged_weapons as gear

V=Vector
Q=Quaternion
SIGN={"R":-1.,"L":1.}
RECOVERY=(1.,.87,.66,.43,.18,0.)



def ranged_stance(rig, action, col, bow, variant):
    """Settle weight between planted feet instead of playing a sword lunge."""
    if action not in ("ready", "attack", "reload"):
        return
    from infantry_rig import REST
    focus = 1. if action == "ready" else (.45 if action == "reload" else RECOVERY[col])
    alternate = bool(variant and action=="attack")
    pelvis_z = .923 - (.025 if alternate else .019)*focus
    hip = V(((.029 if alternate else .013)*focus,-.028*focus,pelvis_z))
    yaw = ((-.59 if alternate else -.40) if bow else (-.23 if alternate else -.15))*focus
    rig.anchor("pelvis", hip, Q((0,0,1), .28*yaw))
    chest = rig.delta("pelvis") @ REST["spine"][0]
    rig.anchor("spine", chest, Q((0,0,1),yaw) @ Q((1,0,0),radians(4)*focus))
    head = rig.delta("spine") @ REST["head"][0]
    rig.anchor("head",head,Q((0,0,1),.032*focus)@Q((1,0,0),.036*focus))
    for side in ("L","R"):
        ankle=REST["foot."+side][0].copy()
        ankle.x+=SIGN[side]*.013*focus
        ankle.y-=SIGN[side]*.092*focus
        rig.leg(side,ankle)


def bind_flexible_hem(rig, obj):
    """Let separate overlapped fabric flaps follow the actual upper legs."""
    weights={"pelvis":{},"thigh.R":{},"thigh.L":{}}
    for v in obj.data.vertices:
        x,_,z=v.co
        travel=max(0.,min(.75,(.949-z)*4.6))
        l=max(0.,min(1.,.5+4.7*x))
        weights["pelvis"][v.index]=1.-travel
        if travel*l>1e-4:
            weights["thigh.L"][v.index]=travel*l
        if travel*(1.-l)>1e-4:
            weights["thigh.R"][v.index]=travel*(1.-l)
    return rig.add_weighted_mesh(obj,weights)

def sleeves(rig,m,sarven,role):
    from infantry_rig import REST
    for side in ("L","R"):
        s=SIGN[side]
        a,b,_=REST["upper_arm."+side]
        c,d,_=REST["forearm."+side]
        q=MeshBatch(f"{side} articulated shooting sleeve overlay",m)
        if role=="archer":
            q.path([c.lerp(d,.28),c.lerp(d,.54),c.lerp(d,.86)],
                   [.043,.040,.034],"leather",.91,12)
            for t in (.39,.69,.83):
                p=c.lerp(d,t)
                q.donut(p, (1,0,0), (0,0,1),.04,.005,
                        "accent" if sarven else "seam",12,5)
        else:
            q.path([c.lerp(d,.21),c.lerp(d,.48),c.lerp(d,.87)],
                   [.058,.056,.038],"dark",.89,14)
            q.path([c.lerp(d,.25)+V((s*.042,-.012,.017)),
                    c.lerp(d,.44)+V((s*.044,-.01,.018)),
                    c.lerp(d,.79)+V((s*.033,-.01,.012))],
                   [.03,.027,.019],"steel",.76,10)
            for t in (.31,.66,.8):
                p=c.lerp(d,t)+V((s*.05,-.02,.016))
                q.ellipsoid(p,(.009,.009,.011),"accent",9,5)
        rig.attach(q.obj(),"forearm."+side)
        if role!="archer":
            q=MeshBatch(f"{side} independent shoulder protection",m)
            if sarven:
                count=3 if side=="R" else 2
            else:
                count=2
            for j in range(count):
                p=a.lerp(b,.14+.17*j)+V((s*.03,0,.024))
                # Flatter, curved plates stay close to the upper arm; no spherical
                # shoulder pads concealing where the elbow actually begins.
                q.ellipsoid(p,(.064-.006*j,.089-.008*j,.043-.006*j),
                            "dark" if sarven else "steel",16,8)
                q.path([p+V((s*.028,-.06,.011)),p+V((s*.074,-.012,.009)),
                        p+V((s*.047,.061,-.002))],.006,
                       "accent" if sarven else "dark",n=7)
            rig.attach(q.obj(),"upper_arm."+side)


def wrist_range(rig):
    """Measurements for visual QA, not a runtime weapon system."""
    return {side: round(d,6) for side,d in sorted(rig.wrist_errors.items())}


def bow_pose(cord,arrow,lower,upper,sarven):
    def hook(rig,action,col,variant):
        ranged_stance(rig,action,col,True,variant)
        phase=col*pi/3
        tilt=Q((1,0,0),radians(9 if sarven else 2)) @ Q((0,1,0),radians(13 if sarven else 11))
        rot=tilt
        bowloc=V((.322,-.289,1.14 if sarven else 1.158))
        off=V((-.241,-.206,1.075))
        draw=.006
        string_center=V((0,(lower.y+upper.y)*.5,0))
        arrow_shown=False
        if action=="climb":
            r=Q((0,1,0),radians(29)) @ Q((1,0,0),radians(-16))
            rig.set_prop("L",(.175,.223,1.169),r)
            gear.set_string(cord,lower,string_center,upper)
            arrow.hide_render=True
            arrow.hide_viewport=True
            return
        if action=="walk":
            bowloc+=V((.015*sin(phase),.071*cos(phase),-.027+ .024*cos(phase)))
            off.y -= .083*cos(phase)
            off.z += .027*cos(phase)
            rot=Q((1,0,0),.11*cos(phase))@tilt
        elif action=="ready":
            bowloc=V((.215,-.519,1.459))
            rot=Q((0,1,0),radians(5 if sarven else -5))
            draw=.294 if sarven else .267
            arrow_shown=True
        elif action=="attack":
            k=RECOVERY[col]
            lunge=(.272,-.482,1.505) if variant else (.219,-.534,1.461)
            bowloc=bowloc.lerp(V(lunge),k)
            lean=Q((0,1,0),radians(22 if variant else 2))
            if variant:
                lean=Q((1,0,0),radians(7))@lean
            rot=tilt.slerp(lean,k)
            draw= ((.036,-.042,.061,.021,.002,0) if variant else
                    (.123,-.026,.036,.014,.003,0))[col]
            end=(-.122,-.084,1.48) if variant else (.057,-.048,1.492)
            off=V((-.241,-.206,1.075)).lerp(V(end),k)
        elif action=="reload":
            t=(0.,.18,.33,.62,.83,1.)[col]
            bowloc=bowloc.lerp(V((.228,-.444,1.429)),t)
            bowloc.x -= (0.,.036,.079,.119,.079,.036)[col]
            rot=tilt.slerp(Q((0,1,0),radians(6 if sarven else -3)),t)
            draw=(0.,0.,.006,.119,.194,.292)[col]
            off=V((-.19,.018,1.502)).lerp(V((.072,-.264,1.399)),t)
            arrow_shown=col>=2
        elif action=="hit":
            k=RECOVERY[col]
            bowloc+=V((.055,.123,-.139))*k
            off+=V((-.104,.168,-.101))*k
            rot=Q((1,0,0),-.26*k)@tilt
        elif action=="death":
            k=col/5.
            bowloc+=V((.033,.08,-.775))*k
            off+=V((-.12,.02,-.89))*k
            rot=Q((0,1,0),1.18*k)@tilt
        actual=rig.grip("L",bowloc,rot,pole=(.34,-.05,1.14))
        nock=string_center+V((0,draw,.034))
        if action=="ready" or action=="reload" and col>=3:
            wanted=actual+rot@nock
            true_nock=rig.grip("R",wanted,Q((0,0,1),radians(-39)),
                               pole=(-.376,.082,1.39),prop=False)
            # Retain the physically reached position; keep the string attached to fingertips.
            nock=rot.inverted()@(true_nock-actual)
        else:
            true_nock=rig.grip("R",off,Q((1,0,0),radians(-25)),
                               pole=(-.36,.03,1.13),prop=False)
        gear.set_string(cord,lower,nock,upper)
        if arrow_shown:
            point=actual+rot@nock if action=="ready" or col>=3 else true_nock
            axis=V((.012,-1,.009))
            rig.set_prop("R",point,axis.to_track_quat("Z","Y"))
        arrow.hide_render=not arrow_shown
        arrow.hide_viewport=not arrow_shown
    return hook


def crossbow_pose(cord,bolt,a,b,nock0,sarven):
    def hook(rig,action,col,variant):
        ranged_stance(rig,action,col,False,variant)
        phase=col*pi/3
        loc=V((-.129,-.240,1.153))
        axis=V((.85,-.31,.434))
        recoil=RECOVERY[col]
        nock=nock0.copy()
        bolt_on=False
        unlink=False
        if action=="climb":
            rig.set_prop("R",(.088,.245,1.17),Q((0,1,0),radians(31)))
            gear.set_string(cord,a,nock,b,.004)
            bolt.hide_render=True
            bolt.hide_viewport=True
            return
        if action=="ready":
            loc=V((-.101,-.235,1.441))
            axis=V((.014,-.999,.016))
            nock.z-=.299 if sarven else .342
            bolt_on=True
        elif action=="attack":
            point=(-.154,-.222,1.50) if variant else (-.11,-.224,1.443)
            loc=loc.lerp(V(point),recoil)
            if variant:
                loc.y += (0,.041,.087,.048,.017,0)[col]
                loc.z += (0,.018,.020,-.012,-.011,0)[col]
            axis=axis.lerp(V((.018,-.999,.057 if variant else .021)),recoil)
            nock.z-= (.042,-.010,.004,0.,0.,0.)[col]
        elif action=="reload":
            loc=V(((-.105,-.246,1.331),(-.106,-.206,1.24),(-.077,-.185,1.227),
                   (-.108,-.202,1.212),(-.105,-.213,1.33),(-.10,-.232,1.43))[col])
            axis=V(((.42,-.64,-.64),(.55,-.55,-.62),(.54,-.63,-.54),
                    (.45,-.72,-.49),(.25,-.91,-.31),(.02,-.999,.008))[col])
            nock.z-=(.019,.073,.171,.242,.282,.30)[col]
            bolt_on=col>=4
            unlink=True
        elif action=="walk":
            loc.y+=.042*cos(phase)
            loc.z+=.021*sin(phase)
        elif action=="hit":
            loc+=V((-.057,.102,-.103))*recoil
            axis=axis.lerp(V((.78,.08,.63)),recoil)
        elif action=="death":
            loc+=V((-.15,.12,-.927))*(col/5)
            axis=axis.lerp(V((.8,.06,.37)),col/5)
        rot=axis.normalized().to_track_quat("Z","Y") @ Q((0,0,1),pi)
        main_hand_rot=Q((0,0,1),radians(-37))@Q((1,0,0),radians(-6))
        actual=rig.grip("R",loc,rot,pole=(-.355,.08,1.207),hand_rotation=main_hand_rot)
        rest=(0,.038,.198 if sarven else .212)
        if action=="attack" and variant:
            rest=(.007,.041,rest[2]+.025*recoil)
        if unlink and col in (2,3):
            rest=(0,-.025,nock.z+.028)
        grip=actual+rot@V(rest)
        # Left palm supports the underside of the stock. Finger curl belongs
        # to the hand part, never baked into the prop.
        pole=(.411,-.078,1.238) if action=="attack" and variant and col<3 else (.382,-.036,1.09)
        rig.grip("L",grip,Q((0,0,1),radians(-64)),pole=pole,prop=False)
        gear.set_string(cord,a,nock,b,.004)
        if bolt_on:
            point=actual+rot@(nock+V((0,-.015,.018)))
            rig.set_prop("L",point,rot)
        bolt.hide_render=not bolt_on
        bolt.hide_viewport=not bolt_on
    return hook


def corrected_shield_pose(sarven):
    def hook(rig,action,col,variant):
        if action=="climb":
            rig.set_prop("L",(.004,.247,1.118),Q((0,0,1),pi)@Q((0,1,0),.22))
            return
        loc=rig.world("prop.L").translation.copy()
        stance=Q((0,0,1),radians(18 if sarven else -17))
        if action in ("ready","attack"):
            stance=Q((0,1,0),radians(-7 if variant else 7))@stance
        if action=="attack" and variant:
            k=(1.,.84,.64,.42,.18,0.)[col]
            initial=rig.world("prop.R").translation
            right=initial.lerp(V((-.371,-.453,1.391)),k)
            baseline=rig.prop_delta("R").to_quaternion() @ V((0,0,1))
            # A separate rising thrust. Leave a visual gap beside the leading
            # leg even in the frontal attack; still points toward the target.
            axis=baseline.lerp(V((-.48,-.85,.105)),k).normalized()
            orient=V((0,0,1)).rotation_difference(axis)
            rig.grip("R",right,orient,pole=(-.381,-.05,1.184))
        if action=="hit":
            stance=Q((1,0,0),-.22*RECOVERY[col])@stance
        elif action=="death":
            stance=Q((0,1,0),-1.04*col/5)@stance
            loc.z-=.08*col/5
        rig.grip("L",loc,stance,pole=(.349,.093,1.09))
    return hook


def build(rig,faction,kind,style=0):
    sarven=faction=="sarven"
    if not sarven and faction!="erenwald":
        raise ValueError(faction)
    if kind not in ("archer","crossbowman","pavise"):
        raise ValueError(kind)
    from infantry_materials import palette as infantry_palette
    m=palette(faction)
    base=infantry_palette(faction, style)
    base["cloth"]=m["cloth"]
    base["trim"]=m["hem"]
    m["boot"]=base["leather"]
    rig.body(base, omit=("skirt","belt"))
    if kind=="archer":
        rig.attach(costume.hooded_head(m,sarven,style),"head")
        rig.attach(costume.archer_coat(m,sarven,style),"spine")
        rig.attach(costume.mantle(m,sarven,style),"spine")
    else:
        rig.attach(costume.helmet(m,sarven,kind=="pavise",style),"head")
        rig.attach(costume.brigandine(m,sarven,kind=="pavise",style),"spine")
        if kind=="crossbowman":
            rig.attach(costume.crossbow_mantle(m,sarven),"spine")
    if kind!="archer":
        bind_flexible_hem(rig,costume.mail_fald(m,sarven,kind))
        bind_flexible_hem(rig,costume.armored_surcoat(m,sarven,kind=="pavise"))
    bind_flexible_hem(rig,costume.coat_tails(m,sarven,kind=="pavise",style))
    sleeves(rig,m,sarven,kind)
    for bone, obj in costume.gaiters(m,sarven,kind,style):
        rig.attach(obj,bone)
    beard=costume.facial_hair(m,sarven,kind)
    if beard is not None:
        rig.attach(beard,"head")
    if kind=="archer":
        body,a,b=gear.bow(m,sarven)
        cord=gear.moving_string(m)
        arrow=gear.arrow(m)
        rig.attach_prop(body,"L")
        rig.attach_prop(cord,"L")
        rig.attach_prop(arrow,"R")
        rig.attach(costume.quiver(m,sarven,False,style),"spine")
        rig.configure_weapon("bow","L",pose_hook=bow_pose(cord,arrow,a,b,sarven))
    elif kind=="crossbowman":
        body,a,b,nock=gear.crossbow(m,sarven)
        cord=gear.moving_string(m,"Crossbow string")
        bolt=gear.arrow(m,True)
        rig.attach_prop(body,"R")
        rig.attach_prop(cord,"R")
        rig.attach_prop(bolt,"L")
        rig.attach(costume.quiver(m,sarven,True,style),"spine")
        rig.configure_weapon("crossbow","R",pose_hook=crossbow_pose(cord,bolt,a,b,nock,sarven))
    else:
        rig.attach_prop(gear.shield(m,sarven,style),"L")
        rig.attach_prop(gear.pavise_sword(m,sarven),"R")
        rig.configure_weapon("sword","R",shield=True,pose_hook=corrected_shield_pose(sarven))
    from carry_keeper import install_keepers
    install_keepers(rig,m,kind,sarven)
    rig.object["faction_art"]=faction
    rig.object["unit_art"]=kind
    rig.object["variant"]=style
    rig.pose()
    return rig
