"""Two-segment anatomical solids, garments and physical chain links."""
from math import cos, sin, pi, tau
import bpy
from mathutils import Vector as V
from infantry_rig import REST, SIDES, SIGNS

def mesh(name, vertices, faces, mat=None, smooth=True):
    data=bpy.data.meshes.new(name)
    data.from_pydata(vertices,[],faces)
    data.update()
    ob=bpy.data.objects.new(name,data)
    bpy.context.collection.objects.link(ob)
    if mat:
        data.materials.append(mat)
    if smooth:
        for p in data.polygons:
            p.use_smooth=True
    return ob

def shell(name, rows, mat, sides=32, ripple=0., flat=0.):
    """Elliptic cross-sections (z,rx,ry,cx,cy), ascending or descending Z."""
    vertices=[]
    for k,(z,rx,ry,cx,cy) in enumerate(rows):
        for j in range(sides):
            a=j*tau/sides
            r=(1.+ripple*(.62*cos(5*a+k*.68)+.38*cos(9*a-k*.41)))
            xx=cos(a)
            yy=sin(a)
            # broad but not flat-sided chest or boot toe.
            if flat:
                xx=(1-flat)*xx+flat*(abs(xx)**.66)*(1 if xx>=0 else -1)
                yy=(1-flat)*yy+flat*(abs(yy)**.72)*(1 if yy>=0 else -1)
            vertices.append((cx+xx*rx*r, cy+yy*ry*r, z))
    return _loft(name, vertices,len(rows),sides,mat,rows[-1][0]<rows[0][0])

def _loft(name, vertices, n, sides, mat, flip=False):
    faces=[tuple(range(sides-1,-1,-1))]
    for k in range(n-1):
        for i in range(sides):
            j=(i+1)%sides
            faces.append((k*sides+i,k*sides+j,(k+1)*sides+j,(k+1)*sides+i))
    faces.append(tuple(range((n-1)*sides,n*sides)))
    if flip:
        faces=[f[::-1] for f in faces]
    return mesh(name,vertices,faces,mat)

def section(name, start, end, profile, mat, sides=20, ripple=.02):
    a,b=V(start),V(end)
    n=(b-a).normalized()
    x=n.cross(V((0,1,0)))
    if x.length<.15:
        x=n.cross(V((0,0,1)))
    x.normalize()
    y=n.cross(x)
    v=[]
    for k,(t,rx,ry) in enumerate(profile):
        base=a.lerp(b,t)
        for i in range(sides):
            angle=i*tau/sides
            r=1.+ripple*(.59*cos(angle*4+k*.56)+.41*cos(angle*7+k*.33))
            v.append(base+r*(rx*cos(angle)*x+ry*sin(angle)*y))
    return _loft(name,v,len(profile),sides,mat)

def ellipsoid(name, center, scale, mat):
    c=V(center)
    rings=[]
    for j in range(13):
        a=-pi/2+pi*j/12
        rings.append((c.z+scale[2]*sin(a),max(.0001,scale[0]*cos(a)),
                      max(.0001,scale[1]*cos(a)),c.x,c.y))
    return shell(name,rings,mat,24)

def strap(name, controls, width, depth, mat, direction=(0,1,0)):
    """Leather ribbon follows a smooth contour, rather than piercing the kit."""
    d=V(direction).normalized()*depth/2
    p=[V(q) for q in controls]
    verts=[]
    for i,q in enumerate(p):
        tan=p[min(i+1,len(p)-1)]-p[max(i-1,0)]
        lat=tan.cross(d).normalized()*width/2
        verts.extend([q-lat-d,q+lat-d,q+lat+d,q-lat+d])
    return _loft(name,verts,len(p),4,mat)

def linked_mail(name, rows, mat, pitch=.028, radius=.012, arc=tau):
    """Narrow veil of actual interleaved riveted links; concavity readable at close zoom."""
    vert=[]; faces=[]
    for k,(z,rx,ry,cx,cy) in enumerate(rows):
        n=max(6,round(max(rx,ry)*arc/pitch))
        for j in range(n):
            a=-pi*.5+arc*((j+.46*(k%2))/n-.5)
            center=V((cx+rx*cos(a),cy+ry*sin(a),z))
            tangent=V((-sin(a),cos(a),0))
            across=V((cos(a),sin(a),0))
            b=V((0,0,.87))+across*(.42 if (k+j)%2 else -.42)
            b.normalize()
            normal=tangent.cross(b).normalized()
            ii=len(vert)
            for g in range(8):
                phi=g*tau/8
                spokes=tangent*cos(phi)+b*sin(phi)
                for h in range(4):
                    theta=h*tau/4
                    vert.append(center+spokes*(radius+.0028*cos(theta))+normal*.0028*sin(theta))
            for g in range(8):
                for h in range(4):
                    j0=ii+g*4+h
                    j1=ii+g*4+(h+1)%4
                    j2=ii+((g+1)%8)*4+(h+1)%4
                    j3=ii+((g+1)%8)*4+h
                    faces.append((j0,j1,j2,j3))
    return mesh(name,vert,faces,mat)

