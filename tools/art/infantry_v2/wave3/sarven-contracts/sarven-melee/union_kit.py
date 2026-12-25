"""Original Sarven Union infantry surfaces and equipment for the shared Blender rig.

Facing -Y, Z up, right side -X. All meshes are authored, not downloaded. 'prop'
objects are built grip-locally, then bound at the shared rig's resting grip.
"""
from __future__ import annotations

import math
from math import cos, pi, sin, tau

import bpy
from mathutils import Matrix, Quaternion, Vector

S = 32


def srgb(h):
    h = h.lstrip("#")
    rgb = [int(h[i:i+2],16)/255 for i in (0,2,4)]
    return tuple(v/12.92 if v<=.04045 else ((v+.055)/1.055)**2.4 for v in rgb)


def tone(name, low, high, rough, metal=0, scale=21, bump=.0015, weave=False,
         team=0, flat=False):
    mat = bpy.data.materials.new("SU_" + name)
    mat.diffuse_color = (*srgb(high), 1)
    # Shared baker can classify the geometry by these two named channels.
    mat["team_channel"] = team
    mat["team_mask"] = team
    mat["team_r"] = float(team == 1)
    mat["team_g"] = float(team == 2)
    mat.use_nodes = True
    t = mat.node_tree
    n = t.nodes
    link = t.links.new
    p = n.get("Principled BSDF")
    p.inputs["Metallic"].default_value = metal
    p.inputs["Roughness"].default_value = rough
    texcoord = n.new("ShaderNodeTexCoord")
    noise = n.new("ShaderNodeTexNoise")
    noise.inputs["Scale"].default_value = scale
    noise.inputs["Detail"].default_value = 3
    noise.inputs["Roughness"].default_value = .69
    link(texcoord.outputs["Object"], noise.inputs["Vector"])
    ramp = n.new("ShaderNodeValToRGB")
    ramp.color_ramp.elements[0].position = .16
    ramp.color_ramp.elements[0].color = (*srgb(low), 1)
    ramp.color_ramp.elements[1].position = .81
    ramp.color_ramp.elements[1].color = (*srgb(high), 1)
    link(noise.outputs["Fac"], ramp.inputs[0])
    link(ramp.outputs[0], p.inputs["Base Color"])
    height = noise.outputs["Fac"]
    if weave:
        a, b = (n.new("ShaderNodeTexWave") for i in range(2))
        for w, dr in [(a, "X"), (b, "Z")]:
            w.bands_direction = dr
            w.wave_profile = "SIN"
            w.inputs["Scale"].default_value = 61 if dr == "X" else 78
            w.inputs["Distortion"].default_value = 1.1
            link(texcoord.outputs["Object"],w.inputs[0])
        mix = n.new("ShaderNodeMath")
        mix.operation = "MULTIPLY"
        link(a.outputs[0],mix.inputs[0])
        link(b.outputs[0],mix.inputs[1])
        height = mix.outputs[0]
        p.inputs["Sheen Weight"].default_value = .19
    if bump:
        bn = n.new("ShaderNodeBump")
        bn.inputs["Strength"].default_value = .35
        bn.inputs["Distance"].default_value = bump
        link(height,bn.inputs["Height"])
        link(bn.outputs[0],p.inputs["Normal"])
    return mat


def materials():
    return {
        "body":tone("TEAM_wool_cloth","403d3b","87807a",.74,scale=26,bump=.0012,weave=True,team=1),
        "sleeve":tone("TEAM_quilt","3d3935","908582",.76,scale=38,bump=.0011,weave=True,team=1),
        "trim":tone("TRIM_braided_binding","736b60","bdb3a6",.61,scale=47,bump=.0007,weave=True,team=2),
        "canvas":tone("linen","807257","d3bb8a",.82,scale=42,bump=.0012,weave=True),
        "charcoal":tone("black_wool","252624","54524d",.79,scale=36,bump=.0012,weave=True),
        "dark":tone("waxed_leather","27201c","6a4936",.59,scale=29,bump=.0014),
        "tan":tone("oiled_leather","533929","a57851",.56,scale=41,bump=.001),
        "steel":tone("hammered_steel","3d464a","859397",.36,.66,scale=43,bump=.00045),
        "iron":tone("blue_black_iron","242a2c","535957",.38,.57,scale=62,bump=.0005),
        "edge":tone("ground_steel_edge","808d8b","c3c8b8",.28,.59,scale=100,bump=.00022),
        "mail":tone("riveted_mail","3b3a38","747977",.35,.67,scale=59,bump=.0007),
        "brass":tone("old_brass","6f4826","b89a5d",.37,.62,scale=68,bump=.0003),
        "ash":tone("seasoned_ash","70482d","a98250",.57,scale=25,bump=.0009),
        "oak":tone("split_oak","4f3927","997352",.71,scale=13,bump=.0016),
        "stubble":tone("short_dark_hair","262120","57413a",.66,scale=102,bump=.0011,weave=True),
        "barbe":tone("old_brown_grey_hair","332820","786857",.71,scale=120,bump=.0011,weave=True),
    }


def mesh(name, v, f, material, smooth=True):
    me = bpy.data.meshes.new(name)
    me.from_pydata(v,[],f)
    me.update()
    obj = bpy.data.objects.new(name,me)
    bpy.context.collection.objects.link(obj)
    if material:
        me.materials.append(material)
    for p in me.polygons:
        p.use_smooth=smooth
    return obj


def bind(rig,bone,obj):
    rig.attach(obj,bone)
    return obj


def loft(name, layers, material, count=S, a0=0, a1=tau, cap=True, wave=0):
    """Closed or split garment loft using grouped horizontal rings and drape."""
    loop = abs((a1-a0)-tau)<1e-9
    period = count if loop else count-1
    verts,faces=[],[]
    for j,(z,rx,ry,cy,cx) in enumerate(layers):
        for i in range(count):
            a=a0+(a1-a0)*i/period
            pleat=(1+wave*(.55*cos(8*a+.4*j)+.45*sin(13*a+j*.3)))
            verts.append((cx+rx*sin(a)*pleat,cy-ry*cos(a)*pleat,z))
    for j in range(len(layers)-1):
        for i in range(period):
            u=(i+1)%count
            faces.append((j*count+i,j*count+u,(j+1)*count+u,(j+1)*count+i))
    if cap and loop:
        faces.extend([tuple(range(count-1,-1,-1)),tuple(range((len(layers)-1)*count,len(layers)*count))])
    return mesh(name,verts,faces,material)


