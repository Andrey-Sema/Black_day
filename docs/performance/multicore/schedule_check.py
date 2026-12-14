"""Compare migrations and tick costs over a fixed common tick interval for each series."""
import json,sys
from pathlib import Path
import statistics as st
from collections import defaultdict
from affinity import summary

for folder in (sys.argv[1:] or ["scheduler","repeat"]):
    cases={}
    for f in sorted(Path(folder).glob("case-*.json")):
        o=json.loads(f.read_text())
        records=[j for j in o["jobs"] if j[0]>=2000000]
        assert all(r[9]==l[9]+1 for l,r in zip(records,records[1:]))
        cases[f]=records
    first=max(j[0][9] for j in cases.values())
    last=min(j[-1][9] for j in cases.values())
    assert first<last
    print(folder,"matched ticks",first,last)
    groups=defaultdict(list)
    for path,jobs in cases.items():
        mode=path.stem.split("-")[-1]
        stats=summary(path)
        ids={j[4] for j in jobs}
        swaps=0
        for tid in ids:
            a=[j for j in jobs if j[4]==tid]
            swaps+=sum(left[6]!=right[5] for left,right in zip(a,a[1:]))
        stats["worker_between_jobs"]=swaps
        stats["matched_tick_ms"]=st.mean(j[1] for j in jobs if first<=j[9]<=last)/1000
        stats["same_sample"]=sum(j[5]==j[8] for j in jobs)
        groups[mode].append(stats)
    for g,rows in groups.items():
        print(g,len(rows))
        for k in ["frames","jobs","main_cpu_changes","worker_cpu_changes","worker_between_jobs","same_sample","over100"]:
            print(k,sum(r[k] for r in rows),end=" ")
        print()
        for k in ["fps","low1_fps","mean_tick_ms","matched_tick_ms","p99_ms","queue_p99_ms","worker_ready_p99_ms"]:
            values=[r[k] for r in rows if r[k]!=""]
            if values:
                print(k,*(round(x,4) for x in (min(values),st.median(values),max(values))))
