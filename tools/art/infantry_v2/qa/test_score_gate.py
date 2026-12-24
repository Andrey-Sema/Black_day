"""Synthetic test of strict, hash-tied acceptance on complete faction pairs."""
import unittest
from score_gate import CRITERIA, calculate, receipt

def report(faction,passes=True, frames=144):
    return {'kind':'pikeman','faction':faction,'frames_checked':frames,'technical_pass':passes,
            'records':[{'files':{'atlas.png':{'sha256':('1' if faction=='erenwald' else '2')*64}}}]}

def grades(v,all_equal=9):
    return {**dict.fromkeys(CRITERIA,str(all_equal)), 'kind':v['kind'], 'faction':v['faction'],
            'receipt':receipt(v),'evidence':'sampled complete clothed and silhouette panels, poses'}

class StrictGate(unittest.TestCase):
    def setUp(self):
        self.a=report('erenwald')
        self.b=report('sarven')
        self.ab={('pikeman','erenwald'):self.a,('pikeman','sarven'):self.b}
        self.scores=[grades(self.a),grades(self.b)]
    def test_exactly_floor_and_pair(self):
        for k in ('form','materials','canon','readability_mask','role_049','faction_049_gray'):
            self.scores[1][k]='8'
        x=calculate(self.ab,self.scores)
        self.assertEqual(x['troop_types_accepted'],1)
        self.assertEqual(x['appearances'][1]['total'],120)
        self.assertEqual(calculate(self.ab,self.scores[:1])['troop_types_accepted'],0)
    def test_critical_and_stale(self):
        self.scores[0]['pelvis']='8'
        self.scores[1]['receipt']='invalid'
        x=calculate(self.ab,self.scores)
        self.assertEqual(x['troop_types_accepted'],0)
        self.assertIn('critical anatomy criterion below 9',x['appearances'][0]['reasons'])
        self.assertIn('stale atlas visual review',x['appearances'][1]['reasons'])
    def test_negative_or_review_only(self):
        self.scores[0]['hard_reject']='unattached prop in rear climb'
        self.b['frames_checked']=143
        x=calculate(self.ab,self.scores)
        self.assertEqual(x['troop_types_accepted'],0)
        self.assertIn('unattached prop in rear climb',x['appearances'][0]['reasons'])
        self.assertIn('technical not complete',x['appearances'][1]['reasons'])

if __name__=='__main__':
    unittest.main()