def tube(name, points, radius, material, sides=7, caps=True):
    """Baked rounded edging and seams; no un-applied curve add-on."""
    out, faces=[],[]
    for i,p in enumerate(points):
        p=Vector(p)
        tangent=(Vector(points[min(i+1,len(points)-1)])-Vector(points[max(i-1,0)])).normalized()
        basis=Vector((0,0,1))
        if abs(tangent.dot(basis))>.92:
            basis=Vector((0,1,0))
        u=tangent.cross(basis).normalized()*radius
        w=tangent.cross(u).normalized()*radius
        out.extend(p+u*cos(j*tau/sides)+w*sin(j*tau/sides) for j in range(sides))
    for i in range(len(points)-1):
        for j in range(sides):
            jj=(j+1)%sides
            faces.append((i*sides+j,i*sides+jj,(i+1)*sides+jj,(i+1)*sides+j))
    if caps:
        faces.extend((tuple(range(sides-1,-1,-1)),tuple(range((len(points)-1)*sides,len(points)*sides))))
    return mesh(name,out,faces,material)


def ellipsoid(name, center, radii, mat, nu=22, nv=12):
    x,y,z=center
    rx,ry,rz=radii
    vertices=[(x,y,z-rz)]
    for j in range(1,nv):
        p=pi*j/nv
        for i in range(nu):
            a=tau*i/nu
            vertices.append((x+rx*cos(a)*sin(p),y+ry*sin(a)*sin(p),z-rz*cos(p)))
    vertices.append((x,y,z+rz))
    f=[(0,1+(i+1)%nu,1+i) for i in range(nu)]
    for rows in range(nv-2):
        k=1+rows*nu
        f.extend((k+i,k+(i+1)%nu,k+nu+(i+1)%nu,k+nu+i) for i in range(nu))
    f.extend((len(vertices)-1,len(vertices)-1-nu+i,len(vertices)-1-nu+(i+1)%nu) for i in range(nu))
    return mesh(name,vertices,f,mat)


def ribbon(name, points, width, material, facing=(0,-1,0), thickness=.005):
    verts=[]
    front=Vector(facing).normalized()
    for i,p in enumerate(points):
        p=Vector(p)
        v=(Vector(points[min(i+1,len(points)-1)])-Vector(points[max(i-1,0)])).normalized()
        left=v.cross(front).normalized()*width*.5
        verts.extend([p-left,p+left])
    faces=[(2*i,2*i+1,2*i+3,2*i+2) for i in range(len(points)-1)]
    obj=mesh(name,verts,faces,material)
    so=obj.modifiers.new("Sewn depth","SOLIDIFY")
    so.thickness=thickness
    return obj


def ringpoints(rx,ry,z,c=(0,0),a0=0,a1=tau,n=34):
    x,y=c
    return [(x+rx*sin(a),y-ry*cos(a),z) for a in
            [a0+(a1-a0)*i/(n-1) for i in range(n)]]


def plate_panel(name, poly, mat, y_center, curve=.085, thickness=.012, parent=None):
    """Curved hammered plate: poly in (x,z); separately beveled rim."""
    pts=[(x,y_center+curve*(x/.225)**2,z) for x,z in poly]
    # fan from weighted centroid: softly convex rather than corrugated facets
    sx=sum(p[0] for p in pts)/len(pts)
    sz=sum(p[2] for p in pts)/len(pts)
    v=pts+[(sx,y_center-.007,sz)]
    f=[(len(pts),i,(i+1)%len(pts)) for i in range(len(pts))]
    o=mesh(name,v,f,mat)
    m=o.modifiers.new("Wrought edge","SOLIDIFY")
    m.thickness=thickness
    b=o.modifiers.new("Rounded wear","BEVEL")
    b.width=.004
    b.segments=2
    return o, pts


def mail_panel(name, z0, z1, width, ybase, material, hollow=False, side=1):
    """Rows of actual interlinked geometry across fabric; no bump-only mail."""
    vv, ff=[],[]
    major, minor=.0098,.00165
    nrow=math.ceil((z1-z0)/.0106)
    nc=math.ceil(width/.0148)
    for row in range(nrow):
        z=z0+(z1-z0)*(row+.5)/nrow
        for cc in range(nc):
            x=width*((cc+.35+.42*(row%2))/nc-.5)
            if hollow and (x+.01)**2+((z-z1+.01)*.9)**2<.025**2:
                continue
            y=side*(ybase-.16*x*x/.25+.002*cos(row+cc))
            tilt=(-1 if row%2 else 1)*.58
            index=len(vv)
            for a in range(10):
                phi=tau*a/10
                for b in range(4):
                    th=tau*b/4
                    d=major+minor*cos(th)
                    dz=d*sin(phi)
                    dy=minor*sin(th)
                    vv.append((x+d*cos(phi), y+dy*cos(tilt)+dz*sin(tilt),
                              z+dz*cos(tilt)-dy*sin(tilt)))
            ff.extend((index+4*a+b,index+4*((a+1)%10)+b,index+4*((a+1)%10)+(b+1)%4,index+4*a+(b+1)%4)
                      for a in range(10) for b in range(4))
    return mesh(name,vv,ff,material)


