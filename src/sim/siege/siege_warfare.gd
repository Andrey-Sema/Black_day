class_name SiegeWarfare
extends RefCounted
## Fixed-tick machine lifecycles, defensive tower fire and artillery impact resolution.

const BOUNCE_DISTANCE: float = 115.0
const BOUNCE_TICKS: int = 5
const DIRECT_HIT_RADIUS: float = 19.0
const ENGINE_IMPACT_RADIUS: float = 23.0
const TOWER_TRACK_TICKS: int = 8
## Tower modes that hit siege engines harder, and the siege rule with the factor.
const ENGINE_FACTORS: Dictionary[StringName, String] = {
	&"skewer": "skewer_engine_factor",
	&"catapult": "catapult_engine_factor",
}


static func update(world: SimWorld, siege: SiegeBattle) -> void:
	for machine in siege.machines:
		if machine.active() and machine.profile.mode != &"camp":
			_machine(world, siege, machine)
	for tower: SiegeTower in siege.towers.values():
		if tower.hp > 0 and not siege.fortress.segment(tower.section).captured:
			_update_tower(world, siege, tower)
	for tower in siege.works.towers:
		if tower.hp > 0:
			_update_tower(world, siege, tower)
	_resolve_shots(world, siege)


static func _machine(world: SimWorld, siege: SiegeBattle, engine: SiegeMachine) -> void:
	if world.assault_player != null and not engine.player_ordered:
		return
	var before := engine.pos
	var state := engine.state
	_machine_cycle(world, siege, engine)
	if (
		engine.state != state
		or engine.state != SiegeMachine.State.APPROACH
		or engine.pos.distance_squared_to(before) > 0.01
	):
		engine.moved_at = world.tick


static func _machine_cycle(world: SimWorld, siege: SiegeBattle, engine: SiegeMachine) -> void:
	var wall := siege.fortress
	var section := wall.segment(engine.target_section)
	if world.assault_player != null and section.hp == 0:
		engine.player_ordered = false
		# A deployed ladder lost its wall; an undeployed engine can be ordered elsewhere.
		engine.state = (
			SiegeMachine.State.SPENT
			if engine.state == SiegeMachine.State.ACCESS
			else SiegeMachine.State.APPROACH
		)
		return
	if engine.profile.mode == &"access" and section.tower_profile != &"":
		section = WallTowerWorks.retarget_access(world, siege, engine, section)
		if section == null:
			return
	if engine.bearers >= 0 and not LadderCrew.update(world, siege, engine, section):
		return
	if section.hp == 0:
		if engine.profile.mode == &"access" or engine.profile.mode == &"gate_blast":
			engine.state = SiegeMachine.State.SPENT
			return
		section = _next_wall(siege, engine.pos, section)
		if section == null:
			engine.state = SiegeMachine.State.SPENT
			return
		engine.target_section = section.index
		engine.state = SiegeMachine.State.APPROACH
	if engine.state == SiegeMachine.State.ACCESS:
		return
	if engine.state == SiegeMachine.State.APPROACH:
		if world.assault_player == null and EngineAim.halts(siege, engine):
			engine.ready_at = maxi(engine.ready_at, world.tick + engine.profile.period / 2)
			engine.state = SiegeMachine.State.WORK
			return
		var point := WestAssault.engine_goal(siege, engine, section)
		var slow := 0.55 if engine.slow_until > world.tick else 1.0
		var west := wall.west_section(section.index)
		if engine.pos.x >= engine.march_x if west else engine.pos.x <= engine.march_x:
			engine.march_speed = 1.0
		slow *= engine.march_speed * SideStats.engine_pace(world)
		var travel := engine.profile.speed * slow / float(SimWorld.TICK_RATE)
		if not siege.works.is_empty() and not EngineRoute.roll(world, siege, engine, point, travel):
			return  # battering a field work in its way
		if siege.works.is_empty():
			engine.pos = engine.pos.move_toward(point, travel)
		if engine.pos.is_equal_approx(point):
			engine.ready_at = world.tick + engine.profile.period
			engine.state = SiegeMachine.State.WORK
			if engine.profile.mode == &"dig":
				siege.message("Mining dust: %s", [WallNames.of(siege.fortress, section.index)])
		return
	if world.tick >= engine.ready_at:
		engine.ready_at = world.tick + reload_ticks(siege.engine_rate, engine.profile.period)
		_machine_work(world, siege, engine, section)


