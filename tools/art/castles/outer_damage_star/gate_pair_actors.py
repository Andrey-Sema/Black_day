"""Shared actor geometry from the approved independent tower damage recipe.
Evaluated with the canonical castle builder/material context by bake_gate_pair_layers.py.
"""
# One consistent strike per material and architecture; the wound grows in place in grade two.
recipe={'crown':(-2.35,.49,.70),'star':(-1.10,.68,.54),'wards':(-2.00,.53,.59),'river':(-1.00,.44,.77),
        'forge':(-2.15,.60,.51),'bridge':(-1.36,.49,.64),'bells':(-2.04,.65,.69)}[name]
def degree(angle):return abs(math.atan2(math.sin(angle),math.cos(angle)))
def wound_base(x,y,z,h,r,rise,level,side):
    ang=math.atan2(y,x); k=(z-h)/max(1,rise)
    middle=recipe[0]+side+.18*math.sin(2.7*k+1.5)
    skew=.07*math.sin(x*.28+z*.24)+.035*math.cos(y*.42-z*.19)
    if name=='bells':
        # Steep sheet-metal spire: a peeled vertical seam first, then a snapped finial.
        if level==1:return degree(ang-middle+.23*k)<(.22+.26*k)+skew and -.10<k<.92
        if k>.61+.12*math.sin(ang-.6)+skew:return True
        return degree(ang-middle+.30*k)<1.10+skew and -.57<k
    if name=='river':
        # Fired terracotta slips down in broad, shallow courses; the apex is lightly weighted
        # and survives where the higher conical rafters still join on the far side.
        if level==1:return degree(ang-middle)<.86+skew and -.13<k<.38+skew
        return (degree(ang-middle)<1.80+skew and -.40<k<.81+skew) or k>.91+skew
    if name=='bridge':
        # A corner of a rigid hip roof shears along its diagonal rather than opening a radial bite.
        w=.23 if level==1 else .93
        return (degree(ang-(middle+.52*k))<w+(.22 if k<.3 else 0)+skew and -.42<k<(.69 if level==1 else 1.02)) or (level==2 and k>.83+skew)
    if name=='wards':
        # The timber shingles tear to the timber of a single square face. Far hip still bears.
        if level==1:return degree(ang-middle)<.55+skew and k<.49+.35*math.sin(ang-middle) and k>-.20
        return (degree(ang-middle)<1.29+skew and k>-.51) or k>.85+skew
    if name=='star':
        # Brick castle: thinned slate shell slips toward the opposite side; vertical stepped
        # brick failure is sharper than the crushed limestone of Crown.
        middle+=.35*math.cos(k*5.4)
    if level==1: return degree(ang-middle)<recipe[1]+skew and -.23+skew<k<recipe[2]+skew
    if k>.79+skew: return True
    return degree(ang-middle)<1.52+.24*math.cos(k*3)+skew and -.63+skew<k
def wound(x,y,z,h,r,rise,level,side):
    if name=='crown':
        return wound_base(x,y,z,h,r,rise,level,side)
    # Enlarge the cross-section of the material loss by ~30%, not its contrast.
    # 1.15 x angular coverage, 1.13 x height; independent light/heavy samples
    # share their origin. The heavy phase additionally inherits every failed piece.
    a=math.atan2(y,x); start=recipe[0]+side
    d=math.atan2(math.sin(a-start),math.cos(a-start));rad=math.hypot(x,y)
    phase=start+d/1.15
    zx=h+(.33+((z-h)/rise-.33)/1.13)*rise
    return wound_base(rad*math.cos(phase),rad*math.sin(phase),zx,h,r,rise,level,side)
lost_registry = {}
continuity_report = {}
def radial(a,r,shape):
    if shape=='round':return r
    # Original square towers have 2r-wide orthogonal facades; octagonal corners cut back at 22.5°.
    if shape=='square':return r/max(.001,abs(math.cos(a)),abs(math.sin(a)))
    n=8
    return r/math.cos((a+math.pi/n)%(2*math.pi/n)-math.pi/n)
