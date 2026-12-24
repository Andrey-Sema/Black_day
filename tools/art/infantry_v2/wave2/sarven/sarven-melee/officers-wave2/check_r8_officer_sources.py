"""Verify R8 variants with the same geometric and kinematic audit."""
from pathlib import Path
import sys,runpy
P=Path(__file__).resolve().parent
sys.path[:0]=[str(P),str(P/"sword-r8"),str(P/"war-r8")]
import bake_officers as base
from sword_r8_bake import author as sword
from war_r8_bake import author as war
original=base.author

def author(role,samples=24,ss=2):
    return (sword if role=="swordmaster" else war if role=="war_captain" else original)(role,samples,ss)
base.author=author

if __name__=="__main__":
    arg=sys.argv[sys.argv.index("--")+1:]
    mode=arg[0]
    if mode not in ("bounds","kinematics"):raise ValueError(mode)
    runpy.run_path(str(P/("check_officers_"+mode+".py")),run_name="__main__")
