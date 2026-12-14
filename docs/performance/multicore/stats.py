"""Aggregate from sanitized CSV files (Python >=3.10, standard library)."""
import csv,statistics as st,math
from pathlib import Path
from collections import defaultdict

def load(name):
    with open(name+".csv",encoding="utf-8-sig") as f:
        return list(csv.DictReader(f))

def fmt(vals):
    return " ".join(f"{v:.3f}" for v in vals)

def game(filename):
    groups=defaultdict(list)
    for r in load(filename):
        groups[r['layout'],int(r['fighters']),r['mode']].append(r)
    keys="mean_us p95_us pack_us kernel_us copy_us movement_us unit_ai_us squad_ai_us director_us cleanup_us".split()
    print(filename,*keys,"(ms)")
    for name,group in sorted(groups.items()):
        print(*name,fmt(st.median(float(r[k]) for r in group)/1000 for k in keys))
    for scene in {k[0] for k in groups}:
        for n in (1200,2500,5000,10000):
            matched=[r for k,b in groups.items() if k[:2]==(scene,n) for r in b]
            assert len({(r["checksum"],r["events"],r["event_hash"]) for r in matched})==1

def jobs():
    groups=defaultdict(list)
    for r in load("jobs"):
        n=min([1200,2500,5000,10000],key=lambda n:abs(n-int(r["bodies"])))
        assert abs(n-int(r["bodies"]))<=100
        groups[n,r['mode'],int(r['lanes']),int(r['repeat'])].append((int(r['prepare_ns'])+int(r['jobs_ns']))/1e6)
    assert len(groups)==336 and all(len(v)==40 for v in groups.values())
    print("n mode lanes median(mean_ms) median(p95_ms) gain_over_serial")
    for n in [1200,2500,5000,10000]:
        for mode in ["fused","split","packed"]:
            for lanes in [1,2,4,6]:
                blocks=[groups[n,mode,lanes,i] for i in range(1,8)]
                mean=st.median(map(st.mean,blocks))
                if lanes==1: serial=mean
                print(n,mode,lanes,fmt([mean,st.median(sorted(b)[37] for b in blocks),serial/mean]))

if __name__=="__main__":
    game("baseline")
    game("full")
    jobs()
    for r in load("director"):
        print(r["fighters"],{k:round(float(v)/1000,3) for k,v in r.items() if k.endswith("_us") and v and float(v)>500})
    assert len(load("ticks"))==60
    for n in ("1200","2500","5000","10000"):
        ticks=[tuple(list(r.values())[3:]) for r in load("ticks") if r["fighters"]==n]
        assert len(ticks)==15 and len(set(ticks))==1 and len(ticks[0])==52
    print("Tick hashes agree.")
