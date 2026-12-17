class_name Combat
extends RefCounted
## Melee blows, charges and bracing, shooting with aim lead and spread, projectile impacts,
## damage and death.

## Ticks a soldier stays "engaged" after giving or taking a melee blow.
const ENGAGE_TICKS: int = SimWorld.TICK_RATE
## Ticks of galloping for a full-strength charge.
const CHARGE_BUILD_TICKS: int = SimWorld.TICK_RATE
## Ticks standing still before pikes count as set against a charge.
const BRACE_TICKS: int = SimWorld.TICK_RATE * 3 / 4
## A landing projectile hits a body if it lands within body radius + this.
const IMPACT_RADIUS: float = 4.0
## Spread never shrinks below this share even at point-blank range.
const MIN_SPREAD_SHARE: float = 0.2
## A target faster than this (px/s) counts as moving for a miss (miss_offset).
const MOVING_SPEED: float = 8.0

# Diagnostic fork only: test fixtures enable this while stepping one exact
# reference tick. The tap observes locals; it never draws or replays RNG.
static var diagnostic_launch_probe: Callable


static func charge_of(unit: SimUnit) -> float:
	if unit.def.charge_bonus <= 0.0:
		return 0.0
	return clampf(float(unit.run_ticks) / float(CHARGE_BUILD_TICKS), 0.0, 1.0)


static func is_braced(unit: SimUnit) -> bool:
	return unit.def.can_brace() and unit.still_ticks >= BRACE_TICKS


static func melee_possible(world: SimWorld, attacker: SimUnit, target: SimUnit) -> bool:
	return world.siege == null or world.siege.melee_possible(attacker, target)


## Main melee weapon. Handles a charge connecting with, or breaking on, set pikes.
static func melee_attack(world: SimWorld, attacker: SimUnit, target: SimUnit) -> void:
	if not melee_possible(world, attacker, target):
		return
	world.events.append(SimEvent.between(SimEvent.Type.SWING, attacker, target))
	var damage := (
		CombatRules.compute_damage(attacker.def, target.def) + HeroProgress.bonus(world, attacker)
	)
	if is_braced(attacker) and charge_of(target) >= CombatRules.MIN_CHARGE:
		# Set pikes meet a galloping rider first (longer reach): the charge dies on the points.
		damage = roundi(damage * CombatRules.BRACE_COUNTER_MULT)
		target.run_ticks = 0
		world.events.append(SimEvent.between(SimEvent.Type.BRACED, attacker, target, damage))
		_engage(world, attacker, target)
		apply_damage(world, target, damage, attacker.pos)
		return
	var charge := charge_of(attacker)
	var critical := (
		charge < CombatRules.MIN_CHARGE
		and CriticalHits.roll(world, CriticalHits.melee_chance(world, attacker, target))
	)
	if critical:
		damage = (
			CriticalHits.damage(world, attacker.def, target.def)
			+ HeroProgress.bonus(world, attacker)
		)
	damage = Leadership.command_damage(world, attacker, damage)
	var drill := SquadDrill.of(world, attacker)
	if drill != null:
		damage = drill.strike(damage)
	if attacker.cursed_until > world.tick:
		damage = maxi(1, damage * 3 / 4)
	if CombatRules.mounted_guard(attacker.def, target.def):
		damage = maxi(1, roundi(damage * world.db.rules.combat.mounted_guard_factor))
	damage = SquadDrill.ward(attacker.def, world.get_squad(target.squad_id), damage)
	if charge >= CombatRules.MIN_CHARGE:
		attacker.run_ticks = 0
		if is_braced(target):
			var counter := CombatRules.compute_damage(target.def, attacker.def)
			counter = roundi(counter * CombatRules.BRACE_COUNTER_MULT)
			world.events.append(SimEvent.between(SimEvent.Type.BRACED, target, attacker, counter))
			_engage(world, attacker, target)
			apply_damage(world, attacker, counter, target.pos)
			return
		if not target.def.champion:  # a champion sidesteps the lance: a plain blow
			damage = roundi(damage * CombatRules.charge_multiplier(attacker.def, charge))
		world.events.append(SimEvent.between(SimEvent.Type.CHARGE, attacker, target, damage))
		_charge_shock(world, target)
	_engage(world, attacker, target)
	var hit := SimEvent.between(SimEvent.Type.HIT, attacker, target, damage)
	hit.critical = critical
	world.events.append(hit)
	if critical:
		CriticalHits.shock(world, target)
	apply_damage(world, target, damage, attacker.pos)
	Champion.cleave(world, attacker, target, damage)


