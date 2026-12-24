"""Record an already-issued root art grade against a verified exact variant."""
from argparse import ArgumentParser
from pathlib import Path
from hashlib import sha256
import csv,json
from score_gate import CRITERIA,receipt

def run():
    p=ArgumentParser()
    p.add_argument('checkpoint',type=Path,help='directory with audit + resolved manifest')
    p.add_argument('kind')
    p.add_argument('faction',choices=('erenwald','sarven'))
    p.add_argument('expected_receipt')
    p.add_argument('votes',help='14 root-issued integers separated by commas, never guessed')
    p.add_argument('--evidence',required=True)
    p.add_argument('--reason',default='',help='explicit hard rejection if root supplied one')
    p.add_argument('--scores',type=Path,required=True)
    a=p.parse_args()
    votes=[int(x) for x in a.votes.split(',')]
    assert len(votes)==14 and all(0<=v<=10 for v in votes)
    records=json.loads((a.checkpoint/'audit.json').read_text())['appearances']
    r=next(r for r in records if r['kind']==a.kind and r['faction']==a.faction)
    q=next(r for r in json.loads((a.checkpoint/'resolved-manifest.json').read_text()) if r['kind']==a.kind and r['faction']==a.faction)
    provided=receipt(r)
    assert provided.startswith(a.expected_receipt) and len(a.expected_receipt)>=8
    fs={n:v for z in r['records'] for n,v in z['files'].items()}
    assert len(fs)==12 and r['technical_pass'] and r['frames_checked']==144
    root=a.checkpoint/q['directory']
    assert all(sha256((root/n).read_bytes()).hexdigest()==f['sha256'] for n,f in fs.items())
    old=[]
    if a.scores.exists():
        with a.scores.open(newline='') as fo:
            old=list(csv.DictReader(fo))
    old=[v for v in old if (v['kind'],v['faction'])!=(a.kind,a.faction)]
    old.append({'kind':a.kind,'faction':a.faction,'receipt':provided,
                **dict(zip(CRITERIA,votes)), 'hard_reject':a.reason,'evidence':a.evidence})
    with a.scores.open('w',newline='') as fo:
        w=csv.DictWriter(fo,fieldnames=('kind','faction','receipt',*CRITERIA,'hard_reject','evidence'))
        w.writeheader()
        w.writerows(sorted(old,key=lambda r:(r['kind'],r['faction'])))
    print(a.faction,a.kind,sum(votes),provided,'verified 12/12 exact PNG SHA')

if __name__=='__main__':
    run()
