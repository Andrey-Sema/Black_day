"""Optional Windows x64 CPU scaling on a machine with >=6 distinct physical cores.
Only this launcher and its own child process receive masks. No changes to an installed game.
Run from a fresh directory containing the built lab and these scripts.
"""
import argparse
import csv
import ctypes as ct
import json
import os
from pathlib import Path
import subprocess
import sys

from affinity import topology
from gather import checks, reduce_row

def main():
    p=argparse.ArgumentParser()
    p.add_argument("--rounds",type=int,default=3)
    p.add_argument("--out",type=Path,default=Path("physical"))
    a=p.parse_args()
    if sys.platform!="win32" or a.rounds<1:
        p.error("Requires Windows x64 and positive rounds")
    groups=topology()
    if len(groups)<6:
        raise SystemExit("Fewer than 6 distinct cores. Do not count SMT siblings twice.")
    exe=Path("full/engine.exe").resolve(strict=True)
    proc=ct.c_void_p(-1)
    api=ct.WinDLL("kernel32",use_last_error=True)
    saved,system=ct.c_size_t(),ct.c_size_t()
    if not api.GetProcessAffinityMask(proc,ct.byref(saved),ct.byref(system)):
        raise ct.WinError(ct.get_last_error())
    if "LAB_SCHED" in os.environ:
        raise SystemExit("Unset LAB_SCHED before the test")
    a.out.mkdir(exist_ok=False)
    (a.out/"topology.json").write_text(json.dumps(groups))
    seen={}
    result=[]
    try:
        for iteration in range(a.rounds):
            order=[1,2,4,6]
            if iteration%2:
                order.reverse()
            for count in (1200,2500,5000,10000):
                for n in order:
                    mask=sum(1<<g[0] for g in groups[:n])
                    if not api.SetProcessAffinityMask(proc,ct.c_size_t(mask)):
                        raise ct.WinError(ct.get_last_error())
                    mode="p"+str(n)
                    modes=f"default,{mode}" if iteration%2==0 else f"{mode},default"
                    command=[str(exe),"--headless","--","--formation=dense",f"--units={count}",
                             "--warmup=12","--ticks=40","--repeat=1",f"--modes={modes}"]
                    raw=subprocess.check_output(command,text=True,encoding="utf-8",errors="replace",
                                                stderr=subprocess.STDOUT)
                    rows=[json.loads(l[11:]) for l in raw.splitlines() if l.startswith("MATRIX_ROW ")]
                    if len(rows)!=2 or "ERROR:" in raw or ",".join(r["mode"] for r in rows)!=modes:
                        raise RuntimeError(raw[-1200:])
                    for r in rows:
                        signature=(checks(r),r["tick_hashes"])
                        if r["validation"] or len(r["tick_hashes"])!=52 or seen.setdefault(count,signature)!=signature:
                            raise RuntimeError(f"Validation failed at {count}, {n}, {mode}")
                        result.append(dict(round=iteration+1,allowed_cores=n,cpu_mask=hex(mask),**reduce_row(r)))
                    print(iteration+1,count,n,flush=True)
    finally:
        if not api.SetProcessAffinityMask(proc,saved):
            raise ct.WinError(ct.get_last_error())
    with (a.out/"results.csv").open("w",newline="") as f:
        writer=csv.DictWriter(f,list(result[0]))
        writer.writeheader()
        writer.writerows(result)

if __name__=="__main__":
    main()
