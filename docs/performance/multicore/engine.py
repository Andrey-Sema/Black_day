"""Start with a fresh lab copy patched ONLY by prepare.py. Dense stress fixture only."""
from pathlib import Path
lab = Path("lab")
p=lab/"src/sim/native_bridge.gd"
p.write_text(p.read_text()+r'''

static var lab_lanes: int = 0
var initial := true
var rows := PackedFloat64Array()


func lab_field(world: SimWorld) -> void:
	probe.call(0)
	var stride := 18 if initial else 8
	var bodies := world.units
	rows.resize(bodies.size() * stride)
	for i in bodies.size():
		var u := bodies[i]
		var flags := 0
		if u.is_alive():
			flags = ALIVE
			if u.still_ticks >= Movement.SETTLED_TICKS:
				flags |= SETTLED
			elif (u.id + world.tick) % 2 == 0:
				flags |= LOOKS
			if Movement.slips(world, u):
				flags |= SLIPS
		var j := i * stride
		rows[j] = u.id
		rows[j+1] = u.pos.x
		rows[j+2] = u.pos.y
		if initial:
			rows[j+3] = u.def.radius
			rows[j+4] = -u.z-1.0 if u.def.flyer else u.z
			rows[j+5] = flags
			rows[j+6] = u.prev_pos.x
			rows[j+7] = u.prev_pos.y
			rows[j+8] = u.def.speed
			rows[j+9] = u.still_ticks
			rows[j+10] = u.run_ticks
			rows[j+11] = int(u.is_engaged())
			rows[j+12] = u.push_carry.x
			rows[j+13] = u.push_carry.y
			rows[j+14] = u.push_later.x
			rows[j+15] = u.push_later.y
			rows[j+16] = u.push_last.x
			rows[j+17] = u.push_last.y
		else:
			rows[j+3] = flags
			rows[j+4] = u.prev_pos.x
			rows[j+5] = u.prev_pos.y
			rows[j+6] = u.run_ticks
			rows[j+7] = int(u.is_engaged())
	probe.call(1)
	var out: PackedFloat64Array = _kernels.call(&"lab_step",rows,lab_lanes,world.max_body_radius)
	probe.call(2)
	initial = false
	if out.size() != bodies.size()*14:
		push_error("Unsupported fixture")
		OS.crash("Stopping invalid measurement")
	for i in bodies.size():
		var j := 14*i
		var u := bodies[i]
		u.push_carry = Vector2(out[j+8],out[j+9])
		u.push_later = Vector2(out[j+10],out[j+11])
		u.push_last = Vector2(out[j+12],out[j+13])
		u.shoved = Vector2(out[j+6],out[j+7])
		if u.shoved != Vector2.ZERO:
			var moved := Vector2(out[j],out[j+1])
			if moved != u.pos and u.still_ticks > 0:
				Movement._unsettle(world,u)
			u.pos = moved
			world.grid.move(u)
		u.velocity = Vector2(out[j+2],out[j+3])
		u.still_ticks = int(out[j+4])
		u.run_ticks = int(out[j+5])
	probe.call(3)
'''.replace('OS.crash("Stopping invalid measurement")', 'return'))
p=lab/"src/sim/sim_world.gd"
s=p.read_text()
old="\tMovement.separate_bodies(self, _pushes, _query)\n\tMovement.update_motion_counters(self)"
assert s.count(old)==1
p.write_text(s.replace(old,"""	if NativeBridge.lab_lanes > 0:
		native.lab_field(self)
	else:
		Movement.separate_bodies(self, _pushes, _query)
		Movement.update_motion_counters(self)"""))
p=lab/"tools/profile_performance_matrix.gd"
s=p.read_text().replace('"nobatch"]','"nobatch","p1","p2","p4","p6"]')
s=s.replace("\t\t\t\t_mode = mode",'''				_mode = mode
				NativeBridge.lab_lanes = mode.substr(1).to_int() if mode.begins_with("p") else 0
				if NativeBridge.lab_lanes > 0 and _formation != "dense":
					quit(2)
					return''')
s=s.replace("\tfor i in _warmup:", "\tvar tick_hashes: Array[int] = []\n\tfor i in _warmup:")
s=s.replace("\t\tworld.step()\n", "\t\tworld.step()\n\t\ttick_hashes.append(world.checksum())\n")
s=s.replace("\t\twall.append(stop - start)","\t\twall.append(stop - start)\n\t\ttick_hashes.append(world.checksum())")
s=s.replace('"fighters": n,','"fighters": n, "tick_hashes": tick_hashes,')
p.write_text(s)


p=lab/"src/sim/sim_world.gd"
s=p.read_text()
for stmt,phase in [
    ("commander.update(self)","commander"),
    ("assault_player.garrison_response.update(self)","garrison"),
    ("BossTactics.update(self)","front"),
    ("Misfortune.update(self)","misfortune"),
    ("morale.update(self)","morale"),
    ("BattleMorale.track_routs(self, _routed_since)","routs"),
    ("BattleMorale.leader_losses(self)","leaders"),
    ("talk.update(self)","talk"),
    ("_remove_dead()","dead"),
    ("opening.update(self)","opening"),
    ("siege.finish_assault_tick(self)","finish")
]:
    needle = ("\t" if phase=="dead" else "\t\t")+stmt+"\n"
    assert s.count(needle)==1,(stmt,s.count(needle))
    s=s.replace(needle,needle+'\tif profiling and siege != null:\n\t\tprobe.call(&"'+phase+'")\n')
p.write_text(s)
