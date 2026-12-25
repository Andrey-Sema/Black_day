"""Independent reach numbers for the next ranged prototypes (Blender only)."""
from pathlib import Path
import sys
import json
ROOT=Path(__file__).resolve().parents[2]
sys.path[:0]=[str(Path(__file__).resolve().parent),str(ROOT/"src"),str(ROOT.parent/"rig")]
from wave2_ranged import build
from infantry_rig import Rig, new_scene, VIEW_ROWS, SIDE_ROWS
out = {}
for faction in ("erenwald","sarven"):
    for unit in ("arquebusier","slinger"):
        new_scene(4,1)
        rig=build(Rig(f"{faction}_{unit}"),faction,unit)
        cases=[]
        for action in sorted(set(VIEW_ROWS+SIDE_ROWS)):
            for variant in range(2) if action=="attack" else range(1):
                for n in range(6):
                    rig.pose(action,n,variant)
                    cases.append((action,n,variant,dict(rig.wrist_errors)))
        out[f"{faction}_{unit}"]=cases
print("BD_WAVE2_QA="+json.dumps(out))