def helmet(r,m,role):
    M=lambda o:bind(r,"head",o)
    # Separate lining/skull and stock cheek guards. Open visor leaves an intact jaw silhouette.
    if role=="militia":
        M(loft("Fulled wool dock cap",[(1.677,.111,.097,-.001,0),
             (1.708,.127,.114,.008,.008),(1.753,.128,.106,.020,.016),
             (1.785,.086,.088,.023,.016),(1.794,.022,.027,.018,.016)],
             m["charcoal"],wave=.078))
        M(tube("Turned cap edge",ringpoints(.115,.101,1.687,(0,.005)),.012,m["tan"]))
        M(tube("Undyed rough seam beneath cap welt",ringpoints(.113,.100,1.696,(0,.005)),.0032,m["canvas"]))
        M(tube("Cap repair, hand stitching",[(-.085,-.066,1.703),(-.069,-.088,1.727),
             (-.054,-.089,1.751),(-.047,-.056,1.784)],.0035,m["canvas"]))
        return
    is_field=role in ("spearman","pikeman")
    pike=role=="pikeman"
    is_shield=role=="rondashier"
    rx=.120 if is_shield else (.114 if is_field else .107)
    rise=.024 if pike else (-.013 if is_shield else 0.)
    M(loft("Blackened raised helmet crown",[
        (1.688,rx,.111,.009,0),(1.713,rx*1.02,.117,.011,0),
        (1.762,rx*(.91 if pike else .96),.110,.014,0),(1.800+rise,rx*.74,.090,.016,0),
        (1.825+rise,rx*.42,.064,.014,0),(1.839+rise,.014,.018,.004,0)],m["iron"] if not is_field or pike else m["steel"]))
    # Brim curves down at the back and away from the face. Not a large bowl.
    br = .159 if role=="spearman" else (.127 if pike else (.122 if is_shield else .133))
    def brim(zz,dx,dy):
        return [(dx*sin(i*tau/48),.010-dy*cos(i*tau/48),zz+.030*cos(i*tau/48))
                for i in range(49)]
    outer=brim(1.683,br,.158 if is_field else .139)
    inner=brim(1.708,rx-.005,.104)
    brim_o=mesh("Hammered visibility brim",inner[:-1]+outer[:-1],
                [(i,(i+1)%48,48+(i+1)%48,48+i) for i in range(48)],m["steel"])
    solid=brim_o.modifiers.new("Forged brim thickness","SOLIDIFY")
    solid.thickness=.009
    M(brim_o)
    M(tube("Rolled brim lip",outer,.0038,m["edge"]))
    M(tube("Crown ridge",[(0,-.093,1.754),(0,-.077,1.790+rise*.5),(0,-.041,1.825+rise),
                          (0,.001,1.842+rise),(0,.048,1.834+rise),(0,.084,1.803+rise*.55)],
           .011 if role=="swordsman" else .006,m["brass"] if pike else m["steel"]))
    if role=="swordsman":
        # The deep neck tail distinguishes this armour from a brimmed field
        # helmet even when all team colours are stripped.
        tail=loft("Tapered sallet neck extension",[
            (1.608,.086,.134,.049,0),(1.639,.103,.128,.031,0),
            (1.682,.108,.120,.021,0)],m["iron"],a0=.56*pi,a1=1.44*pi,cap=False)
        t=tail.modifiers.new("Turned sallet tail","SOLIDIFY")
        t.thickness=.009
        M(tail)
        M(tube("Sallet tail rolled lower edge",ringpoints(.086,.134,1.608,(0,.049),.56*pi,1.44*pi),
               .004,m["edge"]))
    if is_shield:
        M(tube("Helmet cheek/face reinforcing band",ringpoints(.123,.119,1.713,(0,.011)),.009,m["tan"]))
    if pike:
        for t in (.3,.9,1.56,2.2,2.8,3.45,4.06,4.7,5.3,5.92):
            M(ellipsoid("Crown band assembly peen",(.114*sin(t),.012-.118*cos(t),1.721),(.005,.005,.005),m["brass"]))
    # Nasal/face remains an opening, iron cheeks angle inward at the jaw.
    for s in (-1,1):
        pts=[(s*.106,-.045,1.703),(s*.106,-.068,1.658),(s*.095,-.058,1.601),
             (s*.103,.032,1.627),(s*.113,.064,1.680)]
        o=mesh("Angled cheek guard",pts,[(0,1,2,3,4)],m["iron"],False)
        ol=o.modifiers.new("Cheek plate edge","SOLIDIFY")
        ol.thickness=.009
        M(o)
        M(tube("Guard folded rim",pts[:3],.004,m["edge"]))
        for pp in ((s*.111,-.039,1.682),(s*.113,.031,1.682)):
            M(ellipsoid("Helmet hinge pin",pp,(.006,.006,.006),m["brass"]))
    if is_shield or role=="swordsman":
        for zz in [1.635,1.653,1.671]:
            M(tube("Overlapping rear helmet neck lame",ringpoints(rx*.96,.112,zz,(0,.019),.46*pi,1.54*pi),.011,m["iron"]))
    elif is_field:
        M(tube("Oxidized helmet band",ringpoints(rx*1.00,.119,1.723,(0,.012)),.005,m["tan"]))