## Ticks between shots of a [param period] weapon firing [param rate] percent faster.
static func reload_ticks(rate: int, period: int) -> int:
	return maxi(1, period * 100 / (100 + rate))


static func _next_wall(siege: SiegeBattle, point: Vector2, previous: SiegeSegment) -> SiegeSegment:
	var best: SiegeSegment
	var distance := INF
	var wall := siege.fortress
	var lanes := wall.ring.rear_sections() if wall.west_section(previous.index) else wall.segments
	for section in lanes:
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
			siege.message(
				"%s deployed: %s", [profile.title, WallNames.of(siege.fortress, section.index)]
			)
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
			siege.message(
				"%s struck: %s", [profile.title, WallNames.of(siege.fortress, section.index)]
			)
		_:
			# Stone- and bolt-throwers hunt towers first (EngineAim), the wall only after.
			var tower: SiegeTower
			if world.assault_player != null:
				for candidate in siege.towers_on(section.index):
					if EngineAim.standing(siege, candidate):
						tower = candidate
						break
				if tower == null:
					for candidate in siege.works.ring_towers:
						if (
							candidate.section == section.index
							and EngineAim.standing(siege, candidate)
						):
							tower = candidate
							break
			else:
				tower = EngineAim.choose(siege, engine)
			if world.assault_player == null and tower == null and EngineAim.relocate(siege, engine):
				return
			var target := SiegeShot.Target.WALL
			var aim := siege.fortress.center(section)
			var damage := profile.damage
			if tower != null:
				target = SiegeShot.Target.TOWER
				aim = tower.point(siege.fortress)
				damage = profile.tower_damage
			var shot := SiegeShot.new(
				target, 1, engine.pos, aim, world.tick, profile.flight, damage
			)
			shot.section = section.index
			if tower != null:
				shot.target_id = tower.site
			shot.bounces = profile.mode == &"ball"
			shot.lob = profile.mode == &"lob"
			shot.look = profile.id
			siege.shots.append(shot)
			engine.shots += 1


static func _update_tower(world: SimWorld, siege: SiegeBattle, tower: SiegeTower) -> void:
	if world.tick >= tower.ready_at:
		_tower(world, siege, tower)
	else:
		_track_idle_gun(world, siege, tower)


static func _track_idle_gun(world: SimWorld, siege: SiegeBattle, tower: SiegeTower) -> void:
	if not tower.automatic_gun(siege) or posmod(world.tick + tower.site, TOWER_TRACK_TICKS) != 0:
		return
	var origin := tower.point(siege.fortress)
	var reach := TowerLines.reach(siege, tower) * (1.0 + TowerSupport.spotting(siege, tower).y)
	var at := TowerTargeting.closest(world, siege, tower, origin, reach).point()
	if at.is_finite():
		tower.track(at - origin)


