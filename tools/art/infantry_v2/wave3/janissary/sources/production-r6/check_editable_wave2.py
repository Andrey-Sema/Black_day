"""Validate actual published Blender timeline grips and cosmetic prop cues."""
from hashlib import sha256
from pathlib import Path
import json
import sys
import bpy
from mathutils import Vector


def audit(src):
    bpy.ops.wm.open_mainfile(filepath=str(src),load_ui=False)
    sc=bpy.context.scene
    (actor,)=tuple(o for o in sc.objects if o.type=='ARMATURE' and 'unit_art' in o)
    kind=actor['unit_art']; faction=actor['faction_art']; prefix={
        'arquebusier':('Sarven dark arquebus', 'Erenwald long ash arquebus'),
        'janissary':('Decorated long contract gun',),
        'slinger':('Braided split sling',),
    }[kind]
    (equipment,)=tuple(o for o in sc.objects if o.type=='MESH' and o.name.startswith(prefix))
    assert equipment.parent==actor and equipment.parent_bone=='prop.R'
    gunner=kind in ('arquebusier','janissary')
    if gunner:
        (cue,)=tuple(o for o in sc.objects if o.name.startswith('Painted staging rod'))
        assert cue.parent==actor and cue.parent_bone=='prop.L'
    off_model=Vector((0,.036,.22 if faction=='sarven' else .25))
    grip=Vector((0,-.069,-.018))
    bounds={'primary_mm':0.,'offhand_mm':0.,'cue_mm':0.,'min_aim_alignment':1.}
    source={name:bpy.data.objects[actor.name].data.bones[name].matrix_local.copy().inverted()
            for name in ('hand.R','hand.L')}
    moments=0
    for marker in sc.timeline_markers:
        for idx in range(6):
            moments+=1;sc.frame_set(marker.frame+idx)
            dg=bpy.context.evaluated_depsgraph_get(); ev=actor.evaluated_get(dg)
            item=equipment.evaluated_get(dg).matrix_world
            hands={}
            for side in ('L','R'):
                name='hand.'+side
                at=actor.data.bones[name].head_local+grip
                hands[side]=ev.matrix_world@ev.pose.bones[name].matrix@source[name]@at
            if marker.name!='climb':
                bounds['primary_mm']=max(bounds['primary_mm'],1000*(hands['R']-item.translation).length)
            if gunner:
                rod=cue.evaluated_get(dg)
                visible=marker.name=='reload' and idx in (1,2,3)
                assert rod.hide_render!=visible and rod.hide_viewport!=visible, (marker.name,idx)
                if visible:
                    bounds['cue_mm']=max(bounds['cue_mm'],1000*(hands['L']-rod.matrix_world.translation).length)
                elif marker.name!='climb':
                    bounds['offhand_mm']=max(bounds['offhand_mm'],1000*(hands['L']-item@off_model).length)
                if marker.name in ('attack','attack_alternate') and idx==0:
                    proj=(item.to_3x3()@Vector((0,0,1))).normalized().dot(Vector((0,-1,0)))
                    bounds['min_aim_alignment']=min(bounds['min_aim_alignment'],proj)
    assert moments==54, moments
    for label in ('primary_mm','offhand_mm','cue_mm'):
        assert bounds[label] < .10,(label,bounds[label])
    assert bounds['min_aim_alignment']>.98,bounds
    return {'source_sha256':sha256(src.read_bytes()).hexdigest(),'kind':kind,
            'faction':faction,'timeline_frames':moments,'bounds':bounds}


if __name__=='__main__':
    path,out=map(Path,sys.argv[sys.argv.index('--')+1:]); row=audit(path)
    out.write_text(json.dumps(row,indent=2)+'\n')
    print(json.dumps(row))