def body(r,m,role):
    M=lambda o:bind(r,"spine",o)
    P=lambda o:bind(r,"pelvis",o)
    # Long shaped doublet reaches the hip joint from outside. Asymmetric tails
    # are split, so they don't cross the legs/crotch during step.
    girth=1.075 if role=="rondashier" else (1.029 if role=="swordsman" else 1.008)
    M(loft("Padded torso shell",[
        (1.018,.174,.108,.000,0),(1.096,.170,.114,-.003,0),
        (1.229,.181*girth,.120,-.001,0),(1.365,.203*girth,.129,.002,0),
        (1.450,.209*girth,.113,.009,0),(1.493,.134,.091,.012,0),
        (1.512,.074,.070,.000,0)],m["body"],wave=.017))
    # Soft weights make each loose vent follow only its own leg. Upper end
    # overlaps the belt/pelvis; the shell surrounds the shared hip volume.
    for a,b,z_tip,extra,side in [(.18,3.04,.791,.020,"L"),(3.26,5.98,.840,.011,"R")]:
        if role=="militia":
            z_tip+=.043
        if role=="rondashier":
            z_tip-=.048
        if role=="pikeman":
            z_tip-=.118
            extra+=.022
        if role=="spearman":
            z_tip+=.018
        layers=[(z_tip,.193+extra,.159,.011,0),(z_tip+.070,.202,.157,.006,0),
                (.970,.195,.143,.001,0),(1.067,.171,.116,-.003,0)]
        skirt=loft("Split wrap coat wool tail "+side,layers,m["body"],a0=a,a1=b,cap=False,wave=.022)
        hem=tube("Diagonal wool hem "+side,ringpoints(.193+extra,.159,z_tip,(0,.011),a,b),.0047,m["trim"])
        for obj in (skirt,hem):
            hip,thigh={},{}
            for v in obj.data.vertices:
                w=min(.76,max(0.,(1.032-v.co.z)/(1.032-z_tip)*.76))
                hip[v.index]=1-w
                thigh[v.index]=w
            rigs={"pelvis":hip,"thigh."+side:thigh}
            r.add_weighted_mesh(obj,rigs)
        s=skirt.modifiers.new("Stitched hem thickness","SOLIDIFY")
        s.thickness=.010
        if role=="pikeman":
            for angle in [a+.12,a+.46,a+.80,a+1.14,a+1.48,a+1.82,a+2.16,a+2.50]:
                if angle>b-.03:
                    continue
                # Sandwiched panel hems follow the same anatomical weight as
                # the long overcoat, with hand-braided exterior piping.
                pts=[]
                for zz,rx,ry,cy,cx in layers:
                    rx+=.006
                    ry+=.006
                    zz=max(zz,z_tip+.014)
                    pts.append((rx*sin(angle),cy-ry*cos(angle),zz))
                seam=tube("Stitched long coat vertical seam "+side,pts,.0040,m["trim"],5)
                vv=seam.data.vertices
                ww={v.index:min(.76,max(0.,(1.032-v.co.z)/(1.032-z_tip)*.76)) for v in vv}
                r.add_weighted_mesh(seam,{"pelvis":{i:1-w for i,w in ww.items()},"thigh."+side:ww})
        if role=="rondashier":
            # The fauld is visibly heavier than the swordman's draped cloth.
            # Three nested plate edges work under the belt like real overlaps.
            for j in range(3):
                zz=.925+j*.041
                aa=a+(j%2)*.035
                bb=b-(j%2)*.041
                folds=loft("Round shield bearer's articulated hip lame",[
                      (zz,.198-j*.003,.146-j*.007,.010,0),
                      (zz+.035,.191-j*.004,.140-j*.006,.009,0)],m["iron"],
                     a0=aa,a1=bb,cap=False,count=26,wave=.012)
                thick=folds.modifiers.new("Half-round forged overlap","SOLIDIFY")
                thick.thickness=.008
                P(folds)
                P(tube("Ronda fauld pinned raised rim",ringpoints(.198-j*.003,.146-j*.007,zz,
                         (0,.010),aa,bb),.004,m["edge"],6))

    # The independent rear facing is fully outside the *pelvis* envelope.
    # Letting two thigh-weighted vents meet along the seat exposed jagged
    # patches of breeches when either leg rotated. Here a rear facing hangs
    # from the belt (and covers both vents), while the shorter lateral vents
    # still follow their individual thighs. Retain visibly separate legs.
    if role!="rondashier":
        hem_z={"pikeman":.695,"swordsman":.811,"spearman":.814,"militia":.825}[role]
        shell_depth=.180 if role!="pikeman" else .186
        rows=[(hem_z,.210,shell_depth,.026,0),
              (hem_z+.067,.224,shell_depth+.005,.025,0),
              (.929,.222,.183,.021,0),(1.001,.199,.172,.014,0),
              (1.065,.177,.126,.000,0)]
        rr=loft("Continuous rear waist facing under belt",
                rows,m["body"],count=34,a0=1.63,a1=4.55,cap=False,wave=.012)
        solid=rr.modifiers.new("Folded rear cloak edge","SOLIDIFY")
        solid.thickness=.010
        P(rr)
        P(tube("Rear skirt welt",ringpoints(.210,shell_depth,hem_z,
                                          (0,.026),1.63,4.55),.004,m["trim"],6))
        if role=="pikeman":
            for a in (1.8,2.19,2.58,2.97,3.4,3.83,4.27,4.47):
                pts=[((rx+.004)*sin(a),cy-(ry+.006)*cos(a),z+.010)
                     for z,rx,ry,cy,cx in rows]
                P(tube("Rear coat worked linen stitch",pts,.0033,m["trim"],6))
        elif role=="militia":
            P(ribbon("Canvas wrap patch tail",[(.116,.147,.852),
                  (.107,.178,.903),(.102,.179,.940)],.055,m["canvas"],facing=(0,1,0)))
    else:
        # Unbroken leather fauld backing, with separate iron lames and
        # visible edges; red cloth is not used as a cover over the metal.
        back=loft("Riveted leather across the seat of the fauld",[
            (.817,.208,.162,.028,0),(.892,.223,.173,.023,0),(.952,.210,.174,.023,0),
            (1.024,.199,.151,.012,0),(1.065,.173,.118,.0,0)],m["dark"],
            a0=1.73,a1=4.55,cap=False,count=34,wave=.013)
        th=back.modifiers.new("Leather folded edges","SOLIDIFY")
        th.thickness=.010
        P(back)
        for j in range(3):
            zz=.866+.041*j
            ashape=ringpoints(.218-j*.005,.172-j*.004,zz,(0,.023),1.79,4.50)
            P(tube("Back half of forged fauld at waist",ashape,.0105,m["iron"],7))
            P(tube("Back fauld rolled edge",[(x,y+.004,z-.006) for x,y,z in ashape],
                   .0036,m["edge"],6))
    # In the field good supply means good layers, not magically expensive armor.
    if role in ("swordsman","rondashier","pikeman"):
        M(loft("Mail collar underlayer",[(1.431,.144,.111,0,0),(1.476,.114,.085,0,0),
                                       (1.528,.081,.072,0,0),(1.549,.074,.066,0,0)],m["mail"]))
        M(mail_panel("Riveted chain links at throat",1.414,1.532,.119,.092,m["mail"],True,-1))
        M(mail_panel("Riveted chain shoulder liner",1.388,1.502,.154,.088,m["mail"],False,1))
        if role=="swordsman":
            shape=[(-.176,1.418),(-.089,1.471),(.085,1.463),(.174,1.415),
                   (.163,1.322),(.122,1.26),(.026,1.198),(-.077,1.221),(-.152,1.281)]
            armor,pts=plate_panel("Pinned bevelled chest placket",shape,m["iron"],-.133,curve=.077)
            M(armor)
            M(tube("Visible polished plate rim",pts+pts[:1],.0054,m["edge"]))
            for i in range(3):
                zz=1.219+i*.040
                M(tube("Sliding lower iron lame",
                    [(-.145,-.099,zz+.036),(-.085,-.133,zz+.014),(-.012,-.144,zz),
                     (.070,-.135,zz+.016),(.144,-.102,zz+.046)],.012,m["steel"]))
        else:
            for yy in (-.132,.133):
                for zz in [1.214,1.277,1.339,1.399]:
                    for j in range(4):
                        xx=-.141+j*.084+(.016 if zz in (1.277,1.399) else 0)
                        zz0=zz-.016*cos(17*xx)
                        poly=[(xx-.034,zz0+.022),(xx+.035,zz0+.021),(xx+.032,zz0-.013),
                              (xx+.004,zz0-.027),(xx-.030,zz0-.014)]
                        if yy<0:
                            p,_=plate_panel("Staggered brigandine splint",poly,m["iron"],yy,curve=.033)
                            M(p)
                        else:
                            M(ellipsoid("Brigandine backing rivet",(xx,yy-.031*(xx/.21)**2,zz0),(.007,.005,.007),m["brass"]))
                        if yy<0:
                            M(ellipsoid("Brigandine face rivet",(xx,yy+.025*(xx/.21)**2-.012,zz0+.013),(.006,.005,.006),
                                        m["brass"] if role=="rondashier" else m["edge"]))
            if role=="pikeman":
                for xx in (-.096,.096):
                    M(tube("Pikeman steel lacing reinforcement",[(xx,-.126,1.211),(xx*1.14,-.137,1.314),
                                                                 (xx*1.31,-.128,1.437)],.008,m["tan"]))
    else:
        # Quilt raised stitches follow the curve in broad unequal channels.
        for i in range(-4,5):
            xx=i*.034
            for d in (-1,1):
                M(tube("Padded doublet quilt seam",[(xx*.87,d*(.114-.33*xx*xx),1.075),
                  (xx,d*(.126-.33*xx*xx),1.214),(xx*1.12-.005,d*(.135-.37*xx*xx),1.342),
                  (xx*1.04+.012,d*(.124-.29*xx*xx),1.450)],.0039,m["charcoal"]))
        for sign in (-1,1):
            M(tube("Canvas shirt edge",
                [(sign*.027,-.071,1.529),(sign*.061,-.094,1.481),
                 (sign*.051,-.115,1.390),(sign*.038,-.121,1.324)],.006,m["canvas"]))
    if role=="swordsman":
        # Staggered rows of worked ringlets visible under armholes and waist,
        # so the flat front plate does not look painted onto a linen shirt.
        for side in (-1,1):
            M(mail_panel("Open chainmail below cuirass",1.104,1.230,.240,.114,m["mail"],False,side))
        for sign in (-1,1):
            M(tube("Mail collar cloth selvedge",[(sign*.030,-.087,1.527),
               (sign*.060,-.114,1.479),(sign*.122,-.108,1.432)],.0045,m["trim"],5))
    if role=="pikeman":
        # War-house issue back panels and stiffened shoulder underlayers,
        # clearly distinct from the levy spear's cloth-only silhouette.
        M(loft("High split neck guard of darkened mail",[(1.466,.119,.094,.005,0),
            (1.496,.108,.087,.004,0),(1.545,.076,.071,.000,0)],
            m["mail"],a0=.31*pi,a1=1.69*pi,cap=False))
        for k in range(4):
            zz=1.210+.062*k
            for j,x in enumerate((-.110,-.035,.041,.114)):
                from infantry_body import section
                cha=section("Narrow rear pikeman splints",(x,.112-.20*x*x,zz),
                            (x,.121-.19*x*x,zz+.041),
                            [(0,.030,.006),(.27,.033,.010),(.84,.031,.009),
                             (1,.027,.004)],m["iron"],12,ripple=.015)
                M(cha)
                M(ellipsoid("Peened construction rivet",(x,.130-.19*x*x,zz+.025),
                            (.005,.005,.005),m["brass"],12,8))
        for side,sgn in (("R",-1),("L",1)):
            bind(r,"upper_arm."+side,ellipsoid("Pike-lane articulated shoulder plate",
                (sgn*.229,.006,1.432),(.060,.092,.057),m["steel"]))
    if role=="spearman":
        # A soft wrapped coif at the neck; no metal plates, unlike the pike
        # regiment. Structure is visible from either side in greyscale.
        M(loft("Folded workman's canvas coif mantle",[(1.370,.154,.114,.016,0),
             (1.413,.173,.123,.010,0),(1.469,.145,.097,.008,0),
             (1.515,.078,.073,.005,0)],m["canvas"],a0=.34*pi,a1=1.73*pi,
             cap=False,wave=.037))
        M(tube("Coif hem running stitch",ringpoints(.157,.116,1.374,(0,.016),
                         .34*pi,1.73*pi),.0036,m["trim"],5))
    if role=="militia":
        rear=[(-.167,.091,1.444),(-.100,.124,1.350),(-.092,.131,1.276),
              (-.171,.095,1.291),(-.188,.081,1.370)]
        patch=mesh("Rough woven shoulder panel, recycled canvas",rear,
                   [(0,1,4),(1,2,3,4)],m["canvas"],False)
        so=patch.modifiers.new("Double canvas seam","SOLIDIFY")
        so.thickness=.006
        M(patch)
        M(tube("Hand repairs on wear panel",rear+rear[:1],.0026,m["dark"],5))
        top=[(.012,-.106,1.436),(.035,-.130,1.401),(.070,-.137,1.357),
             (.087,-.137,1.301),(.110,-.118,1.243)]
        M(ribbon("Repaired diagonal front welt",top,.031,m["tan"]))
        for j in range(5):
            x,y,z=top[j]
            M(tube("Loose bootmaker cross stitch",[(x-.015,y-.008,z-.009),
                  (x+.016,y-.008,z+.006)],.0036,m["canvas"],6))
    # Faction mark: diagonal fastening with visible edging. Holds a shoulder
    # overlap in front and back rather than floating through the breastplate.
    front=[(-.123,-.066,1.496),(-.108,-.120,1.437),(-.068,-.151,1.340),
           (.016,-.143,1.246),(.101,-.119,1.141),(.144,-.088,1.066)]
    back=[(-.123,.067,1.496),(-.116,.092,1.439),(-.078,.115,1.331),
          (.005,.131,1.246),(.067,.118,1.181),(.144,.085,1.066)]
    for side,pts in [(-1,front),(1,back)]:
        M(ribbon("Waxed diagonal carrying strap",pts,.034,m["dark"],(0,side,0)))
        M(tube("Strap braid",[(x-.013,y+.004*side,z-.010) for x,y,z in pts],
               .0027,m["tan"]))
    P(tube("Wrapped wide belt",ringpoints(.172,.116,1.060),.014,m["dark"]))
    P(tube("Belt stitched edge",ringpoints(.176,.120,1.067),.0031,m["tan"]))
    P(tube("Rectangular brass clasp",[(.030,-.133,1.072),(.060,-.133,1.072),
         (.060,-.133,1.049),(.030,-.133,1.049),(.030,-.133,1.072)],.0045,m["brass"]))
    P(tube("Buckle tongue",[(.030,-.135,1.059),(.055,-.135,1.059)],.0028,m["brass"]))
    P(ellipsoid("Side belt pouch",(.167,.037,.957),(.058,.049,.072),m["tan"]))
    P(ellipsoid("Pouch flap",(.179,.060,.999),(.046,.033,.028),m["dark"]))
    if role=="swordsman":
        # Short wool right shoulder sash tucked behind the plate, visible
        # from profile as well as front/back; also a faction silhouette cue.
        shoulder=[(-.163,.085,1.464),(-.228,.052,1.422),(-.273,.063,1.398),
                  (-.267,.074,1.353),(-.228,.093,1.306),(-.179,.102,1.261),
                  (-.166,.099,1.341),(-.165,.092,1.407)]
        mantle=mesh("Folded coloured shoulder cloth beneath strap",shoulder,
                    [(0,1,7),(1,2,7),(2,3,7),(3,4,6,7),(4,5,6)],m["body"])
        so=mantle.modifiers.new("Heavy wool selvage","SOLIDIFY")
        so.thickness=.014
        M(mantle)
        M(tube("Hand-bound fold at shoulder sash",shoulder[2:6],.0045,m["trim"]))
    if role in ("rondashier","swordsman"):
        for j,s in enumerate([-1,1]):
            bind(r,"upper_arm."+("R" if s<0 else "L"),
                 ellipsoid("Upper-arm reinforced leather shell",(s*.212,-.009,1.415),
                           (.069,.080,.090),m["dark"]))
            # On the arm bone, not visible behind in a disconnected location.
            for t in range(2):
                bind(r,"upper_arm."+("R" if s<0 else "L"),
                     ellipsoid("Shoulder splint", (s*(.226+.014*t),-.022,1.402-.041*t),
                               (.059,.079,.041),m["iron"]))
    if role=="militia":
        M(ellipsoid("License-tag canvas reinforcement",(.103,-.119,1.272),
           (.025,.006,.040),m["canvas"]))
        M(tube("Coat hand repairs",[(.083,-.121,1.241),(.087,-.128,1.298),(.123,-.121,1.303)],
               .003,m["charcoal"]))



