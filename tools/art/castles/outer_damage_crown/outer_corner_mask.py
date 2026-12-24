"""Render exact integral corner silhouettes; the broad picking envelope includes live walls."""
import sys
from pathlib import Path
args=dict(a[2:].split('=',1) for a in sys.argv if a.startswith('--') and '=' in a)
src=Path(args['source']).resolve();base,_=src.read_text().rsplit('\nmaterials()\n',1)
env={'__file__':str(src),'__name__':'__main__'};exec(compile(base,str(src),'exec'),env)
env['materials']();env['PLAN']['towers']=[t for t in env['PLAN']['towers'] if t['key']=='corner']
env['towers']()
s=env['stage'];bpy=env['bpy']
mask=bpy.data.materials.new('coverage only');mask.use_nodes=True
tree=mask.node_tree;tree.nodes.clear()
light=tree.nodes.new('ShaderNodeEmission');tree.links.new(light.outputs[0],tree.nodes.new('ShaderNodeOutputMaterial').inputs['Surface'])
s.scene.view_layers[0].material_override=mask
for catcher in s.catchers:catcher.hide_render=True
s.sheet.camera_and_light(s.scene,samples=4);s.scene.cycles.use_denoising=False
s.sheet.render(s.scene,args['out']);print('DONE',args['out'])
