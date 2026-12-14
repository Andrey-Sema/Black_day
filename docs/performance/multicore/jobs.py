"""Run on input traces produced by trace.sh. Optional --pin selects one Linux CPU per lane."""
import csv
import itertools
import os
from pathlib import Path
import random
import subprocess
import sys

exe = str(Path("jobs.exe" if os.name == "nt" else "jobs").resolve())
rng = random.Random(71)
pin = "--pin" in sys.argv
if pin:
    cpus = sorted(os.sched_getaffinity(0))
    if len(cpus) < 6:
        sys.exit("Need six distinct available CPUs for pinned run")
with open("jobs.csv", "w", encoding="utf-8", newline="") as out:
    out.write("bodies,lanes,repeat,mode,block,tick_index,prepare_ns,jobs_ns\n")
    cases = list(itertools.product([1200,2500,5000,10000],[1,2,4,6],["fused","split","packed"]))
    for repeat in range(1,8):
        rng.shuffle(cases)
        for size, lanes, mode in cases:
            prefix = ["taskset", "-c", ",".join(map(str, cpus[:lanes]))] if pin else []
            output = subprocess.check_output(prefix + [exe, f"dense-{size}.bin", str(lanes), str(repeat),mode], text=True)
            if len(output.splitlines()) != 40:
                raise RuntimeError((size, lanes, mode))
            out.write(output)
        print("Completed",repeat,flush=True)