## A charge that connects shakes the struck squad (rules.combat.charge_shock).
static func _charge_shock(world: SimWorld, victim: SimUnit) -> void:
	var squad := world.get_squad(victim.squad_id)
	var rules := world.db.rules.combat
	if squad != null and squad.shock < rules.charge_shock_cap:
		squad.shock = mini(rules.charge_shock_cap, squad.shock + rules.charge_shock)


## Shooter's dagger/sword when the enemy is too close to shoot.
static func backup_attack(world: SimWorld, attacker: SimUnit, target: SimUnit) -> void:
	if not melee_possible(world, attacker, target):
		return
	world.events.append(SimEvent.between(SimEvent.Type.SWING, attacker, target))
	var damage := CombatRules.compute_backup_damage(attacker.def, target.def)
	_engage(world, attacker, target)
	world.events.append(SimEvent.between(SimEvent.Type.HIT, attacker, target, damage))
	var drill := SquadDrill.of(world, attacker)
	var bounty := drill.kill_gold if attacker.team == 0 and drill != null else 0
	apply_damage(world, target, damage, attacker.pos, bounty)


static func ground_line_clear(world: SimWorld, origin: Vector2, target: Vector2) -> bool:
	return (
		world.siege == null
		or not world.army_balance
		or (
			not world.siege.fortress.blocks_line(origin, target, 0.0)
			and _field_line_clear(world.siege.works, origin, target)
		)
	)


static func _field_line_clear(works: FieldWorks, origin: Vector2, target: Vector2) -> bool:
	return works.walls.is_empty() or works.shot_index.crossing(works, origin, target) >= 1.0


## Ground troops cannot fire through masonry. Fire from the wall and against elevated
## targets is still resolved by the actual projectile height at the crossing.
static func shot_clear(world: SimWorld, shooter: SimUnit, target: SimUnit) -> bool:
	return (
		shooter.z > 0.0
		or target.z > 0.0
		or shooter.def.flyer
		or target.def.flyer
		or ground_line_clear(world, shooter.pos, target.pos)
	)


## Fire with aim lead and spread. True only if a shot was launched.
static func fire(world: SimWorld, shooter: SimUnit, target: SimUnit, keep_clear := Rect2()) -> bool:
	if not shot_clear(world, shooter, target):
		return false
	if world.front != null and shooter.def.projectile == UnitDef.Projectile.BULLET:
		if not world.front.firearm_ready(world, shooter.team):
			return false
	if not BattleSupplies.pay_shot(world, shooter):
		if world.talk != null:
			var squad := world.get_squad(shooter.squad_id)
			if squad != null and squad.talk_flags & BattleTalk.SAID_NO_AMMO == 0:
				squad.talk_flags |= BattleTalk.SAID_NO_AMMO
				world.talk.note(squad, &"no_ammo")
		return false
	for shot in Arcana.shots(world, shooter):  # a mage's surge fires several bolts at once
		_launch(world, shooter, target, keep_clear)
	return true


