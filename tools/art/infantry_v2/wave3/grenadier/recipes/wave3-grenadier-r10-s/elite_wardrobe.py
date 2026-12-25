"""Original Black Day faction wardrobe geometry. Rest-space Z up, forward -Y.

Art only: dimensions describe Blender miniature meshes, not real equipment.
The body, pose solver, camera, lighting and render/export are supplied by the
shared infantry rig. Clothing joints overlap at hips, knees, wrists and elbows.
"""
import math
from dataclasses import dataclass

import bpy
from mathutils import Vector

from grips import banner, carry_anchor, drummer, medic, paired_melee
from role_visual_poses import firearm_pose, orbital_pose

PI = math.pi
TAU = math.tau


@dataclass(frozen=True)
class Costume:
    helm: str
    shell: str
    skirt: str
    padding: str
    shoulder: str
    badge: str
    prop: str


COSTUMES = {
    "erenwald": {
        "musketeer": Costume("fieldwide", "doublet", "split", "slashed", "none", "bars", "long_staged_prop"),
        "grenadier": Costume("soft_worker", "brigandine", "apron", "quilt", "none", "bars", "sealed_orb"),
        "halberdier": Costume("brim", "cuirass", "split", "puff", "round", "bars", "halberd"),
        "greatsword": Costume("sallet", "fluted", "tassets", "slashed", "layered", "bars", "greatsword"),
        "billman": Costume("brim", "brigandine", "split", "quilt", "round", "bars", "bill"),
        "sapper": Costume("brim", "leather", "apron", "quilt", "none", "bars", "pick"),
        "standard": Costume("plume", "cuirass", "tassets", "puff", "round", "bars", "banner"),
        "drummer": Costume("beret", "doublet", "split", "slashed", "none", "bars", "drum"),
        "medic": Costume("hood", "doublet", "apron", "quilt", "none", "cross", "satchel"),
    },
    "sarven": {
        "musketeer": Costume("fieldturned", "doublet", "diagonal", "quilt", "none", "chevron", "long_staged_prop"),
        "grenadier": Costume("soft_fold", "leather", "diagonal", "slashed", "none", "chevron", "sealed_orb"),
        "halberdier": Costume("ridge", "brigandine", "diagonal", "quilt", "lamellar", "chevron", "halberd"),
        "greatsword": Costume("visor", "curved", "diagonal", "slashed", "layered", "chevron", "greatsword"),
        "billman": Costume("ridge", "lamellar", "diagonal", "quilt", "lamellar", "chevron", "bill"),
        "sapper": Costume("ridge", "leather", "apron", "quilt", "none", "chevron", "pick"),
        "standard": Costume("plume_visor", "curved", "diagonal", "puff", "lamellar", "chevron", "banner"),
        "drummer": Costume("shawl", "doublet", "diagonal", "slashed", "none", "chevron", "drum"),
        "medic": Costume("hood", "leather", "apron", "quilt", "none", "cross", "satchel"),
    },
}


def material(name, low, high, roughness, metal=0.0, scale=36.0, bump=0.0008, mask=0):
    key = "BD5_" + name
    old = bpy.data.materials.get(key)
    if old:
        return old
    mat = bpy.data.materials.new(key)
    mat.diffuse_color = (*high, 1)
    mat.use_nodes = True
    mat["mask_channel"] = mask
    mat["team_r"] = float(mask == 1)
    mat["team_g"] = float(mask == 2)
    mat["infantry_mask_channel"] = mask
    nd = mat.node_tree.nodes
    link = mat.node_tree.links.new
    bs = nd.get("Principled BSDF")
    bs.inputs["Roughness"].default_value = roughness
    bs.inputs["Metallic"].default_value = metal
    if name.startswith(("team", "line", "linen", "dark_cloth", "hood")):
        bs.inputs["Sheen Weight"].default_value = 0.23
        bs.inputs["Sheen Roughness"].default_value = 0.73
    coord = nd.new("ShaderNodeTexCoord")
    noise = nd.new("ShaderNodeTexNoise")
    noise.inputs["Scale"].default_value = scale
    noise.inputs["Detail"].default_value = 3.1
    noise.inputs["Roughness"].default_value = 0.63
    link(coord.outputs["Object"], noise.inputs["Vector"])
    tone = nd.new("ShaderNodeValToRGB")
    tone.color_ramp.elements[0].position = 0.18
    tone.color_ramp.elements[0].color = (*low, 1)
    tone.color_ramp.elements[1].position = 0.77
    tone.color_ramp.elements[1].color = (*high, 1)
    link(noise.outputs["Fac"], tone.inputs[0])
    link(tone.outputs[0], bs.inputs["Base Color"])
    micro = nd.new("ShaderNodeTexNoise")
    micro.inputs["Scale"].default_value = 156 if metal else 145
    micro.inputs["Detail"].default_value = 2.0
    link(coord.outputs["Object"], micro.inputs["Vector"])
    dents = nd.new("ShaderNodeBump")
    dents.inputs["Strength"].default_value = 0.12 if metal else 0.36
    dents.inputs["Distance"].default_value = bump
    link(micro.outputs["Fac"], dents.inputs["Height"])
    link(dents.outputs["Normal"], bs.inputs["Normal"])
    return mat


def palette(faction):
    e = faction == "erenwald"
    colors = {
        "steel": ((.046,.049,.056),(.26,.25,.23),.51,.64,33,.00055,0),
        "edge": ((.128,.127,.118),(.37,.36,.31),.49,.64,39,.0005,0),
        "blacksteel": ((.027,.032,.032),(.115,.121,.116),.52,.61,35,.0008,0),
        "mail": ((.035,.033,.030),(.26,.25,.21),.53,.63,38,.0005,0),
        "brass": ((.14,.069,.021),(.46,.29,.083),.36,.64,55,.0006,0),
        "leather": ((.041,.020,.010),(.15,.082,.037),.70,.0,53,.0024,0),
        "pickwood": ((.066,.030,.011),(.296,.176,.081),.57,.0,31,.0020,0),
        "pickedge": ((.172,.169,.159),(.63,.594,.520),.42,.60,34,.00053,0),
        "wood": ((.034,.018,.009),(.22,.118,.046),.56,.0,32,.0019,0),
        "linen": ((.24,.19,.13),(.66,.56,.40),.87,.0,65,.0020,0),
        "feltblack": ((.006,.011,.014),(.041,.044,.036),.91,.0,41,.0011,0),
        "orb_pouch": ((.080,.036,.016),(.303,.168,.070),.81,.0,49,.0021,0),
        "orb_iron": ((.058,.048,.039),(.333,.275,.195),.54,.48,31,.00061,0),
        "dark_cloth": ((.023,.023,.020),(.11,.099,.073),.83,.0,40,.0015,0),
        "team_main": ((*((.033,.061,.12) if e else (.12,.023,.020)),),
                       (*((.125,.225,.385) if e else (.39,.058,.035)),), .79,.0,37,.0020,1),
        "line_trim": ((*((.31,.24,.12) if e else (.23,.11,.041)),),
                       (*((.65,.48,.22) if e else (.64,.32,.099)),), .75,.0,77,.0014,2),
        "hood": ((.18,.15,.11),(.52,.43,.31),.85,.0,47,.0024,0),
        "bottle": ((.033,.069,.045),(.10,.22,.12),.28,.18,59,.00048,0),
    }
    return {name: material(f"{name}_{faction}" if mask else name,
                           left,right,rough,met,scale,bump,mask)
            for name, (left,right,rough,met,scale,bump,mask) in colors.items()}


def surface(name, pts, faces, mat, bevel=0.0, smooth=False):
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(pts, [], faces)
    mesh.update()
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    if mat:
        obj.data.materials.append(mat)
    if smooth:
        for p in mesh.polygons:
            p.use_smooth = True
    if bevel:
        mod = obj.modifiers.new("Soft worn lip", "BEVEL")
        mod.width = bevel
        mod.segments = 2
        mod.limit_method = "ANGLE"
        norm = obj.modifiers.new("Weighted normals", "WEIGHTED_NORMAL")
        norm.keep_sharp = True
    return obj


def rings(name, sections, mat, sides=40, bevel=.0, ripple=0.0, power=1.0):
    """Waist/chest/dome from horizontal loft sections (z, rx, ry, cy)."""
    pts = []
    for h, rx, ry, cy in sections:
        for a in range(sides):
            t = a * TAU/sides
            c,s = math.cos(t),math.sin(t)
            r = 1 + ripple * (.67*math.cos(9*t+2.4*h)+.33*math.cos(13*t+4*h))
            x = rx*math.copysign(abs(c)**power,c)*r
            y = ry*math.copysign(abs(s)**power,s)*r + cy
            pts.append((x,y,h))
    faces = [tuple(range(sides-1,-1,-1))]
    for j in range(len(sections)-1):
        for k in range(sides):
            n = (k+1)%sides
            idx = j*sides
            faces.append((idx+k, idx+n, idx+sides+n,idx+sides+k))
    faces.append(tuple(range(len(pts)-sides,len(pts))))
    return surface(name,pts,faces,mat,bevel,True)


