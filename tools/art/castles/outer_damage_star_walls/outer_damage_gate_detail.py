"""Fast local gate detail pass for existing registered light/heavy renders (optional).
The full bake already runs outer_damage_gate.install; use this only on an older bake.
"""
import sys
from pathlib import Path
args=dict(a[2:].split('=',1) for a in sys.argv if a.startswith('--') and '=' in a)
source=Path(args['source']).resolve()
base,_=source.read_text().rsplit('\nmaterials()\n',1)
env={'__file__':str(source),'__name__':'__main__'}
exec(compile(base,str(source),'exec'),env)
sys.path.insert(0,str(Path(__file__).resolve().parent))
from outer_damage_gate import install
env['materials']();install(env,int(args['grade']))
s=env['stage']
for catcher in s.catchers:catcher.hide_render=True
s.sheet.camera_and_light(s.scene,samples=12);s.scene.cycles.use_denoising=False
s.sheet.render(s.scene,args['out']);print('DONE',args['out'])
