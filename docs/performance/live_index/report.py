import csv,json,pathlib,statistics as stats,re
folder=pathlib.Path("results")
rows=[]
proof=[]
for file in sorted(folder.glob("rel-*.jsonl")):
    name=file.stem[4:]
    if name.startswith("smoke"):continue
    for line in file.read_text().splitlines():
        r=json.loads(line)
        head={key:value for key,value in r.items() if key not in ['digest','rows']}
        if r['digest']:
            proof.append(dict(series=name,**head,digest=r['digest']))
        for row in r['rows']:
            out=dict(series=name,**head)
            for key,v in row.items():
                if isinstance(v,dict):
                    for metric,sample in v.items():out[key+'_'+metric]=sample
                else:out[key]=v
            rows.append(out)
def save(name,data):
    if data:
        with (folder/name).open('w',newline='') as f:
            w=csv.DictWriter(f,fieldnames=data[0].keys(),lineterminator='\n')
            w.writeheader();w.writerows(data)
def show(group,labels):
    subset=[r for r in rows if re.fullmatch(group,r['series'])]
    if not subset:return
    print(group,labels)
    for scene,count in sorted(set((r['layout'],r['n']) for r in subset)):
        filt=[r for r in subset if r['layout']==scene and r['n']==count]
        assert len(set((r['initial'],r['checksum'],r['warmup'],r['ticks']) for r in filt))==1
        ab=[[r for r in filt if r['label']==k] for k in labels]
        if not ab[0] or len(ab[0])!=len(ab[1]):continue
        print(scene,count,'n=',len(ab[0]),end=' ')
        for col in ['pack_mean_us','kernel_mean_us','sync_mean_us','separation_mean_us','move_mean_us','step_mean_us','step_p95_us','step_p99_us']:
            x,y=[stats.median(i[col] for i in section) for section in ab]
            pct=f"{(y/x-1)*100:+.1f}" if x!=0 else '—'
            win=sum(i[col]>j[col] for i,j in zip(*ab))
            print(f"{x/1000:.3f}→{y/1000:.3f} ({pct};{win})",end=' ')
        print()
if __name__=='__main__':
    save("timings.csv",rows); save("proof.csv",proof)
    for regex,comparisons in [(r"screen[1-3]",("ac","ab","cd","ad","bd")),(r"hold[1-3]",("aq","ax","xy","ay")),(r"long[1-5]",("ac","ab","cd","ad","bd")),(r"carry[1-3]",("aq","ax","xy","ay"))]:
        for pair in comparisons:show(regex,pair)
    print(len(rows),"rows",len(proof),"signatures")