def details(r,m,role):
    """Move with the wearer: cuffs/greaves rigid, ties overlap live joints."""
    H=lambda obj:bind(r,"head",obj)
    if role in ("swordsman","rondashier","militia"):
        beard=m["barbe"] if role in ("rondashier","militia") else m["stubble"]
        if role in ("rondashier","militia"):
            H(loft("Beard and triangular tail",[
              (1.493 if role=="rondashier" else 1.519,.015,.015,-.043,.004),
              (1.528,.038,.032,-.048,.004),(1.552,.059,.045,-.053,0),
              (1.578,.073,.032,-.052,0)],beard,wave=.065))
        for s in (-1,1):
            H(tube("Bent moustache",[(s*.005,-.087,1.591),(s*.022,-.097,1.587),
              (s*.046,-.088,1.580),(s*.058,-.075,1.577)],.0058,beard))
        if role=="swordsman":
            H(tube("Short jaw stubble join",[(.050,-.072,1.567),(.024,-.083,1.546),
                 (-.018,-.066,1.539),(-.044,-.061,1.558)],.006,beard))
    for t,d in [("R",-1),("L",1)]:
        shin="shin."+t
        arm="forearm."+t
        foot="foot."+t
        # Small copper-iron closures fix the matte boots to the foot. At
        # least one visible overlap reveals a hinged ankle to the camera.
        bind(r,foot,tube("Sewn vamp seam",
             [(d*.194,-.088,.080),(d*.178,-.138,.070),(d*.145,-.164,.072),
              (d*.112,-.152,.071),(d*.089,-.101,.081)],.0031,m["tan"]))
        if role in ("swordsman","pikeman","rondashier"):
            bind(r,shin,tube("Wool puttee top",ringpoints(.066,.056,.309,(d*.134,-.020)),.010,m["dark"]))
            shape=[(d*.139-.058,.427),(d*.139+.056,.419),(d*.139+.043,.339),
                   (d*.139+.027,.230),(d*.139-.028,.229),(d*.139-.048,.339)]
            # Generic panel helper curvature is centred at torso, so use an
            # explicit ankle-local plate with midline ridge.
            verts=[(x,-.129-.071*(z-.32)+.033*((x-d*.139)/.061)**2,z) for x,z in shape]
            vv=verts+[(d*.139,-.144,.329)]
            ob=mesh("Forged half-greave "+t,vv,[(6,i,(i+1)%6) for i in range(6)],m["iron"])
            so=ob.modifiers.new("Rolled steel thickness","SOLIDIFY")
            so.thickness=.007
            bind(r,shin,ob)
            bind(r,shin,tube("Scuffed visible greave lip",verts+verts[:1],.0043,m["edge"]))
            for zz in (.253,.391):
                bind(r,shin,ellipsoid("Greave leather-anchor rivet",(d*.176,-.125-.065*(zz-.32),zz),
                      (.006,.005,.006),m["brass"]))
        else:
            for zz in (.223,.250,.278):
                bind(r,shin,tube("Wrapped ankle cloth loops",
                     ringpoints(.062,.054,zz,(d*.139,-.006)),.0055,m["charcoal"]))
        # Bracer traces the forearm's axis with open cuff (not a hand stump).
        wrist=r.wrist(t,rest=True)
        origin=wrist+Vector((d*.002,.061,-.004))
        tip=wrist+Vector((d*.013,.138,-.010))
        if role!="militia":
            from infantry_body import section
            bind(r,arm,section("Independent compound forearm bracer "+t,origin,tip,
                              [(0,.034,.033),(.22,.041,.042),(.86,.047,.047),
                               (1,.046,.039)],m["iron"] if role=="rondashier" else m["dark"],
                              18,ripple=.035))
            bind(r,arm,section("Bracer rolled upper cuff "+t,origin,tip,
                              [(.84,.046,.041),(.92,.050,.049),(1.04,.052,.047)],
                              m["tan"],18))
        else:
            from infantry_body import section
            bind(r,arm,section("Rough-linen turned cuffs "+t,origin,tip,
                              [(0,.034,.034),(.28,.043,.045),(.44,.044,.043)],
                              m["canvas"],18))


