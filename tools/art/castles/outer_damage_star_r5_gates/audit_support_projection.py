"""Report any true projected West support the opaque/transparent source would clip."""
import argparse,ast,json
from pathlib import Path
import numpy as np
from PIL import Image
p=argparse.ArgumentParser()
for k in ("repo","packer","pilot","raw","support","out"):p.add_argument("--"+k,type=Path,required=True)
p.add_argument('--garden-dir',type=Path)
a=p.parse_args()
idx=json.loads((a.repo/"assets/art/fortress/keeps/keeps.json").read_text())
f=next(x for x in ast.parse(a.packer.read_text()).body if isinstance(x,ast.FunctionDef) and x.name=="patch")
scope={'np':np,'cells':idx['2']['cells'],'d':idx['density']};exec(compile(ast.Module([f],[]),str(a.packer),'exec'),scope)
patch=scope['patch'];plane=np.asarray(Image.open(a.support).convert("L"));result={}
for state in ("even","odd","all"):
 variant=plane
 if a.garden_dir:
  variant=np.maximum(variant,np.asarray(Image.open(a.garden_dir/f'west_garden_rim_{state}_native_L8.png').convert("L")))
 a4=np.zeros((*plane.shape,4),np.uint8);a4[...,3]=variant
 atlas=np.asarray(Image.open(a.pilot/"export"/f"2_{state}.webp").convert("RGBA"))
 for gate in ("front9","front16","rear9","rear16"):
  root=a.raw/gate;g=json.loads((root/"geometry.json").read_text());area=g["world_rect"];pixels=g["pixels"]
  ref=patch(atlas,area,pixels);support=patch(a4,area,pixels)[...,3]
  bank=np.asarray(Image.open(root/f"bank_{state}.png").convert("RGBA"))
  with np.load(root/f"mask_{state}.npz",allow_pickle=False) as z:cut=z['cut']
  verified=(support>16)&(bank[...,3]>16)&(cut>0)
  clipped=verified&(ref[...,3]==0)
  result[gate+":"+state]={"physical_support_ray_texels":int(verified.sum()),"source_transparent_support_ray_texels":int(clipped.sum())}
a.out.write_text(json.dumps(result,indent=2)+"\n")
print(a.out.read_text())
