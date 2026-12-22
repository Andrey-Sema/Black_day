extends RefCounted
## Observes the published native battle. A manual wall battery may make one useful
## UI turn or one ordinary focused shot at observed hostile artillery.

const ARTILLERY: Array[StringName] = [&"lob", &"bolt", &"ball"]


class Aim:
	var tower: SiegeTower
	var engine: SiegeMachine
	var direction: int
	var distance: float

	func better_than(other: Aim) -> bool:
		if other == null:
			return true
		var firing := engine.state == SiegeMachine.State.WORK
		var other_firing := other.engine.state == SiegeMachine.State.WORK
		if firing != other_firing:
			return firing
		if distance != other.distance:
			return distance < other.distance
		if engine.id != other.engine.id:
			return engine.id < other.engine.id
		return tower.site < other.tower.site


static func artillery(engine: SiegeMachine) -> bool:
	return (
		engine.hp > 0
		and engine.active()
		and not engine.carried()
		and engine.profile.mode in ARTILLERY
	)


static func order(world: SimWorld) -> SiegeCommand:
	var siege := world.siege
	if world.commander == null or world.commander.raid or world.supplies == null:
		return null
	var step := roundi(siege.catalog.number("tower_aim_step"))
	var limit := roundi(siege.catalog.number("tower_aim_limit"))
	if step <= 0 or limit <= 0:
		return null
	var best: Aim
	for tower: SiegeTower in siege.towers.values():
		if not _ready(world, tower):
			continue
		var aim := _aim(siege, tower, step, limit)
		if aim != null and aim.better_than(best):
			best = aim
	if best == null:
		return null
	var side := SiegeCommand.AIM_LEFT if best.direction < 0 else SiegeCommand.AIM_RIGHT
	var cmd := SiegeCommand.create(
		world.tick + 1, SiegeCommand.Action.AIM_TOWER, best.tower.section, [], side
	)
	cmd.spot = best.tower.site
	return cmd


## Only act when a lawful shot can be attempted now. The native owner is the
## final authority on reach, field of fire and whether the gun can still fire.
static func focus(world: SimWorld) -> BatteryFocusCommand:
	var siege := world.siege
	if world.supplies == null:
		return null
	var best: Aim
	for tower: SiegeTower in siege.towers.values():
		if (
			not BatteryFocusCommand.can_order(world, tower)
			or maxi(tower.ready_at, tower.sabotaged_until) > world.tick + 1
			or world.supplies.powder < tower.powder_cost(world.db.rules.economy)
		):
			continue
		var origin := tower.point(siege.fortress)
		var reach := TowerLines.reach(siege, tower)
		for engine in siege.machines:
			if not artillery(engine):
				continue
			var delta := engine.pos - origin
			var distance := delta.length()
			var covers := (
				tower.auto_can_face(delta)
				if tower.automatic_gun(siege)
				else tower.covers(origin, engine.pos)
			)
			if distance > reach or not covers:
				continue
			var aim := Aim.new()
			aim.tower = tower
			aim.engine = engine
			aim.distance = distance
			if aim.better_than(best):
				best = aim
	if best == null:
		return null
	return BatteryFocusCommand.create(world.tick + 1, best.tower.site, best.engine.id)


static func _ready(world: SimWorld, tower: SiegeTower) -> bool:
	var siege := world.siege
	var section := siege.fortress.segment(tower.section)
	return (
		section != null
		and section.hp > 0
		and not section.captured
		and tower.hp > 0
		and tower.site >= 0
		and tower.profile.damage > 0
		and tower.sector()
		and not tower.on_field()
		and not tower.ring_turret
		and not tower.automatic_gun(siege)
		and maxi(tower.ready_at, tower.sabotaged_until) <= world.tick
		and world.supplies.powder >= tower.powder_cost(world.db.rules.economy)
	)


static func _aim(siege: SiegeBattle, tower: SiegeTower, step: int, limit: int) -> Aim:
	var origin := tower.point(siege.fortress)
	var reach := TowerLines.reach(siege, tower)
	var result: Aim
	for engine in siege.machines:
		if not artillery(engine):
			continue
		var offset := engine.pos - origin
		var distance := offset.length()
		if distance > reach:
			continue
		# Do not drop a machine which the battery could already shoot; turning
		# delays the next shot. Never churn through several speculative angles.
		if tower.covers(origin, engine.pos):
			return null
		var direction := 1 if tower.facing().cross(offset) > 0.0 else -1
		var turn := clampi(tower.aim + direction * step, -limit, limit) - tower.aim
		if (
			not turn
			or (
				offset.normalized().dot(tower.facing().rotated(deg_to_rad(float(turn))))
				< tower.profile.arc_cos
			)
		):
			continue
		var aim := Aim.new()
		aim.tower = tower
		aim.engine = engine
		aim.direction = direction
		aim.distance = distance
		if aim.better_than(result):
			result = aim
	return result
