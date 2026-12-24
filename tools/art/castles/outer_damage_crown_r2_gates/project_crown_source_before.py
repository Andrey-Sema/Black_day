"""Project actual previous Crown R2 before heavy PNG into the exact new full-deck crop."""
import argparse,ast,json
from pathlib import Path
import numpy as np
from PIL import Image
p=argparse.ArgumentParser()
for k in ("repo","packer","previous","raw"):p.add_argument("--"+k,type=Path,required=True)
a=p.parse_args()
idx=json.loads((a.repo/"assets/art/fortress/keeps/keeps.json").read_text())
func=next(n for n in ast.parse(a.packer.read_text()).body if isinstance(n,ast.FunctionDef) and n.name=="patch")
scope={"np":np,"cells":idx["1"]["cells"],"d":idx["density"]}
exec(compile(ast.Module([func],[]),str(a.packer),"exec"),scope)
source=np.asarray(Image.open(a.previous).convert("RGBA"))
for g in ("front9","front16","rear9","rear16"):
    d=a.raw/g;meta=json.loads((d/"full_deck_geometry.json").read_text())
    old=scope["patch"](source,meta["world_rect"],meta["pixels"])
    Image.fromarray(old).save(d/"full_deck_before.png")
    print(g,"exact old shipped atlas crop",old.shape)
