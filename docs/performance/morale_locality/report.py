from pathlib import Path
import re,json,csv,statistics,collections
out=Path("results")
stream=[]
proof=[]
for f in sorted(out.glob("rel-*.jsonl")):
    tag=f.stem[4:]
    if tag=="smoke":continue
    for line in f.read_text().splitlines():
        r=json.loads(line)
        base={k:v for k,v in r.items() if k not in ("rows","digest")}
        if r['digest']:
            proof.append(dict(series=tag,**base,digest=r['digest']))
            continue
        for at,result in enumerate(r['rows']):
            row=dict(series=tag,**base,at=at,role=result["label"],calls=result["adjacent_calls"])
            for name in ["step","morale","move"]:
                for metric in ["mean_us","p50_us","p95_us","p99_us"]:
                    row[f'{name}_{metric}']=result[name].get(metric,"")
            stream.append(row)
def save(name, rows):
    if rows:
        with (out/name).open('w',newline='') as f:
            w=csv.DictWriter(f,fieldnames=rows[0].keys(),lineterminator='\n')
            w.writeheader();w.writerows(rows)
def compare(pattern,labels):
    selected=[r for r in stream if re.fullmatch(pattern,r['series'])]
    print(pattern,labels)
    for scene,n in sorted(set((r['layout'],r['n']) for r in selected)):
        s=[r for r in selected if (r['layout'],r['n'])==(scene,n)]
        assert len(set((r['initial'],r['checksum'],r['warmup'],r['ticks']) for r in s))==1
        ab=[[r for r in s if (r['at']==j if labels=="aa" else r['role']==label)] for j,label in enumerate(labels)]
        if not ab[0] or len(ab[0])!=len(ab[1]):continue
        print(f"{scene} {n} x{len(ab[0])}",end="   ")
        for m in ['morale_mean_us','move_mean_us','step_mean_us','step_p95_us','step_p99_us']:
            if ab[0][0][m]=="":print('n/a', end='  ');continue
            a,b=[statistics.median(r[m] for r in group) for group in ab]
            win=sum(x[m]>y[m] for x,y in zip(*ab))
            print(f'{a/1000:.3f}→{b/1000:.3f} ({100*(b/a-1):+.1f}%;{win})',end='  ')
        print()
compare('(m|xl)[1-3]','ac')
compare('long[1-6]','ac')
compare('noise[1-6]','aa')
compare('aaLong','aa')
for k in ['ac','ab','cd','ad']: compare('factor[1-6]',k)
compare('cross[1-5]','ac')
compare('dense[1-5]','cd')
compare('null[24]','aa')
if __name__=="__main__":
    save("release.csv",stream)
    save("release-proof.csv",proof)
print(len(stream),"observations",len(proof),"proofs",sum(r['warmup']+r['ticks'] for r in proof),"ticks")

# Two copies per role are nested in one process; do not count them as independent runs.
for metric in ("step_mean_us", "step_p95_us", "step_p99_us"):
    blocks=[]
    for i in range(1,6):
        pair=[r for r in stream if r['series']==f"cross{i}" and r['layout']=='ridge']
        if not pair:
            continue
        assert len(pair)==4 and "".join(r['role'] for r in pair) in ('acca','caac')
        blocks.append([statistics.median(r[metric] for r in pair if r['role']==role) for role in 'ac'])
    if blocks:
        a,b=map(statistics.median,zip(*blocks))
        print("Ridge 300, blocked",metric,a,b,100*(b/a-1),sum(x>y for x,y in blocks),len(blocks))
