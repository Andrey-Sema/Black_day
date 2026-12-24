"""Measure pelvis and planted foot positions from the submitted Blender source."""
from argparse import ArgumentParser
from hashlib import sha256
import json
from pathlib import Path
import sys
import bpy

def run(source):
    sc=bpy.context.scene
    must=('pelvis','foot.R','foot.L')
    rigs=[o for o in bpy.data.objects if o.type=='ARMATURE' and all(k in o.pose.bones for k in must)]
    if len(rigs)!=1:
        raise ValueError('A single Black Day infantry armature is required for the proof')
    rig=rigs[0]
    rig.animation_data_create()
    result={'source_sha256':sha256(source.read_bytes()).hexdigest(),'blender':bpy.app.version_string}
    for name in ('idle','hit'):
        actions=[a for a in bpy.data.actions if a.name.endswith(' / '+name)]
        if len(actions)==1:
            start=1
            action=actions[0]
            rig.animation_data.action=action
            slot=next((s for s in getattr(action,'slots',()) if s.target_id_type=='OBJECT'),None)
            if slot is not None:
                rig.animation_data.action_slot=slot
        elif not actions and rig.animation_data.action is not None and sc.timeline_markers.get(name):
            # Ranged authors use one keyed action with labeled six-frame
            # markers, preserving concurrent bowstring shape/prop toggles.
            start=int(sc.timeline_markers[name].frame)
        else:
            raise ValueError(f'Missing unique Blender pose source for {name}')
        frames=[]
        for i in range(6):
            sc.frame_set(start+i)
            source_bones=rig.evaluated_get(bpy.context.evaluated_depsgraph_get()).pose.bones
            resolved={}
            for name_ in must:
                b=source_bones[name_]
                v=rig.matrix_world @ b.matrix.translation
                resolved[name_]=[round(float(c),7) for c in v]
            frames.append(resolved)
        result[name]=frames
    return result

if __name__=='__main__':
    arg=ArgumentParser(description=__doc__)
    arg.add_argument('source',type=Path)
    arg.add_argument('out',type=Path)
    a=arg.parse_args(sys.argv[sys.argv.index('--')+1:])
    path=a.source.resolve()
    bpy.ops.wm.open_mainfile(filepath=str(path),load_ui=False)
    meta=run(path)
    a.out.parent.mkdir(parents=True,exist_ok=True)
    a.out.write_text(json.dumps(meta,indent=2,sort_keys=True)+'\n')
    print(f"Actual source rig sampled: {a.source.name}")
