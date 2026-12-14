"""Pass a directory with the four public f7f1363 F9 CSV files."""
from pathlib import Path
import sys,csv,statistics as s
root=Path(sys.argv[1])
rows=[]
prefix='f9-home-2026-12-13-f7f1363-'
def read(name):
    with (root/(prefix+name+'.csv')).open(encoding="utf-8-sig") as f:
        return list(csv.DictReader(f))
for name in ['day-1','day-2','ravens-keep-d3']:
    rows.extend(read(name))
slow=read('slow-frames')
by={(r['capture'],r['seconds_ago']):r for r in rows}
peaks=[f for f in slow if float(f['max_frame_ms'])>100]
peak_rows=[by[f['capture'],f['seconds_ago']] for f in peaks]
stable=[r for r in peak_rows if all(r[k]==r[k+'_end'] for k in ('day','mode','speed')) and not int(r['ticks'])]
defense=[r for r in rows if r['row_type']=='sample' and r['mode']=='defense' and not int(r['mixed'])]
print('worst frames flagged held',sum(int(r['frame_held']) for r in peaks))
for name,group in [('peaks',peak_rows),('same endpoints and no ticks',stable),('defense',defense)]:
    print(name,len(group),'over100',sum(int(r['frames_over_100ms']) for r in group))
    for field in ('jobs','ticks','held_frames','worker_queue_ms','worker_queue_max_ms','backlog_max'):
        v=[float(r[field] or 0) for r in group]
        print(field,'intervals with activity / median / max',sum(t>0 for t in v),s.median(v),max(v))
