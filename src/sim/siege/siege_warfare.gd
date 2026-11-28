class_name SiegeWarfare
extends RefCounted
## Fixed-tick machine lifecycles, defensive tower fire and artillery impact resolution.

const BOUNCE_DISTANCE: float = 115.0
const BOUNCE_TICKS: int = 5
const DIRECT_HIT_RADIUS: float = 19.0
const ENGINE_IMPACT_RADIUS: float = 23.0


static func update(world: SimWorld, siege: SiegeBattle) -> void:
	for machine in siege.machines:
		if machine.active() and machine.profile.mode != &"camp":
			_machine(world, siege, machine)
	for tower: SiegeTower in siege.towers.values():
		if tower.hp > 0 and not siege.fortress.segments[tower.section].captured:
			if world.tick >= tower.ready_at:
				_tower(world, siege, tower)
	_resolve_shots(world, siege)


static func _machine(world: SimWorld, siege: SiegeBattle, engine: SiegeMachine) -> void:
	var wall := siege.fortress
	var section := wall.segments[engine.target_section]
	if section.hp == 0:
		if engine.profile.mode == &"access" or engine.profile.mode == &"gate_blast":
			engine.state = SiegeMachine.State.SPENT
			return
		section = _next_wall(siege, engine.pos)
		if section == null:
			engine.state = SiegeMachine.State.SPENT
			return
		engine.target_section = section.index
		engine.state = SiegeMachine.State.APPROACH
	if engine.state == SiegeMachine.State.ACCESS:
		return
	if engine.state == SiegeMachine.State.APPROACH:
		var point := wall.face(section, 1, engine.profile.reach)
		var slow := 0.55 if engine.slow_until > world.tick else 1.0
		if engine.pos.x <= engine.march_x:
			engine.march_speed = 1.0
		slow *= engine.march_speed
		engine.pos = engine.pos.move_toward(
			point, engine.profile.speed * slow / float(SimWorld.TICK_RATE)
		)
		if engine.pos.is_equal_approx(point):
			engine.ready_at = world.tick + engine.profile.period
			engine.state = SiegeMachine.State.WORK
			if engine.profile.mode == &"dig":
				siege.message("Mining dust at section %d", [section.index + 1])
		return
	if world.tick >= engine.ready_at:
		engine.ready_at = world.tick + engine.profile.period
		_machine_work(world, siege, engine, section)


static func _next_wall(siege: SiegeBattle, point: Vector2) -> SiegeSegment:
	var best: SiegeSegment
	var distance := INF
	for section in siege.fortress.segments:
		var cost := absf(point.y - section.center())
		if section.hp > 0 and cost < distance:
			best = section
			distance = cost
	return best


static func _machine_work(
	world: SimWorld, siege: SiegeBattle, engine: SiegeMachine, section: SiegeSegment
) -> void:
	var profile := engine.profile
	match profile.mode:
		&"access":
			engine.state = SiegeMachine.State.ACCESS
			siege.message("%s deployed at section %d", [profile.title, section.index + 1])
		&"ram":
			engine.shots += 1
			siege.damage_wall(world, section, profile.damage)
		&"dig", &"blast", &"gate_blast":
			engine.shots += 1
			engine.state = SiegeMachine.State.SPENT
			siege.damage_wall(world, section, profile.damage)
			var center := siege.fortress.center(section)
			if profile.mode != &"dig":
				SiegeHazards.blast(world, center, 63.0, profile.damage / 3)
				SiegeHazards.ignite_near(world, siege, center, 62.0)
			siege.message("%s struck section %d", [profile.title, section.index + 1])
		_:
			var target := SiegeShot.Target.WALL
			var tower := siege.tower_on(section.index)
			var aim := siege.fortress.center(section)
			if tower != null and tower.hp > 0 and engine.shots % 2 == 0:
				target = SiegeShot.Target.TOWER
				aim = tower.point(siege.fortress)
			var shot := SiegeShot.new(
				target, 1, engine.pos, aim, world.tick, profile.flight, profile.damage
			)
			shot.section = section.index
			if target == SiegeShot.Target.TOWER:
				shot.target_id = tower.site
			shot.bounces = profile.mode == &"ball"
			shot.lob = profile.mode == &"lob"
			shot.payload = (
				SiegeShot.Payload.STONE
				if shot.lob
				else (
					SiegeShot.Payload.CANNONBALL if shot.bounces else SiegeShot.Payload.HEAVY_BOLT
				)
			)
			siege.shots.append(shot)
			engine.shots += 1


