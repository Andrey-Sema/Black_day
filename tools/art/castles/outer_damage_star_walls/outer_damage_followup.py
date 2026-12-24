#!/usr/bin/env python3
"""Stage the next fortress, or print the exact production commands.

Defaults to no writes and no renders. --plans writes geometry JSON only.
--render explicitly performs the heavy work after the Crown pilot is accepted.
One invocation prepares exactly one castle. Do not run in the repo's asset
directory; transfer validated results and imports in a per-castle commit.
"""
import argparse
import json
import os
from pathlib import Path
import shlex
import shutil
import subprocess
import sys


FAMILIES={2:("star",1824),3:("wards",1852),4:("river",1692),
          5:("forge",1628),6:("bridge",1792),7:("bells",1856)}


def main():
    cli=argparse.ArgumentParser(description=__doc__)
    cli.add_argument("castle",type=int,choices=FAMILIES)
    cli.add_argument("--recipes",type=Path,required=True,help="canonical tools/art/castles")
    cli.add_argument("--scripts",type=Path,default=Path(__file__).resolve().parent)
    cli.add_argument("--source",type=Path,required=True,help="original parent commit keeps")
    cli.add_argument("--work",type=Path,required=True)
    cli.add_argument("--gate-owner",type=Path,required=True)
    cli.add_argument("--blender",default="blender")
    cli.add_argument("--threads",type=int,default=4)
    cli.add_argument("--samples",type=int,default=12)
    mode=cli.add_mutually_exclusive_group()
    mode.add_argument("--plans",action="store_true")
    mode.add_argument("--render",action="store_true")
    a=cli.parse_args()
    number=a.castle; name,height=FAMILIES[number]
    recipes=a.recipes.resolve(); work=a.work.resolve(); scripts=a.scripts.resolve()
    source=a.source.resolve(); gate=a.gate_owner.resolve()
    if work.is_relative_to(source):
        raise ValueError("Cannot use a source art directory as a bake directory")
    from PIL import Image
    row=json.loads((source/"keeps.json").read_text())
    assert row["density"]==1.5 and row[str(number)]["name"]==name
    size=(2560,height)
    assert len(row[str(number)]["cells"])==54
    for variant in ("intact","even","odd","all"):
        assert Image.open(source/f"{number}_{variant}.webp").size==size
    assert Image.open(gate).size==size
    assert (recipes/"bake.py").is_file() and (recipes/"plan.py").is_file()
    commands=[]
    py=sys.executable
    def plan(grade, path,*extra):
        commands.append(("plan",[py,str(scripts/"outer_damage_plan.py"),name,str(number),str(grade),str(path),
                         "--recipes",str(recipes),*extra]))
    def bake(script, plan_json, out, *extra):
        commands.append(("render",[a.blender,"-b","-t",str(a.threads),"--python-exit-code","1","-P",str(script),"--",
            f"--source={recipes/'bake.py'}",f"--plan={plan_json}","--density=1.5",
            f"--samples={a.samples}",f"--out={out}",*extra]))
    for grade in (1,2):
        path=work/f"{name}_{grade}.json"
        plan(grade,path)
        # Separate gate arch pass, as in the accepted Crown pilot.
        bake(scripts/"outer_damage_render.py",path,work/f"live_{grade}.png",f"--grade={grade}")
        bake(scripts/"outer_damage_gate_detail.py",path,work/f"gate_detail_{grade}.png",f"--grade={grade}")
    bake(scripts/"outer_corner_mask.py",work/f"{name}_1.json",work/"corner_only.png")
    bake(scripts/"outer_breach_rubble.py",work/f"{name}_2.json",work/"low_banks.png")
    physical=(number!=6)
    if physical:
        for kind in ("even","odd","all"):
            path=work/f"ruin_{kind}.json"
            plan(2,path,"--ruin",kind)
            bake(scripts/"outer_ruin_render.py",path,work/f"ruin_{kind}.png","--grade=1")
    commands.append(("pack",[py,str(scripts/"outer_damage_pack.py"),str(number),
        "--source",str(source),"--work",str(work),"--output",str(work/"export"),
        "--recipes",str(recipes),"--gate-owned",str(gate),
        *(["--physical-ruins"] if physical else [])]))
    commands.append(("qa",[py,str(scripts/"outer_damage_qa.py"),str(source),str(work),
       str(work/"export"),str(gate),"--castle",str(number),"--recipes",str(recipes)]))
    for role,cmd in commands:
        print(f"[{role}] {shlex.join(cmd)}",flush=True)
    if not a.plans and not a.render:
        print("DRY RUN only; no geometry written, no Blender invoked.")
        return
    work.mkdir(parents=True,exist_ok=True)
    if a.render:
        free=shutil.disk_usage(work).free
        if free < 100 * (1<<20):
            raise RuntimeError(f"Need at least 100 MiB scratch for this castle; have {free/(1<<20):.1f} MiB")
    env=dict(os.environ,PYTHONDONTWRITEBYTECODE="1")
    for role,cmd in commands:
        if a.plans and role!="plan":continue
        subprocess.run(cmd,check=True,env=env)


if __name__=="__main__":
    main()
