"""Single fixed frame for a cross-process deterministic render/check."""
import sys
from pathlib import Path
p=Path(__file__).resolve().parent
sys.path.insert(0,str(p))
from bake_union import author
from infantry_rig import render_frame, render_mask
role,view,action,col,alt,output=sys.argv[sys.argv.index("--")+1:]
rig=author(role,samples=24,supersample=2)
dest=Path(output)
render_frame(rig,view,action,int(col),dest,variant=int(alt))
render_mask(rig,dest.with_name(dest.stem+"_mask.png"))
