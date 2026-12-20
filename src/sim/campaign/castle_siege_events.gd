class_name CastleSiegeEvents
extends RefCounted
## Rank-II castle relief and recovery, isolated from the core combat random stream.

const CAVALRY: StringName = &"dragoon"
const GUARD: Array[StringName] = [&"greatsword", &"swordsman"]
const CAVALRY_COUNT: int = 2
const POSTERN_CLEARANCE: float = 85.0

var record: CastleEventRecord
var day: int
var room: int
var cavalry_ids := PackedInt32Array()
var native_guard_ids := PackedInt32Array()
var corruption_gold: int = 0
var _roll_start: int = 0
var _pending_cavalry: int = 0
var _guard_next: int = 0
var _guard_target := Vector2.INF
var _watch_walls: Array[SiegeSegment] = []
var _watch_towers: Array[SiegeTower] = []
var _tower_start_hp: Dictionary[int, int] = {}


func _init(p_record: CastleEventRecord, p_day: int, p_room: int, siege: SiegeBattle) -> void:
	record = p_record
	day = p_day
	room = maxi(0, p_room)
	for piece in siege.fortress.segments:
		if piece.hp > 0:
			_watch_walls.append(piece)
	if siege.fortress.ring != null:
		for piece in siege.fortress.ring.pieces:
			if piece.hp > 0:
				_watch_walls.append(piece)
	for tower: SiegeTower in siege.towers.values():
		if tower.hp > 0:
			_watch_towers.append(tower)
			_tower_start_hp[tower.site] = tower.hp
	for tower in siege.works.towers:
		if tower.hp > 0:
			_watch_towers.append(tower)
			_tower_start_hp[tower.site] = tower.hp


func step(world: SimWorld) -> void:
	if world.siege.phase != SiegeBattle.Phase.ASSAULT:
		return
	var rules := world.db.rules.events
	if (
		record.cavalry_day != day
		and room - world.supplies.raid_squads.size() >= CAVALRY_COUNT
		and world.tick % rules.vassal_period_ticks == 0
		and _roll(world, 1, rules.vassal_chance)
	):
		_queue_cavalry(world)
	if (
		record.gold_day != day
		and world.tick % rules.corruption_period_ticks == 0
		and _roll(world, 2, rules.corruption_chance)
	):
		_recover_gold(world, rules)
	if _pending_cavalry > 0:
		_advance_cavalry(world)
	if not record.guard_used:
		_watch_line(world)
		if (
			record.breaches.size() >= rules.guard_lost_walls
			or record.hit_towers.size() >= rules.guard_hit_towers
		):
			record.guard_used = true
			_guard_next = GUARD.size()
			world.siege.message("Ferdinand's Guard: reinforcements are rushing to the breach!")
	if _guard_next > 0 and world.tick % 5 == 0:
		_deploy_guards(world)


func _roll(world: SimWorld, field: int, chance: int) -> bool:
	return posmod(hash([world.rng_seed, day, world.tick, field, 424739]), 10000) < chance


func _recover_gold(world: SimWorld, rules: EventRules) -> void:
	record.gold_day = day
	var span := maxi(1, rules.corruption_gold_max - rules.corruption_gold_min + 1)
	var amount := rules.corruption_gold_min + posmod(hash([world.rng_seed, day, 463193]), span)
	corruption_gold = mini(amount, world.supplies.costs.gold_limit - world.supplies.starting_gold)
	world.supplies.starting_gold += corruption_gold
	world.siege.message("Corrupt official exposed: +%d gold", [corruption_gold])


func _queue_cavalry(world: SimWorld) -> void:
	record.cavalry_day = day
	_roll_start = world.tick
	_pending_cavalry = CAVALRY_COUNT
	world.supplies.raid_room = mini(world.supplies.raid_room, room - CAVALRY_COUNT)
	world.siege.message("Vassal's Loyalty: two cavalry squads ride for the north gate")


func postern_open(world: SimWorld) -> bool:
	var gate := _postern(world)
	if not gate.is_finite():
		return false
	for ordinal in CAVALRY_COUNT:
		var point := convoy_point(world, ordinal)
		if point.is_finite() and point.distance_squared_to(gate) < POSTERN_CLEARANCE ** 2:
			return true
	return false


## Transit is intentionally not combat: the patrols have no army IDs until the final muster.
## Both visuals and spawning use this fixed-tick path, so replays cannot reroll the arrival.
func convoy_point(world: SimWorld, ordinal: int, sample_tick: int = -1) -> Vector2:
	if _roll_start <= 0 or ordinal < CAVALRY_COUNT - _pending_cavalry or ordinal >= CAVALRY_COUNT:
		return Vector2.INF
	var tick := world.tick if sample_tick < 0 else sample_tick
	var elapsed := tick - _roll_start - ordinal * world.db.rules.events.vassal_spacing_ticks
	if elapsed < 0:
		return Vector2.INF
	var points := _route(world)
	var distance := float(elapsed) * world.db.rules.events.vassal_march_speed / SimWorld.TICK_RATE
	for leg in range(1, points.size()):
		var span := points[leg - 1].distance_to(points[leg])
		if distance < span:
			return points[leg - 1].lerp(points[leg], distance / span)
		distance -= span
	return points[points.size() - 1]


