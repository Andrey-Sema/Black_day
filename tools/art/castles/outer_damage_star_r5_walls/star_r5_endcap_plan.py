"""True authored Star E/W width and deterministic fracture requests.
No Blender or game data writes. A prior neighbour alone governs a tall
abutment; adjacent-breach all gets grounded fragments only.
"""
import argparse,json,sys
from pathlib import Path
from shapely.geometry import box,LineString
from shapely.ops import unary_union

def main():
    cli=argparse.ArgumentParser()
    cli.add_argument('--recipes',type=Path,required=True)
    cli.add_argument('--out',type=Path,required=True)
    a=cli.parse_args();sys.path.insert(0,str(a.recipes.resolve()))
    import plan as P
    c=P.star()
    mass=unary_union([p for p,h,_ in c.masses if h==P.HEIGHT])
    req=[]
    for side in ('front','rear'):
        for k in range(1,P.FRONT-1):
            y=(k+.5)*P.MODULE
            line=LineString([(-3000,y),(800,y)])
            section=mass.intersection(line).intersection(box(-300,-300,500,2000) if side=='front'
                     else box(P.WEST-400,-300,P.WEST+100,2000))
            l,_,r,_=section.bounds
            # The grounded west flank and its corbel sentry are separately
            # owned physical actors. Leave room for their new support geometry.
            exclude=[[-1683,-1593],[-1749,-1715]] if side=='rear' and 10<=k<=15 else []
            req.append(dict(side=side,k=k,x0=l,x1=r,y=y,
                screen=k*P.MODULE*.66-60,band=P.MODULE*.66,
                seed=138271+(0 if side=='front' else 49991)+k*1437,
                separate_static_tower_ranges=exclude))
    assert len(req)==48
    a.out.write_text(json.dumps(dict(castle='star',density=1.5,sites=req),indent=2)+'\n')
    print('48 actual width/fracture requests; no output game assets')
if __name__=='__main__':main()