static func _launch(world: SimWorld, shooter: SimUnit, target: SimUnit, keep_clear: Rect2) -> void:
	var traced := diagnostic_launch_probe.is_valid()
	var rng_start := world.rng.state if traced else 0
	var speed := shooter.def.projectile_speed
	var aim := lead_point(shooter.pos, target, speed) if world.aim_lead else target.pos
	var led := aim
	var distance := shooter.pos.distance_to(aim)
	var rules := world.db.rules.combat
	var drill := SquadDrill.of(world, shooter)
	var extra_reach := drill.extra_reach if drill != null else 0
	if shooter.z > 0.0:
		var squad := world.get_squad(shooter.squad_id)
		if squad != null:
			extra_reach += roundi(squad.rampart_bonus())
	var share := clampf(distance / (shooter.def.attack_range + extra_reach), MIN_SPREAD_SHARE, 1.2)
	var spread := shooter.def.spread * FactionDoctrine.spread_factor(world, shooter)
	if drill != null:
		spread = drill.spread(spread)
	var radius_sample := world.rng.randf()
	var error := spread * share * sqrt(radius_sample)
	var smoke := world.commander != null and world.commander.obscures(world, target.pos)
	if smoke:
		error += rules.smoke_spread
	var angle_sample := world.rng.randf()
	var angle := angle_sample * TAU
	var direction := Vector2.from_angle(angle)
	var spread_offset := direction * error
	aim += spread_offset
	var spread_aim := aim
	var rng_before_miss := world.rng.state if traced else 0
	var miss := Vector2.ZERO
	if world.siege != null and shooter.team == 0:
		miss = miss_offset(world, rules.miss_percent, target)
		aim += miss
	var wind := 0.0
	if (
		world.front != null
		and world.front.weather == "wind"
		and shooter.def.projectile == UnitDef.Projectile.ARROW
	):
		wind = minf(rules.wind_drift_max, distance * rules.wind_drift_share)
		aim.y += wind
	var unclamped := aim
	aim = world.clamp_to_field(aim)
	var clamped := aim
	var blocked := (
		keep_clear.has_area()
		and (keep_clear.has_point(aim) or FieldWorks._entry(keep_clear, shooter.pos, aim) >= 0.0)
	)
	if blocked:
		aim = target.pos
	var flight_ticks := maxi(1, ceili(shooter.pos.distance_to(aim) / speed * SimWorld.TICK_RATE))
	var projectile := world.projectiles.acquire()
	projectile.setup(world.next_projectile_id(), shooter, aim, world.tick, flight_ticks)
	projectile.target_height = target.z
	projectile.crit_aim = CriticalHits.aim_chance(world, shooter, distance, extra_reach)
	if drill != null:
		projectile.drill_percent = drill.damage_percent
		projectile.drill_flat = drill.flat_damage
		projectile.crit_aim += drill.crit + drill.school_crit
		projectile.school_shot_percent = drill.shot_percent
		if shooter.team == 0:
			projectile.school_kill_gold = drill.kill_gold
	var event := SimEvent.between(SimEvent.Type.FIRE, shooter, target)
	event.ranged = true
	world.events.append(event)
	if traced:
		(
			diagnostic_launch_probe
			. call(
				world,
				projectile.id,
				{
					"source": shooter.id,
					"target_id": target.id,
					"team": shooter.team,
					"kind": projectile.kind,
					"origin": shooter.pos,
					"target": target.pos,
					"velocity": target.velocity,
					"speed": speed,
					"aim_lead": world.aim_lead,
					"led": led,
					"distance": distance,
					"reach": shooter.def.attack_range + extra_reach,
					"share": share,
					"spread": spread,
					"smoke": smoke,
					"radius_sample": radius_sample,
					"error": error,
					"angle_sample": angle_sample,
					"angle": angle,
					"direction": direction,
					"spread_offset": spread_offset,
					"spread_aim": spread_aim,
					"miss": miss,
					"miss_percent": rules.miss_percent,
					"moving_threshold": MOVING_SPEED,
					"rng_start": rng_start,
					"rng_before_miss": rng_before_miss,
					"rng_end": world.rng.state,
					"wind": wind,
					"unclamped": unclamped,
					"clamped": clamped,
					"blocked": blocked,
					"aim": aim,
				}
			)
		)


## Where a defender's shot strays when it misses (0.19.0): Vector2.ZERO on a hit. It misses
## with [param percent] (combat.moving_miss_percent of that against a moving target) and then
## lands combat.miss_scatter px off its aim, where it may still find someone else.
static func miss_offset(world: SimWorld, percent: int, target: SimUnit) -> Vector2:
	var rules := world.db.rules.combat
	var chance := percent * 100
	if target.velocity.length_squared() > MOVING_SPEED * MOVING_SPEED:
		chance = chance * rules.moving_miss_percent / 100
	if world.rng.randi_range(0, 9999) >= chance:
		return Vector2.ZERO
	return Vector2.from_angle(world.rng.randf() * TAU) * rules.miss_scatter


## Where to aim so a projectile flying at [param speed] meets a target moving straight on.
static func lead_point(from: Vector2, target: SimUnit, speed: float) -> Vector2:
	var point := target.pos
	for i in 2:
		var flight_time := from.distance_to(point) / speed
		point = target.pos + target.velocity * flight_time
	return point


