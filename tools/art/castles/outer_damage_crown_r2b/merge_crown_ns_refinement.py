"""Combine the actual northern refinement with the already accepted south.

The initial N/S sparse bake remains frozen. No actual source is regenerated
or modified by this packaging step. The three north files come exclusively
from the explicitly refined sparse render, the three south files remain
exact previous native output bytes.
"""
import argparse,hashlib,json,shutil
from pathlib import Path

def main():
    a=argparse.ArgumentParser()
    for k in ('initial','north','out'):a.add_argument('--'+k,type=Path,required=True)
    f=a.parse_args();f.out.mkdir(parents=True,exist_ok=True)
    n=json.loads((f.north/'crown-ns-r2b-source.json').read_text())
    initial=json.loads((f.initial/'crown-ns-r2b-source.json').read_text())
    assert 'south' in initial and 'south' not in n and n['geometry']['north']['irregular_face_fragments']==8
    assert initial['geometry']['south']==n['geometry']['south']
    out={'north':n['north'],'south':initial['south'],'geometry':{
        'north':n['geometry']['north'],'south':initial['geometry']['south']}}
    for s,folder in (('north',f.north),('south',f.initial)):
        for name in ('before.png','after.png','physical.npz'):
            src=folder/f'{s}_{name}';dest=f.out/src.name
            shutil.copy2(src,dest)
            assert hashlib.sha256(src.read_bytes()).digest()==hashlib.sha256(dest.read_bytes()).digest()
    (f.out/'crown-ns-r2b-source.json').write_text(json.dumps(out,indent=2)+'\n')
    print('Northern real refined crop + original southern physical source, six exact bytes copies')
if __name__=='__main__':main()
