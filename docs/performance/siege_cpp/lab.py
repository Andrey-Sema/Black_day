"""Run from a clean d1213fc5 checkout after a Godot import. Only the new copy is modified."""
from pathlib import Path
import re,shutil,sys,subprocess
src=Path.cwd()
assert subprocess.check_output(["git","rev-parse","HEAD"],text=True).strip()=="d1213fc5bc0598652546c96e21befd9894e5b1e5"
out=Path(sys.argv[1]).resolve()
out.mkdir()
shutil.copytree(src/'src',out/'src')
for x in ['bin','data','tools','project.godot','icon.svg','assets','scenes']:
 if (src/x).exists(): (out/x).symlink_to(src/x)
(out/'.godot').mkdir()
for x in ('extension_list.cfg','global_script_class_cache.cfg','uid_cache.bin'):
 shutil.copy(src/'.godot'/x,out/'.godot'/x)
(out/'.godot/imported').symlink_to(src/'.godot/imported')
shutil.copy(Path(__file__).with_name('audit.gd'),out/'audit.gd')
def replace(f,a,b):
 p=out/'src/sim'/f
 s=p.read_text()
 assert s.count(a)==1,(f,a)
 p.write_text(s.replace(a,b))
replace('soldier_batch.gd','static var enabled: bool = true','static var enabled: bool = true\nstatic var bypass: int = 0\nstatic var audit: Dictionary = {}\n\nstatic func count_call(label: String) -> void:\n\taudit[label] = DataConvert.to_int(audit.get(label), 0) + 1')
replace('soldier_batch.gd','return world.siege == null and world.water == null and world.front == null','return bypass == 2 or ((bypass == 1 or world.siege == null) and world.water == null and world.front == null)')
for f,names in [('siege/siege_battle','unit_goal unit_step melee_possible anchor_step anchor_goal'), ('siege/field_works','detour strike'),('siege/wall_assault','strike'),('systems/combat','shot_clear melee_attack fire'), ('systems/unit_ai','update _nearest_in_grid_reference'),('systems/movement','_apply_pushes'),('soldier_batch','retire update')]:
 for name in names.split():
  file=f+'.gd'
  sig=re.search(r'^(?:static )?func '+name+r'\(.*?\) -> [^:\n]+:\n',(out/'src/sim'/file).read_text(),re.M|re.S).group()
  replace(file,sig,sig+'\tSoldierBatch.count_call("'+f.split('/')[-1]+'.'+name+'")\n')
replace('native_bridge.gd','\t\tpushes[i] = found[i]\n\treturn true','\t\tpushes[i] = found[i]\n\tSoldierBatch.count_call("separation_ok")\n\treturn true')
# Log the rejected best candidates on the unchanged path, before any movement.
anchor='\t\tif world.siege != null and not world.siege.melee_possible(unit, other):\n'
replace('systems/unit_ai.gd',anchor,anchor+'''\t\t\tif SoldierBatch.bypass == 0 and ((unit.id == 184 and world.tick == 346) or (unit.id == 697 and world.tick == 1) or (unit.id == 319 and world.tick == 131)):
				print("REJECT ", JSON.stringify({"n":world.units.size(),"tick":world.tick,"id":unit.id,"candidate":other.id,"z":unit.z,"their_z":other.z,"blocked":world.siege.fortress.blocks_line(unit.pos,other.pos,unit.z)}))
''')
fixture=Path('tools/profile_sim.gd').read_text()
assert fixture.count('section.hp = 0')==1
(out/'valid.gd').write_text(fixture.replace('section.hp = 0','siege.damage_wall(world, section, section.hp)'))