def get_recipe(r,h,t):
    if t['shape']=='round': return r*1.3
    return {'pyramid':.95,'spire':2.3,'cone':1.15}.get(t['top'],.90)*r
def tower(index,t,level,slot):
    r=t['r']; h=t['h']; top=t['top']; shape=t['shape']
    off=stage.cell(slot); b=B.Builder(seed=200+index,offset=off,bevel=.35)
    positions=[]
    saved_bm=b._bm
    def part_bm(mat):
        bm,layer,m=saved_bm(mat)
        if bm.verts.layers.int.get('fracture_piece') is None:bm.verts.layers.int.new('fracture_piece')
        return bm,bm.verts.layers.float['variation'],m
    b._bm=part_bm
    original_tag=b._tag
    def tag(verts,layer,variation):
        subset=original_tag(verts,layer,variation); mat=b._last
        marker=mat.verts.layers.int.get('fracture_piece') or mat.verts.layers.int.new('fracture_piece')
        n=len(positions)+1; positions.append(True)
        for v in subset:v[marker]=n
        return subset
    b._tag=tag
    draw=dict(D,roof=t.get('roof',D['roof']))
    fin=C['tower'](b,M,draw,dict(shape=shape,r=r,h=h,top=top),(0,1),True,False)
    roof=top in {'cone','pyramid','spire','hoarding'}
    if roof:ctx['pennon'](b,fin[2]-C['POLE'],1)
    b._tag=original_tag
    if level:
        side=.16 if t['key']=='front9' else -.15
        rise=get_recipe(r,h,t); a0=recipe[0]+side
        def crown_z(a):
            # Failure follows staggered bed joints, with two standing teeth on the torn lip.
            d=degree(a-a0)
            spread=(.88 if name=='forge' and level==1 else .56 if level==1 else 1.21)
            if name!='crown':spread*=1.13
            if d>spread: return h+9
            if name=='forge' and level==1:
                # Three neighbouring merlons and the flagstones that supported their corbels
                # are gone. Keep the brazier lit, but make the first stage read at map size.
                if degree(a-a0)>.85:return h+8
                return h-3-(.11+.16*(1-degree(a-a0)/.85))*r
            if name=='star' and level==2:
                return h-6*round((.18+.96*(1-d/spread)**.45)*r/6)
            if name=='bells' and level==2:spread*=.93; d=min(d,spread)
            if level==1: drop=(.035+.10*(1-d/spread)**.5)*r
            else: drop=(.17+.65*(1-d/spread)**.68)*r
            if name!='crown':drop*=1.14
            return min(h-1,h-4.6*round(drop/4.6)+2.8*math.sin(a*13+.9))
        def deck_tear(x,y):
            # The entry impact shears a shallow oval of paving right through to timber,
            # not merely a change of colour or a gap behind an invisible flat slab.
            if name!='forge' or roof:return False
            ax,ay=math.cos(a0),math.sin(a0)
            q=(x*ax+y*ay)/r;v=(-x*ay+y*ax)/r
            reach=(.50 if level==1 else .72)
            wide=(.33 if level==1 else .71)
            return ((q-.76)/reach)**2+((v+.035*math.sin(q*9))/wide)**2<1
        roles=defaultdict(set)
        for key,mat in M.items():
            if hasattr(mat,'name'): roles[mat.name].add(key)
        for mn,(bm,_,m) in b._meshes.items():
            vs=defaultdict(list); marker=bm.verts.layers.int.get('fracture_piece')
            if marker is None:continue
            for v in bm.verts:vs[v[marker]].append(v)
            kill=[]; keys=roles[mn]
            for piece in vs.values():
                c=sum((v.co for v in piece),Vector((0,0,0)))/len(piece); x,y,z=c
                zz=[v.co.z for v in piece]
                if ((level==2 or name=='forge') and 'mortar' in keys and min(zz)<h-r*.7 and max(zz)>h-2 and len(piece)>6):
                    # This is a big solid under the original individually modelled blocks. A
                    # plaster monocylinder peeking through a hole would fake a breach.
                    kill+=piece;continue
                if name=='forge' and not roof:
                    radius_max=max(math.hypot(v.co.x,v.co.y) for v in piece)
                    if (keys&{'dressed','bed'} and h-1<=z<=h+8 and
                        len(piece)>=16 and math.hypot(x,y)<.20*r and radius_max>.80*r):
                        kill+=piece;continue
                    if keys&{'flag','dressed','body','bed','void'} and z>h-7 and deck_tear(x,y):
                        kill+=piece;continue
                is_stone=bool(keys&{'body','dressed','bed','flag','void'})
                side_z=crown_z(math.atan2(y,x))
                if is_stone and math.hypot(x,y)>.64*r and z>side_z and max(zz)-min(zz)<.38*r:
                    kill+=piece;continue
                if keys & {'underlay'} and z>h-3:
                    kill+=piece;continue
                hit=wound(x,y,z,h,r,rise,level,side)
                if roof:
                    if z>h+rise*.97 and level==2:kill+=piece;continue
                    if keys & {draw['roof'],'ridge','gold'} and z>h-7 and hit:kill+=piece;continue
                else:
                    # Actual stones of the parapet and projecting support corbels.
                    if level==2 and 'body' not in keys and z>h+13 and math.hypot(x,y)<.55*r:kill+=piece;continue
                    width=.55 if level==1 else 1.21
                    if degree(math.atan2(y,x)-a0)<width and z>h-(4 if level==1 else 13) and len(piece)<=40:kill+=piece;continue
                ang=degree(math.atan2(y,x)-a0)
                # Follow the displaced run of stone down to the largest slit.
                fall=(h-z)/r
                if keys&{'body','dressed'} and .02<fall<(.40 if level==1 else .78) and ang<(.12+.12*level)*(1-fall*.64) and len(piece)<30:kill+=piece
            reg=(name,index,mn)
            removed={v[marker] for v in kill}
            if level==1:lost_registry[reg]=removed
            else:
                high=set(removed)
                formerly=lost_registry.get(reg,set())
                if name!='crown':
                    # A broken shingle, coping block or brace cannot magically come back.
                    removed.update(formerly)
                    kill=[v for v in bm.verts if v[marker] in removed]
                record=continuity_report.setdefault(str(index),{'old_lost':0,'heavy_lost':0,'would_return':0,'actually_returned':0})
                record['old_lost']+=len(formerly);record['heavy_lost']+=len(removed)
                record['would_return']+=len(formerly-high);record['actually_returned']+=len(formerly-removed)
            if kill:bmesh.ops.delete(bm,geom=kill,context='VERTS')
        rng=random.Random(907+index)
        # Rebuild the interior shell with actual thickness. The torn bed of each course
        # shows its top and inside face; the new floor visible below it lies inside the shell.
        segments=48 if shape=='round' else (32 if shape=='square' else 40)
        apot=1.0-3.4/r if shape=='round' else (1.0-2.9/r)
        low=h-r*.93
        for j in range(segments if (level==2 or name=='forge' and level==1) else 0):
            a=j*math.tau/segments; aa=(j+1)*math.tau/segments; m=(a+aa)/2
            r0=radial(a,r*apot,shape); r1=radial(aa,r*apot,shape)
            zz=min(h-.7,crown_z(m)-.65)
            def corner(q,ra,z): return (math.cos(q)*ra,math.sin(q)*ra,z)
            pts=[corner(q,rr,zz0) for zz0 in (1.0,zz) for q,rr in [(a,r0),(aa,r1),(aa,r1-.14*r),(a,r0-.14*r)]]
            b.solid(M['mortar'],pts,[(0,3,2,1),(4,5,6,7),(0,1,5,4),(1,2,6,5),(2,3,7,6),(3,0,4,7)])
            if zz<h-3:
                # Cross bed of the exposed ring, short enough to read as stone not a uniform ribbon.
                b.beam(M['body' if j%4 else 'dressed'],corner(a,r0-r*.065,zz+.7),corner(aa,r1-r*.065,zz+.7),min(5,r*.092),r*.13)
        if name=='forge' and not roof:
            # Rebuild the otherwise monolithic deck only where real paving survives.
            # In the wound it shows mortar thickness and the torn ends of adjoining joists.
            for j in range(40):
                a=math.tau*j/40;aa=math.tau*(j+1)/40;m=(a+aa)/2
                for k in range(8):
                    fr0=max(.001,k/8);fr1=(k+1)/8
                    rm=radial(m,r+.7,shape)*(fr0+fr1)/2
                    if deck_tear(math.cos(m)*rm,math.sin(m)*rm):continue
                    ring=[(a,fr0),(a,fr1),(aa,fr1),(aa,fr0)]
                    pts=[(math.cos(z)*radial(z,r+.7,shape)*fr,math.sin(z)*radial(z,r+.7,shape)*fr,zz)
                          for zz in (h+.7,h+7.0) for z,fr in ring]
                    b.solid(M['bed'],pts,[(0,3,2,1),(4,5,6,7),(0,1,5,4),(1,2,6,5),(2,3,7,6),(3,0,4,7)])
            for j in (-1,0,1):
                dx,dy=math.cos(a0),math.sin(a0)
                u=.45*r;v=j*.17*r;off=.81*r
                b.beam(M['log'],(dx*u-dy*v,dy*u+dx*v,h-3),
                       (dx*off-dy*v,dy*off+dx*v,h-9-2*abs(j)),max(1.8,r*.045))
        # Recessed platform at the bottom of the wound. The gate tower is not hollow through to the grass.
        floor_radius=.85*r
        for k in range(-10,11):
            xx=k*floor_radius*.092; half=math.sqrt(max(0,floor_radius**2-xx**2))
            b.box(M['dark' if k%5==0 else 'log'],(xx,0,low+1.0),(floor_radius*.084,half*2,2.4))
        if roof:
            # In the exposed sector the tiles now have partial sheathing and structural rafters,
            # not an unbroken dark cone. Back half is built too, so cut surfaces read hollow.
            for j in range(32):
                a=math.tau*j/32; a1=math.tau*(j+1)/32; am=(a+a1)/2
                rad0=radial(a,r-.7,shape);rad1=radial(a1,r-.7,shape)
                for k in range(8):
                    low=k/8;high=(k+1)/8
                    mid=(low+high)/2;rm=radial(am,r-.7,shape)*(1-mid)
                    if wound(math.cos(am)*rm,math.sin(am)*rm,h+mid*rise,h,r,rise,level,side):continue
                    pts=[]
                    for a2,ra,ht in ((a,rad0,low),(a1,rad1,low),(a1,rad1,high),(a,rad0,high)):
                        pts.append((math.cos(a2)*ra*(1-ht),math.sin(a2)*ra*(1-ht),h+ht*rise-1.5))
                    if high>.99: b.solid(M['underlay'],pts[:3],[(0,1,2)])
                    else:b.solid(M['underlay'],pts,[(0,1,2,3)])
            for j in range(15):
                a=math.tau*j/15;rb=radial(a,r*.93,shape);c,s=math.cos(a),math.sin(a)
                cut=1.0 if level==1 else (.27+rng.random()*.36 if degree(a-a0)<1.60 else .73+rng.random()*.10)
                if level==2 and crown_z(a)<h-r*.26:
                    # Rafter heel lost its stone bearing; it slipped in and now leans into the lower floor.
                    if j%3==0:continue
                    b.beam(M['log'],(c*rb*.72,s*rb*.72,low+5+j%3*2),(c*rb*.15-s*7,s*rb*.10+c*6,h+r*(.02+.05*(j%4))),3.4 if r>35 else 2.35)
                else:
                    start=min(h+1,crown_z(a)+1)
                    b.beam(M['log'],(c*rb,s*rb,start),(c*rb*(1-cut),s*rb*(1-cut),h+rise*cut-4),2.8 if r>35 else 2.0)
            # Exposed supporting wall plate and two lodged splintered rafters.
            for j in range(20):
                a=math.tau*j/20; c=math.cos(a);s=math.sin(a); a1=a+math.tau/20; rr=radial(a,r*.83,shape)
                rr1=radial(a1,r*.83,shape)
                if level==2 and crown_z(a)<h-r*.28:continue
                b.beam(M['log'],(c*rr,s*rr,h+1),(math.cos(a1)*rr1,math.sin(a1)*rr1,h+1),3.2)
            if level==2:
                for delta,k in [(-.46,.76),(.55,.47)]:
                    a=a0+delta;ra=radial(a,r*.88,shape);c=math.cos(a);s=math.sin(a)
                    b.beam(M['log'],(c*ra*.77,s*ra*.77,low+4+k*5),(-s*r*.25,-c*r*.13,h-r*(.25+.12*k)),3.1)
        if not roof and name=='forge' and level==1:
            for j in range(5):
                a=a0+(j-2)*.12
                b.box(M['dressed' if j%2 else 'body'],(math.cos(a)*r*.6,math.sin(a)*r*.66,h+4+j%2*1.5),(r*.16,r*.11,r*.075),(.12,.09,a+.48))
        if not roof and level==2 and top=='beacon':
            # The brazier lies inside the collapsed parapet rather than burning in mid-air.
            b.log(M['iron'],(-.2*r,-.28*r,h+6),(.24*r,-.48*r,h+10),3.7,8)
            for j in range(4):
                b.beam(M['iron'],(-.06*r,-.36*r,h+8),(.20*r,-.47*r+j*2.7,h+6+j),1.1)
        if roof and name in ('bells','river','wards','bridge') and level==2:
            # Salvage still inside the building: actual local roof material, never grey rubble.
            c,sn=math.cos(a0),math.sin(a0)
            if name=='bells':
                for j in range(3):
                    x=c*r*(.31+.11*j);y=sn*r*(.30+.13*j);z=low+5+j*1.3
                    b.solid(M[draw['roof']],[(x-5,y-3,z),(x+6,y-3,z+1.2),(x+7,y+2,z+4),(x,y+3,z+1),(x-5,y+1,z)],[(0,1,3,4),(1,2,3)])
            if name=='river':
                for j in range(9):
                    a=a0+(j%3-1)*.27;d=r*(.29+.12*(j//3))
                    b.box(M[draw['roof']],(math.cos(a)*d,math.sin(a)*d,low+3+j*.45),(3.8,6.4,1.3),(.34,.13,j*.47))
            if name=='wards':
                for j in range(4):
                    x=c*r*(.22+j*.14);y=sn*r*.31
                    b.beam(M['shingle'],(x-r*.13,y,low+3+j*.95),(x+r*.16,y+r*(.08+j*.07),low+4+j*1.1),1.3,4.4)
            if name=='bridge':
                b.beam(M['log'],(r*.47,-r*.39,low+3),(-r*.17,-r*.28,h-r*.08),4.2,3.8)
        # Small displaced masonry sits on paving INSIDE the tower's existing footprint.
        for j in range((7 if level==1 else 19)):
            a=a0+rng.uniform(-.66,.66); d=r*rng.uniform(.19,.78); sz=rng.uniform(1.7,4.1)
            b.box(M['dressed' if j%3==0 else 'body'],(math.cos(a)*d,math.sin(a)*d,((low+2) if roof else (h+8))+sz*.48),(sz*1.44,sz,sz*.84),(.05,.13,rng.uniform(-1.2,1.2)))
    b.finish(stage.inked,soft=stage.soft,quiet=stage.quiet)