def make_body(rig,m,omit=()):
    omit=set(omit)
    made=[]
    def put(tag, bone, obj):
        if tag in omit or tag.split('.')[0] in omit or bone in omit:
            bpy.data.objects.remove(obj,do_unlink=True)
        else:
            rig.attach(obj,bone,tag)
            made.append(obj)
    def skip(tag,bone):
        return tag not in omit and tag.split('.')[0] not in omit and bone not in omit
    if skip('hips','pelvis'):
        # Pelvis overlaps the upper thighs by ~.071 m: individual legs emerge
        # below the hips, not from the crop line of a painted chest.
        put('hips','pelvis',shell('Braced hip and breeches seat',[
            (.810,.121,.085,0,.016),(.852,.190,.122,0,.016),(.896,.201,.137,0,.024),
            (.954,.199,.140,0,.010),(.998,.174,.129,0,.008),(1.092,.152,.104,0,0)
        ],m['hose'],ripple=.054,flat=.13))
        put('hips','pelvis',shell('Overlapping tunic waist',[
            (.946,.192,.137,0,.018),(.995,.181,.131,0,.010),(1.060,.161,.120,0,.009),
            (1.110,.153,.114,0,.003)
        ],m['cloth'],ripple=.047))
        put('belt','pelvis',shell('Belting around waist',[
            (1.055,.161,.120,0,.008),(1.064,.163,.124,0,.008),(1.093,.161,.126,0,.009),
            (1.101,.156,.122,0,.008)
        ],m['rawhide'],ripple=.01))
        put('belt','pelvis',ellipsoid('Oval waist buckle',(0,-.12,1.081),(.041,.014,.023),m['brass']))
        put('belt','pelvis',ellipsoid('Buckle tongue',(.003,-.132,1.081),(.031,.008,.004),m['edge']))
    if skip('torso','spine'):
        put('torso','spine',shell('Shaped gambeson, ribcage and waist',[
            (1.038,.139,.104,0,.001),(1.109,.156,.118,0,.003),(1.170,.174,.123,0,-.002),
            (1.267,.200,.151,0,-.008),(1.364,.213,.136,0,.001),(1.447,.222,.107,0,.005),
            (1.484,.153,.083,0,.005),(1.507,.099,.074,0,.009)
        ],m['cloth'],ripple=.035,flat=.28))
        put('torso','spine',shell('Split stand collar',[
            (1.453,.098,.091,0,.003),(1.488,.089,.082,0,.004),(1.516,.078,.078,0,.002),
            (1.531,.073,.074,0,.003)
        ],m['trim'],ripple=.042))
    if skip('skirt','pelvis'):
        put('skirt','pelvis',shell('Upper overlapping skirt under belt',[
            (.953,.178,.126,0,.017),(.991,.174,.131,0,.014),(1.048,.162,.118,0,.008)
        ],m['cloth'],ripple=.068))
        # Tailored four-panel hem with real front/back/side vents. Top of
        # every panel tucks under the upper belt overlap, the lower segment
        # eases toward each moving thigh. No competing underskirts in one volume.
        for side in SIDES:
            d=SIGNS[side]
            for front in (True,False):
                pts=[]; faces=[]
                layers=[(1.012,.176,.146),(.952,.212,.163),(.869,.247,.181),(.798,.234,.176)]
                nn=10
                for j,(z,xr,yr) in enumerate(layers):
                    for k in range(nn+1):
                        t=k/nn
                        a=.085+t*1.41
                        x=d*xr*cos(a)
                        y=(-1 if front else 1)*yr*sin(a)
                        zc=z+(.034*(1-t) if j==3 else .0)
                        wave=.006*sin(k*1.58+j*.69)*(j/3)
                        pts.append((x+d*wave,y+(-1 if front else 1)*wave+.009,zc))
                for j in range(len(layers)-1):
                    for k in range(nn):
                        a=j*(nn+1)+k
                        f=(a,a+1,a+nn+2,a+nn+1)
                        if (d<0)==front: f=f[::-1]
                        faces.append(f)
                obj=mesh('Vented coat '+side+(' front' if front else ' back'),pts,faces,m['cloth'])
                weights={'pelvis':{},'thigh.'+side:{}}
                for vert in obj.data.vertices:
                    w=max(0,min(.55,(.97-vert.co.z)*2.9))
                    if w>.00001: weights['thigh.'+side][vert.index]=w
                    weights['pelvis'][vert.index]=1.-w
                rig.add_weighted_mesh(obj,weights)
                obj['body_part']='skirt'
                rig.base_geom['skirt'].append(obj)
                md=obj.modifiers.new('Wool hem thickness','SOLIDIFY')
                md.thickness=.008
                md.offset=-.6
                made.append(obj)
    if skip('head','head'):
        put('head','head',shell('Neck behind collar',[
            (1.453,.067,.067,0,.003),(1.510,.070,.070,0,.0),(1.566,.076,.074,0,-.006)
        ],m['skin']))
        put('head','head',shell('Face, orbital and cheek forms',[
            (1.523,.040,.048,0,-.037),(1.549,.060,.068,0,-.030),
            (1.579,.078,.079,0,-.014),(1.617,.084,.087,0,-.009),
            (1.654,.086,.086,0,-.006),(1.676,.083,.085,0,.001),
            (1.727,.075,.077,0,.010),(1.761,.042,.049,0,.015),(1.770,.010,.016,0,.015)
        ],m['skin'],flat=.32))
        put('head','head',shell('Nose bridge and alae',[
            (1.593,.016,.009,0,-.089),(1.612,.026,.022,0,-.098),
            (1.643,.018,.014,0,-.095),(1.664,.014,.008,0,-.086)
        ],m['skin'],sides=20,flat=.18))
        for d in (-1,1):
            put('head','head',ellipsoid('Ear',(d*.080,.000,1.628),(.014,.020,.028),m['skin']))
            put('head','head',ellipsoid('Eye line',(d*.036,-.087,1.645),(.026,.012,.007),m['mouth']))
            put('head','head',section('Brow ridge',(d*.013,-.092,1.659),(d*.063,-.079,1.663),
                 [(0,.002,.003),(.27,.007,.006),(.72,.007,.005),(1,.001,.002)],m['hair']))
        put('head','head',ellipsoid('Lip line',(0,-.087,1.574),(.031,.0075,.0048),m['mouth']))
        for d in (-1,1):
            put('head','head',ellipsoid('Lower orbital cheek',(d*.048,-.077,1.609),(.027,.014,.023),m['skin']))
            put('head','head',section('Short cut moustache',(d*.006,-.097,1.588),(d*.029,-.085,1.581),
                [(0,.003,.003),(.45,.007,.006),(1.0,.003,.002)],m['hair'],12))
        put('head','head',ellipsoid('Trimmed chin beard',(0,-.076,1.551),(.029,.010,.019),m['hair']))
        put('head','head',shell('Close cropped hair',[
            (1.684,.080,.073,0,.018),(1.723,.076,.076,0,.009),
            (1.757,.051,.056,0,.011),(1.772,.014,.018,0,.013)
        ],m['hair'],ripple=.051))
    for side in SIDES:
        s=SIGNS[side]
        thigh='thigh.'+side
        shin='shin.'+side
        joined=skip(thigh,thigh) and skip(shin,shin)
        if joined:
            trousers=shell('Continuous trousers with knee ease '+side,[
                (.134,.054,.059,s*.140,0),(.188,.059,.062,s*.139,-.007),
                (.257,.065,.062,s*.135,-.006),(.339,.082,.083,s*.129,.003),
                (.402,.092,.082,s*.129,-.014),(.476,.081,.073,s*.125,-.044),
                (.518,.080,.071,s*.124,-.056),(.552,.084,.074,s*.123,-.056),
                (.591,.089,.078,s*.118,-.049),(.638,.094,.085,s*.117,-.040),
                (.713,.104,.093,s*.116,-.024),(.809,.111,.099,s*.112,-.013),
                (.894,.108,.094,s*.110,-.001),(.984,.088,.086,s*.105,.010)
            ],m['hose'],sides=28,ripple=.064,flat=.11)
            weights={thigh:{},shin:{}}
            for vert in trousers.data.vertices:
                t=max(0.,min(1.,(vert.co.z-.458)/.170))
                if t>0: weights[thigh][vert.index]=t
                if t<1: weights[shin][vert.index]=1.-t
            rig.add_weighted_mesh(trousers,weights)
            trousers['body_part']='leg.'+side
            rig.base_geom['leg.'+side].append(trousers)
            made.append(trousers)
        for tag,profile,material in (
            ('thigh',[(-.13,.089,.091),(.05,.111,.102),(.27,.110,.102),(.60,.091,.085),
                      (.90,.077,.074),(1.06,.074,.070)],'hose'),
            ('shin',[(-.12,.077,.074),(.04,.083,.074),(.23,.090,.073),(.42,.084,.068),
                     (.76,.066,.060),(1.10,.056,.053)],'hose'),
            ('upper_arm',[(-.16,.064,.079),(.07,.076,.077),(.34,.071,.070),
                           (.66,.057,.061),(1.15,.050,.049)],'cloth'),
            ('forearm',[(-.15,.048,.049),(.05,.056,.052),(.31,.058,.050),(.62,.048,.043),
                        (.85,.038,.039),(1.11,.028,.033)],'cloth'),
        ):
            b=tag+'.'+side
            if skip(b,b) and not (joined and tag in ('thigh','shin')):
                put(b,b,section(b+' tailored',*REST[b][:2],profile,m[material],ripple=.086))
        b='foot.'+side
        if skip(b,b):
            # Heel stays behind ankle, long asymmetrical toe extends forward.
            put(b,b,shell('Stitched ankle boot '+side,[
                (.017,.080,.126,s*.145,-.069),(.036,.082,.129,s*.145,-.069),
                (.062,.080,.119,s*.144,-.068),(.091,.066,.098,s*.141,-.055),
                (.128,.061,.075,s*.140,-.026),(.181,.063,.066,s*.140,-.007),
                (.231,.064,.067,s*.138,-.004),(.265,.063,.065,s*.137,-.006)
            ],m['leather'],ripple=.043,flat=.44))
            put(b,b,shell('Full sole with toe and heel '+side,[
                (.0,.077,.127,s*.144,-.069),(.014,.080,.128,s*.144,-.069),
                (.023,.078,.124,s*.144,-.069)
            ],m['sole'],ripple=.012,flat=.44))
            put(b,b,shell('Integrated boot-top leather edge '+side,[
                (.236,.063,.066,s*.138,-.006),(.251,.067,.069,s*.138,-.006),
                (.267,.065,.067,s*.137,-.006)
            ],m['rawhide'],ripple=.022))
            put(b,b,strap('Worn stitched boot vamp '+side,[(s*.144-.067,-.119,.052),
                (s*.143-.041,-.131,.076),(s*.143,-.147,.088),(s*.143+.041,-.128,.079),
                (s*.144+.067,-.118,.056)],.022,.008,m['rawhide'],(0,1,-1)))
        b='hand.'+side
        if skip(b,b):
            w=REST[b][0]
            g=REST['prop.'+side][0]
            # Palm, thumb and curled digits are actual separate anatomy.
            # Gaps surround grip on the appropriate side; shaft runs through
            # a cylindrical socket without entering the wrist or bracer.
            put(b,b,section('Wrist and palm '+side,w,w+V((s*.035,-.087,-.013)),
                [(-.12,.024,.028),(.22,.030,.031),(.63,.036,.031),(1,.030,.027)],m['leather']))
            for j in range(4):
                z=g.z+.032-j*.021
                a=(g.x+s*.027,g.y-.009,z)
                k=(g.x+s*.014,g.y-.046,z-.005)
                e=(g.x-s*.023,g.y-.026,z-.007)
                put(b,b,section(f'{side} finger {j+1} proximal',a,k,
                    [(-.2,.011,.011),(.47,.013,.013),(1.12,.010,.011)],m['leather'],12))
                put(b,b,section(f'{side} finger {j+1} curl',k,e,
                    [(-.15,.010,.011),(.43,.012,.011),(1,.008,.008)],m['leather'],12))
            put(b,b,section('Opposing thumb '+side,w+V((-s*.022,-.026,.015)),
                g+V((-s*.027,-.009,.031)),[(-.07,.015,.016),(.48,.018,.017),(1,.011,.013)],
                m['leather'],16))
    return made
