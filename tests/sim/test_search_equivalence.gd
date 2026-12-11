extends TestCase
## The target searches of SquadAI and UnitAI prune candidates early for speed. Each pruned
## search must pick exactly what a plain scan over every squad or soldier picks: a mismatch
## is a missed enemy, or a silent change of every battle (and of replay checksums). The
## reference scans below keep the plain form of the search rules; change both together.

const SAMPLE_TICKS: Array[int] = [60, 240, 420, 600, 900]

var _db: GameDB


func before_each() -> void:
	_db = load_db()


func test_squad_target_search_matches_a_plain_scan() -> void:
	var checked := 0
	for world in _battles():
		var tick := 0
		for sample in SAMPLE_TICKS:
			while tick < sample and world.get_winner() == SimWorld.NO_WINNER:
				world.step()
				tick += 1
			checked += _compare_squad_targets(world)
	assert_true(checked > 200, "enough searches compared (%d)" % checked)


## Regression: the grid was queried with the bare reach, a gap between bodies, so an enemy
## within reach whose centre stood in a cell just outside it was missed (~0.2% of searches).
func test_soldier_target_search_matches_a_plain_scan() -> void:
	var checked := 0
	var query: Array[SimUnit] = []
	for world in _battles():
		var tick := 0
		for sample in SAMPLE_TICKS:
			while tick < sample and world.get_winner() == SimWorld.NO_WINNER:
				world.step()
				tick += 1
			for unit in world.units:
				for reach: float in [20.0, 90.0, 160.0]:
					var fast := UnitAI._nearest_in_grid(world, unit, reach, query)
					var plain := _plain_nearest(world, unit, reach)
					checked += 1
					if fast != plain:
						fail("tick %d unit %d reach %.0f" % [world.tick, unit.id, reach])
						return
	assert_true(checked > 1000, "enough searches compared (%d)" % checked)


## The current enemy wins against a squad up to ~15% nearer, even a little beyond the reach:
## the early distance cut must not drop it before that margin applies.
func test_current_enemy_slightly_beyond_reach_is_kept() -> void:
	var world := SimWorld.new(_db, 3, BattleSetup.FIELD)
	var squad := world.spawn_squad(&"swordsman", 0, Vector2(500, 300), Vector2.RIGHT)
	var reach := squad.def.sight_range + squad.width()
	var enemy := world.spawn_squad(&"militia", 1, Vector2(500 + reach * 1.08, 300), Vector2.LEFT)
	squad.retarget_phase = 0
	squad.target_squad_id = enemy.id
	assert_eq(_plain_target(world, squad, false), enemy, "plain rule keeps it")
	assert_eq(SquadAI._target_squad(world, squad, false), enemy, "pruned search keeps it")
	squad.target_squad_id = -1
	assert_eq(SquadAI._target_squad(world, squad, false), null, "a new enemy must be in reach")


func _battles() -> Array[SimWorld]:
	var worlds: Array[SimWorld] = [
		BattleSetup.from_replay(_db, BattleSetup.sandbox_replay(3, false)),
		BattleSetup.from_replay(_db, BattleSetup.sandbox_replay(7, true)),
		BattleSetup.from_replay(_db, BattleSetup.commander_replay(5, 1, 0)),
	]
	return worlds


## Runs the real search on every squad as if it were its retarget tick, then restores it.
func _compare_squad_targets(world: SimWorld) -> int:
	var checked := 0
	for squad in world.squads:
		var saved_target := squad.target_squad_id
		var saved_phase := squad.retarget_phase
		var saved_thought := squad.thought_tick
		squad.retarget_phase = posmod(-world.tick, SquadAI.RETARGET_PERIOD)
		squad.thought_tick = -1  # not yet decided this tick (squads decide every few: SimSchedule)
		for holding: bool in [false, true]:
			squad.target_squad_id = saved_target
			var plain := _plain_target(world, squad, holding)
			var fast := SquadAI._target_squad(world, squad, holding)
			checked += 1
			if fast != plain:
				fail("tick %d squad %d holding %s" % [world.tick, squad.id, holding])
		squad.target_squad_id = saved_target
		squad.retarget_phase = saved_phase
		squad.thought_tick = saved_thought
	return checked


## SquadAI._target_squad without the early cuts (on a retarget tick).
func _plain_target(world: SimWorld, squad: SimSquad, holding: bool) -> SimSquad:
	var current := world.get_squad(squad.target_squad_id)
	var lost := squad.target_squad_id != -1 and (current == null or not current.is_alive())
	var reach := squad.def.sight_range + squad.width()
	if world.front != null:
		reach *= world.front.visibility()
	if holding and not squad.def.is_ranged():
		reach = SquadAI.HOLD_ENGAGE_RANGE
	var best: SimSquad = null
	var best_dist := reach * reach
	for other in world.squads:
		if other.team == squad.team or not other.is_alive():
			continue
		if not squad.def.is_ranged() and (other.wall_section >= 0) != (squad.wall_section >= 0):
			continue
		var dist := squad.anchor.distance_squared_to(other.anchor)
		if world.morale != null:
			if dist >= reach * reach:
				continue
			if other.def.has_tag(&"saboteur"):
				dist *= 0.45
			if other.routed:
				dist *= 2.0
		if other == current and not lost:
			dist *= SquadAI.RETARGET_MARGIN_SQ
		if dist < best_dist or (dist == best_dist and best != null and other.id < best.id):
			best = other
			best_dist = dist
	return best


## UnitAI._nearest_in_grid as a scan over every soldier of the world.
func _plain_nearest(world: SimWorld, unit: SimUnit, reach: float) -> SimUnit:
	var best: SimUnit = null
	var best_gap := INF
	for other in world.units:
		if other.team == unit.team or not other.is_alive():
			continue
		if world.siege != null and not world.siege.melee_possible(unit, other):
			continue
		var gap := CombatRules.gap_between(unit.pos, unit.def.radius, other.pos, other.def.radius)
		if gap > reach:
			continue
		if world.morale != null and other.def.has_tag(&"saboteur"):
			gap -= 45.0
		if gap < best_gap or (gap == best_gap and best != null and other.id < best.id):
			best = other
			best_gap = gap
	return best