static func _tower(world: SimWorld, siege: SiegeBattle, tower: SiegeTower) -> void:
	# Enemy fortifications never draw from the expedition's powder wagon.
	var powder := tower.powder_cost(world.db.rules.economy)
	if powder > 0:
		var stock := (
			world.assault_player.defender_powder
			if world.assault_player != null
			else BattleSupplies.powder_stock(world)
		)
		if stock >= 0 and stock < powder:
			_track_idle_gun(world, siege, tower)
			return
	var point := tower.point(siege.fortress)
	var spotted := TowerSupport.spotting(siege, tower)
	var reach := TowerLines.reach(siege, tower) * (1.0 + spotted.y)
	# Towers keep pace with the bigger squads of 0.17.0 (siege.json tower_crowd_percent).
	var boost := roundi(siege.catalog.number("tower_crowd_percent")) + siege.tower_damage
	var damage := tower.damage_value(siege.catalog) * (100 + boost) / 100
	damage = roundi(damage * (1.0 + spotted.x))
	var mode := tower.profile.mode
	if mode in TowerSupport.MODES:
		if TowerSupport.work(world, siege, tower, reach, damage):
			tower.ready_at = world.tick + reload_ticks(siege.tower_rate, tower.profile.period)
		return
	var auto := tower.automatic_gun(siege)
	var choice := TowerTargeting.pick(
		world,
		siege,
		point,
		reach,
		mode,
		tower.profile.splash,
		siege.scratch,
		tower.profile.id,
		tower,
		auto
	)
	if auto:
		var tracked := choice.point()
		if tracked.is_finite():
			tower.track(tracked - point)
	var machine := choice.machine
	var unit := choice.unit
	if machine == null and unit == null:
		return
	if world.front != null and powder > 0 and not world.front.firearm_ready(world, 0):
		tower.ready_at = world.tick + reload_ticks(siege.tower_rate, tower.profile.period)
		return  # a misfire in the rain: checked first, so it no longer burns the powder
	if tower.profile.id in Misfortune.GUN_TOWERS:
		if Misfortune.strikes(world, Misfortune.Kind.JAM, world.db.rules.misfortune.jam_chance):
			tower.ready_at = world.tick + reload_ticks(siege.tower_rate, tower.profile.period)
			siege.message("A gun jammed: %s", [WallNames.of(siege.fortress, tower.section)])
			return
	if powder > 0:
		if world.assault_player != null:
			world.assault_player.defender_powder -= powder
		elif not BattleSupplies.charge_powder(world, powder):
			return
	var aim := machine.pos if machine != null else unit.pos
	var distance := point.distance_to(aim)
	var delay := maxi(2, ceili(distance * 0.03))
	if machine != null:
		aim = engine_lead(world, siege, machine, delay)
	var kind := SiegeShot.Target.MACHINE if machine != null else SiegeShot.Target.AREA
	var shot := SiegeShot.new(kind, 0, point, aim, world.tick, delay, damage)
	shot.target_id = machine.id if machine != null else -1
	shot.elevation = siege.fortress.height
	shot.radius = maxf(DIRECT_HIT_RADIUS, tower.profile.splash)
	shot.bounces = mode == &"ball"
	shot.arrow = mode == &"rapid"
	shot.lob = mode in [&"splash", &"tar", &"catapult"]
	shot.effect = mode if mode in [&"tar", &"frost", &"fire"] else &""
	shot.look = tower.profile.id
	if tower.sector():
		shot.weapon_side = tower.weapon_side()
	shot.pierce = tower.profile.pierce
	shot.bonus_vs = tower.profile.bonus_vs
	shot.shock = tower.profile.shock
	if machine != null:
		var factor: float = tower.profile.bonus_vs.get(&"engine", 1.0)
		if mode in ENGINE_FACTORS:
			factor = siege.catalog.number(ENGINE_FACTORS[mode])
		shot.damage = roundi(damage * engine_factor(siege, machine, factor))
	if unit != null and machine == null:
		var miss := Combat.miss_offset(
			world, roundi(siege.catalog.number("tower_miss_percent")), unit
		)
		shot.point = world.clamp_to_field(
			unit.pos + unit.velocity * (float(delay) / SimWorld.TICK_RATE) + miss
		)
		if mode == &"skewer":
			_skewer(world, siege, shot, point)
	if tower.profile.splash > 0.0 and machine != null:
		shot.radius = tower.profile.splash
	siege.shots.append(shot)
	tower.ready_at = world.tick + reload_ticks(siege.tower_rate, tower.profile.period)


## A tower's damage factor against [param engine]: a ram's roof takes part of the extra damage.
static func engine_factor(siege: SiegeBattle, engine: SiegeMachine, factor: float) -> float:
	if engine.profile.mode != &"ram" or factor <= 1.0:
		return factor
	return 1.0 + (factor - 1.0) * siege.catalog.number("ram_bonus_percent") / 100.0


## Where [param engine] will be in [param ticks]: still rolling towards the wall, or where it
## stands. Tower shots at engines used to aim at where the engine was, and a ball in flight for
## two seconds fell 60 px behind a rolling tower (most bombard and cannon shots missed).
static func engine_lead(
	world: SimWorld, siege: SiegeBattle, engine: SiegeMachine, ticks: int
) -> Vector2:
	if engine.state != SiegeMachine.State.APPROACH:
		return engine.pos
	var section := siege.fortress.segment(engine.target_section)
	var goal := WestAssault.engine_goal(siege, engine, section)
	var slow := 0.55 if engine.slow_until > world.tick else 1.0
	slow *= engine.march_speed * SideStats.engine_pace(world)
	var travel := engine.profile.speed * slow * ticks / SimWorld.TICK_RATE
	return engine.pos.move_toward(goal, travel)