def migrate_grip(r, objects, side):
    """Bind locally authored frame: weapon +Z, across-hand X, grip at origin."""
    if hasattr(r,"attach_prop"):
        for obj in objects:
            r.attach_prop(obj,side,grip_local=True)
        return
    if hasattr(r,"prop_rest"):
        mat=r.prop_rest(side)
    else:
        bone=r.armature.data.bones["prop."+side]
        mat=r.armature.matrix_world @ bone.matrix_local
    for obj in objects:
        obj.data.transform(mat)
        bind(r,"prop."+side,obj)


def shaft(name,length,radius,m):
    return loft(name,[(-.27,radius*.93,radius*.93,0,0),(.05,radius,radius,0,0),
                     (length,radius*.81,radius*.81,0,0)],m,count=12)


def blade(name,z0,z1,width,mat,edge,sweep=0):
    v=[]
    for t,w in [(0,.91),(.08,1),(.55,.94),(.86,.66),(.986,.23),(1,.06)]:
        x=sweep*t*t
        z=z0+(z1-z0)*t
        v.extend([(x-w*width*.5,0,z),(x,-.006*w,z),(x+w*width*.5,0,z),
                  (x,.006*w,z)])
    F=[(4*i+a,4*i+(a+1)%4,4*i+4+(a+1)%4,4*i+4+a) for i in range(5) for a in range(4)]
    b=mesh(name,v,F,mat,False)
    b.data.materials.append(edge)
    for p in b.data.polygons:
        p.material_index=int(p.index%4 in (0,3))
    return b


