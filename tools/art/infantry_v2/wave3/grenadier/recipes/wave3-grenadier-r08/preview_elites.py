"""Blender proof/production runner for the elite and support faction wardrobe."""
import argparse
import sys
from pathlib import Path

import bpy
from mathutils import Vector

HERE=Path(__file__).resolve().parent
sys.path[:0] = [str(HERE),str(HERE.parent.parent/"rig")]
import infantry_rig as core
from elite_wardrobe import COSTUMES, build_elite, material, palette, rod, sphere, rings


def demo_body(rig, faction):
    """Fallback geometry for fit checks while the shared weighted body is in flight."""
    m=palette(faction)
    skin=material("fit_tan",(.26,.109,.062),(.49,.241,.151),.55,bump=.0012)
    st=material("fit_stubble",(.037,.021,.014),(.105,.067,.046),.67,bump=.0018)
    lips=material("fit_rose",(.19,.059,.041),(.37,.135,.094),.56,bump=.001)
    iris=material("fit_iris",(.014,.012,.011),(.034,.025,.018),.43,bump=.0004)
    # Distinct form planes for neck, skull, jaw, temple, ears, nose, lid and mouth.
    # Elongated loft avoids a spherical toy head.
    rig.attach(rings("Sculpted face block",
                [(1.511,.042,.054,-.007),(1.543,.058,.065,-.013),
                 (1.571,.067,.072,-.014),(1.605,.075,.074,-.011),
                 (1.639,.077,.077,-.001),(1.670,.076,.079,.006),
                 (1.711,.061,.067,.009),(1.738,.035,.043,.009)],skin,sides=36),"head")
    rig.attach(rod("Neck below skull",(0,.003,1.447),(0,0,1.563),.042,.045,skin),"head")
    for sign in (-1,1):
        rig.attach(sphere("Shaped ear",(sign*.076,-.000,1.603),(.017,.018,.031),skin),"head")
        rig.attach(sphere("Face cheekbone",(sign*.047,-.073,1.596),(.034,.015,.028),skin),"head")
        eye=sphere("Fine orbital shadow",(sign*.028,-.077,1.621),(.025,.009,.009),st)
        eye.rotation_euler[1]=sign*.12; rig.attach(eye,"head")
        rig.attach(sphere("Eye at game scale",(sign*.028,-.084,1.621),(.013,.004,.004),iris),"head")
        rig.attach(sphere("Muscular jaw",(sign*.034,-.062,1.552),(.035,.024,.020),st),"head")
    rig.attach(sphere("Faceted nose structure",(0,-.083,1.603),(.019,.024,.030),skin),"head")
    rig.attach(sphere("Mouth shadow",(0,-.089,1.563),(.029,.007,.005),st),"head")
    rig.attach(sphere("Upper lip",(0,-.096,1.566),(.016,.004,.003),lips),"head")
    rig.attach(rings("Hips under open coat front",[(.851,.111,.084,.003),(.893,.139,.098,.001),
                     (.949,.151,.099,.004),(1.032,.139,.087,.006)],m["dark_cloth"],power=.83),"pelvis")
    for side in core.SIDES:
        a,b,_=core.REST["thigh."+side]
        rig.attach(rod("Trousers from hip socket",a+Vector((0,0,.068)),b,.077,.053,m["dark_cloth"],22),
                   "thigh."+side)
        rig.attach(sphere("Layered knee undercloth",b,(.057,.057,.068),m["dark_cloth"]),"thigh."+side)
        a,b,_=core.REST["shin."+side]
        rig.attach(rod("Fitted wool greave hose",a,b,.052,.037,m["dark_cloth"],20),"shin."+side)
        rig.attach(rod("Leather turned boot shaft",b+Vector((0,0,.17)),b,.039,.046,m["leather"],17),
                   "shin."+side)
        foot=b+Vector((core.SIGNS[side]*.006,-.076,-.075))
        rig.attach(sphere("Boot fits heel and narrow toe",foot,(.053,.109,.049),m["leather"]),"foot."+side)
        rig.attach(sphere("Sole",foot-Vector((0,0,.030)),(.055,.109,.019),m["blacksteel"]),"foot."+side)
        a,b,_=core.REST["upper_arm."+side]
        rig.attach(rod("Tailoring backing",a,b,.065,.061,m["team_main"],20),"upper_arm."+side)
        a,b,_=core.REST["forearm."+side]
        rig.attach(rod("Forearm taper",a,b,.056,.036,m["blacksteel"],18),"forearm."+side)
        rig.attach(rod("Gauntlet wrist cuff",b+(a-b)*.28,b,.046,.047,m["leather"],14),"forearm."+side)
        a=core.REST["hand."+side][0]
        g=rig.neutral_grip(side)
        sg=core.SIGNS[side]
        rig.attach(sphere("Leather palm separate from handle",a+Vector((0,-.057,-.015)),
                          (.036,.051,.032),m["leather"]),"hand."+side)
        for j in range(4):
            z=g.z+.030-j*.018
            rig.attach(rod("Bent segmented gloved finger",(g.x+sg*.027,g.y+.018,z),
                           (g.x+sg*.011,g.y-.027,z),.010,.009,m["leather"],10),"hand."+side)
        rig.attach(rod("Separate thumb",(g.x-sg*.029,g.y+.008,g.z+.026),
                       (g.x-sg*.015,g.y-.025,g.z+.033),.014,.012,m["leather"],12),"hand."+side)


