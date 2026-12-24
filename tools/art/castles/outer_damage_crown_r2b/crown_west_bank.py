"""Exact bank-only Crown large west flank geometry used by its proven isolated PNG."""
from crown_west_footing import add_crown_west_footing

CX,CY=-1592,832

def add_crown_west_bank(env):
    """Canonical static flank + only ivy attached to it + existing physical footing."""
    scene=env['stage'].scene;before=set(scene.objects)
    i,t=next((i,t) for i,t in enumerate(env['PLAN']['towers'])
             if t['key']=='flank' and (t['x'],t['y'])==(CX,CY))
    assert (t['r'],t['h'],t['top'],t['shape'])==(46,150,'cone','round')
    b=env['builder'](CX,CY,seed=200+i,bevel=.35)
    spec={k:t[k] for k in ('shape','r','h','top')}
    design=dict(env['D'],roof=t.get('roof',env['D']['roof']))
    tip=env['C']['tower'](b,env['M'],design,spec,(0,1),True,False)
    env['pennon'](b,tip[2]-env['C']['POLE'],1.0)
    env['done'](b)
    prior=env['FACES'][:]
    try:
        env['FACES'][:]=[((CX,-CY,t['r']),None,0,t['h']-14)]
        env['ivy']()
    finally:
        env['FACES'][:]=prior
    add_crown_west_footing(env)
    return {o for o in set(scene.objects)-before if o.type=='MESH'}
