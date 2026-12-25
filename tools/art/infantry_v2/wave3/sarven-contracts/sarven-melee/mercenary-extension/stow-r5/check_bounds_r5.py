from pathlib import Path
import sys,runpy
P=Path(__file__).resolve().parent;sys.path[:0]=[str(P),str(P.parent)]
import bake_mercenaries as base
from stow_r5_bake import author
base.author=author
mode=sys.argv[sys.argv.index("--")+1];assert mode in ("bounds","kinematics")
runpy.run_path(str(P.parent/f"check_mercenary_{mode}.py"),run_name="__main__")