## Lands every projectile due this tick and recycles it.
static func resolve_impacts(world: SimWorld, query: Array[SimUnit]) -> void:
	for projectile in world.projectiles.active:
		if world.siege != null and _blocked_projectile(world, projectile):
			projectile.arrive_tick = world.tick
		elif projectile.arrive_tick == world.tick:
			_impact(world, projectile, query)
	world.projectiles.expire(world.tick)


static func _blocked_projectile(world: SimWorld, projectile: SimProjectile) -> bool:
	if projectile.shooter_def.flyer:
		return false
	var wall := world.siege.fortress
	var ground := (
		world.army_balance and projectile.origin_height == 0.0 and projectile.target_height == 0.0
	)
	var works := world.siege.works
	if ground and not works.walls.is_empty() and world.tick > projectile.launch_tick:
		var begin := float(world.tick - 1)
		var end := float(world.tick)
		var impact := works.shot_index.crossing(
			works, projectile.position_at(begin), projectile.position_at(end)
		)
		if impact < 1.0:
			return _wall_miss(world, projectile, lerpf(begin, end, impact))
	if wall.ring != null and _blocked_by_ring(world, projectile, wall, ground):
		return true
	if wall.side(projectile.origin) == wall.side(projectile.target):
		return false
	var ratio := inverse_lerp(projectile.origin.x, projectile.target.x, wall.x)
	var crossing := lerpf(float(projectile.launch_tick), float(projectile.arrive_tick), ratio)
	if crossing <= float(world.tick - 1) or crossing > float(world.tick):
		return false
	var height := 0.0 if ground else projectile.height_at(crossing)
	if not wall.blocks_front_line(projectile.origin, projectile.target, height):
		return false
	return _wall_miss(world, projectile, crossing)


static func _blocked_by_ring(
	world: SimWorld, shot: SimProjectile, wall: SiegeFortress, ground: bool
) -> bool:
	if world.tick <= shot.launch_tick:
		return false
	var begin := float(world.tick - 1)
	var end := float(world.tick)
	var impact := wall.ring.crossing(shot.position_at(begin), shot.position_at(end))
	if impact >= 1.0:
		return false
	var time := lerpf(begin, end, impact)
	if not ground and shot.height_at(time) >= wall.height:
		return false
	return _wall_miss(world, shot, time)


static func _wall_miss(world: SimWorld, shot: SimProjectile, tick: float) -> bool:
	var event := SimEvent.from_projectile(SimEvent.Type.MISS, shot, null)
	event.to = shot.position_at(tick)
	world.events.append(event)
	return true


static func _impact(world: SimWorld, projectile: SimProjectile, query: Array[SimUnit]) -> void:
	query.clear()
	world.grid.query_radius(projectile.target, world.max_radius + IMPACT_RADIUS, query)
	var victim: SimUnit = null
	var best := INF
	for unit in query:
		if (
			unit.team == projectile.team
			or not unit.is_alive()
			or unit.z != projectile.target_height
		):
			continue
		var dist := unit.pos.distance_to(projectile.target)
		if dist > unit.def.radius + IMPACT_RADIUS:
			continue
		if (
			projectile.origin_height == 0.0
			and unit.z == 0.0
			and not projectile.shooter_def.flyer
			and not unit.def.flyer
			and not ground_line_clear(world, projectile.target, unit.pos)
		):
			continue
		if dist < best or (dist == best and victim != null and unit.id < victim.id):
			victim = unit
			best = dist
	if victim == null:
		world.events.append(SimEvent.from_projectile(SimEvent.Type.MISS, projectile, null))
		Arcana.impact(world, projectile, null)
		return
	var critical := CriticalHits.roll(world, CriticalHits.shot_chance(world, projectile, victim))
	var damage := (
		CriticalHits.damage(world, projectile.shooter_def, victim.def)
		if critical
		else CombatRules.compute_damage(projectile.shooter_def, victim.def)
	)
	var squad := world.get_squad(victim.squad_id)
	var rules := world.db.rules.combat
	var cover := 1.0
	if (
		world.morale != null
		and victim.def.has_tag(&"shield")
		and (squad == null or CombatRules.from_front(squad.facing, victim.pos, projectile.origin))
	):
		cover = rules.shield_projectile_factor
	var arrow := projectile.shooter_def.projectile == UnitDef.Projectile.ARROW
	var shielded := CombatRules.missile_factor(victim.def, arrow, cover, rules.arrow_ward_factor)
	if shielded < 1.0:
		damage = CombatRules.scale_damage(damage, shielded, world.rng.randf())
	if victim.def.has_tag(&"cavalry"):
		damage = maxi(1, roundi(damage * rules.cavalry_missile_factor))
	if squad != null and squad.projectile_damage_factor < 1.0:
		damage = maxi(1, roundi(damage * squad.projectile_damage_factor))
	if projectile.drill_percent != 0 or projectile.drill_flat != 0:
		damage = maxi(1, damage * (100 + projectile.drill_percent) / 100 + projectile.drill_flat)
	if projectile.school_shot_percent > 0:
		damage = roundi(damage * (100 + projectile.school_shot_percent) / 100.0)
	damage = Arcana.damage(world, projectile, victim, damage)
	damage = SquadDrill.ward(projectile.shooter_def, squad, damage)
	var hit := SimEvent.from_projectile(SimEvent.Type.HIT, projectile, victim, damage)
	hit.critical = critical
	world.events.append(hit)
	if critical:
		CriticalHits.shock(world, victim)
	apply_damage(world, victim, damage, projectile.origin, projectile.school_kill_gold)
	Arcana.impact(world, projectile, victim)


