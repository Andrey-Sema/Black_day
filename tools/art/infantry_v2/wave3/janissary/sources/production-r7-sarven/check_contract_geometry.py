"""Inspect full rig/weapon coverage before committing to raster rendering."""
from pathlib import Path
import sys,json

HERE=Path(__file__).resolve().parent
BASE=HERE.parents[1]
sys.path[:0]=[str(HERE),str(BASE/'src'),str(BASE/'next/src'),str(BASE/'third/src'),str(BASE.parent/'rig')]
import check_mercenary_geometry as audit
from contract_gunner import build

result={f:audit.test(f,'janissary',build) for f in ('erenwald','sarven')}
out=Path(sys.argv[sys.argv.index('--')+1]);out.write_text(json.dumps(result,indent=2)+'\n')
print(json.dumps(result))
