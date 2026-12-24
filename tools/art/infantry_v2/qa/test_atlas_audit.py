"""Pure synthetic tests; these are not art acceptance evidence."""
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
import json
import numpy as np
from PIL import Image
from atlas_audit import Audit, SIDE, AXIAL, VIEWS, FACES, HEIGHT, WIDTH
from atlas_audit import sheets, unit_table

def sample(row, col):
    body=np.zeros((HEIGHT,WIDTH,4),dtype=np.uint8)
    mask=np.zeros_like(body)
    def rect(x0,y0,x1,y1,c, weight=0):
        body[y0:y1,x0:x1]=(c[0],c[1],c[2],255)
        mask[y0:y1,x0:x1]=(weight,0,0,255)
    rect(52,110,62,122,(54,42,31))
    rect(66,110,76,122,(55,43,33))
    shift=0 if row in ('idle','ready','reload') else col-3
    rect(55+shift,48,72+shift,104,(84,92,101),255)
    rect(53,98,75,111,(72,65,61))
    rect(72+shift,70-col,85+shift,76-col,
         (123 if row=='attack2' else 87,66,42))
    if row=='attack2':
        rect(29+shift,76,52+shift,87,(123,77,20))
    return body,mask

def write_bundle(folder, kind='swordsman', breaks=()):
    folder.mkdir(parents=True,exist_ok=True)
    for v in VIEWS:
        for variant in (False,True):
            n=('attack2',) if variant else SIDE if v=='side' else AXIAL
            prefix='unit_'+kind+FACES[v]+('_attack2' if variant else '')
            p,q=[Image.new('RGBA',(WIDTH*6,HEIGHT*len(n))) for unused in range(2)]
            for i,row in enumerate(n):
                for j in range(6):
                    b,m=sample('idle' if row=='reload' else row,
                               0 if 'duplicate' in breaks and row=='attack2' else j)
                    if v=='front' and row=='attack' and j==1:
                        if 'alpha' in breaks: m[48,60,3]=55
                        if 'blue' in breaks: m[48,60,2]=10
                        if 'clip' in breaks: b[1,50]=m[1,50]=(0,0,0,255)
                    p.paste(Image.fromarray(b),(j*WIDTH,i*HEIGHT))
                    q.paste(Image.fromarray(m),(j*WIDTH,i*HEIGHT))
            p.save(folder/(prefix+'_atlas.png'))
            q.save(folder/(prefix+'_mask.png'))

def sample_pose(path, wrong=False):
    b={'pelvis':[0,0,.9],'foot.R':[-.18,0,.13],'foot.L':[.18,0,.13]}
    h=[{**b,'pelvis':[0,0,.99 if wrong else .9-(.16,.12,.07,.04,.01,0)[i]]} for i in range(6)]
    path.write_text(json.dumps({'idle':[b]*6,'hit':h,'source_sha256':None}))
    return path

class QA(unittest.TestCase):
    def test_valid_and_repeat(self):
        with TemporaryDirectory() as td:
            root=Path(td)
            write_bundle(root)
            pose=sample_pose(root/'test.json')
            a=Audit('erenwald','swordsman',root)
            one=a.run(pose)
            two=Audit('erenwald','swordsman',root).run(pose)
            self.assertEqual(one,two)
            self.assertTrue(one['technical_pass'],one)
            self.assertEqual(one['frames_checked'],144)
            b=Audit('sarven','swordsman',root)
            b.run(pose)
            self.assertEqual(len(sheets({'erenwald':a,'sarven':b},root/'sheets')),3)
    def test_attack_type_comes_from_pinned_table(self):
        with TemporaryDirectory() as td:
            root=Path(td)
            t=root/'units.csv'
            t.write_text('# pinned rules\npavise,special,3,melee,178\narcher,shooters,2,ranged,79\n')
            table=unit_table(t)
            self.assertFalse(table['pavise'])
            self.assertTrue(table['archer'])
            write_bundle(root,kind='pavise')
            pose=sample_pose(root/'test.json')
            r=Audit('erenwald','pavise',root,ranged=table['pavise']).run(pose)
            self.assertTrue(r['technical_pass'],r)
            self.assertFalse(r['ranged'])
            for v in VIEWS:
                n=next(z for z in r['records'] if z['view']==v and z['variant']==0)
                self.assertEqual(n['rows']['reload']['distinct_rgba'],n['rows']['idle']['distinct_rgba'])

    def test_negatives(self):
        with TemporaryDirectory() as td:
            root=Path(td)
            write_bundle(root,breaks=('alpha','blue','clip','duplicate'))
            pose=sample_pose(root/'test.json',wrong=True)
            one=Audit('erenwald','swordsman',root).run(pose)
            self.assertFalse(one['technical_pass'])
            reasons=' '.join(x['detail'] for x in one['flags'] if x['severity']=='error')
            for token in ('alpha differs','nonzero blue','transparent border','different rendered frames','pelvis rises'):
                self.assertIn(token,reasons)

if __name__=='__main__':
    unittest.main()
