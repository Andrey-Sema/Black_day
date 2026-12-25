"""Combined source gate for exact routier, rank-corrected shield and stealth-corrected sab."""
from pathlib import Path
import sys,runpy
P=Path(__file__).resolve().parent
sys.path[:0]=[str(P),str(P/"shield-r4"),str(P/"sab-r5")]
import bake_specialists as base
from shield_r4_bake import author as shield
from sab_r5_bake import author as sab
plain=base.author
base.author=lambda role,samples=24,ss=2:(shield if role=="shield_captain" else sab if role=="saboteur" else plain)(role,samples,ss)
mode=sys.argv[sys.argv.index("--")+1];assert mode in ("bounds","kinematics")
runpy.run_path(str(P/f"check_specialists_{mode}.py"),run_name="__main__")
