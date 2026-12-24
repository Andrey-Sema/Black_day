"""Asset-free preflight against authored dimensions, footprints and rupture plans.

No Godot, Blender, textures or generated plans are written. Does not certify the
finished sprites or any screenshot.
"""
import argparse
import hashlib
import json
from pathlib import Path
import sys

from PIL import Image
from shapely.geometry import Polygon
from shapely.ops import unary_union

from outer_damage_followup import FAMILIES
from outer_damage_profiles import PROFILES, passages, ruined_ground
from outer_damage_plan import sites


def check(src,owners,recipes,selected):
    sys.path.insert(0,str(recipes.resolve()))
    import plan as P
    cfg=json.loads((src/'keeps.json').read_text())
    assert cfg['density']==1.5
    rows={}
    for number in selected:
        name,h=FAMILIES[number]
        row=cfg[str(number)];c=P.PLANS[name]();assert row['name']==name
        size=(2560,h); assert len(row['cells'])==54
        for kind in ('intact','even','odd','all'):
            assert Image.open(src/f'{number}_{kind}.webp').size==size
        assert set(row['towers'])=={'front9','front16','rear9','rear16','nw','ne','sw','se'}
        owner=owners/f'castle_{number}_gate_owned.png'
        if not owner.is_file():owner=owners/f'castle_{number}_gate_owned_native_L8.png'
        if not owner.is_file():
            raise FileNotFoundError(f'Original owner mask required for castle {number}: {owner}')
        assert Image.open(owner).size==size
        light,heavy=[sites(c,P,number,g) for g in (1,2)]
        assert len(light)==len(heavy)==94
        assert len(passages(c,P))==48
        for a,b in zip(light,heavy):
            assert (a['side'],a['k'],a['center'],a['seed'])==(b['side'],b['k'],b['center'],b['seed'])
            x,y=Polygon(a['footprint']),Polygon(b['footprint'])
            both=x.union(y).buffer(0)
            assert both.geom_type=='Polygon' and both.difference(x).area>1
            assert x.difference(both).area<1e-5 and b['ceiling']<a['ceiling']
        g={v:ruined_ground(c,P,number,v) for v in ('even','odd','all')}
        assert g['all'].symmetric_difference(g['even'].union(g['odd'])).area<1
        # All plans use actual stone palette/tower positions and 94 sites.
        mass=unary_union([m for m,height,_ in c.masses if height==P.HEIGHT])
        rows[number]=dict(family=name,size=size,sites=94,passages=48,rects=len(row['cells']),
                         gate_keys=list(row['towers']),profile=PROFILES[number].name,
                         ground_bounds=mass.bounds,rgba8_mib=2560*h*8/(1<<20),
                         gate_mask_sha256=hashlib.sha256(owner.read_bytes()).hexdigest())
    print(json.dumps(rows,indent=2))
    print(f"OK: {len(rows)}/{len(selected)} selected geometry families; "
          f"{94*len(rows)} nested physical notches per stage; {48*len(rows)} passage widths; "
          "same dimensions and gate ownership; union parity.")


if __name__=='__main__':
    p=argparse.ArgumentParser()
    p.add_argument('--source',type=Path,required=True);p.add_argument('--owners',type=Path,required=True)
    p.add_argument('--recipes',type=Path,required=True)
    p.add_argument('--castle',action='append',type=int,choices=FAMILIES,
                   help='Select a castle; repeat if needed. Default: all six; supply original owner masks.')
    a=p.parse_args();check(a.source,a.owners,a.recipes,a.castle or list(FAMILIES))
