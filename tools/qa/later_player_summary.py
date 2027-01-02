#!/usr/bin/env python3
"""Summarize actual LATER_CASE JSON logs; never count excluded/partial as terminal."""
import argparse
import collections
import json
import pathlib


def rows(path):
    for line in pathlib.Path(path).read_text().splitlines():
        if line.startswith('LATER_CASE '):
            yield json.loads(line[len('LATER_CASE '):])


def merge_counts(cases,key):
    out=collections.Counter()
    for row in cases:
        out.update(row.get(key,{}))
    return dict(sorted(out.items()))


def summary(cases):
    expected=merge_counts(cases,'expected_refusals'); unexpl=merge_counts(cases,'unexplained_refusals'); accepted=merge_counts(cases,'accepted'); refused=merge_counts(cases,'refused')
    elapsed_tick=sum(x.get('tick',0) for x in cases); native_tick=sum(x.get('native_ticks',0) for x in cases)
    prep=collections.Counter(x['action'] for row in cases for x in row.get('prep',[]) if x['accepted'])
    prep_ref=collections.Counter(x['notice'] for row in cases for x in row.get('prep',[]) if not x['accepted'])
    return {'cases':len(cases),'statuses':dict(collections.Counter(x['status'] for x in cases)),'admission':dict(collections.Counter(x['admission'] for x in cases)), 'execution':dict(collections.Counter(x.get('execution','not_run') for x in cases)), 'replay':dict(collections.Counter(x.get('replay','not_run') for x in cases)), 'receipt':dict(collections.Counter(x.get('receipt','not_run') for x in cases)), 'prep_accepted':sum(x.get('prep_accepted',0) for x in cases), 'prep_refused':sum(x.get('prep_refused',0) for x in cases), 'prep_types':dict(prep), 'prep_reasons':dict(prep_ref), 'accepted_orders':sum(accepted.values()), 'refused_orders':sum(refused.values()), 'accepted_types':accepted, 'refused_types':refused, 'expected_refusal_reasons':expected, 'unexplained_refusal_reasons':unexpl, 'dropped':sum(x.get('dropped',0) for x in cases), 'ticks':elapsed_tick, 'native_ticks':native_tick, 'valid_proof_count':sum(str(x.get('proof','')).startswith('defense-') for x in cases), 'sources':len({x.get('source_sha') for x in cases}), 'scenes':dict(collections.Counter(x.get('scene','unknown') for x in cases)), 'days':dict(collections.Counter(x.get('day','unknown') for x in cases)), 'night_cases':sum(bool(x.get('night')) for x in cases), 'field_wall_cases':sum(x.get('field_walls',0)>0 for x in cases), 'field_tower_cases':sum(x.get('field_towers',0)>0 for x in cases)}


def main():
    p=argparse.ArgumentParser(); p.add_argument('logs',nargs='+'); p.add_argument('--out'); args=p.parse_args()
    cases=[]
    for path in args.logs: cases.extend(rows(path))
    ids=[x['id'] for x in cases]
    assert len(set(ids))==len(ids), 'Duplicate case IDs in input logs; pilot/full run should remain separate'
    stats={'total':summary(cases), 'policies':{p:summary([x for x in cases if x.get('policy')==p]) for p in ('gate','support','works')},'issues':[]}
    for row in cases:
        if row['status'] in ('checkpoint','terminal'): continue
        stats['issues'].append({'id':row['id'],'status':row['status'],'detail':row.get('detail',''),'refusal':row.get('refusal',''),'drop':row.get('drop_reason',''),'tick':row.get('tick',0),'native_ticks':row.get('native_ticks',0),'replay':row.get('replay','not_run'),'unexplained_orders':[x for x in row.get('orders',[]) if not x['accepted'] and not x['local'] and not x['visible']]})
    if args.out: pathlib.Path(args.out).write_text(json.dumps(stats,ensure_ascii=False,indent=2)+'\n')
    print(json.dumps(stats,ensure_ascii=False,indent=2))

if __name__=='__main__':main()