def shield_objs(m):
    # Round shield face locally −Y. Raw hide couch-bead rim and tapered boss.
    r=.267
    poly=[(r*sin(i*tau/48),r*cos(i*tau/48)) for i in range(48)]
    # curved shell reveals thickness from side, return grip visible from back
    v=[(0,-.070,0)]
    v.extend((x,-.067*npow((x*x+z*z)/(r*r))-.015,z) for x,z in poly)
    v.extend((x,.009,z) for x,z in poly)
    faces=[(0,1+i,1+(i+1)%48) for i in range(48)]
    faces.extend((1+i,49+i,49+(i+1)%48,1+(i+1)%48) for i in range(48))
    faces.append(tuple(range(49,97)))
    o=mesh("Oil-finished round wooden shield, iron rim",v,faces,m["oak"])
    o.data.materials.append(m["oak"])
    o.data.polygons[-1].material_index=1
    p=[(x,-.018,z) for x,z in poly]+[(poly[0][0],-.018,poly[0][1])]
    out=[o,tube("Rawhide round shield binding",p,.010,m["tan"]),
          tube("Iron rim contrast",[(x*.934,-.030,z*.934) for x,_,z in p],.005,m["iron"]),
          ellipsoid("Shallow hand-hammered shield boss",(0,-.098,0),(.078,.043,.075),m["steel"])]
    for xx in (-.130,-.058,.050,.129):
        rr=(r*r-xx*xx)**.5-.024
        points=[(xx,-.015-.067*npow((xx*xx+z*z)/(r*r))-.003,z)
                for z in [-rr,-rr*.63,-rr*.31,0,rr*.35,rr*.69,rr]]
        out.append(tube("Shield stave seam",points,.0028,m["dark"],5))
    # Quartered cloth/paint not an invented canon coat of arms.
    # Fabric over part of the shield is a diegetic faction accent: a wide
    # dyed textile band riveted under the rim, not metal marked as team cloth.
    vv=[]
    for rad in (.103,.182):
        for i in range(24):
            a=tau*i/24
            vv.append((rad*sin(a),-.022-.067*npow((rad/.267)**2),rad*cos(a)))
    vv=[(x-.018*z,y,z) for x,y,z in vv]
    patch=mesh("Dyed linen appliqué inset on shield",vv,
               [(i,(i+1)%24,24+(i+1)%24,24+i) for i in range(24)],m["body"])
    out.append(patch)
    for rad in (.103,.182):
        points=[(rad*sin(t),-.025-.067*npow((rad/.267)**2),rad*cos(t))
                for t in [tau*i/31 for i in range(32)]]
        out.append(tube("Stitched linen shield applique border",points,.0037,m["trim"],5))
    for i in range(12):
        t=i*tau/12
        out.append(ellipsoid("Evenly-riveted shield rim",(.223*sin(t),-.041,.223*cos(t)),(.006,.007,.006),m["brass"]))
    for x in [-.090,.073]:
        lim=(r*r-x*x)**.5-.018
        out.append(tube("Shield rear strap crossbar",[(x,.014,-lim),(x,.026,0),(x,.014,lim)],
                        .010,m["dark"]))
    out.append(tube("True shield hand grip",[(-.072,.025,0),(-.045,.063,0),
         (0,.069,0),(.048,.065,0),(.078,.025,0)],.012,m["tan"]))
    return out


def npow(x):
    return max(0,1-x)**.6


