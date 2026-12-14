"""Validate and reduce logs. Logs are local, CSVs do not contain paths or system logs."""
import csv
from pathlib import Path
import json
import statistics as st
import math

def read(name):
    lines=Path(name+".log").read_text(encoding="utf-8").splitlines()
    assert not any("ERROR:" in r for r in lines),name
    rows=[json.loads(r[11:]) for r in lines if r.startswith("MATRIX_ROW ")]
    assert rows and all(not r["validation"] and r["native_loaded"] for r in rows),name
    return rows

def write(name,rows):
    fields=list(dict.fromkeys(k for r in rows for k in r))
    with open(name+".csv","w",encoding="utf-8",newline="") as stream:
        writer=csv.DictWriter(stream,fields)
        writer.writeheader()
        writer.writerows(rows)

def reduce_row(r):
    fields="layout fighters mode repeat after_warmup survivors checksum event_hash events helpers pack_us kernel_us copy_us stepped back".split()
    d={k:r[k] for k in fields}
    d.update(r["tick"])
    d.update({k+"_us":v["mean_us"] for k,v in r["phase"].items()})
    return d

def checks(r):
    return tuple(r[k] for k in ("after_warmup","survivors","checksum","events","event_hash"))

def shadow(case):
    r=read(case)[0]
    stats=next(json.loads(l[7:]) for l in Path(case+".log").read_text().splitlines() if l.startswith("SHADOW "))
    assert stats[1]==sum(stats[2:5])
    return dict(case=case,checksum=r["checksum"],event_hash=r["event_hash"],
                calls=stats[0],mismatch=stats[1],missed=stats[2],invalid=stats[3],still_valid=stats[4],first=stats[5])

if __name__=="__main__":
    raw=[]
    stress=[]
    shadows=[]
    side=[]
    tick_records=[]
    for n in (1200,2500,5000,10000):
        for layout in ("dense","ridge"):
            name=f"{layout}-{n}"
            rows=read(name)
            assert len(rows)==6 and len({checks(r) for r in rows})==1
            assert all(r["helpers"]==(40 if r["mode"]=="workers" else 0) for r in rows)
            stress.extend(map(reduce_row,rows))
            assert checks(read("trace-"+name)[0])==checks(rows[0])
            if layout=="ridge":
                shadows.append(shadow("trace-"+name))
                details=read("director-"+str(n))
                assert checks(details[0])==checks(rows[0])
                side.extend(map(reduce_row,details))
            else:
                runs=read("full-"+str(n))
                assert len(runs)==15
                for r in runs:
                    assert checks(r)==checks(rows[0])
                    assert len(r["tick_hashes"])==52 and r["tick_hashes"]==runs[0]["tick_hashes"]
                    tick_records.append(dict(fighters=n,mode=r["mode"],repeat=r["repeat"],
                                             **{"t"+str(i+1):v for i,v in enumerate(r["tick_hashes"])}))
                raw.extend(map(reduce_row,runs))
    for scene in ("guard","ridge","siege"):
        shadows.append(shadow("late-"+scene))
    for name,records in [("full",raw),("baseline",stress),("shadow",shadows),("director",side),("ticks",tick_records)]:
        write(name,records)