static func _tower(world: SimWorld, siege: SiegeBattle, tower: SiegeTower) -> void:
	var point := tower.point(siege.fortress)
	var reach := tower.reach(siege.catalog) * (100 + siege.tower_reach) / 100.0
	var damage := tower.damage_value(siege.catalog) * (100 + siege.tower_damage) / 100
	var mode := tower.profile.mode
	if mode in [&"watch", &"heal", &"repair"]:
		if _support(world, siege, mode, point, reach, damage):
			tower.ready_at = world.tick + tower.profile.period
		return
	var choice := TowerTargeting.pick(
		world, siege, point, reach, mode, tower.profile.splash, siege.scratch
	)
	var machine := choice.machine
	var unit := choice.unit
	if machine == null and unit == null:
		return
	if world.front != null and mode == &"ball" and not world.front.firearm_ready(world):
		tower.ready_at = world.tick + tower.profile.period
		return  # a misfire in the rain: checked first, so it no longer burns the powder
	if (
		tower.profile.mode == &"ball"
		and world.supplies != null
		and not world.supplies.spend_powder(world.supplies.costs.powder_per_cannon)
	):
		return
	var aim := machine.pos if machine != null else unit.pos
	var distance := point.distance_to(aim)
	var delay := maxi(2, ceili(distance * 0.03))
	var kind := SiegeShot.Target.MACHINE if machine != null else SiegeShot.Target.AREA
	var shot := SiegeShot.new(kind, 0, point, aim, world.tick, delay, damage)
	shot.target_id = machine.id if machine != null else -1
	shot.elevation = siege.fortress.height
	shot.radius = maxf(DIRECT_HIT_RADIUS, tower.profile.splash)
	shot.bounces = mode == &"ball"
	shot.arrow = mode == &"rapid"
	shot.lob = mode in [&"splash", &"tar"]
	shot.payload = _tower_payload(tower.profile)
	shot.source_site = tower.site
	shot.effect = mode if mode in [&"tar", &"frost", &"fire"] else &""
	if unit != null and machine == null:
		shot.point = world.clamp_to_field(
			unit.pos + unit.velocity * (float(delay) / SimWorld.TICK_RATE)
		)
	if tower.profile.splash > 0.0 and machine != null:
		shot.radius = tower.profile.splash
	siege.shots.append(shot)
	tower.ready_at = world.tick + tower.profile.period


static func _tower_payload(profile: SiegeProfile) -> SiegeShot.Payload:
	match profile.id:
		&"catapult":
			return SiegeShot.Payload.STONE
		&"ballista":
			return SiegeShot.Payload.HEAVY_BOLT
		&"arquebus":
			return SiegeShot.Payload.BULLET
	match profile.mode:
		&"rapid":
			return SiegeShot.Payload.ARROW
		&"ball":
			return SiegeShot.Payload.CANNONBALL
		&"splash":
			return SiegeShot.Payload.MORTAR_SHELL
		&"tar":
			return SiegeShot.Payload.TAR_POT
		&"magic":
			return SiegeShot.Payload.ARCANE
		&"frost":
			return SiegeShot.Payload.FROST
		&"fire":
			return SiegeShot.Payload.EMBER
	return SiegeShot.Payload.BOLT


static func _support(
	world: SimWorld,
	siege: SiegeBattle,
	mode: StringName,
	point: Vector2,
	reach: float,
	strength: int
) -> bool:
	if mode == &"watch":
		var engine := _near_engine(siege, point, reach * 2.0, world.tick)
		if engine != null:
			engine.marked_until = world.tick + SimWorld.TICK_RATE * 3
			return true
	elif mode == &"heal":
		for unit in world.units:
			if (
				unit.team == 0
				and unit.is_alive()
				and unit.hp < unit.def.max_hp
				and unit.pos.distance_to(point) <= reach
			):
				unit.hp = mini(unit.def.max_hp, unit.hp + strength)
				return true
	else:
		for section in siege.fortress.segments:
			if (
				section.hp > 0
				and section.hp < section.max_hp
				and siege.fortress.center(section).distance_to(point) <= reach
			):
				var before := section.hp
				siege.repair_wall(world, section, strength)
				if section.hp > before:
					return true
	return false


static func _near_engine(
	siege: SiegeBattle, point: Vector2, reach: float, tick: int
) -> SiegeMachine:
	var best: SiegeMachine
	var best_distance := INF
	for engine in siege.machines:
		if engine.profile.mode == &"camp" or not engine.active():
			continue
		var cap := reach + 85.0 if engine.marked_until > tick else reach
		var distance := engine.pos.distance_squared_to(point)
		if distance <= cap * cap and distance < best_distance:
			best = engine
			best_distance = distance
	return best


