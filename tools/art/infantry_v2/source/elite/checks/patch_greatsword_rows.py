"""Union unchanged source frames and the surgical, new Greatsword pose bake."""
from argparse import ArgumentParser
from pathlib import Path

import numpy as np
from PIL import Image

RAW_CHANGES = {f"{r}_{c}"+suffix+".png"
               for r,cols in (("idle",range(6)),("walk",range(6)),("ready",range(6)),
                              ("attack",range(3,6)),("hit",range(5)),("attack-second",range(6)))
               for c in cols for suffix in ("","_mask")}


def assemble(base, edited, target):
    assert not target.exists(), f"refusing to overwrite staging tree {target}"
    target.mkdir(parents=True)
    reused=total=0
    for v in ("front","back","side"):
        fn=target/v
        fn.mkdir()
        for old in sorted((base/v).glob("*.png")):
            if old.name in RAW_CHANGES:
                new=edited/v/old.name
                if not new.exists() and old.name.startswith("ready_"):
                    new=edited/v/("ready_0_mask.png" if old.stem.endswith("_mask") else "ready_0.png")
                if not new.exists():
                    raise FileNotFoundError(new)
            else:
                reused+=1
                new=old
            (fn/old.name).symlink_to(new.resolve())
            total+=1
    return reused,total


def audit(before,after,role):
    altered=kept=0
    for direction in ("side","front","back"):
        stem="unit_"+role if direction=="side" else "unit_"+role+"_"+direction
        for channel in ("atlas","mask"):
            path=stem+"_"+channel+".png"
            old=np.array(Image.open(before/path))
            new=np.array(Image.open(after/path))
            assert old.shape == new.shape == (1008,1152,4)
            for y in range(7):
                for x in range(6):
                    a=old[y*144:(y+1)*144,x*192:(x+1)*192]
                    b=new[y*144:(y+1)*144,x*192:(x+1)*192]
                    same=np.array_equal(a,b)
                    if (y==5 and direction!="side") or (y==6 and direction=="side") or (y==3 and x<3):
                        assert same, f"unexpected change {direction}/{channel} row{y} col{x}"
                    if same:kept+=1
                    else:altered+=1
            path=stem+"_attack2_"+channel+".png"
            old=np.array(Image.open(before/path))
            new=np.array(Image.open(after/path))
            assert old.shape == new.shape == (144,1152,4)
            for x in range(6):
                a=old[:,x*192:(x+1)*192]
                b=new[:,x*192:(x+1)*192]
                if np.array_equal(a,b):kept+=1
                else:altered+=1
    return kept,altered


def main():
    p=ArgumentParser(description=__doc__)
    group=p.add_subparsers(dest="action",required=True)
    q=group.add_parser("assemble")
    q.add_argument("before",type=Path)
    q.add_argument("changed",type=Path)
    q.add_argument("stage",type=Path)
    q=group.add_parser("audit")
    q.add_argument("before",type=Path)
    q.add_argument("after",type=Path)
    q.add_argument("role")
    a=p.parse_args()
    if a.action=="assemble":
        kept,n=assemble(a.before,a.changed,a.stage)
        print(f"{kept}/{n} raw beauty and mask files linked unchanged; only wanted samples rerendered")
    else:
        kept,changed=audit(a.before,a.after,a.role)
        print(f"{kept} unchanged + {changed} changed atlas/mask cells; climb, death and first three normal-attack frames are byte-exact")


if __name__=="__main__":
    main()