def shared_body(rig, faction, profile):
    try:
        import infantry_materials as material_module
        import infantry_body as body_module  # noqa: F401
    except ModuleNotFoundError:
        demo_body(rig,faction)
        return False
    try:
        colors=material_module.palette(faction, tone={"halberdier":0,"greatsword":1,"billman":2,"sapper":1,"standard":0,"drummer":2,"medic":1,"musketeer":1,"grenadier":2}.get(profile,0))
    except (AttributeError, KeyError) as exc:
        print("Standard palette unavailable; using fit body:",exc)
        demo_body(rig,faction)
        return False
    rig.body(colors,omit={"torso","skirt","upper_arm","forearm","belt","hips"})
    return True


def parse():
    p=argparse.ArgumentParser()
    p.add_argument("--out",default=str(HERE.parent/"out"))
    p.add_argument("--faction",choices=COSTUMES,default="erenwald")
    p.add_argument("--role",default="halberdier")
    p.add_argument("--quality",default="fit",choices=["fit","close","production"])
    p.add_argument("--full",action="store_true")
    p.add_argument("--masks",action="store_true")
    p.add_argument("--views",default="front,back,side")
    p.add_argument("--render-points",default="idle:0,attack:0,hit:0")
    p.add_argument("--rig-only",action="store_true")
    p.add_argument("--scene",action="store_true")
    a=sys.argv[sys.argv.index("--")+1:] if "--" in sys.argv else []
    return p.parse_args(a)


def save_scene(rig, dest):
    rig.bake_actions()
    rig.bake_actions(("attack",),variant=1)
    core.scene_camera("front")
    rig.pose("idle")
    bpy.context.preferences.filepaths.save_version=0
    bpy.ops.wm.save_as_mainfile(filepath=str(dest),compress=True)


def run():
    args=parse()
    dest=Path(args.out)/f"{args.faction}-{args.role}"
    dest.mkdir(parents=True,exist_ok=True)
    samples,scale={"fit":(28,2),"close":(96,4),"production":(48,2)}[args.quality]
    sc=core.new_scene(samples, scale)
    sc.cycles.use_denoising=False
    sc.render.threads_mode="FIXED"
    sc.render.threads=2
    rig=core.Rig(f"{args.faction.upper()} {args.role}")
    using_shared=shared_body(rig,args.faction,args.role)
    rig.object["production_body"] = using_shared
    build_elite(rig,args.faction,args.role)
    print(f"BODY {'shared-anatomical' if using_shared else 'preview fallback'}", flush=True)
    if args.scene:
        save_scene(rig,dest/f"{args.faction}-{args.role}.blend")
    if args.rig_only:
        return
    for view in args.views.split(","):
        folder=dest/view
        folder.mkdir(exist_ok=True)
        points=[]
        if args.full:
            rows=core.SIDE_ROWS if view=="side" else core.VIEW_ROWS
            points=[(r,c,0) for r in rows for c in range(6) if (r,c)!=("hit",5)]
            points += [("attack",c,1) for c in range(6)]
        else:
            points=[("attack" if a=="attack2" else a,int(c),int(a=="attack2"))
                    for a,c in [p.split(":") for p in args.render_points.split(",")]]
        for r,c,variant in points:
            name=f"{r}{'-second' if variant else ''}_{c}"
            if r=="reload":
                # The shared helper deliberately maps reload to idle for
                # melee/profile fallback; these local art-only characters
                # have authored event poses independent of that mapping.
                core.scene_camera(view)
                rig.pose(r,c,variant)
                sc.render.filepath=str((folder/f"{name}.png").resolve())
                bpy.ops.render.render(write_still=True)
            else:
                core.render_frame(rig,view,r,c,folder/f"{name}.png",variant)
            print(f"GRIP {view} {r} {c} {variant} {dict(rig.wrist_errors)}", flush=True)
            if args.full or args.masks:
                core.render_mask(rig, folder/f"{name}_mask.png")


if __name__=="__main__":
    run()
