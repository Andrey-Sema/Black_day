"""Run once on the disposable Release bench made by prepare.py. No timing claims from this build."""
from pathlib import Path
import os
os.chdir("lab")
p = Path("src/sim/systems/unit_ai.gd")
s = p.read_text()
start = s.index("static func _nearest_in_grid_reference(")
end = s.index("static func _gap(", start)
func = s[start:end]
# Reuse the exact algorithm, including radius / tie break / saboteur / wall.
frozen = func.replace("_nearest_in_grid_reference", "_frozen").replace("world.grid.query_opponents", "old_grid.query_opponents")
p.write_text(s[:start] + r'''
static var old_grid: SpatialHash
static var old: Dictionary[int, SimUnit] = {}
static var checks := 0
static var changes := 0
static var valid_old := 0
static var missed := 0
static var invalid := 0
static var first := ""
static var dump: FileAccess
static var measure := false


static func take(world: SimWorld) -> void:
	if not measure or dump != null:
		return
	old_grid = SpatialHash.new(world.grid.cell_size, world.bounds)
	old.clear()
	for u in world.units:
		var copy := SimUnit.new(u.id, u.def, u.team, u.pos)
		copy.z = u.z
		copy.state = u.state
		old[u.id] = copy
		if u.in_grid:
			old_grid.insert(copy)


static func _nearest_in_grid_reference(
	world: SimWorld, unit: SimUnit, reach: float, query: Array[SimUnit]
) -> SimUnit:
	var live := _actual(world, unit, reach, query)
	if not measure or old_grid == null or not old.has(unit.id):
		return live
	var scratch: Array[SimUnit] = []
	var predicted := _frozen(world, old[unit.id], reach, scratch)
	var expected := live.id if live != null else -1
	var candidate := predicted.id if predicted != null else -1
	checks += 1
	if expected != candidate:
		changes += 1
		if first.is_empty():
			first = "%d/%d/%d/%d" % [world.tick, unit.id, candidate, expected]
		var previous := world.get_unit(candidate)
		if predicted == null:
			missed += 1
		elif previous != null and previous.is_alive() and previous.in_grid and previous.team != unit.team and _gap(unit, previous) <= reach and (world.siege == null or world.siege.melee_possible(unit, previous)):
			valid_old += 1
		else:
			invalid += 1
	return live


''' + func.replace("_nearest_in_grid_reference","_actual") + frozen + s[end:])
p = Path("src/sim/sim_world.gd")
s = p.read_text().replace("\tunit_passes += 1", "\tUnitAI.take(self)\n\tunit_passes += 1")
assert s.count("UnitAI.take(self)") == 1
p.write_text(s.replace("\tMovement.update_motion_counters(self)",r'''	Movement.update_motion_counters(self)
	if UnitAI.dump != null:
		var result := PackedFloat64Array()
		for u in units:
			result.append_array(PackedFloat64Array([u.pos.x,u.pos.y,u.velocity.x,u.velocity.y,u.still_ticks,u.run_ticks,u.shoved.x,u.shoved.y,u.push_carry.x,u.push_carry.y,u.push_later.x,u.push_later.y,u.push_last.x,u.push_last.y]))
		UnitAI.dump.store_buffer(result.to_byte_array())'''))
p = Path("src/sim/native_bridge.gd")
s = p.read_text().replace("\tprobe.call(1)",r'''	if UnitAI.dump != null:
		var rows := PackedFloat64Array([count, world.max_body_radius])
		for i in count:
			var u := units[i]
			rows.append_array(PackedFloat64Array([u.id,u.pos.x,u.pos.y,_radii[i],_heights[i],_flags[i],u.prev_pos.x,u.prev_pos.y,u.def.speed,u.still_ticks,u.run_ticks,int(u.is_engaged()),u.push_carry.x,u.push_carry.y,u.push_later.x,u.push_later.y,u.push_last.x,u.push_last.y]))
		UnitAI.dump.store_buffer(rows.to_byte_array())
	probe.call(1)''')
p.write_text(s)
p = Path("tools/profile_performance_matrix.gd")
s=p.read_text().replace("\tfor i in _ticks:",r'''	UnitAI.measure = true
	if layout == "dense":
		UnitAI.dump = FileAccess.open(OS.get_environment("TRACE_FILE"), FileAccess.WRITE)
		if UnitAI.dump == null:
			return false
	for i in _ticks:''').replace("\tvar checksum := world.checksum()",r'''	if UnitAI.dump != null:
		UnitAI.dump.close()
		UnitAI.dump = null
	print("SHADOW ", JSON.stringify([UnitAI.checks,UnitAI.changes,UnitAI.missed,UnitAI.invalid,UnitAI.valid_old,UnitAI.first]))
	var checksum := world.checksum()''')
p.write_text(s)
