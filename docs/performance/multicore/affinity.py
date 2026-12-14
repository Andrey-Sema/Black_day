"""Windows x64 and Linux. One process per case. WPR recording is separately opt-in."""
import argparse
import csv
import ctypes as ct
import json
import math
import os
from pathlib import Path
import platform
import statistics as st
import subprocess
import sys

def topology():
    """Return distinct available cores, as lists of logical CPU numbers."""
    if sys.platform == "win32":
        if ct.sizeof(ct.c_void_p) != 8:
            raise SystemExit("Requires 64-bit Python")
        api=ct.WinDLL("kernel32",use_last_error=True)
        if api.GetActiveProcessorGroupCount()!=1:
            raise SystemExit("This lab only supports one Windows processor group")
        class Logical(ct.Structure):
            _fields_=[("mask",ct.c_size_t),("relation",ct.c_uint32),("reserved",ct.c_uint64*2)]
        assert ct.sizeof(Logical)==32
        n=ct.c_uint32()
        api.GetLogicalProcessorInformation(None,ct.byref(n))
        if not n.value:
            raise ct.WinError(ct.get_last_error())
        infos=(Logical*(n.value//32))()
        if not api.GetLogicalProcessorInformation(infos,ct.byref(n)):
            raise ct.WinError(ct.get_last_error())
        allowed,system=ct.c_size_t(),ct.c_size_t()
        if not api.GetProcessAffinityMask(ct.c_void_p(-1),ct.byref(allowed),ct.byref(system)):
            raise ct.WinError(ct.get_last_error())
        cores=[[i for i in range(64) if c.mask & allowed.value & (1<<i)]
               for c in infos if c.relation==0]
        return [c for c in cores if c]
    cores={}
    for c in sorted(os.sched_getaffinity(0)):
        key=Path(f"/sys/devices/system/cpu/cpu{c}/topology/thread_siblings_list").read_text().strip()
        cores.setdefault(key,[]).append(c)
    return list(cores.values())

def q(values,fraction):
    return sorted(values)[math.ceil(len(values)*fraction)-1]

def summary(path):
    data=json.loads(path.read_text())
    if data["debug"]:
        raise ValueError("Debug build")
    rows=[r for r in data["frames"] if r[0]-r[1]>=2000000]
    js=[r for r in data["jobs"] if r[0]>=2000000]
    if not rows or not js:
        raise ValueError("Empty sample")
    d=[r[1]/1000 for r in rows]
    worst=sorted(d,reverse=True)[:math.ceil(len(d)/100)]
    waits=[r[4]/1e6 for r in rows]
    ticks=[j[1]/1000 for j in js]
    active=[j[7]/1e6 for j in js]
    queues=[j[3]/1000 for j in js]
    linux=data["os"]=="Linux"
    slow=q(d,.99)
    return dict(run=path.stem,frames=len(rows),jobs=len(js),fps=1000/st.mean(d),
                low1_fps=1000/st.mean(worst),p95_ms=q(d,.95),p99_ms=slow,
                max_ms=max(d),over100=sum(t>100 for t in d),
                mean_tick_ms=st.mean(ticks),tick_p95_ms=q(ticks,.95),tick_p99_ms=q(ticks,.99),
                queue_p95_ms=q(queues,.95),queue_p99_ms=q(queues,.99),
                held_pct=100*st.mean(r[5] for r in rows),
                workers=len({j[4] for j in js}),
                main_cpu_changes=sum(a[3]!=b[3] for a,b in zip(rows,rows[1:])),
                worker_cpu_changes=sum(j[5]!=j[6] for j in js),
                same_sample_pct=100*st.mean(j[5]==j[8] for j in js),
                main_ready_p99_ms=q(waits,.99) if linux else "",
                slow_main_ready_ms=st.mean(w for t,w in zip(d,waits) if t>=slow) if linux else "",
                worker_ready_p99_ms=q(active,.99) if linux else "")

def analyze(folder):
    rows=[summary(f) for f in sorted(folder.glob("case-*.json"))]
    if not rows:
        raise SystemExit("No case recordings")
    with (folder/"scheduler.csv").open("w",newline="") as out:
        writer=csv.DictWriter(out,list(rows[0]))
        writer.writeheader()
        writer.writerows(rows)
    modes=sorted({r["run"].split("-")[-1] for r in rows})
    for m in modes:
        group=[r for r in rows if r["run"].endswith("-"+m)]
        print(m,len(group),{k:round(st.median(r[k] for r in group),4)
                            for k in rows[0] if k!="run" and rows[0][k]!=""})

if __name__=="__main__":
    parser=argparse.ArgumentParser()
    parser.add_argument("--out",type=Path,default=Path("scheduler"))
    parser.add_argument("--seconds",type=int,default=8)
    parser.add_argument("--rounds",type=int,default=3)
    parser.add_argument("--engine",type=Path,default=Path("full/engine.exe" if os.name=="nt" else "full/engine.x86_64"))
    parser.add_argument("--window",action="store_true")
    parser.add_argument("--etw",action="store_true")
    parser.add_argument("--confirm",action="store_true")
    parser.add_argument("--summarize",action="store_true")
    a=parser.parse_args()
    if a.summarize:
        analyze(a.out)
        sys.exit(0)
    if a.seconds<4 or a.rounds<1 or (a.etw and os.name!="nt"):
        parser.error("Check seconds / rounds / ETW availability")
    cores=topology()
    if len(cores)<2:
        raise SystemExit("Two eligible cores required")
    # Avoid the first core where possible. Never assume consecutive logical CPUs are separate cores.
    x,y=cores[-2][0],cores[-1][0]
    pairs={"auto":(-1,-1),"apart":(x,y),"same":(x,x)}
    if len(cores[-2])>=2:
        pairs["smt"]=(x,cores[-2][1])
    if a.confirm:
        pairs={"auto":(-1,-1),"apart":(cores[-1][0],cores[0][0])}
    a.out.mkdir(parents=True,exist_ok=False)
    config=dict(cores=cores,pairs=pairs,system=platform.system(),seconds=a.seconds,window=a.window,
                etw=a.etw,rounds=a.rounds)
    if os.name=="nt":
        freq=ct.c_longlong()
        ct.windll.kernel32.QueryPerformanceFrequency(ct.byref(freq))
        config["qpc_freq"]=freq.value
    (a.out/"config.json").write_text(json.dumps(config,indent=2))
    print(config,flush=True)
    order=list(pairs)
    for i in range(a.rounds):
        for j,mode in enumerate(order[i%len(order):]+order[:i%len(order)]):
            host,worker=pairs[mode]
            stem=f"case-{i+1:02d}-{j+1:02d}-{mode}"
            out=(a.out/(stem+".json")).resolve()
            env=dict(os.environ,LAB_SCHED="1",LAB_MAIN=str(host),LAB_SIM=str(worker),
                     LAB_OUT=str(out),LAB_SECONDS=str(a.seconds))
            args=[str(a.engine.resolve())]+(["--resolution","1920x1080","--disable-vsync","--rendering-method","gl_compatibility"] if a.window else ["--headless"])
            if a.etw:
                subprocess.run(["wpr","-start","CPU","-filemode"],check=True)
            try:
                with (a.out/(stem+".log")).open("w") as log:
                    proc=subprocess.Popen(args,env=env,stdout=log,stderr=subprocess.STDOUT)
                    (a.out/(stem+".pid")).write_text(str(proc.pid))
                    try:
                        code=proc.wait(timeout=a.seconds+90)
                    except subprocess.TimeoutExpired:
                        proc.kill()
                        proc.wait()
                        raise
                if code or "ERROR:" in (a.out/(stem+".log")).read_text(errors="replace"):
                    raise RuntimeError(stem)
            finally:
                if a.etw:
                    subprocess.run(["wpr","-stop",str(out.with_suffix(".etl"))],check=True)
            raw=json.loads(out.read_text())
            if host>=0:
                assert all(f[3]==host for f in raw["frames"])
                assert all(j[5]==j[6]==worker for j in raw["jobs"])
            print(stem,round(summary(out)["fps"],2),flush=True)
    analyze(a.out)
