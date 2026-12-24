"""Count accepted troop TYPES, never mere technical variants. No invented marks."""
from argparse import ArgumentParser
from hashlib import sha256
from pathlib import Path
import csv
import json

FACTIONS=('erenwald','sarven')
CRITERIA=(
    'pelvis','proportions','joints','grip','form','materials','close_detail',
    'role_049','faction_049_gray','canon','individuality','animation',
    'readability_mask','delivery',
)
HARD_FLOOR=9
STANDARD_FLOOR=7
TOTAL_FLOOR=120

def receipt(v):
    """Different staged revisions cannot share an earlier manual score."""
    return sha256(json.dumps(
        sorted((name, meta['sha256'])
                  for pack in v['records'] for name,meta in pack['files'].items()),
        separators=(',',':'),ensure_ascii=True,
    ).encode()).hexdigest()

def calculate(audits,rows):
    assessed={}
    for row in rows:
        key=row['kind'],row['faction']
        if key in assessed:
            raise ValueError(f'duplicate visual review: {key}')
        assessed[key]=row
    results=[]
    for key, report in sorted(audits.items()):
        kind,faction=key
        r=assessed.get(key)
        record={'kind':kind,'faction':faction,'technical':report['technical_pass'],
                'exact_144':report['frames_checked']==144,
                'receipt':receipt(report),'total':None,'accepted':False}
        reasons=[]
        if not record['technical'] or not record['exact_144']:
            reasons.append('technical not complete')
        if not r:
            reasons.append('no visual review')
        elif r['receipt']!=record['receipt']:
            reasons.append('stale atlas visual review')
        else:
            try:
                votes=[int(r[c]) for c in CRITERIA]
            except (TypeError,ValueError,KeyError):
                reasons.append('14 integer grades required')
                votes=[]
            if votes:
                if min(votes)<0 or max(votes)>10:
                    reasons.append('grades must be 0–10')
                record['total']=sum(votes)
                if record['total']<TOTAL_FLOOR:
                    reasons.append('below 120/140')
                if min(votes[:4])<HARD_FLOOR:
                    reasons.append('critical anatomy criterion below 9')
                if min(votes[4:])<STANDARD_FLOOR:
                    reasons.append('noncritical criterion below 7')
            if r.get('hard_reject','').lower().strip() not in ('','no','false','0'):
                reasons.append(r['hard_reject'])
            if not r.get('evidence','').strip():
                reasons.append('no manual inspection evidence note')
        record['reasons']=reasons
        record['accepted']=not reasons
        results.append(record)
    by={(r['kind'],r['faction']):r for r in results}
    verdicts={kind: all(by.get((kind,f),{}).get('accepted',False) for f in FACTIONS)
              for kind in sorted({r['kind'] for r in results})}
    return {'troop_types_accepted':sum(verdicts.values()),'types':verdicts,'appearances':results}

def run():
    p=ArgumentParser(description=__doc__)
    p.add_argument('audit',type=Path,nargs='+')
    p.add_argument('--scores',type=Path)
    p.add_argument('--template',type=Path)
    p.add_argument('--out',type=Path,required=True)
    a=p.parse_args()
    audited={}
    for f in a.audit:
        for v in json.loads(f.read_text())['appearances']:
            audited[v['kind'],v['faction']]=v
    if a.template:
        with a.template.open('w',newline='') as fo:
            w=csv.DictWriter(fo,fieldnames=('kind','faction','receipt',*CRITERIA,'hard_reject','evidence'))
            w.writeheader()
            for key,v in sorted(audited.items()):
                w.writerow({'kind':key[0],'faction':key[1],'receipt':receipt(v)})
    if a.scores:
        with a.scores.open(newline='') as f:
            scores=list(csv.DictReader(f))
    else:
        scores=[]
    verdict=calculate(audited,scores)
    a.out.write_text(json.dumps(verdict,indent=2,ensure_ascii=False,sort_keys=True)+'\n')
    print(f"{verdict['troop_types_accepted']}/{len(verdict['types'])} troop types accepted; "
          f"{len(verdict['appearances'])} variants in evidence")

if __name__=='__main__':
    run()