def weapons(r,m,role):
    if role in ("spearman","pikeman"):
        is_p=role=="pikeman"
        ln=1.25 if is_p else .937
        ob=[shaft("Tapered Union lance staff",ln,.013,m["ash"]),
            loft("Iron shoe",[(-.276,.010,.010,0,0),(-.258,.015,.015,0,0),
                               (-.223,.015,.015,0,0)],m["steel"],count=12),
            loft("Socket, forged shoulder",[(ln-.055,.015,.015,0,0),(ln,.016,.016,0,0),
                 (ln+.065,.008,.008,0,0)],m["steel"],count=16)]
        ob.append(blade("Point with folded centre ridge",ln+.009,ln+(.25 if is_p else .19),
                        .062 if is_p else .082,m["steel"],m["edge"]))
        for off in [0,.13,.45 if is_p else .31]:
            ob.append(loft("Leather binding separate from glove",[(-.052+off,.016,.016,0,0),
              (.063+off,.016,.016,0,0)],m["dark"],count=12))
        migrate_grip(r,ob,"R")
        if is_p:
            prior=r.pose_hook
            def pole_safety(rig,action,col,variant):
                if prior:
                    prior(rig,action,col,variant)
                if action=="climb":
                    # Strapped lower along the back before taking the ladder;
                    # both real hands stay available for the rungs.
                    rig.set_prop("R",(-.15,.21,1.055),
                         Vector((0,0,1)).rotation_difference(Vector((-.58,.20,.79)).normalized()))
                elif action=="attack" and col in (3,4):
                    # Recover diagonally before returning upright. Keep
                    # weapon length and hand positions on shaft, not cropped.
                    move=rig.prop_delta("R")
                    base=move@rig.neutral_grip("R")
                    axis=move.to_3x3()@Vector((0,0,1))
                    axis=axis.lerp(Vector((.81,-.25,.49)),.68)
                    q=Vector((0,0,1)).rotation_difference(axis.normalized())
                    base=rig.grip("R",base,q)
                    rig.grip("L",base+q@Vector((0,0,rig.off_grip)),q,prop=False)
            r.pose_hook=pole_safety
        return
    if role=="militia":
        ob=[shaft("Hand-worn reserve cudgel shaft",.474,.018,m["ash"]),
            loft("Re-used iron ferrule",[(.321,.023,.023,0,0),(.407,.053,.044,0,0),
                (.474,.050,.044,0,0),(.527,.035,.031,0,0)],m["iron"],count=9)]
        for a in range(0,9,2):
            t=tau*a/9
            ob.append(tube("Rounded iron cudgel reinforcement",
               [(.040*sin(t),.038*cos(t),.409),(.059*sin(t),.046*cos(t),.455),
                (.032*sin(t),.031*cos(t),.510)],.008,m["steel"]))
        migrate_grip(r,ob,"R")
        prior=r.pose_hook
        def club_release(rig,action,col,variant):
            if prior:
                prior(rig,action,col,variant)
            if action=="attack" and variant==1:
                q=(1.,.87,.70,.47,.18,0.)[col]
                prop=rig.prop_delta("R")
                center=prop@rig.neutral_grip("R")
                axis=(prop.to_3x3()@Vector((0,0,1))).lerp(Vector((-.53,-.69,-.43)),q*.94)
                center.x-=.058*q
                rig.grip("R",center,Vector((0,0,1)).rotation_difference(axis.normalized()))
        r.pose_hook=club_release
        return
    ob=[loft("Separate wrapped sword hilt",[(-.113,.020,.016,0,0),(-.08,.017,.015,0,0),
          (.062,.017,.015,0,0),(.087,.019,.016,0,0)],m["dark"],count=12),
        ellipsoid("Flattened brass pommel",(0,0,-.108),(.031,.021,.027),m["brass"]),
        tube("Downturned iron quillons",[(-.109,0,.069),(-.081,0,.09),(0,0,.094),
                                         (.067,0,.109),(.099,0,.093)],.012,m["steel"]),
        blade("Tapered trade-house military blade",.086,.775 if role=="swordsman" else .702,
              .063,m["steel"],m["edge"],.036 if role=="swordsman" else .010)]
    for zz in [-.077,-.049,-.022,.004,.028,.055]:
        ob.append(tube("Hilt winding seam",ringpoints(.018,.016,zz,n=12),.0018,m["tan"],5))
    migrate_grip(r,ob,"R")
    if role=="rondashier":
        shield=shield_objs(m)
        # Palm-clamp origin is at the handle centre, not behind the metal boss.
        for o in shield:
            o.data.transform(Matrix.Translation((0,-.069,0)))
        migrate_grip(r,shield,"L")
    scabbard=[(.173,.032,.990),(.180,.081,.844),(.199,.151,.646),(.221,.244,.323)]
    bind(r,"pelvis",tube("Suspended sword scabbard",scabbard,.034,m["dark"],12))
    bind(r,"pelvis",tube("Scabbard mouth",[(.176,.045,.980),(.178,.057,.959)],.028,m["brass"],12))
    bind(r,"pelvis",tube("Scabbard toe",[(.217,.231,.366),(.221,.244,.323)],.031,m["brass"],12))
    steel=next(o for o in ob if o.name.startswith("Tapered trade-house military blade"))
    prior=r.pose_hook
    def adjust(rig,action,col,variant):
        # Park the sword at the real mouth of the sheath when climbing.
        # The housed blade is hidden; the hilt remains a recognizable,
        # physically separate object. No dangling blade by the ladder.
        if prior:
            prior(rig,action,col,variant)
        sheathed=action=="climb"
        if role=="rondashier" and not sheathed:
            # Keep the guard face partially visible in the standard profile
            # camera without breaking the wrist/socket. The earlier +13°
            # neutral put the shield almost exactly edge-on to that camera.
            center=rig.prop_delta("L")@rig.neutral_grip("L")
            yaw=-27 if action in ("idle","walk") else -21 if action in ("ready","attack") else -25
            quat=Quaternion((0,0,1),math.radians(yaw))
            rig.grip("L",center,quat)
        if action=="attack" and variant==1:
            # Alternate cut remains chiefly toward its target. The blade
            # comes down outboard of the shin, not through its silhouette.
            k=(1.,.87,.71,.48,.20,0.)[col]
            move=rig.prop_delta("R")
            grip=move@rig.neutral_grip("R")
            axis=move.to_3x3()@Vector((0,0,1))
            aim=axis.lerp(Vector((-.46,-.76,-.48)),k*.90).normalized()
            q=Vector((0,0,1)).rotation_difference(aim)
            grip.x-=.086*k
            rig.grip("R",grip,q)
        steel.hide_render=sheathed
        steel.hide_viewport=sheathed
        if sheathed:
            q=rig.delta("pelvis")
            loc=q@Vector(scabbard[0])
            heading=(q@Vector(scabbard[-1])-loc).normalized()
            rotation=Vector((0,0,1)).rotation_difference(heading)
            rig.set_prop("R",loc-rotation@Vector((0,0,.095)),rotation)
    r.pose_hook=adjust


def build(rig,role,gear=True):
    """Add complete role-dependent overlay meshes to an existing Rig."""
    if role not in ("swordsman","spearman","pikeman","rondashier","militia"):
        raise ValueError("Unknown Sarven infantry role: " + role)
    m=materials()
    body(rig,m,role)
    helmet(rig,m,role)
    details(rig,m,role)
    if gear:
        weapons(rig,m,role)
    return m
