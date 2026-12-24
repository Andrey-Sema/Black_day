"""One sparse physical scene, two real RGBA outputs; no full fortress mesh."""
from pathlib import Path
import json,sys
a=dict(s[2:].split('=',1) for s in sys.argv if s.startswith('--') and '=' in s)
source=Path(a['source']).resolve()
base,_=source.read_text().rsplit('\nmaterials()\n',1)
env={'__file__':str(source),'__name__':'__main__'}
exec(compile(base,str(source),'exec'),env)
sys.path.insert(0,str(Path(__file__).resolve().parent))
from star_r5_endcaps import add_endcaps
requests=json.loads(Path(a['endcaps']).read_text())['sites']
env['materials']()
stage=env['stage'];scene=stage.scene
common=add_endcaps(env,requests,'preview','low',include_bottom=False)
for o in stage.catchers:o.hide_render=True
stage.sheet.camera_and_light(scene,samples=int(a.get('samples','12')))
scene.cycles.use_denoising=False
out=Path(a['out']);out.mkdir(parents=True,exist_ok=True)
stage.sheet.render(scene,str(out/'endcaps_low.png'))
tall=add_endcaps(env,requests,'preview','tall')
stage.sheet.render(scene,str(out/'endcaps_isolated.png'))
print('Sparse Star endcap objects:',len(common),len(tall),'real RGBA outputs at',scene.render.resolution_x,scene.render.resolution_y,flush=True)