static func _resolve_shots(world: SimWorld, siege: SiegeBattle) -> void:
	var flying := siege.shots
	siege.shots = []
	for shot in flying:
		if shot.hit_tick > world.tick:
			siege.shots.append(shot)
		else:
			_impact(world, siege, shot)


static func _impact(world: SimWorld, siege: SiegeBattle, shot: SiegeShot) -> void:
	if shot.lob or shot.bounces:
		var event := SimEvent.new()
		event.type = SimEvent.Type.IMPACT
		event.to = shot.point
		world.events.append(event)
	match shot.kind:
		SiegeShot.Target.WALL, SiegeShot.Target.TOWER:
			_hit_structure(world, siege, shot)
		SiegeShot.Target.MACHINE:
			if siege.fortress.blocks_line(shot.origin, shot.point, shot.elevation):
				return
			var machine := siege.get_machine(shot.target_id)
			if (
				machine != null
				and machine.active()
				and machine.pos.distance_to(shot.point) <= maxf(shot.radius, ENGINE_IMPACT_RADIUS)
			):
				var damage := shot.damage
				if world.commander != null and AssaultDirector.screens_ram(world, machine):
					damage = ceili(damage * 0.65)
				machine.damage(damage, shot.arrow)
				if shot.effect == &"frost" or shot.effect == &"tar":
					machine.slow_until = world.tick + SimWorld.TICK_RATE * 2
			if shot.radius > DIRECT_HIT_RADIUS:
				_hit_units(world, siege, shot)
		_:
			_hit_units(world, siege, shot)
	if shot.effect == &"fire" or shot.effect == &"tar":
		SiegeHazards.ignite_near(world, siege, shot.point, shot.radius)
	if shot.bounces:
		_bounce(world, siege, shot)


static func _hit_structure(world: SimWorld, siege: SiegeBattle, shot: SiegeShot) -> void:
	var section := siege.fortress.segments[shot.section]
	var tower: SiegeTower = siege.towers.get(shot.target_id)
	if shot.kind == SiegeShot.Target.TOWER and tower != null and tower.hp > 0:
		tower.hp = maxi(0, tower.hp - shot.damage)
	else:
		siege.damage_wall(world, section, shot.damage)
	if shot.bounces or shot.lob:
		SiegeHazards.ignite_near(world, siege, shot.point, 50.0)


static func _hit_units(world: SimWorld, siege: SiegeBattle, shot: SiegeShot) -> void:
	for unit in world.units:
		if unit.team == shot.team or not unit.is_alive():
			continue
		var distance := unit.pos.distance_to(shot.point)
		if shot.kind == SiegeShot.Target.RICOCHET:
			distance = unit.pos.distance_to(
				Geometry2D.get_closest_point_to_segment(unit.pos, shot.origin, shot.point)
			)
		if distance > shot.radius + unit.def.radius:
			continue
		if (
			shot.kind == SiegeShot.Target.RICOCHET
			and (unit.z > 0.0 or siege.fortress.blocks_line(shot.origin, unit.pos, 0.0))
		):
			continue
		if (
			shot.kind == SiegeShot.Target.AREA
			and not shot.lob
			and siege.fortress.blocks_line(
				shot.origin, unit.pos, siege.fortress.height if shot.team == 0 else 0.0
			)
		):
			continue
		if world.morale != null and (shot.bounces or shot.lob or shot.radius > 30.0):
			var squad := world.get_squad(unit.squad_id)
			squad.shock = mini(55, squad.shock + 13)
		Combat.apply_damage(world, unit, shot.damage, shot.origin)
		if shot.effect == &"frost" or shot.effect == &"tar":
			SiegeHazards.slow(world, unit, 0.6, SimWorld.TICK_RATE * 2)


static func _bounce(world: SimWorld, siege: SiegeBattle, shot: SiegeShot) -> void:
	var direction := (shot.point - shot.origin).normalized()
	if direction.is_zero_approx():
		return
	var start := shot.point
	if shot.section >= 0:
		var section := siege.fortress.segments[shot.section]
		if not section.passable():
			return
	var end := world.clamp_to_field(start + direction * BOUNCE_DISTANCE)
	var bounce := SiegeShot.new(
		SiegeShot.Target.RICOCHET,
		shot.team,
		start,
		end,
		world.tick,
		BOUNCE_TICKS,
		maxi(1, shot.damage / 2)
	)
	bounce.radius = DIRECT_HIT_RADIUS
	bounce.payload = shot.payload
	siege.shots.append(bounce)
