"""Run from the parent of a disposable, imported project copy named lab."""
from pathlib import Path
import os
os.chdir("lab")
def edit(filename, pairs):
 p=Path(filename)
 s=p.read_text()
 for a,b in pairs:
  assert a in s, (filename,a)
  s=s.replace(a,b,1)
 p.write_text(s)
edit("project.godot",[('[application]', '[application]\nrun/main_loop_type="ResearchMatrix"')])
edit("export_presets.cfg",[('tests/*,tools/*,','tests/*,')])
edit("src/sim/native_bridge.gd",[
 ('var _kernels:', 'var probe: Callable\nvar _kernels:'),
 ('var units := world.units','probe.call(0)\n\tvar units := world.units'),
 ('var found:','probe.call(1)\n\tvar found:'),
 ('if found.size()', 'probe.call(2)\n\tif found.size()'),
 ('pushes[i] = found[i]', 'pushes[i] = found[i]\n\tprobe.call(3)')])
edit("tools/profile_performance_matrix.gd",[
 ('_units > 2400', '_units > 10000'),
 ('extends SceneTree','''class_name ResearchMatrix
extends SceneTree

var spans: Array[int] = [0,0,0]
var stamp: int = 0

func _capture(i: int) -> void:
	var end := Time.get_ticks_usec()
	if i > 0:
		spans[i-1] += end - stamp
	stamp = Time.get_ticks_usec()
'''),
 ('"workers", "auto"', '"workers", "auto", "nobatch"'),
 ('NativeBridge.enabled = mode','SoldierBatch.enabled = mode != "nobatch"\n\t\t\t\tNativeBridge.enabled = mode'),
 ('"guard",','"guard", "ridge",'),
 ('var world := fixture(db, n, layout)','''var world: SimWorld
	if layout == "ridge":
		var profile := StoryProfile.new()
		profile.completed.append(db.story.start)
		var state := profile.prepare(db, "ridge_pass")
		state.seed_value = SEED
		if not CampaignBattle.begin(state, false):
			return false
		world = BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
		var scenario := preload("res://tools/profile_story_assault.gd").new()
		if n > 0:
			scenario._stress(world, n)
		scenario._orders(world, world.siege.fortress.gate_index)
		scenario.free()
		n = world.units.size()
	else:
		world = fixture(db, n, layout)
	if world.native == null:
		return false
	world.native.probe = _capture'''),
 ('var warm_count :=','''spans.fill(0)
	var helped := 0
	var ehash := 0
	var ec := 0
	var batch := world.soldier_batch
	var stepped := batch.stepped if batch != null else 0
	var back := batch.handed_back if batch != null else 0
	var warm_count :='''),
 ('wall.append(stop - start)','''wall.append(stop - start)
		helped += DataConvert.to_int(world.native._kernels.call(&"worker_count")) - 1
		for e in world.events:
			ec += 1
			ehash = hash([ehash, world.tick, e.type, e.source_id, e.source_team, e.target_id, e.from, e.to, e.amount, e.ranged, e.critical, e.source_z, e.target_z, e.projectile_kind, e.line, e.plain, e.priority, e.wink])'''),
 ('"fighters": n,','''"fighters": n,
						"helpers": helped, "event_hash": ehash, "events": ec,
						"stepped": batch.stepped - stepped if batch != null else 0,
						"back": batch.handed_back - back if batch != null else 0,
						"pack_us": spans[0] / float(_ticks), "kernel_us": spans[1] / float(_ticks),
						"copy_us": spans[2] / float(_ticks),
						"validation": Array(world.validate()),''')])
p=Path("tools/profile_performance_matrix.gd")
story=Path("tools/profile_story_assault.gd").read_text()
p.write_text(p.read_text().replace('\t\tvar scenario := preload("res://tools/profile_story_assault.gd").new()\n','').replace('scenario._','_').replace('\n\t\tscenario.free()', '')+'\n\n'+next(line for line in story.splitlines() if line.startswith('const STRESS_KINDS'))+'\n\n'+story[story.index('func _orders'):story.index('func _add_works')])
