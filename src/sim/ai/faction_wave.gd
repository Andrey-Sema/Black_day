class_name FactionWave
extends RefCounted
## Waves of a faction's army (world.front: doctrine from factions.json), sent by
## AssaultDirector instead of its default wave when a battlefront is set.


static func send(world: SimWorld, d: AssaultDirector) -> void:
	var front := world.front
	var doctrine := front.faction
	var wall := world.siege.fortress
	d.main_section = d.weakest(world, -1)
	if not d.raid and front.objective == "sortie":
		d.main_section = d.weakest(world, wall.gate_index)
	var limit := d.spent + (d.budget - d.spent) / (1 if d.endless else d.wave_count - d.waves)
	var squads_from := world.squads.size()
	var machines_from := world.siege.machines.size()
	if front.boss and (d.waves == 0 or d.endless):
		_deploy_boss(world, d, front.boss_kind)
		limit = maxi(d.spent, limit)
	limit = d.ruses.prepare(world, d, limit)
	var threat := d._observed_threat(world)
	var two_fronts := d.difficulty == AssaultDirector.Difficulty.OATHBOUND
	two_fronts = two_fronts or (d.oaths & AssaultDirector.Oath.DOUBLE_FRONT) != 0
	d._form_up(world, threat, two_fronts)
	if front.objective != "sortie":
		EnemyBattery.deploy(world, d, limit)
		EnemyAdaptation.answer_works(world, d, limit)
	EnemyCaptains.deploy(world, d, d.main_section, limit)
	var role := "line"
	if d.difficulty >= AssaultDirector.Difficulty.VETERAN:
		role = "screen" if threat.x > threat.y else ("brace" if threat.y > 0 else "line")
	var engine := StringName(str(doctrine["engine"]))
	if front.boss and engine == front.boss_kind:
		engine = &"ladder"
	d._hire_sapper(world, d.main_section, limit)
	if front.objective != "sortie":
		var main := wall.segments[d.main_section]
		if d.raid:
			engine = &"petardier" if main.gate else &"miner"
		if not main.passable():
			d._engine(world, engine, d.main_section, limit, 180.0)
		d._ladders(world, d.main_section, limit)
	if d.raid:
		d._smoke_attack(world, d.main_section, limit)
	d._squad(world, StringName(str(doctrine[role])), d.main_section, limit, 146.0)
	var special := StringName(str(doctrine["special"]))
	d._squad(world, special, d.main_section, limit, 230.0)
	var flank_lane := d.weakest(world, d.main_section)
	d._squad(world, StringName(str(doctrine["flank"])), flank_lane, limit, 245.0)
	var reserve := &"wight" if (d.oaths & AssaultDirector.Oath.DREAD) != 0 else special
	var second_front := (
		(d.oaths & AssaultDirector.Oath.DOUBLE_FRONT) != 0
		or d._splits(world)
		or (
			AssaultIntel.pressure(d.recent_lane_losses, d.main_section)
			>= AssaultIntel.LOSS_THREAT_CAP / 2
		)
		or (d.raid and d.difficulty >= AssaultDirector.Difficulty.VETERAN)
	)
	if second_front and front.objective != "sortie":
		d._contest_flank(world, flank_lane, limit, StringName(str(doctrine["screen"])), special)
	if reserve != special:
		d._squad(world, reserve, d.main_section, limit, 360.0)
	d._squad(world, StringName(str(doctrine["line"])), d.main_section, limit, 310.0)
	var kinds: Array[StringName] = [
		StringName(str(doctrine["line"])), StringName(str(doctrine[role])), reserve
	]
	kinds.append_array(EnemyAdaptation.counters(world, d, threat))
	d._reinforce(world, kinds, d.main_section, limit, 370.0)
	d.ruses.launch(world, squads_from, machines_from, kinds)
	d.waves += 1
	d.next_wave = world.tick + SideStats.slow_clock(world, d.rules.wave_interval_ticks)
	AssaultDirector.announce(
		world,
		"%s · wave %d · section %d · %s",
		[str(doctrine["name"]), d.waves, d.main_section + 1, role]
	)
	AssaultDirector.announce(world, "The enemy attacks in %s formation", [d.plan.title()])


static func _deploy_boss(world: SimWorld, d: AssaultDirector, kind: StringName) -> void:
	var front := world.front
	if kind == &"dragon":
		var dragon := d._squad(world, kind, d.main_section, d.budget, 85.0, false)
		front.boss_squad = dragon.id if dragon != null else -1
	elif d.rules.engine_cost.has(String(kind)):
		var count := world.siege.machines.size()
		d._engine(world, kind, d.main_section, d.budget, 112.0)
		if world.siege.machines.size() > count:
			front.boss_engine = world.siege.machines[count].id
	else:
		var general := d._squad(world, kind, d.main_section, d.budget, 104.0, false)
		front.boss_squad = general.id if general != null else -1
