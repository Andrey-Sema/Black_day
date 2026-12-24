"""Check animated rig reach and model/world registration without rendering."""
from __future__ import annotations
from pathlib import Path
import os
import json
import sys

HERE=Path(__file__).resolve().parent
sys.path[:0]=[str(HERE),os.environ.get("BD_INFANTRY_RIG",str(HERE.parent.parent/"rig"))]
import bpy
from mathutils import Vector
from infantry_rig import new_scene, Rig, VIEW_ROWS, SIDE_ROWS
from ranged_kit import build

def check():
    out={}
    for faction in ("erenwald","sarven"):
        for kind in ("archer","crossbowman","pavise"):
            new_scene(4,1)
            rig=build(Rig(faction+"_"+kind),faction,kind)
            cases=[]
            for act in sorted(set(VIEW_ROWS+SIDE_ROWS)):
                for variant in range(2) if act=="attack" else range(1):
                    for col in range(6):
                        rig.pose(act,col,variant)
                        record={"action":act,"frame":col,"variant":variant,
                                "wrist_reach":{k:round(v,6) for k,v in rig.wrist_errors.items()}}
                        cases.append(record)
            out[f"{faction}_{kind}"]=cases
    print("BD_RANGED_ANALYTIC="+json.dumps(out))
if __name__=="__main__":
    check()
