"""Portable relative-path deterministic exact sample across both correction poses."""
import sys
from pathlib import Path
P=Path(__file__).resolve().parent;sys.path.insert(0,str(P))
from stow_r5_bake import author,render_frame,render_mask
out=Path(sys.argv[-1]);out.mkdir(parents=True,exist_ok=True)
for role,v,f in (('gallowglass','front',0),('landsknecht','back',3)):
    r=author(role,24,2);stem=out/f'{role}_{v}_climb_{f}_0'
    render_frame(r,v,'climb',f,str(stem)+'.png',variant=0);render_mask(r,str(stem)+'_mask.png')