## The only place where hp goes down. Death leaves a corpse; removal happens at tick end.
static func apply_damage(
	world: SimWorld, victim: SimUnit, damage: int, source_pos: Vector2, school_bounty: int = 0
) -> void:
	if not victim.is_alive():
		return
	if world.supplies != null and victim.team == (1 if world.assault_player != null else 0):
		damage = maxi(1, damage - world.supplies.armor)
	var squad := world.get_squad(victim.squad_id)
	if squad != null and squad.carried_engine >= 0 and world.siege != null:
		damage = LadderCrew.damage(world.siege.catalog, damage)
	if squad != null and squad.guard_until > world.tick:
		damage = maxi(1, roundi(damage * world.db.rules.combat.guard_damage_factor))
	if squad != null and squad.hero_gear == HeroProgress.Gear.VEST:
		damage = maxi(1, damage - world.db.rules.heroes.vest_armor)
	if squad != null and squad.drill != null:
		damage = squad.drill.endure(damage)
	damage = Champion.ward(world, victim, damage)
	var siege := world.siege
	if (
		victim.team == 1
		and siege != null
		and not world.attacker_controlled
		and not victim.def.flyer
		and victim.z == 0.0
		and victim.pos.x > siege.fortress.x
		and damage > 0
		and damage < victim.hp
		and victim.pos.distance_squared_to(source_pos) >= DangerMap.FIRE_SHOT_RANGE ** 2
	):
		siege.danger.observe_fire(victim, damage, world.tick)
	victim.hp = maxi(0, victim.hp - damage)
	if victim.hp > 0:
		return
	victim.state = SimUnit.State.DEAD
	var incidents := world.siege.incidents if world.siege != null else null
	if incidents != null:
		incidents.record_death(world, victim, squad)
	if world.supplies != null and victim.team == (0 if world.assault_player != null else 1):
		world.supplies.record_kill(victim.def, world.db.rules.doctrine)
		world.supplies.shooter_gold += school_bounty
	elif victim.team == 1 and world.commander != null and world.commander.camp != null:
		world.commander.camp.record_kill(victim.def)
	if victim.team == 1 and incidents != null:
		incidents.lucky_find(world, victim.def)
	var died := SimEvent.new()
	died.type = SimEvent.Type.DIED
	died.target_id = victim.id
	died.source_team = victim.team
	died.from = source_pos
	died.to = victim.pos
	world.events.append(died)
	world.add_corpse(SimCorpse.new(victim.pos, victim.def, victim.team, world.tick))


static func _engage(world: SimWorld, a: SimUnit, b: SimUnit) -> void:
	# A fresh contact calls both squads at once, whatever their cadence (SimSchedule).
	if a.engaged_ticks == 0:
		SquadCadence.note_contact(world, a.squad_id)
	if b.engaged_ticks == 0:
		SquadCadence.note_contact(world, b.squad_id)
	a.engaged_ticks = ENGAGE_TICKS
	b.engaged_ticks = ENGAGE_TICKS
