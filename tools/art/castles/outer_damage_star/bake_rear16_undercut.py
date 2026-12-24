"""Selective physical rear16 heavy replacement using verified immutable actor depths."""
import json
import sys
from pathlib import Path

a = dict(word[2:].split('=', 1) for word in sys.argv if word.startswith('--') and '=' in word)
assert (a.get('castle'),a.get('state'),a.get('gates')) == ('2','heavy','rear16')
script=Path(a['base-bake']).resolve()
recipes=Path(a['recipes']).resolve()
sys.path[:0]=[str(script.parent),str(Path(__file__).resolve().parent),str(recipes)]

import gate_deck_cavity as cavity
import outer_damage_gate

old=outer_damage_gate.install

def gate_install(env, grade, detail=True):
    cavity.install(old,env,grade,detail)

outer_damage_gate.install=gate_install
text=script.read_text()
key="        picture(static,output/f'wall_{state}.png')"
assert text.count(key)==1
inject="""
        cavity_objects={o for o in static if any(
            m is not None and m.name.startswith(('Star rear16 broken core','Star rear16 broken fragments'))
            for m in o.data.materials)}
        assert cavity_objects, 'identified physical cavity models'
        exposed_z=depth(cavity_objects)
        exposed=np.rint(255*(np.isfinite(exposed_z)&(exposed_z<=wall_z+.065)).mean(axis=-1)).astype(np.uint8)
        assert int(np.count_nonzero(exposed))>=150, ('visible raw cavity',int(np.count_nonzero(exposed)))
        np.savez_compressed(output/'rear16-cavity-mask.npz',visible=exposed)
        print('STAR rear16 exposed samples',int(np.count_nonzero(exposed)),flush=True)
"""
text=text.replace(key,inject+key)
try:
    # Use the original, byte-confirmed renderer source for the actor signature.
    # Only the static gate builder and the audit ray instrumentation are changed.
    scope={'__file__':str(script),'__name__':'__main__'}
    exec(compile(text,str(script),'exec'),scope)
    report=scope['env']['star_rear16_cavity_geometry']
    p=Path(a['out'])/'rear16'/'rear16-cavity-geometry.json'
    p.write_text(json.dumps(report,indent=2)+'\n')
finally:
    outer_damage_gate.install=old
