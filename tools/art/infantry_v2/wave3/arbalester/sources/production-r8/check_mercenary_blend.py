"""Check hands against the actual separately keyed props in the .blend."""
from hashlib import sha256
from pathlib import Path
import json, sys
import bpy
from mathutils import Vector


def audit(p):
    bpy.ops.wm.open_mainfile(filepath=str(p),load_ui=False)
    sc=bpy.context.scene
    (actor,)=tuple(o for o in sc.objects if o.type=='ARMATURE' and 'unit_art' in o)
    f,role=actor['faction_art'],actor['unit_art']; bow=role=='longbowman'; sarven=f=='sarven'
    weapon=('Tapered contract longbow','Broad stave contract longbow') if bow else (
        'Damasked contract arbalest','Long ash arbalest')
    (prop,)=tuple(o for o in sc.objects if o.type=='MESH' and o.name.startswith(weapon))
    prefix='Bowstring' if bow else 'Crossbow string'
    (cord,)=tuple(o for o in sc.objects if o.type=='MESH' and o.name.startswith(prefix))
    hand='L' if bow else 'R'; other='R' if bow else 'L'
    assert prop.parent==actor and prop.parent_bone=='prop.'+hand
    assert cord.parent==actor and cord.parent_bone==prop.parent_bone
    grip=Vector((0,-.069,-.018))
    thresh=.0015  # Surface exterior clearances are visually inspected separately.
    maxerr={'main':0.,'support':0.}; captures=[]
    for marker in sc.timeline_markers:
        for j in range(6):
            sc.frame_set(marker.frame+j)
            graph=bpy.context.evaluated_depsgraph_get(); sk=actor.evaluated_get(graph)
            pp=prop.evaluated_get(graph).matrix_world
            cc=cord.evaluated_get(graph)
            hand_coords={}
            for side in ('R','L'):
                name='hand.'+side;b=actor.data.bones[name]
                hand_coords[side]=sk.matrix_world@sk.pose.bones[name].matrix@b.matrix_local.inverted()@(b.head_local+grip)
            if marker.name=='climb':continue
            d=(pp.translation-hand_coords[hand]).length;maxerr['main']=max(d,maxerr['main'])
            if bow:
                if marker.name!='ready' and not (marker.name=='reload' and j>=3):continue
                pts=[cc.data.vertices[k].co for k in range(6,12)]
                actual=cc.matrix_world@(sum(pts,Vector())/6)
            else:
                if marker.name=='reload' and j in (2,3):
                    nock_z=(.683 if sarven else .756)-.053-(.171 if j==2 else .242)
                    off=(0,-.025,nock_z+.028)
                elif marker.name=='attack_alternate':
                    k=(1.,.87,.66,.43,.18,0.)[j]
                    off=(.007,.041,(.198 if sarven else .212)+.025*k)
                else: off=(0,.038,.198 if sarven else .212)
                actual=pp@Vector(off)
            e=(actual-hand_coords[other]).length;maxerr['support']=max(e,maxerr['support'])
            captures.append([marker.name,j,round(1000*e,6)])
    assert max(maxerr.values()) < thresh, (p.name,maxerr)
    return {'kind':role,'faction':f,'source_sha256':sha256(p.read_bytes()).hexdigest(),
            'max_grip_error_mm':{k:1000*v for k,v in maxerr.items()},'support_samples':captures}


if __name__=='__main__':
    f,out=map(Path,sys.argv[sys.argv.index('--')+1:])
    report=audit(f);out.write_text(json.dumps(report,indent=2)+'\n')
    print(f'{f.name}: {report["max_grip_error_mm"]}')