def sphere(name,center,scale,mat,seg=18):
    bpy.ops.mesh.primitive_uv_sphere_add(segments=seg,ring_count=max(8,seg//2),location=center)
    o=bpy.context.object
    o.name=name
    o.scale=scale
    o.data.materials.append(mat)
    for p in o.data.polygons: p.use_smooth=True
    return o


def line(name, coords, radius, mat):
    cu=bpy.data.curves.new(name, "CURVE")
    cu.dimensions="3D"; cu.resolution_u=12; cu.bevel_depth=radius
    cu.bevel_resolution=2; cu.use_fill_caps=True
    sp=cu.splines.new("POLY"); sp.points.add(len(coords)-1)
    for p,co in zip(sp.points,coords):
        p.co=(*co,1)
    o=bpy.data.objects.new(name,cu); bpy.context.collection.objects.link(o)
    o.data.materials.append(mat)
    return o


def curve_el(rx, ry, z, cy=0, t0=0, t1=TAU, n=50):
    return [(rx*math.cos(t),cy+ry*math.sin(t),z(t) if callable(z) else z)
            for t in (t0+(t1-t0)*i/n for i in range(n+1))]


def box(name,center,scale,mat,bevel=.005):
    bpy.ops.mesh.primitive_cube_add(size=1,location=center)
    o=bpy.context.object;o.name=name;o.dimensions=scale
    bpy.ops.object.transform_apply(location=False,rotation=False,scale=True)
    o.data.materials.append(mat)
    if bevel:
        m=o.modifiers.new("Round cut edges","BEVEL");m.width=bevel;m.segments=2
        w=o.modifiers.new("Weighted normals","WEIGHTED_NORMAL");w.keep_sharp=True
    return o


def rod(name,p0,p1,r0,r1,mat,n=14):
    start,end=Vector(p0),Vector(p1)
    d=end-start
    bpy.ops.mesh.primitive_cone_add(vertices=n,radius1=r0,radius2=r1,depth=d.length,
                                   location=(start+end)*.5)
    o=bpy.context.object;o.name=name
    o.rotation_mode="QUATERNION";o.rotation_quaternion=d.to_track_quat("Z","Y")
    o.data.materials.append(mat)
    for p in o.data.polygons:
        p.use_smooth=len(p.vertices)==4
    return o


def panel(name, points, mat, thickness=.008, bevel=.002):
    """Lofted cloth, leather or steel plate; points are a row-major rectangular grid."""
    cols=len(points[0]);rows=len(points)
    faces=[]
    for j in range(rows-1):
        for i in range(cols-1):
            a=j*cols+i
            faces.append((a,a+1,a+cols+1,a+cols))
    o=surface(name,[p for row in points for p in row],faces,mat,smooth=True)
    t=o.modifiers.new("Material thickness","SOLIDIFY");t.thickness=thickness;t.offset=0
    b=o.modifiers.new("Worn edge","BEVEL");b.width=bevel;b.segments=2
    return o


def stitch_row(name, coords, mat, radius=.0014):
    # Use individual short polygons in one mesh, not object-per-stitch.
    verts=[];faces=[]
    for a,b in zip(coords[::2],coords[1::2]):
        a,b=Vector(a),Vector(b)
        p=Vector((radius,0,radius))
        j=len(verts)
        verts.extend([a-p,a+p,b+p,b-p])
        faces.append((j,j+1,j+2,j+3))
    return surface(name,verts,faces,mat)


def arm_sleeve(rig, side, cfg, p):
    sign=-1 if side=="R" else 1
    shoulder=Vector((sign*.209,0,1.466)); elbow=Vector((sign*.265,.012,1.18))
    d=elbow-shoulder
    name=f"Upper tailoring {side}"
    # Rest rig's published endpoint contract; sleeves cover the upper arm only.
    bend=rig.object.data.bones[f"upper_arm.{side}"]
    shoulder,elbow=Vector(bend.head_local),Vector(bend.tail_local)
    d=elbow-shoulder
    e1=d.normalized().cross(Vector((0,1,0))).normalized()
    e2=e1.cross(d.normalized()).normalized()
    pts=[]; n=32
    for s,r in [(-.19,.064),(.02,.074),(.35,.097),(.62,.081),(.86,.065),(1.075,.061)]:
        if cfg.padding=="quilt" or cfg.plate_shell_is_light:
            r*=.84
        for i in range(n):
            t=TAU*i/n
            puf=.88+.12*math.cos(8*t+1.8*s)
            if cfg.padding in {"slashed","puff"}:
                puf=.91+.09*math.cos(6*t+1.5*s)
            pts.append(shoulder+d*s+(e1*math.cos(t)+e2*math.sin(t))*r*puf)
    f=[(j*n+i,j*n+(i+1)%n,(j+1)*n+(i+1)%n,(j+1)*n+i)
       for j in range(len(pts)//n-1) for i in range(n)]
    # These are sewn sleeves, not open tubes. Overlap a compliant padded
    # gusset centred at the physical shoulder, hiding the join from back/top.
    f.extend([tuple(range(n-1,-1,-1)),tuple(range(len(pts)-n,len(pts)))])
    o=surface(name,pts,f,p["team_main"],smooth=True)
    o.data.materials.append(p["linen"])
    rig.attach(sphere("Padded shoulder gusset spanning real joint",shoulder+d*.022,
                      (.073,.070,.073),p["team_main"],22),f"upper_arm.{side}")
    if cfg.padding in {"slashed","puff"}:
        for q in o.data.polygons:
            if q.index//n in (1,2,3) and q.index%n%8 in ((3,4) if cfg.padding=="slashed" else (4,)):
                q.material_index=1
    rig.attach(o,f"upper_arm.{side}")
    if cfg.padding=="quilt":
        for theta in (-.93,-.56,0,.56,.93):
            nodes=[]
            for j,r in [(1,.095),(2,.097),(3,.076),(4,.060)]:
                s=(.14,.37,.64,.85)[j-1]
                rad=r*.84*(.88+.12*math.cos(8*theta+1.8*s))+.0018
                nodes.append(shoulder+d*s+(e1*math.cos(theta)+e2*math.sin(theta))*rad)
            rig.attach(line("Quilt rib",nodes,.0017,p["line_trim"]),f"upper_arm.{side}")
    if cfg.shoulder=="none":
        return
    count={"round":1,"layered":3,"lamellar":4}[cfg.shoulder]
    if cfg.shell=="curved" and side=="L":
        count=1
    if cfg.shoulder=="lamellar" and side=="L":
        count=2
    for j in range(count):
        t=.06+.18*j
        center=shoulder+d*t
        r=.122-.012*j + (.012 if cfg.shoulder=="layered" else 0.0)
        if cfg.shoulder=="lamellar":
            rows=[]
            for q in (0,.34,.67,1):
                rows.append([(center.x+sign*(.022+r*math.cos(t))*(1-.32*q),
                              center.y+(.098-.008*j)*math.sin(t),center.z+.029-q*.076+.009*math.cos(2*t))
                             for t in (-1.05,-.75,-.45,-.15,0,.15,.45,.75,1.05)])
            o=panel("Laced overlapping Sarven shoulder lame",rows,p["steel"],.009)
            rig.attach(line("Scalloped leading shoulder rim",rows[0],.0031,p["blacksteel"]),f"upper_arm.{side}")
        else:
            o=sphere("Shoulder lame",center+Vector((sign*.019,.009,.014)),(r,.112-.008*j,.047),p["steel"],28)
            o.rotation_euler[1]=sign*.37
        rig.attach(o,f"upper_arm.{side}")
        for y in (-.058,.048):
            riv=sphere("Shoulder fastening",(center.x+sign*.080,center.y+y,center.z+.023),
                       (.009,.007,.007),p["brass"],10)
            rig.attach(riv,f"upper_arm.{side}")



def dressed_forearm(rig, side, cfg, p, faction):
    b=rig.object.data.bones[f"forearm.{side}"]
    a,b=Vector(b.head_local),Vector(b.tail_local)
    direction=(b-a).normalized()
    e1=direction.cross(Vector((0,0,1))).normalized()
    e2=e1.cross(direction).normalized()
    profiles=[(-.19,.054),(-.03,.062),(.21,.062),(.40,.053),(.62,.043),(.84,.036),(1.052,.031)]
    rows=[]
    for q,r in profiles:
        co=a.lerp(b,q)
        rows.append([co+(e1*math.cos(t)+e2*math.sin(t))*r*
                     (1+.047*math.cos(6*t+2*q)+.024*math.sin(11*t+2.5*q))
                     for t in [TAU*i/30 for i in range(31)]])
    rig.attach(panel("Bent forearm sleeve under independent glove",rows,p["team_main"],.008),
               f"forearm.{side}")
    # Closed cloth gusset centred on the same endpoint as the upper-arm joint;
    # socket articulation does not create a black hole in the sleeve.
    rig.attach(sphere("Overlapped shaped elbow cloth",a,(.061,.060,.063),p["team_main"],20),
               f"forearm.{side}")
    # Slightly rolled cuff and seams on the actual arm, not the weapon.
    rig.attach(line("Turned-back glove cuff",rows[-2],.006,p["leather"]),f"forearm.{side}")
    plug=rod("Overlapped sleeve lining at wrist",b-direction*.071,b+direction*.025,
             .033,.028,p["leather"],18)
    rig.attach(plug,f"forearm.{side}")
    for i in range(4,28,8):
        rig.attach(line("Sewn sleeve grain",[row[i] for row in rows[1:-1]],.0024,
                        p["line_trim"] if cfg.padding=="quilt" and side=="L" else p["dark_cloth"]),
                   f"forearm.{side}")
    if cfg.shell in {"fluted","curved","lamellar","cuirass"} or (cfg.shell=="brigandine" and side=="R"):
        rows=[]
        angle=2.2 if side=="R" else .94
        for q,r,arc in [(.13,.068,1.49),(.28,.067,1.62),(.48,.058,1.61),(.74,.046,1.34),(.92,.039,1.12)]:
            co=a.lerp(b,q)
            rows.append([co+(e1*math.cos(t)+e2*math.sin(t))*r for t in
                         [angle+arc*(i/12-.5) for i in range(13)]])
        rig.attach(panel("Independently bent plate vambrace",rows,
                         p["steel"] if faction=="erenwald" else p["blacksteel"],.007),f"forearm.{side}")
        rig.attach(line("Forged vambrace upper edge",rows[0],.0039,p["edge"]),f"forearm.{side}")
        rig.attach(line("Forged vambrace lower edge",rows[-1],.0039,p["edge"]),f"forearm.{side}")


def facial_details(rig, p, faction, role, cfg):
    if cfg.helm in {"visor","plume_visor"}:
        return
    skin_style={"halberdier":"moustache","greatsword":"beard","billman":"beard",
                "sapper":"stubble","standard":"moustache","medic":"beard","drummer":"none",
                "musketeer":"moustache","grenadier":"stubble"}[role]
    if skin_style=="none":
        return
    hair=material("short_beard_"+faction,(.018,.013,.010),(.067,.043,.024),.82,.0,74,.0013)
    for sign in (-1,1):
        rig.attach(line("Individually brushed moustache",
            [(sign*.006,-.101,1.589),(sign*.026,-.098,1.582),
             (sign*.043,-.086,1.579),(sign*.050,-.076,1.571)],
             .0067 if skin_style=="moustache" else .0056,hair),"head")
    if skin_style in {"beard","stubble"}:
        rig.attach(rings("Varied close-cropped jaw hair",[
                    (1.513,.030,.049,-.039),(1.529,.048,.057,-.041),
                    (1.555,.061,.044,-.039),(1.568,.052,.035,-.040)
                    ],hair,sides=27,ripple=.053),"head")



# Presentation data dataclass stays small; this test makes tailoring positive only
# for cloth/leather rather than inferring role from the outer model's name.
Costume.plate_shell_is_light = property(lambda self: self.shell in {"leather", "doublet"})


def mail_band(rig, mat, start, end, radius, height, bone="spine", n=27):
    """Alternating visible links compressed into one mesh."""
    center=Vector(start)
    axis=(Vector(end)-center).normalized()
    u=axis.cross(Vector((0,1,0))).normalized()
    v=u.cross(axis).normalized()
    verts=[];faces=[]
    for j in range(max(1,round(height/.016))):
        for k in range(n):
            t=TAU*(k+.5*(j%2))/n
            normal=u*math.cos(t)+v*math.sin(t)
            tangent=-u*math.sin(t)+v*math.cos(t)
            a=(tangent+.35*(-1)**j*normal).normalized()
            b=axis
            c=a.cross(b).normalized()
            co=center+normal*radius+axis*(j*.016)
            base=len(verts)
            for l in range(8):
                t0=TAU*l/8; ring=a*math.cos(t0)+b*math.sin(t0)
                for m in range(4):
                    t1=TAU*m/4
                    verts.append(co+ring*(.010+.0024*math.cos(t1))+c*.0024*math.sin(t1))
            for l in range(8):
                for m in range(4):
                    faces.append((base+l*4+m,base+((l+1)%8)*4+m,
                                  base+((l+1)%8)*4+(m+1)%4,base+l*4+(m+1)%4))
    o=surface("Alternating riveted mail",verts,faces,mat,smooth=True)
    rig.attach(o,bone)
    return o


def body(rig, cfg, p, faction):
    attach=rig.attach
    base=[(.975,.139,.097,.009),(1.065,.159,.107,.006),(1.18,.168,.119,.004),
          (1.32,.192,.124,.006),(1.43,.200,.105,.013),(1.49,.139,.093,.014),
          (1.51,.077,.072,.013)]
    attach(rings("Fitted wool foundation",base,p["team_main"],power=.82,ripple=.046),"spine")
    plated=cfg.shell in {"curved","fluted","cuirass"}
    armored=cfg.shell not in {"doublet","leather"}
    if armored:
        attach(rings("Padded backing under steel mail",[(1.425,.134,.094,.004),
                      (1.48,.120,.093,.002),(1.533,.087,.079,0)],p["blacksteel"]),"spine")
        mail_band(rig,p["mail"],(0,0,1.456),(0,0,1.55),.092,.072)
    if plated:
        # Raised shoulder edges, eased waist line, ribbed globose chest.
        zrx=[(1.032,.148,.109,.004),(1.067,.156,.113,.006),
             (1.153,.150,.119,-.002),(1.241,.166,.140,-.008),
             (1.337,.197,.146,-.009),(1.419,.194,.122,.001),
             (1.462,.166,.101,.006),(1.477,.119,.087,.010)]
        attach(rings("Shaped forged breast and back shell",zrx,p["steel"],power=.84),"spine")
        attach(line("Waist-cuirass rolled rim",curve_el(.148,.110,1.041,.004),.0035,p["edge"]),"spine")
        top=[(x,y,z+.018*math.cos(2*t)) for t,(x,y,z) in
             zip([TAU*i/50 for i in range(51)],curve_el(.125,.091,1.472,.01))]
        attach(line("Cuirass neck edge",top,.0038,p["edge"]),"spine")
        if cfg.shell=="fluted":
            for x in (-.096,-.064,-.030,.030,.064,.096):
                coords=[(x*fac,-y,z) for fac,y,z in ((.66,.117,1.075),(.82,.13,1.162),
                                                     (1,.151-abs(x)*.17,1.269),
                                                     (1.18,.130-abs(x)*.16,1.373))]
                attach(line("Hammered vertical flute",coords,.0036,p["edge"]),"spine")
        else:
            for j in range(3):
                attach(line("Sliding waist fauld",curve_el(.156+j*.003,.118+j*.005,1.128-j*.030,.001,
                                                          PI+.20,2*PI-.25,32),
                            .0038,p["edge"]),"spine")
    elif cfg.shell in {"brigandine","lamellar","leather"}:
        cut=[(1.038,.153,.111,.005),(1.105,.166,.116,.005),(1.20,.171,.125,.004),
             (1.325,.188,.132,.006),(1.425,.188,.111,.012),(1.467,.134,.094,.01)]
        attach(rings("Tailored hide and canvas shell",cut,p["leather"],power=.76,ripple=.020),"spine")
        count=6 if cfg.shell!="leather" else 2
        for z in [1.077+i*.052 for i in range(count)]:
            band=curve_el(.169+(z-1.077)*.046,.119+(z-1.077)*.049,z,.004,0,TAU,44)
            if cfg.shell=="lamellar":
                attach(line("Overlapping lamellar seams",band,.007,p["blacksteel"]),"spine")
                attach(line("Laced painted lamellae",[(x*1.005,y*1.010,h+.008) for x,y,h in band],
                            .003,p["edge"]),"spine")
            for x,y,h in band[1:-1:4]:
                attach(sphere("Brigandine backing rivet",(x,y,h),(.006,.006,.006),p["brass"],9),"spine")
    # Every kit has a visible bifurcation above the proper hip joints.
    attach(rings("Sewn waistbelt",[(1.013,.158,.112,.002),(1.055,.157,.113,.002)],
                 p["leather"],power=.82),"pelvis")
    for z in (1.016,1.050):
        attach(line("Belt edge stitch",curve_el(.159,.115,z,.001),.0018,p["line_trim"]),"pelvis")
    attach(box("Forged belt buckle bottom",(0,-.120,1.034),(.047,.014,.038),p["brass"],.004),"pelvis")
    attach(box("Buckle dark opening",(0,-.129,1.034),(.032,.005,.022),p["leather"],.002),"pelvis")
    attach(box("Buckle tongue",(.002,-.133,1.034),(.039,.005,.005),p["edge"],.001),"pelvis")
    if faction=="sarven":
        if cfg.prop in {"bill","pick"}:
            tailored=[(-.165,-.095,1.451),(-.124,-.128,1.382),(-.069,-.145,1.318),
                    (-.004,-.146,1.250),(.059,-.131,1.176),(.120,-.107,1.108)]
            width=.073 if cfg.prop=="pick" else .063
            edges=[[(x+width*t,y-.012+abs(t)*.004,z+width*t*.77)
                             for t in (-1.,-.6,-.3,0,.3,.6,1.)] for x,y,z in tailored]
            attach(panel("Real asymmetric torso livery and tool sash",edges,p["team_main"],.009),"spine")
            for k in (0,-1):
                attach(line("Woven work-sash binding",[row[k] for row in edges],
                            .004,p["line_trim"]),"spine")
        attach(line("Diagonal officer-cut gear strap",[(-.145,-.100,1.477),(-.111,-.136,1.401),
                    (-.051,-.155,1.317),(.006,-.150,1.252),(.078,-.135,1.166),(.125,-.106,1.098)],
                    .023,p["leather"]),"spine")
        attach(line("Doubled strap stitch",[(-.134,-.113,1.475),(-.101,-.149,1.401),
                    (-.041,-.171,1.317),(.016,-.164,1.252),(.088,-.150,1.166),(.130,-.115,1.098)],
                    .0034,p["line_trim"]),"spine")
        attach(line("Split diagonal back harness",[(-.147,.100,1.465),(-.083,.131,1.345),
                    (.016,.137,1.229),(.109,.119,1.104)],.017,p["leather"]),"spine")
    elif plated:
        for s in (-1,1):
            attach(line("Parallel shoulder strap",[(s*.112,.100,1.24),(s*.126,.119,1.370),
                        (s*.139,.089,1.464),(s*.133,.010,1.495),(s*.126,-.093,1.456),
                        (s*.128,-.132,1.363)],.013,p["leather"]),"spine")
    if faction=="erenwald" and cfg.prop=="pick":
        bib=[]
        for z,y,rx in [(1.420,-.115,.099),(1.365,-.143,.116),(1.286,-.150,.121),
                       (1.215,-.145,.103),(1.138,-.139,.091),(1.073,-.136,.084)]:
            bib.append([(rx*t,y+.011*t*t,z) for t in (-1,-.66,-.33,0,.33,.66,1)])
        attach(panel("Sapper padded bib under leather tool apron",bib,p["team_main"],.008),"spine")
        for k in (0,-1):
            attach(line("Deep stitched sapper bib border",[row[k] for row in bib],.0049,p["linen"]),"spine")
    if cfg.prop=="drum":
        # Saddled spare drumhead wrist leather spreads load across the back.
        # The non-dyed wax linen visibly differs from the soldier's team cloth.
        rows=[]
        for z,rx,y in [(1.432,.109,.122),(1.353,.113,.134),(1.272,.090,.144),
                       (1.188,.080,.125),(1.101,.094,.116)]:
            rows.append([(rx*t+.036*(1.38-z),y-.029*t*t,z) for t in (-1,-.66,-.33,0,.33,.66,1)])
        attach(panel("Undyed cloth back-load saddle",rows,p["hood"],.008),"spine")
        for k in (0,-1):
            attach(line("Heavy drum-harness strap", [row[k] for row in rows],.007,p["leather"]),"spine")
    if cfg.badge=="cross":
        for a,b in [((-.05,-.128,1.30),(.05,-.128,1.30)),((0,-.127,1.248),(0,-.129,1.349))]:
            attach(rod("Stitched aid cloth cross",a,b,.008,.008,p["linen"],6),"spine")
    if cfg.badge in {"bars","chevron"}:
        # Two marks are shop/workshop devices, not asserted historical heraldry.
        paths=[[(x,-.142,1.406),(x,-.154,1.355),(x,-.154,1.311)] for x in (-.038,.006)]
        if cfg.badge=="chevron":
            paths=[[(-.079,-.146,j-.027),(0,-.158,j+.034),(.068,-.143,j-.029)]
                    for j in (1.377,1.314)]
        for n in paths:
            attach(line("Distinctive workshop stitch",n,.005,p["line_trim"]),"spine")


def accessories(rig, cfg, p, faction, role):
    # Usable silhouette accents: hand-worked construction, not decorative
    # steel rivets repeated on a straight texture line.
    attach=rig.attach
    if role in {"musketeer","grenadier"}:
        e=faction=="erenwald"
        # Role-specific local kit, attached to the spine and pelvis. Neither
        # model implies a change in faction provenance of the game unit.
        strap=[(-.138,.115,1.464),(-.140,.007,1.500),(-.125,-.127,1.441),
               (-.077,-.169,1.350),(.025,-.174,1.244),(.110,-.124,1.109)]
        attach(line("Wide worked leather local field-kit shoulder strap",
                    strap,.022,p["leather"]),"spine")
        attach(line("Hand stitching follows bandolier strap",
                    [(x+.012,y-.011,z) for x,y,z in strap],.0035,p["line_trim"]),"spine")
        if role=="musketeer":
            if not e:
                # Sarven's asymmetric ribbon of real folded unpainted waist
                # cloth makes the side silhouette unlike the vertical E coat.
                panels=[]
                for z,w,tilt in [(1.055,.151,.001),(.995,.175,.030),
                                 (.933,.202,.059),(.883,.187,.078)]:
                    panels.append([(x*w,.129-.052*x*x+tilt*x,z+tilt*x)
                                   for x in (-1,-.66,-.34,0,.34,.66,1)])
                attach(panel("Sewn angled Sarven waist sash and resting fold",
                             panels,p["hood"],.009),"pelvis")
                attach(line("Contrast stitch at hinged hanging waist fold",
                            panels[-1],.0054,p["line_trim"]),"pelvis")
                attach(line("Visible fold closure holds the sash",
                            [(.166,.096,1.079),(.151,.125,1.013),
                             (.126,.143,.946)],.009,p["leather"]),"pelvis")
            for j in range(6):
                z=1.333-j*.027
                x=-.083+.031*j
                y=-.153-.026*(1-abs(j-2.5)/3)
                cap_mat=p["brass"] if not e else p["wood"]
                attach(rod("Closed turned wooden costume bobbin",(x,y,z-.060),
                           (x,y,z+.016),.014,.014,p["wood"],14),"spine")
                attach(rod("Costume bobbin narrow protective lip",(x,y,z+.007),
                           (x,y,z+.019),.016,.016,cap_mat,15),"spine")
            add_basis=[(1.463,.093,.085,.012),(1.516,.081,.067,.010),
                       (1.538,.060,.056,.006)]
            attach(rings("Rolled high collar on field tunic",add_basis,
                         p["linen"] if e else p["hood"],ripple=.06),"spine")
            col=((-1,.01), (1,-.01))
            for sg,off in col:
                rows=[[(sg*(.059+.018*k),-.113+.014*k,1.502-.012*k+off)
                        for k in (0,.42,1)],
                      [(sg*(.041+.056*k),-.127+.020*k,1.405+.009*k+off)
                        for k in (0,.42,1)]]
                attach(panel("Folded linen notch collar",rows,p["linen"],.007),"spine")
            origin=Vector((.11 if e else -.12,.182,1.029))
            axis=Vector((.52 if e else -.52,.10,.85)).normalized()
            align=Vector((0,0,1)).rotation_difference(axis)
            coords=[origin+align@Vector((x,y,z)) for x,y,z in curve_el(.045,.041,0,n=27)]
            attach(line("Physical retaining loop for back stowed prop",coords,
                        .008,p["leather"]),"spine")
            attach(line("Harness fastening down to stow loop",
               [(.105 if e else -.102,.103,1.402),(.065 if e else -.082,.149,1.289),
                (origin.x,origin.y,origin.z+.04)],.013,p["leather"]),"spine")
        else:
            if e:
                cx,cy,cz=-.267,-.107,1.012
                case=box("Tall Erenwald's rectangular field carrying case",
                         (cx,cy,cz),(.208,.170,.316),p["orb_pouch"],.017)
                attach(case,"pelvis")
                attach(box("Stiff rectangular carrier flap and rounded leather lip",
                          (cx,cy-.081,cz+.093),(.213,.034,.134),p["wood"],.010),"pelvis")
                for i in (-1,1):
                    x=cx+i*.091
                    attach(line("Full vertical case edge is stitched to the facing",
                         [(x,cy-.089,cz+.142),(x,cy-.095,cz+.039),
                          (x,cy-.093,cz-.086),(x,cy-.086,cz-.138)],
                            .0045,p["linen"]),"pelvis")
                    attach(line("Separate vertical cinch wraps the tall kit",
                         [(x*.951,cy+.055,cz+.164),(x*.951,cy-.080,cz+.150),
                          (x*.951,cy-.102,cz+.047),(x*.951,cy-.101,cz-.064),
                          (x*.951,cy-.086,cz-.157)],
                            .009,p["leather"]),"pelvis")
                attach(line("Square lid bound seam",
                       [(cx-.101,cy-.105,cz+.049),(cx,cy-.109,cz+.041),
                        (cx+.101,cy-.105,cz+.052)],.006,p["edge"]),"pelvis")
                attach(box("Tarnished damascene rectangular clasp",
                           (cx,cy-.108,cz+.020),(.048,.015,.048),
                           p["brass"],.004),"pelvis")
                attach(line("Real supporting strap leads directly to tall side case",
                    [(-.150,.081,1.466),(-.163,-.078,1.459),(-.188,-.139,1.355),
                     (-.221,-.151,1.251),(-.255,-.141,1.161)],.020,p["leather"]),"spine")
                # Real dyed wool lining under the tool carrier keeps the
                # leg seam readable without tinting the leather/metal.
                rows=[]
                for z,y,w in [(.996,.025,.074),(.924,.037,.101),(.831,.055,.102),(.762,.068,.071)]:
                    rows.append([(-.178-.029*(1-t*t),y+w*t,z-.023*t)
                                 for t in (-1,-.66,-.33,0,.33,.66,1)])
                attach(panel("Turned blue felt flap lining beneath E side case",
                             rows,p["team_main"],.008),"thigh.R")
                attach(line("Stitched lining lower edging",rows[-1],.0034,p["line_trim"]),"thigh.R")
            else:
                cx,cy,cz=-.129,-.186,1.011
                case=sphere("Low rounded Sarven leather supply cradle",
                     (cx,cy,cz),(.153,.080,.087),p["orb_pouch"],28)
                case.rotation_euler.y=-.260
                attach(case,"pelvis")
                flap=sphere("Rounded slanted Sarven closure sewn from skin",
                     (cx+.010,cy-.052,cz+.034),(.146,.042,.056),p["leather"],26)
                flap.rotation_euler.y=-.260
                attach(flap,"pelvis")
                for j in (-1,1):
                    coords=[]
                    for k in range(21):
                        t=PI*k/20
                        x=cx-.145*math.cos(t)
                        coords.append((x,cy-.075-.010*math.sin(t),
                                   cz+(.047*j-.053)+.029*math.sin(t)-.250*(x-cx)))
                    attach(line("Curved diagonal sewn field case seam",coords,
                                .0047,p["linen"] if j==1 else p["line_trim"]),"pelvis")
                for x in (cx-.073,cx+.074):
                    attach(sphere("Distinct round side of the angled closure",
                             (x,cy-.091,cz+.032-.258*(x-cx)),(.018,.011,.020),p["brass"],16),"pelvis")
                attach(line("Asymmetric supporting sling following actual curved case",
                            [(.151,.051,1.47),(.118,-.093,1.43),
                             (.041,-.161,1.35),(-.039,-.199,1.24),
                             (-.111,-.231,1.117)],.024,p["leather"]),"spine")
                wrap=[]
                for j in range(4):
                    q=j/3
                    wrap.append([((.105+q*.037)*math.cos(t)+q*.050,
                      .023+(.091+.031*q)*math.sin(t),1.533-.107*q-.039*q*math.cos(t))
                      for t in [(-.66+k*(PI+1.32)/31) for k in range(32)]])
                attach(panel("Distinctive padded Sarven wrapped neck cloth",
                       wrap,p["team_main"],.010),"spine")
                attach(line("Fold forward about Sarven padded scarf",
                            wrap[-1],.006,p["linen"]),"spine")
                qrows=[]
                for j in range(6):
                    t=j/5; w=.044*(1-.37*t)
                    qrows.append([(.137+.089*t+u*w,.091+.152*t-.012*u*u,
                                   1.498-.180*t+.038*u*t)
                                  for u in (-1.,-.5,0,.5,1.)])
                attach(panel("Loose woven Sarven scarf tail with deep contour",qrows,p["hood"],.008),"spine")
                attach(line("Rolled scarf tail side piping",[row[0] for row in qrows],
                            .005,p["linen"]),"spine")
                attach(line("Wrapped cloth hem",qrows[-1],.004,p["line_trim"]),"spine")
            rear_x=(.070 if e else -.115)
            rear=box("Visible rear kit for sealed props",
                     (rear_x,.129,1.012),(.206,.116,.143) if e else (.178,.122,.159),
                     p["orb_pouch"],.026)
            rear.rotation_euler.y=.144 if e else -.375
            attach(rear,"pelvis")
            for j in range(3):
                x=rear_x-.064+.060*j
                z=1.088+(-.017*j if not e else .004*j)
                attach(sphere("Round silhouettes visible under rear carrier flap",
                    (x,.185,z),(.028,.026,.029),p["orb_iron"],18),"pelvis")
                attach(line("Rear closed carrying loops",[(x-.025,.177,z+.022),
                           (x,.209,z+.013),(x+.021,.174,z+.026)],
                            .0045,p["line_trim"]),"pelvis")
            attach(line("Genuine rear harness ends at the mounted case",
                        [(-rear_x*.83,.099,1.443),(-rear_x*.43,.137,1.332),
                         (rear_x*.44,.155,1.184),(rear_x,.162,1.072)],
                        .013,p["leather"]),"spine")
            for j in range(3):
                x=(.098+.047*j) if e else (-.074-.051*j)
                y=-.119-.021*(1-abs(j-1))
                z=1.044-.029*j
                attach(sphere("Tied inert supplies silhouette", (x,y,z),
                              (.029,.030,.029),p["blacksteel"],17),"pelvis")
                attach(line("Pouch loops retaining sealed stage supplies",
                      [(x-.021,y+.015,z+.033),(x,y-.032,z),(x+.020,y+.008,z+.028)],
                            .005,p["line_trim"]),"pelvis")
            rows=[]
            for j in range(5):
                q=j/4
                rows.append([((.10+.133*q)*math.cos(t),.010+(.084+.058*q)*math.sin(t),
                       1.51-.174*q+(.038*q*math.cos(t) if not e else 0))
                      for t in [(-.25+i*(PI+.64)/35) for i in range(36)]])
            attach(panel("Shoulder protection for the carrier's role",
                         rows,p["leather"] if e else p["team_main"],.011),"spine")
            attach(line("Stitched binding on carrier shoulder protection",
                        rows[-1],.005,p["line_trim"]),"spine")
    if role=="medic":
        # A two-color nursing mantle; white linen stays linen under team shader.
        flares=[]
        n=41
        for x in range(5):
            k=x/4
            flares.append([((.104+.148*k)*math.cos(t),
                            .009+(.086+.055*k)*math.sin(t),
                            1.537-.185*k-.022*k*max(0,math.sin(t)))
                           for t in [TAU*j/n for j in range(n+1)]])
        attach(panel("Independent linen and field-wool nursing mantle",flares,
                     p["team_main"],.010),"spine")
        attach(line("Bound nurse mantle outer edge",flares[-1],.010,
                    p["linen"] if faction=="erenwald" else p["linen"]),"spine")
        for a,b in [((-.055,-.153,1.350),(.052,-.153,1.350)),((-.004,-.157,1.302),(-.004,-.153,1.403))]:
            attach(rod("Visible front aid cross",a,b,.011,.011,
                       p["linen"],8),"spine")
    if role=="sapper":
        for sg in [-1,1]:
            x = sg*(.154 if sg<0 else .181)
            attach(box("Heavy toolkit satchel",(x,.055,.948),(.104,.084,.144),p["leather"],.017),"pelvis")
            attach(box("Sewn pocket fold",(x,.108,.981),(.111,.021,.067),p["leather"],.006),"pelvis")
            attach(line("Rivet shank on flap",[(x-.046,.119,.999),(x,.125,.957),
                        (x+.046,.119,.999)],.0033,p["line_trim"]),"pelvis")
        sg=-1 if faction=="sarven" else 1
        attach(rod("Spare handle in side loop",(sg*.151,.173,.859),(sg*.133,.181,1.129),.015,.021,
                   p["wood"],12),"pelvis")
        attach(box("Tool head for repair pouch",(sg*.135,.183,1.128),(.119,.049,.044),
                   p["blacksteel"],.007),"pelvis")
        if faction=="sarven":
            co=Vector((sg*.149,.184,1.079))
            # Road crew rope coil lies inside its tie: usable kit, not deco armor.
            path=[]
            for k in range(98):
                t=TAU*k/30
                r=.052+.010*k/97
                path.append(co+Vector((r*math.cos(t),.008*math.sin(t*1.47),r*.97*math.sin(t))))
            attach(line("Prepared carrying coil of flax rope",path,.007,p["linen"]),"pelvis")
            attach(rod("Rope retaining fork",(co.x-.036,.167,co.z-.16),
                       (co.x+.022,.166,co.z+.04),.016,.014,p["wood"],10),"pelvis")
        else:
            attach(box("Iron-edged plane housing",(-.159,.114,.969),(.097,.071,.082),
                       p["wood"],.013),"pelvis")
            attach(rod("Broad steel chisel",(-.184,.145,.895),(-.169,.144,1.086),.011,.017,
                       p["steel"],12),"pelvis")
    if role in {"greatsword","standard","halberdier","billman"}:
        # Rear harness rolls rest close; no bulky gear occluding active hands.
        sg=-1 if faction=="sarven" else 1
        attach(box("Worn flattened rear repair pouch",(sg*.113,.135,1.078),(.096,.071,.101),
                   p["leather"],.014),"pelvis")
        attach(line("Pouch folded lip",[(sg*.081,.172,1.111),(sg*.109,.175,1.098),
                    (sg*.147,.168,1.112)],.004,p["line_trim"]),"pelvis")
        attach(sphere("Back fastening pin",(sg*.114,.175,1.091),(.007,.003,.006),
                      p["brass"],10),"pelvis")
    if role in {"drummer","standard","medic"}:
        for j in range(3):
            z=1.196+j*.076
            attach(sphere("Fastened front garment toggle",(0,-.146,z),
                         (.013,.008,.007),p["edge" if role=="standard" else "brass"],12),"spine")


def coat_pieces(rig,cfg,p,faction):
    # Broad shaped pelvis beneath the jointed folds, without a second belt or
    # gray band sitting on top of the fabric. Hip bones and leg origins remain.
    attach=rig.attach
    seat=[(.826,.106,.073,.017),(.859,.139,.088,.015),(.890,.164,.098,.011),
          (.937,.166,.106,.009),(.982,.154,.106,.004),(1.066,.142,.094,.000)]
    attach(rings("Fitted center seat of breeches",seat,p["dark_cloth"] if faction=="erenwald" else p["leather"],
                 power=.81,ripple=.040),"pelvis")
    wrap=[(.895,.171,.119,.012),(.923,.179,.126,.010),(.951,.172,.125,.006),
          (.980,.162,.119,.004),(1.013,.154,.111,.003),(1.063,.151,.112,.006)]
    attach(rings("Continuous wrapped waist, sewn into hip folds",wrap,p["team_main"],
                 power=.81,ripple=.034),"pelvis")
    # Separate hip-hung, split cloth panels. The inner line is never rigidly anchored
    # to the opposite leg, so a lunge won’t pull the torso down toward the knee.
    for side,s in [("R",-1),("L",1)]:
        bins=[(-PI*.93,-PI*.57),(-PI*.52,-.03),(.03,PI*.53),(PI*.58,PI*.94)]
        for i,(lo,hi) in enumerate(bins):
            # Restrict left and right to own trouser volume.
            if (lo+hi)>0 and s==-1 or (lo+hi)<0 and s==1:
                continue
            bottom={"tassets":.694,"diagonal":.674,"apron":.745,"split":.718}[cfg.skirt]
            if cfg.prop == "pick" and abs(lo+hi)<3.4:
                bottom=.622 if side=="L" else .693
            rows=[]
            for r in range(6):
                q=r/5
                rr=[]
                for j in range(13):
                    t=lo+(hi-lo)*j/12
                    adj=.022*math.cos(5.8*t+q) + .013*math.cos(10.4*t-q*3)
                    z=1.017+(bottom-1.017)*q
                    if cfg.skirt=="diagonal":
                        z+=q*.101*(.5+.5*math.sin(1.55*t+.8))+(1 if side=="L" else 0)*q*.058
                        if cfg.shell=="curved" and side=="R":
                            z-=.084*q**1.7
                    x=(.181+.037*q+(.036*q if cfg.skirt=="diagonal" and side=="R" else 0))*math.sin(t)
                    y=-(.136+q*.044+adj*q)*math.cos(t)
                    rr.append((x,y,z))
                rows.append(rr)
            if cfg.prop=="pick" and abs(lo+hi)<3.4:
                mat=p["leather"]
            elif cfg.skirt=="apron" and cfg.helm=="hood":
                mat=p["linen"]
            else:
                mat=p["team_main"]
            o=panel("Split hip coat panel",rows,mat,.010)
            rig.attach(o,f"thigh.{side}")
            rig.attach(line("Coat hem sewn binding",rows[-1],.007,p["line_trim"]),f"thigh.{side}")
            rig.attach(line("Coat opening binding",[row[0] for row in rows],.0033,p["line_trim"]),
                       f"thigh.{side}")
            if cfg.skirt=="diagonal" and side=="R":
                for k in (1,2):
                    trace=[]
                    for j,row in enumerate(rows):
                        x,y,z=row[min(12,2*j+k)]
                        trace.append((x*1.012,y*1.044,z))
                    rig.attach(line("Woven diagonal field seam",trace,.0045,p["line_trim"]),
                               f"thigh.{side}")
    if cfg.skirt=="diagonal":
        for side,s,count in (("R",-1,5),("L",1,2)):
            for j in range(count):
                z=.984-j*.048
                x=s*(.111+.012*j)
                rows=[[(x+w,-.154 + 7.7*w*w, z+k+.095*s*w)
                       for w in (-.064,-.049,-.038,-.018,0,.018,.038,.049,.064)]
                       for k in (.008,-.022,-.052)]
                rig.attach(panel("Angled skirt tag and hinge",rows,
                                 p["blacksteel"] if cfg.shell in {"curved","brigandine"} else p["leather"],.008),
                           f"thigh.{side}")
                if j%2==0:
                    rig.attach(line("Etched skirt-tag lip",rows[-1],.004,p["edge"]),f"thigh.{side}")
    if cfg.prop in {"bill","pick"}:
        for side,sign in (("R",-1),("L",1)):
            for garment in rig.base_geom.get(f"leg.{side}",()):
                garment.data.materials.append(p["team_main"])
                slot=len(garment.data.materials)-1
                for quad in garment.data.polygons:
                    co=quad.center
                    if (.309 if cfg.prop=="pick" else .396) < co.z < .645 and sign*co.x > (.171 if cfg.prop=="pick" else .185):
                        quad.material_index=slot
    if cfg.skirt=="tassets":
        for side,s in [("R",-1),("L",1)]:
            for j in range(4):
                x=s*.105
                z=.979-j*.052
                rows=[[(x+w,-.139+.045*(abs(w)/.071)**2,k) for w in
                      (-.071,-.054,-.037,-.019,0,.019,.037,.054,.071)]
                      for k in (z,z-.059)]
                rig.attach(panel("Overlapping tasset",rows,p["steel"],.009),
                           f"thigh.{side}")
                rig.attach(line("Hammered tasset rim",rows[-1],.0029,p["edge"]),f"thigh.{side}")
    if cfg.shell in {"fluted","curved"}:
        for side,s in [("R",-1),("L",1)]:
            kne=(s*.125,-.055,.54)
            cup=sphere("Articulated knee cup",(kne[0],kne[1]-.061,kne[2]),
                       (.064,.035,.061),p["steel"],20)
            rig.attach(cup,f"shin.{side}")
            greave=panel("Curved shin plate",[
                [(s*.129+w,-.065 + 9*w*w, z) for w in (-.050,-.041,-.031,-.018,0,.018,.031,.041,.050)]
                for z in (.476,.441,.379,.295,.205,.158)],p["steel"],.009)
            rig.attach(greave,f"shin.{side}")
            rig.attach(line("Shin plate crest",[(s*.129,-.071,z) for z in (.478,.411,.290,.162)],
                            .005,p["edge"]),f"shin.{side}")

def climbing_sling(rig, cfg, p, faction):
    if cfg.prop not in {"halberd","greatsword","bill","pick","banner"}:
        return
    d = -1 if faction=="sarven" else 1
    co, axis = carry_anchor(d,cfg.prop=="greatsword")
    tensor=Vector((0.,0.,1.)).rotation_difference(axis)
    # Strap stitched into a chest-level shoulder belt and a real loop in the
    # same plane as the holster mount. Pole passes through that loop during climb.
    attach=rig.attach
    attach(line("Diagonal leather support harness",[
        (-d*.142,.067,1.462),(-d*.095,.113,1.354),(-d*.035,.145,1.24),
        (d*.047,.156,1.122),(d*.124,.135,1.025)],.014,p["leather"]),"spine")
    attach(line("Visible harness connector to the weapon loop",[
        (-d*.096,.137,1.257),(-d*.119,.150,1.153),
        (co.x,co.y+.017,co.z+.029),(co.x+.005,co.y+.014,co.z-.036)],.013,
        p["leather"]),"spine")
    pts=[co+tensor@Vector((x,y,z)) for x,y,z in curve_el(.031,.027,0,n=30)]
    attach(line("Leather retaining loop surrounds back-stowed shaft",pts,.0068,p["leather"]),"spine")
    attach(line("Bright iron keeper on rear sling",[
                co+tensor@Vector((-.027,.026,.008)),
                co+tensor@Vector((.025,.026,.008))],.005,p["brass"]),"spine")


def helm(rig,cfg,p,faction):
    attach=rig.attach
    style=cfg.helm
    if style in {"fieldwide","fieldturned","soft_worker","soft_fold"}:
        field=style in {"fieldwide","fieldturned"}
        e=style in {"fieldwide","soft_worker"}
        if field:
            attach(rings("Dark shaped felt shooting cap crown",
                 [(1.678,.100,.103,.007),(1.728,.106,.103,.012),
                  (1.769,.091,.092,.015),(1.787,.065,.077,.017)],
                 p["feltblack"],sides=48,ripple=.045),"head")
            edges=[]
            for j in range(6):
                q=j/5
                edges.append([(math.cos(t)*(.100+(.099 if e else .068)*q),.007+
                      (.103+(.103 if e else .077)*q)*math.sin(t),
                      1.682+q*(.010+.009*math.cos(2*t) if e else
                            .018+.075*max(0,math.cos(t))**2)-.012*q*math.sin(t))
                      for t in [TAU*k/53 for k in range(54)]])
            attach(panel("Folded brim fighting cap",edges,p["feltblack"],.009),"head")
            attach(line("Felt locking stitch",edges[-1],.0037,p["leather"]),"head")
            attach(line("Tailored hat band",curve_el(.107,.106,1.713,.008),.009,p["leather"]),"head")
            head_plume(rig,p,((-.081 if e else .098),.019,1.736),-1 if e else 1)
        else:
            fold=p["leather"] if e else p["team_main"]
            coords=[(1.659,.091,.099,.010),(1.697,.110,.103,.011),
                    (1.740,.097,.099,.011),(1.768,.075,.084,.018),
                    (1.789,.051,.061,.031)]
            if e:
                attach(rings("Soft layered workshop cap",coords,fold,ripple=.095),"head")
            else:
                sparse=[(1.660,.089,.099,.011,-.007),
                        (1.699,.110,.102,.013,.001),
                        (1.737,.102,.101,.016,.028),
                        (1.779,.082,.087,.033,.055),
                        (1.824,.064,.073,.057,.073),
                        (1.864,.043,.038,.076,.087),
                        (1.883,.019,.022,.088,.087)]
                cap=[]
                for z,rx,ry,cy,cx in sparse:
                    cap.append([(cx+rx*math.cos(t),cy+ry*math.sin(t),
                                 z+.008*math.cos(4*t)+.011*math.sin(t))
                                for t in [TAU*j/41 for j in range(42)]])
                shell=panel("Sarven authentic curled ridgeline cap",cap,p["leather"],.009)
                shell.data.materials.append(p["team_main"])
                for face in shell.data.polygons:
                    if face.index//41>=2:
                        face.material_index=1
                attach(shell,"head")
                attach(line("Visible fabric seam along curved top fold",
                            [row[7] for row in cap],.0061,p["line_trim"]),"head")
                attach(line("Knotted contrasting wrap around the folded cap",
                            cap[1],.011,p["hood"]),"head")
            attach(line("Rolled worker cap edge",curve_el(.106,.106,1.687,.010),
                        .010,p["line_trim"]),"head")
            attached=[]
            for j in range(4):
                q=j/3
                attached.append([((.100+.043*q)*math.cos(t)+(.024 if not e else -.006)*q,
                    .011+(.104+.047*q)*math.sin(t),1.730-q*.105*(.6+.4*math.sin(t)))
                    for t in [(.12+k*2.98/31) for k in range(32)]])
            attach(panel("Wool skull-cap turned nape flap",attached,fold,.010),"head")
            for k in (0,3):
                attach(line("Tailored cap seam",attached[k],.005,p["dark_cloth"]),"head")
        return
    if style in {"hood","shawl","beret"}:
        if style=="beret":
            hat=rings("Asymmetric felt cap",[(1.695,.103,.103,.007),(1.727,.127,.109,.011),
                       (1.769,.130,.109,.017),(1.785,.086,.089,.017)],p["team_main"],ripple=.122)
            attach(hat,"head")
            attach(line("Rolled cap hem",curve_el(.105,.101,1.711,.007),.009,p["line_trim"]),"head")
            head_plume(rig,p,(.065,.006,1.77),1)
        else:
            # Open in front, full back, wool drape under the chin.
            pts=[]
            angs=[-.89+j*(PI+1.78)/32 for j in range(33)]
            for z,rx,ry,cy in [(1.558,.108,.091,.009),(1.592,.111,.104,.012),
                (1.679,.108,.114,.011),(1.733,.096,.106,.015),
                (1.772,.069,.089,.031),(1.796,.024,.044,.038)]:
                pts.append([(rx*math.cos(t),cy+ry*math.sin(t),z+.010*math.cos(4*t))
                            for t in angs])
            attach(panel("Open linen hood",pts,p["hood"] if style=="hood" else p["team_main"],.010),"head")
            for k in (0,-1):
                attach(line("Lined hood opening",[row[k] for row in pts],.006,p["linen"]),"head")
            attach(rings("Folded neck cowl",[(1.461,.136,.103,.012),(1.507,.134,.097,.004),
                         (1.546,.095,.083,.009)],p["linen"],ripple=.07),"spine")
        return

    french=style in {"sallet","visor","plume_visor"}
    brim=style in {"brim","plume"}
    z=1.668
    sections=[(z,.100,.105,.005),(z+.028,.110,.111,.009),(z+.064,.101,.110,.014),
              (z+.095,.085,.094,.022),(z+.117,.051,.060,.027),(z+.122,.025,.038,.029)]
    if style=="ridge":
        sections=[(z,.097,.094,.009),(z+.04,.099,.097,.009),(z+.075,.086,.090,.013),
                  (z+.107,.066,.073,.016),(z+.136,.047,.057,.017),(z+.160,.019,.025,.020)]
    if style in {"visor","plume_visor"}:
        sections=[(z,.105,.105,.005),(z+.032,.104,.113,.009),
                  (z+.071,.089,.108,.019),(z+.104,.073,.092,.027),
                  (z+.128,.044,.061,.032),(z+.138,.018,.028,.036)]
    attach(rings("Forged rounded helmet skull",sections,p["steel"],sides=48),"head")
    if style in {"visor","plume_visor"}:
        attach(line("Polished tapered helm keel",
                    [(0,-.105,z+.026),(0,-.070,z+.092),(0,-.024,z+.124),
                     (0,.039,z+.149),(0,.096,z+.098),(0,.129,z+.038)],
                    .0069,p["brass"]),"head")
        for side in (-1,1):
            attach(line("Raised segmented cheek guard edge",
                       [(side*.095,-.035,z-.016),(side*.106,.010,z-.036),
                        (side*.099,.070,z-.062)],.0046,p["brass"]),"head")
    if brim:
        rows=[]
        for n in range(5):
            a=n/4
            rows.append([(math.cos(t)*(.098+.056*a),.005+(.099+.052*a)*math.sin(t),
                          z-.001-a*(.009+.037*max(0,math.sin(t)))+.008*math.cos(2*t))
                         for t in [TAU*k/56 for k in range(57)]])
        attach(panel("Kettle cap flared metal brim",rows,p["steel"],.008),"head")
        attach(line("Kettle brim rolled metal edge",rows[-1],.0047,p["edge"]),"head")
    elif french:
        pts=[]
        angles=[-.74+t*(PI+1.48)/40 for t in range(41)]
        for s in range(7):
            q=s/6
            pts.append([(math.cos(t)*(.100+.013*q),.008+(.102+.042*q)*math.sin(t),
                         z-.012-(.041+.035*max(0,math.sin(t)))*q)
                        for t in angles])
        attach(panel("Sallet side plates and layered tail",pts,p["steel"],.008),"head")
        attach(line("Sallet dark lower seam",pts[-1],.0042,p["edge"]),"head")
        if style!="sallet":
            loft=[]
            for c,n in enumerate((.0,.29,.68,1.0)):
                rr=[]
                for i in range(25):
                    t=-1.0+2*i/24
                    x=.098*t
                    y=-.106-.033*(1-t*t)+.016*n
                    z1=z-.020-.058*n+.008*t*t
                    rr.append((x*(1-.18*n),y,z1))
                loft.append(rr)
            attach(panel("Curved divided raised visor",loft,p["steel"],.009),"head")
            attach(line("Visor black face slot",[(-.081,-.124,z-.028),(-.048,-.139,z-.036),
                        (0,-.144,z-.038),(.048,-.139,z-.036),(.081,-.124,z-.028)],
                        .0056,p["blacksteel"]),"head")
            for side in (-1,1):
                for i in range(4):
                    attach(sphere("Visor breath hole",(side*(.018+i*.014),-.130+i*.0023,z-.075),
                        (.004,.002,.004),p["blacksteel"],8),"head")
        for s in (-1,1):
            attach(sphere("Visor hinge",(s*.101,-.028,z-.009),(.009,.015,.014),p["brass"],12),"head")
    else:
        rows=[[(.10*math.cos(t),.010+.102*math.sin(t),z-.029-.020*max(0,math.sin(t))+j*.011)
                for t in [(-.56+k*(PI+1.12)/45) for k in range(46)]] for j in range(4)]
        attach(panel("Lamellar nape guard",rows,p["blacksteel"],.011),"head")
        attach(line("Helmet rolled brow",curve_el(.107,.099,z+.006,.01,0,TAU,48),.006,p["brass"]),"head")
        attach(line("Sharpened ribbed crest",[(0,-.089,z+.02),(0,-.067,z+.078),
                    (0,-.038,z+.127),(0,.013,z+.165),(0,.050,z+.137),(0,.091,z+.074)],
                    .0048,p["edge"]),"head")
        attach(box("Nasal crest under brows",(0,-.113,z-.023),(.019,.014,.061),p["steel"],.003),"head")
        for s in (-1,1):
            attach(panel("Hinged cheek plate",[
                [(s*(.105-.024*q),y+q*.016,z-.01-q*.078) for y in (-.052,-.020,.010,.039)]
                for q in (0,.32,.68,1)],p["blacksteel"],.008),"head")
    for i in range(0,16):
        t=TAU*i/16
        x=.102*math.cos(t);y=.012+.107*math.sin(t)
        attach(sphere("Helmet liner rivet",(x,y,z+.016),(.0055,.0055,.0055),p["brass"],8),"head")
    if cfg.prop=="pick":
        if faction=="erenwald":
            attach(line("Work-helm padded rolled lining",curve_el(.137,.130,z-.027,.004,
                       0,TAU,46),.007,p["leather"]),"head")
        else:
            attach(line("Rough Sarven work-wrap protecting the nape",
                       curve_el(.107,.112,z-.048,.010,-.29,PI+.30,35),
                       .014,p["team_main"]),"head")
    if style.startswith("plume"):
        head_plume(rig,p,(.003,.008,1.788),(-1 if faction=="erenwald" else 1))


def head_plume(rig,p,base,side):
    x,y,z=base
    nodes=[(x,y,z),(x+side*.012,y+.044,z+.063),(x+side*.038,y+.108,z+.080),
           (x+side*.066,y+.163,z+.054),(x+side*.086,y+.183,z-.009)]
    rig.attach(line("Crest feather shaft",nodes,.006,p["linen"]),"head")
    pts=[]
    for j in range(23):
        t=j/22
        xp=x+side*.089*t
        yp=y+.188*t
        zp=z+.080*math.sin(PI*t)-.017*t
        width=.033*math.sin(PI*t)**.59
        pts.append([(xp-width,zp), (xp,zp+.01), (xp+width,zp-.03)])
        if 0<j<22:
            for k in (-1,1):
                rig.attach(line("Layered shaped feather barb",
                    [(xp,yp,zp),(xp+k*width*.56,yp+.013,zp-.007),
                     (xp+k*width,yp+.020,zp-.020)],.0033,p["linen"]),"head")
    rig.attach(panel("Continuous feather underlay",[
        [(xx,y+.188*(j/22)+.012*(i!=1),zz) for i,(xx,zz) in enumerate(row)]
        for j,row in enumerate(pts)],p["linen"],.002),"head")


def weapon_blade(name,outline,thickness,p,ricasso=False):
    """Artist-designed recognizable shape in local XZ profile; two bevel planes."""
    center=(sum(a for a,b in outline)/len(outline),sum(b for a,b in outline)/len(outline))
    pts=[]; n=len(outline)
    for sign in (-1,1):
        pts.extend((x, sign*.001, z) for x,z in outline)
        pts.extend((x*.76+center[0]*.24,sign*thickness,z*.90+center[1]*.10)
                   for x,z in outline)
    faces=[]
    for side in range(2):
        a=2*n*side
        for i in range(n):
            j=(i+1)%n
            q=(a+i,a+j,a+n+j,a+n+i)
            faces.append(q if side==1 else q[::-1])
        q=tuple(range(a+n,a+2*n));faces.append(q if side==1 else q[::-1])
    for i in range(n):
        j=(i+1)%n;faces.append((i,i+2*n,j+2*n,j))
    o=surface(name,pts,faces,p["steel"])
    o.data.materials.append(p["edge"])
    for q in o.data.polygons:
        if q.index%(n+1)!=n:q.material_index=1
    return o


def mount_prop(rig,o,side="R"):
    # No parenting to sleeve; the physical handle origin is at the solved grip.
    rig.attach_prop(o,side,grip_local=True)


def weapon(rig,cfg,p,faction):
    e=faction=="erenwald"
    def add(o):
        if cfg.prop=="greatsword":
            o.location.z -= .244
        mount_prop(rig,o,"R")
    if cfg.prop=="long_staged_prop":
        # Solid, inert toy surfaces for the animated portrait only.
        # No functional internals, no technical mechanism geometry.
        wood_outline=[(-.034,-.559),(.041,-.557),(.047,-.463),(.057,-.350),
                      (.033,-.228),(.030,-.107),(.027,.101),(.021,.381),
                      (.001,.449),(-.026,.409),(-.038,.214),(-.039,-.113),
                      (-.058,-.223),(-.079,-.302),(-.079,-.406),(-.075,-.535)]
        stock_shape=[(x,z if z>=0 else z*.705) for x,z in wood_outline]
        stock=weapon_blade("Sculpted inert timber silhouette",stock_shape,.033,
                           {**p,"steel":p["wood"],"edge":p["leather"]},ricasso=True)
        add(stock)
        add(rod("Closed decorative dark exterior",(.004,-.020,.053),(.002,-.018,.958 if e else .881),
                .029,.022,p["steel"],18))
        end=.958 if e else .881
        add(rod("Solid contrasting art muzzle cap",(.002,-.018,end-.029),
                 (.002,-.018,end+.008),.035,.033,p["blacksteel"],24))
        add(sphere("Distinct small closed prop face in the front camera",(.002,-.018,end+.009),
                    (.022,.023,.005),p["edge"] if e else p["brass"],20))
        for zz in (.119,.347,.686 if e else .631):
            add(line("Non-structural hand-worked exterior bands",
                     curve_el(.032,.033,zz,cy=-.015,n=28),.0046,
                     p["edge"] if e else p["brass"]))
        add(line("Visible timber belly contour",[(.025,.025,z) for z in (-.337,-.218,-.162,-.03,.26)],
                 .0036,p["line_trim"]))
        # Nothing operational; this is a closed silhouette for a game sprite.
        rig.configure_weapon("sword",hand="R",off_grip=.322 if e else .31,pose_hook=firearm_pose)
    elif cfg.prop=="sealed_orb":
        add(sphere("Solid painted round fictional prop",(0,0,.081),(.084,.080,.087)
                   if e else (.082,.075,.093),p["orb_iron"],28))
        add(line("Subtle contrasting wear ring on painted prop",
                 curve_el(.079,.076,.094,n=36),.0058,p["edge"] if e else p["brass"]))
        add(sphere("Cloth-tied carry marker",(0,0,.152),(.032,.024,.020),p["linen"],14))
        add(line("Non-functional tied cloth tab",[(0,0,.157),(-.025,0,.167),
                 (-.062,.018,.152)],.010,p["line_trim"]))
        rig.configure_weapon("short",hand="R",off_grip=0.,pose_hook=orbital_pose)
    elif cfg.prop in {"halberd","bill","pick","banner"}:
        upper=.95 if cfg.prop!="pick" else .675
        lower=-.47 if cfg.prop!="pick" else -.347
        add(rod("Tapered separated haft",(0,0,lower),(0,0,upper),.0195,.014,
                p["pickwood"] if cfg.prop=="pick" else p["wood"]))
        add(rod("Iron shoe",(0,0,lower-.044),(0,0,lower+.072),.012,.018,p["blacksteel"]))
        if cfg.prop!="banner":
            add(rod("Socket collar",(0,0,upper-.205),(0,0,upper-.018),.020,.023,p["blacksteel"]))
            add(rod("Lower wrapped grip",(0,0,-.084),(0,0,.100),.020,.020,p["leather"]))
            for j in range(10):
                z=-.07+j*.016
                add(line("Grip binding stitch",curve_el(.021,.021,z,n=15),.0011,p["line_trim"]))
        if cfg.prop=="halberd":
            upper_head=[(-.018,.78),(.115,.741),(.180,.804),(.173,.885),(.078,.902),(.025,1.012),
                        (0,1.103),(-.025,.973),(-.098,.927),(-.134,.885),(-.090,.892),(-.045,.861)]
            if not e:
                upper_head=[(-.018,.743),(.116,.716),(.178,.759),(.148,.824),(.128,.927),
                        (.045,.893),(.016,1.060),(-.010,1.104),(-.033,.955),(-.119,.900),
                        (-.166,.838),(-.088,.847),(-.032,.866)]
            blade=weapon_blade("Bespoke asymmetric halberd blade",[(x*1.51,z) for x,z in upper_head],.024,p)
            blade.rotation_euler.z=math.radians(-37 if e else -46)
            add(blade)
        elif cfg.prop=="bill":
            blade=weapon_blade("Billhook with square beard",
                [(-.025,.71),(.064,.75),(.124,.86),(.12,.926),(.057,.978),(.031,1.092),
                 (-.022,1.067),(-.102,.965),(-.147,.881),(-.150,.815),(-.086,.852),
                 (-.077,.911),(-.034,.876)],.021,p)
            blade.rotation_euler.z=math.radians(-42 if e else -57)
            add(blade)
        elif cfg.prop=="pick":
            head=([(-.260,.471),(-.217,.587),(-.137,.669),(-.012,.718),
                   (.048,.712),(.166,.677),(.226,.620),(.245,.532),
                   (.203,.559),(.135,.609),(.027,.639),(-.104,.620),
                   (-.189,.565)] if e else
                  [(-.241,.507),(-.185,.621),(-.020,.694),(.094,.707),
                   (.241,.670),(.251,.593),(.236,.536),(.181,.557),
                   (.104,.601),(.021,.605),(-.062,.602),(-.166,.571)])
            forge={**p,"edge":p["pickedge"]}
            blade=weapon_blade("Erenwald curved working pick with narrowed spikes" if e else
                               "Sarven broad flat-faced adze mattock",head,.036,forge)
            blade.rotation_euler.z=math.radians(-36 if e else -43)
            add(blade)
        else:
            # Banner is a single deformed sheet, not an extra straight beam from the hand.
            rows=[]
            for j in range(11):
                t=j/10
                w=(.420 if e else .465)*(1-(.13 if e else .43)*max(0,t-.52)*2.1)
                rows.append([(w*i/19,.057*math.sin(8*i/19+1.6*t)+.018*math.sin(18*i/19-2*t),
                             .980-.57*t+.017*math.sin(i/19*4)) for i in range(20)])
            cloth=panel("Tapered heraldic field standard",rows,p["team_main"],.003)
            cloth.data.materials.append(p["linen"])
            for face in cloth.data.polygons:
                rr,cc=divmod(face.index,19)
                if rr==9 or (not e and abs(cc-(rr+2))<=1):
                    face.material_index=1
            add(cloth)
            for idx in (0,-1):
                add(line("Banner hem",rows[idx],.009,p["line_trim"]))
            for k in (0,-1):
                add(line("Banner edge seam",[row[k] for row in rows],.006,p["line_trim"]))
            for sign in (-1,1):
                if e:
                    for k in (4,13):
                        trace=[(row[k][0],row[k][1]+sign*.0045,row[k][2]) for row in rows[1:]]
                        add(line("Vertical embroidered cloth bands",trace,.014,p["linen"]))
                else:
                    for off in (0,4):
                        trace=[(row[k+off][0],row[k+off][1]+sign*.005,row[k+off][2])
                               for k,row in zip((2,3,4,6,8,9,11,13,14,14),rows[1:])]
                        add(line("Diagonal city-workshop braid",trace,.013,p["line_trim"]))
            for k in (.68,.83,.95):
                add(line("Banner fastening",curve_el(.021,.021,k,n=16),.0028,p["linen"]))
            add(weapon_blade("Short banner spearhead",[(0,1.125),(.035,1.035),(0,.976),
                             (-.035,1.035)],.016,p))
        rig.configure_weapon("polearm" if cfg.prop!="pick" else "axe",
                             hand="R",off_grip={"banner":.264,"pick":.230}.get(cfg.prop,.30),
                             pose_hook=(banner if cfg.prop=="banner" else paired_melee))
    elif cfg.prop=="greatsword":
        ewidth=.113 if e else .119
        add(rod("Oval two-handed wrap",(0,0,-.106),(0,0,.330),.021,.018,p["leather"]))
        for j in range(15):
            add(line("Handgrip twining",curve_el(.0203,.0203,-.09+j*.029,n=16),.0011,p["line_trim"]))
        add(sphere("Faceted pommel",(0,0,-.139),(.035,.025,.045),p["brass"],14))
        if e:
            add(line("Swept horizontal quillons",[(-.173,0,.365),(-.132,0,.332),
                     (-.071,0,.342),(0,0,.351),(.071,0,.342),(.132,0,.332),(.173,0,.365)],
                     .011,p["edge"]))
            for s in [-1,1]:
                add(line("Open guard ring",[(s*(.068+.038*math.cos(t)),.030*math.sin(t),.366+.023*math.cos(t))
                         for t in [TAU*i/22 for i in range(23)]],.0068,p["edge"]))
        else:
            add(line("Curve-forward quillons",[(-.168,0,.417),(-.130,0,.366),(-.074,0,.341),
                     (0,0,.334),(.079,0,.347),(.143,0,.376),(.164,0,.431)],.011,p["blacksteel"]))
        add(weapon_blade("Distinct hardened greatsword blade",[
            (-.023,.359),(-.023,.444),(-ewidth*.66,.455),(-ewidth*.58,.48),(-ewidth*.48,.815),
            (-ewidth*.36,1.039),(.0,1.148 if e else 1.106),(ewidth*.31,1.038),
            (ewidth*.51,.54),(ewidth*.65,.473),(.023,.440),(.023,.359)
        ],.0115,p,ricasso=True))
        rig.configure_weapon("sword",hand="R",off_grip=-.244, pose_hook=paired_melee)
    elif cfg.prop in {"drum","satchel"}:
        carry_goods(rig,cfg,p)
        if cfg.prop=="satchel":
            rig.configure_weapon("short",hand="R",off_grip=0.0,pose_hook=medic)


def carry_goods(rig,cfg,p):
    attach=rig.attach
    if cfg.prop=="drum":
        co=(-.055,-.182,.933)
        a=Vector(co)+Vector((0,.012,-.123));b=Vector(co)+Vector((0,-.028,.124))
        attach(rod("Wooden stave field drum",a,b,.136,.138,p["wood"],26),"pelvis")
        for c in (a,b):
            attach(rod("Taut strapped drumskin",c-Vector((0,0,.010)),c+Vector((0,0,.010)),
                        .145,.145,p["linen"],40),"pelvis")
            attach(line("Pressed drum rim",
                        [(c.x+x,c.y+y,c.z+z) for x,y,z in curve_el(.146,.146,0,n=38)],
                        .0047,p["brass"]),"pelvis")
        for i in range(12):
            t=i*TAU/12;t1=t+TAU/24
            attach(line("Drum tension cord",[(a.x+.139*math.cos(t),a.y+.139*math.sin(t),a.z),
                        (b.x+.139*math.cos(t1),b.y+.139*math.sin(t1),b.z)],.0028,p["linen"]),"pelvis")
        for hand in ("L","R"):
            mount_prop(rig,rod("Tapered drumstick",(0,0,-.055),(0,0,.246),.010,.004,
                               p["wood"],10),hand)
            mount_prop(rig,sphere("Drumstick polished head",(0,0,.232),(.008,.008,.014),p["wood"],12),hand)
        rig.configure_weapon("short",hand="R",off_grip=0.0,pose_hook=drummer)
    else:
        for s in (-1,1):
            attach(box("Stitched supplies satchel",(s*.148,-.105,.942),(.109,.070,.154),
                       p["leather"],.019),"pelvis")
            attach(box("Overlapping satchel cover",(s*.150,-.144,.976),(.101,.017,.077),
                       p["leather"],.011),"pelvis")
            attach(box("Small satchel retaining tab",(s*.155,-.157,.963),(.025,.005,.060),
                       p["line_trim"],.004),"pelvis")
        for s in [-1,1]:
            x=s*.048
            attach(sphere("Dark green medicine bottle",(x,-.135,.948),(.022,.025,.041),
                          p["bottle"],16),"pelvis")
            attach(rod("Wound glass neck",(x,-.135,.974),(x,-.135,1.005),.012,.010,
                       p["bottle"],10),"pelvis")
            attach(rod("Medicine cork",(x,-.135,1.003),(x,-.135,1.017),.010,.010,
                       p["wood"],9),"pelvis")


def build_elite(rig, faction, role):
    """Mount a role wardrobe to the shared human rig."""
    cfg=COSTUMES[faction][role]
    rig.object["elite_faction"]=faction
    rig.object["elite_role"]=role
    mats=palette(faction)
    body(rig,cfg,mats,faction)
    coat_pieces(rig,cfg,mats,faction)
    accessories(rig,cfg,mats,faction,role)
    climbing_sling(rig,cfg,mats,faction)
    for side in ("R","L"):
        arm_sleeve(rig,side,cfg,mats)
        dressed_forearm(rig,side,cfg,mats,faction)
    helm(rig,cfg,mats,faction)
    facial_details(rig,mats,faction,role,cfg)
    weapon(rig,cfg,mats,faction)
    return cfg