func _route(world: SimWorld) -> PackedVector2Array:
	var gate := _postern(world)
	var well := _well(world, 0)
	if not gate.is_finite():
		# Custom training maps without side walls still arrange an uncontested west arrival.
		return PackedVector2Array([Vector2(world.bounds.position.x, well.y), well])
	var north := gate.y - POSTERN_CLEARANCE
	var west := minf(world.bounds.position.x + 32.0, gate.x - POSTERN_CLEARANCE)
	return PackedVector2Array(
		[
			Vector2(west, world.siege.fortress.bounds.get_center().y),
			Vector2(west, north),
			Vector2(gate.x, north),
			Vector2(gate.x, gate.y + POSTERN_CLEARANCE),
			well,
		]
	)


static func _postern(world: SimWorld) -> Vector2:
	return CampaignDeployment.north_postern(world.siege.fortress)


static func _well(world: SimWorld, ordinal: int) -> Vector2:
	return CampaignDeployment.well_muster(world, ordinal)


func _advance_cavalry(world: SimWorld) -> void:
	if world.tick % 5 != 0:
		return
	var ordinal := CAVALRY_COUNT - _pending_cavalry
	var point := convoy_point(world, ordinal)
	if not point.is_finite() or not point.is_equal_approx(_well(world, 0)):
		return
	var def := world.db.get_unit(CAVALRY)
	var anchor := DefenderGround.muster(
		world, def, _well(world, ordinal), CampaignDeployment.well_footprint(world)
	)
	if not anchor.is_finite():
		return  # no sacrifice of collision safety: keep waiting for a free formation
	var squad := world.spawn_squad(CAVALRY, 0, anchor, Vector2.RIGHT)
	BattleSupplies.drill_garrison(world, squad)
	squad.stance = SimSquad.Stance.HOLD_GROUND
	cavalry_ids.append(squad.id)
	_pending_cavalry -= 1
	if _pending_cavalry == 0:
		world.siege.message("Vassal's cavalry assembled at the well")


func _watch_line(world: SimWorld) -> void:
	for piece in _watch_walls:
		if piece.hp != 0 or piece.dismantled or piece.gate or piece.index in record.breaches:
			continue
		record.breaches.append(piece.index)
		_guard_target = world.siege.fortress.face(piece, 0, 42.0)
	for tower in _watch_towers:
		if tower.hp < _tower_start_hp[tower.site] and tower.site not in record.hit_towers:
			record.hit_towers.append(tower.site)
			_guard_target = tower.point(world.siege.fortress)


func _deploy_guards(world: SimWorld) -> void:
	while _guard_next > 0:
		var index := GUARD.size() - _guard_next
		var id := GUARD[index]
		var keep := world.siege.keep
		var origin := keep.point + Vector2(keep.radius + 45.0, (index * 2 - 1) * 55.0)
		var at := DefenderGround.muster(world, world.db.get_unit(id), origin)
		if not at.is_finite():
			return
		var squad := world.spawn_squad(id, 0, at, Vector2.RIGHT)
		BattleSupplies.drill_garrison(world, squad)
		squad.morale_immune = true
		SquadDrill.ensure(squad).fearless = true
		squad.resolve = 0
		if _guard_target.is_finite():
			var goal := world.siege.fortress.courtyard_bounds().grow(-42.0)
			var point := _guard_target.clamp(goal.position, goal.end)
			var facing := at.direction_to(point) if not at.is_equal_approx(point) else Vector2.RIGHT
			squad.issue(SquadOrder.new(SimSquad.Order.ATTACK_MOVE, point, facing), false)
		_guard_next -= 1


## Grant the recorded payout and enlist arrived cavalry into the normal casualty pipeline.
## If the day ended before arrival, its travelling squads safely finish assembly off-camera.
func settle(state: CampaignState, world: SimWorld) -> int:
	state.castle_event_record = record
	var reward := 0
	if corruption_gold > 0:
		reward = state.earn("corruption", corruption_gold)
	for id in cavalry_ids:
		world.supplies.deployment[state.next_id] = id
		state.reinforce(world.db.get_unit(CAVALRY))
	for index in _pending_cavalry:
		state.reinforce(world.db.get_unit(CAVALRY))
	return reward


func checksum() -> int:
	return hash(
		[
			record.write(),
			cavalry_ids,
			corruption_gold,
			_roll_start,
			_pending_cavalry,
			_guard_next,
			_guard_target,
		]
	)
