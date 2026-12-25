from pathlib import Path
import sys,runpy
P=Path(__file__).resolve().parent;sys.path[:0]=[str(P),str(P/"sab-r4")]
import bake_specialists as base
from sab_r4_bake import author as updated
initial=base.author
base.author=lambda role,samples=24,ss=2: (updated if role=="saboteur" else initial)(role,samples,ss)
mode=sys.argv[sys.argv.index("--")+1]
if mode not in ("bounds","kinematics"):raise ValueError(mode)
runpy.run_path(str(P/f"check_specialists_{mode}.py"),run_name="__main__")
