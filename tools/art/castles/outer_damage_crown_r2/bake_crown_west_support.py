"""Actual isolated Crown west flank tower and fractured grounded footing.

World crop coordinates use the canonical castle camera. This is an authored
static flank tower, not one of the eight paired-gate actors. Keep its original
seed/geometry, remove unsupported ivy by rendering only leaves attached to it,
then add a small physical fractured buttress and low west-side rubble.
"""
import math,random,sys
from pathlib import Path
import bpy
from mathutils import Vector

a=dict(w[2:].split('=',1) for w in sys.argv if w.startswith('--') and '=' in w)
source=Path(a['source']).resolve();definition,_=source.read_text().rsplit('\nmaterials()\n',1)
needle='    for i, t in enumerate(PLAN["towers"]):'
assert definition.count(needle)==1
definition=definition.replace(needle,needle+"""
        if not (t['key']=='flank' and abs(t['x']+1592)<.01 and abs(t['y']-832)<.01):
            continue""")
env={'__file__':str(source),'__name__':'__main__'}
exec(compile(definition,str(source),'exec'),env)
env['materials']()
env['towers']()   # retains canonical original enumeration/seed
env['ivy']()      # only FACES of the one physically present tower
M=env['M'];stage=env['stage'];scene=stage.scene
for catcher in stage.catchers:catcher.hide_render=True
stage.sheet.camera_and_light(scene,samples=int(a.get('samples','12')))
scene.cycles.use_denoising=False
# Exact camera world rectangle: [-1664,350,144,264], output 216×396.
x0,y0,x1,y1=-1664+1860,350+680,-1520+1860,614+680
scene.render.use_border=True;scene.render.use_crop_to_border=True
scene.render.border_min_x=x0/2320;scene.render.border_max_x=x1/2320
scene.render.border_min_y=1-y1/2240;scene.render.border_max_y=1-y0/2240
output=Path(a['out']);output.mkdir(parents=True,exist_ok=True)
if a.get('only-support')!='1':
    stage.sheet.render(scene,str(output/'west_actor.png'))
    env['look'].finish(output/'west_actor.png',output/'west_actor.png',contrast=1.2,saturation=1.05)

if a.get('only-actor')!='1':
    # The tower's canonical battered plinth reaches z=0. Place irregular thick
    # stone fragments against that existing footing, not a new blocking curtain.
    # Eastward passage remains clear; the larger chipped buttress sits to west.
    sys.path.insert(0,str(Path(__file__).resolve().parent))
    from crown_west_footing import add_crown_west_footing
    add_crown_west_footing(env)
    stage.sheet.render(scene,str(output/'west_support.png'))
    env['look'].finish(output/'west_support.png',output/'west_support.png',contrast=1.2,saturation=1.05)
    (output/'west_support_rect.json').write_text('{"world_rect":[-1664,350,144,264],"pixels":[216,396],"tower_center":[-1592,832],"projection_density":1.5}\n')
    print('DONE canonical Crown west flank actor and fractured support at ground')
else:
    print('DONE original Crown west flank physical actor')