## Turns [param shot] into a ballista bolt that flies on past its aim from [param origin].
static func _skewer(world: SimWorld, siege: SiegeBattle, shot: SiegeShot, origin: Vector2) -> void:
	var direction := (shot.point - origin).normalized()
	shot.skewer = true
	shot.skewer_from = shot.point
	shot.point = world.clamp_to_field(
		shot.point + direction * siege.catalog.number("skewer_length")
	)
	shot.radius = siege.catalog.number("skewer_width")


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
				if world.commander != null and SiegeThreats.screens_ram(world, machine):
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
	var section := siege.fortress.segment(shot.section)
	if section == null:
		return
	var tower := EngineAim.tower_at(siege, shot.target_id)
	if shot.kind == SiegeShot.Target.TOWER and EngineAim.standing(siege, tower):
		EngineAim.strike(world, siege, tower, shot.damage)
	elif shot.kind == SiegeShot.Target.TOWER and shot.target_id < 0:
		pass  # the field tower fell before the shot landed: it falls on empty ground
	else:
		var damage := shot.damage
		var rules := world.db.rules.misfortune
		if shot.team == 1 and Misfortune.strikes(world, Misfortune.Kind.CRACK, rules.crack_chance):
			damage = roundi(damage * (1.0 + rules.crack_share))
			siege.message("A crack opens: %s", [WallNames.of(siege.fortress, section.index)])
		siege.damage_wall(world, section, damage)
	if shot.bounces or shot.lob:
		SiegeHazards.ignite_near(world, siege, shot.point, 50.0)


static func _hit_units(world: SimWorld, siege: SiegeBattle, shot: SiegeShot) -> void:
	for unit in world.units:
		if unit.team == shot.team or not unit.is_alive():
			continue
		var distance := unit.pos.distance_to(shot.point)
		if shot.skewer:
			distance = unit.pos.distance_to(
				Geometry2D.get_closest_point_to_segment(unit.pos, shot.skewer_from, shot.point)
			)
		elif shot.kind == SiegeShot.Target.RICOCHET:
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
		elif world.morale != null and shot.shock > 0:
			var shaken := world.get_squad(unit.squad_id)
			shaken.shock = mini(55, shaken.shock + shot.shock)
		var damage := CombatRules.siege_damage(shot.damage, shot.pierce, shot.bonus_vs, unit.def)
		var catalog := siege.catalog
		if shot.effect == &"frost" and unit.slow_until > world.tick:
			damage = roundi(damage * catalog.number("frost_shatter"))  # brittle with frost
		if shot.arrow:
			var ward := world.db.rules.combat.arrow_ward_factor
			var factor := CombatRules.missile_factor(unit.def, true, 1.0, ward)
			if factor < 1.0:
				damage = CombatRules.scale_damage(damage, factor, world.rng.randf())
		if shot.team == 0 and unit.def.has_tag(&"cavalry"):
			damage = maxi(1, roundi(damage * world.db.rules.combat.cavalry_missile_factor))
		Combat.apply_damage(world, unit, damage, shot.origin)
		if shot.effect == &"frost":
			var frost_ticks := roundi(catalog.number("frost_seconds") * SimWorld.TICK_RATE)
			SiegeHazards.slow(world, unit, catalog.number("frost_slow"), frost_ticks)
		elif shot.effect == &"tar":
			SiegeHazards.slow(world, unit, 0.6, SimWorld.TICK_RATE * 2)


static func _bounce(world: SimWorld, siege: SiegeBattle, shot: SiegeShot) -> void:
	var direction := (shot.point - shot.origin).normalized()
	if direction.is_zero_approx():
		return
	var start := shot.point
	if shot.section >= 0:
		var section := siege.fortress.segment(shot.section)
		if section == null or not section.passable():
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
	bounce.pierce = shot.pierce
	bounce.bonus_vs = shot.bonus_vs
	siege.shots.append(bounce)
