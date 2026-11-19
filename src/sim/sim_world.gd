class_name SimWorld
extends RefCounted
## The whole battle state and its fixed-tick update. Deterministic: the same seed, setup and
## command list always produce the same result (see tests/sim/test_determinism.gd).
## Rules: no Node, no Input, no Time, no autoloads, no float time accumulators.

const TICK_RATE: int = 20
const RETARGET_PERIOD: int = 10  ## ticks between target re-evaluations (staggered per unit)
const GRID_CELL: float = 128.0
const NO_WINNER: int = -1
const DRAW: int = -2

var tick: int = 0
var rng_seed: int
var bounds: Rect2  ## x: along the battlefield, y: depth
var db: GameDB
var units: Array[SimUnit] = []  ## alive units in spawn order (deterministic iteration)
var events: Array[SimEvent] = []  ## produced by the last step(), read by views

var _by_id: Dictionary[int, SimUnit] = {}
var _next_id: int = 1
var _grid: SpatialHash = SpatialHash.new(GRID_CELL)
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _pending: Array[SimCommand] = []
var _team_advance: Dictionary[int, float] = {}
var _query: Array[int] = []  ## scratch buffer, reused to avoid allocations every tick


func _init(p_db: GameDB, p_seed: int, p_bounds: Rect2) -> void:
	db = p_db
	rng_seed = p_seed
	bounds = p_bounds
	_rng.seed = p_seed


func spawn_unit(def_id: StringName, team: int, pos: Vector2) -> SimUnit:
	var unit := SimUnit.new(_next_id, db.get_unit(def_id), team, clamp_to_field(pos))
	_next_id += 1
	unit.retarget_phase = unit.id % RETARGET_PERIOD
	units.append(unit)
	_by_id[unit.id] = unit
	_grid.insert(unit.id, unit.pos)
	return unit


func get_unit(id: int) -> SimUnit:
	if _by_id.has(id):
		return _by_id[id]
	return null


## Direction along x in which idle units of [param team] advance: +1, -1 or 0 (hold).
func set_team_advance(team: int, direction: float) -> void:
	_team_advance[team] = signf(direction)


func queue_command(cmd: SimCommand) -> void:
	assert(cmd.tick > tick, "command must target a future tick")
	_pending.append(cmd)


func clamp_to_field(point: Vector2) -> Vector2:
	return point.clamp(bounds.position, bounds.end)


func alive_count(team: int) -> int:
	var count := 0
	for unit in units:
		if unit.team == team:
			count += 1
	return count


## Winning team id, DRAW when nobody is left, NO_WINNER while both sides fight.
func get_winner() -> int:
	var teams: Dictionary[int, bool] = {}
	for unit in units:
		teams[unit.team] = true
	if teams.is_empty():
		return DRAW
	if teams.size() == 1:
		return teams.keys()[0]
	return NO_WINNER


func step() -> void:
	tick += 1
	events.clear()
	_apply_commands()
	for unit in units:
		unit.prev_pos = unit.pos
	for unit in units:
		if unit.is_alive():
			_update_unit(unit)
	_separate_bodies()
	_remove_dead()


## Hash of everything that matters. Equal checksums == identical battles.
func checksum() -> int:
	var data := PackedInt64Array([tick, _next_id, units.size()])
	for unit in units:
		data.append(unit.id)
		data.append(unit.hp)
		data.append(roundi(unit.pos.x * 100.0))
		data.append(roundi(unit.pos.y * 100.0))
		data.append(unit.state)
		data.append(unit.target_id)
	return hash(data)


## Invariant check, run every tick in tests and debug builds. Returns problems found.
func validate() -> PackedStringArray:
	var problems := PackedStringArray()
	if _grid.size() != units.size():
		problems.append("grid has %d ids, world has %d units" % [_grid.size(), units.size()])
	var field := bounds.grow(0.5)
	for unit in units:
		if not unit.is_alive():
			problems.append("dead unit %d still in world" % unit.id)
		if unit.hp <= 0 or unit.hp > unit.def.max_hp:
			problems.append("unit %d hp %d outside 1..%d" % [unit.id, unit.hp, unit.def.max_hp])
		if not unit.pos.is_finite() or not field.has_point(unit.pos):
			problems.append("unit %d bad position %s" % [unit.id, unit.pos])
		if unit.cooldown_ticks < 0:
			problems.append("unit %d negative cooldown" % unit.id)
	return problems


func _apply_commands() -> void:
	if _pending.is_empty():
		return
	var later: Array[SimCommand] = []
	for cmd in _pending:
		if cmd.tick == tick:
			cmd.apply(self)
		else:
			later.append(cmd)
	_pending = later


func _update_unit(unit: SimUnit) -> void:
	if unit.cooldown_ticks > 0:
		unit.cooldown_ticks -= 1
	if unit.order == SimUnit.Order.MOVE:
		unit.state = SimUnit.State.MOVING
		if _move_towards(unit, unit.order_point, 0.0):
			unit.order = SimUnit.Order.NONE
		return
	var target := get_unit(unit.target_id)
	var target_lost := unit.target_id != -1 and target == null
	if target_lost or (tick + unit.retarget_phase) % RETARGET_PERIOD == 0:
		target = _find_target(unit)
		unit.target_id = target.id if target != null else -1
	if target == null:
		_advance_or_idle(unit)
		return
	var gap := CombatRules.gap_between(unit.pos, unit.def.radius, target.pos, target.def.radius)
	if gap <= unit.def.attack_range:
		unit.state = SimUnit.State.ATTACKING
		if unit.cooldown_ticks == 0:
			_attack(unit, target, gap)
			unit.cooldown_ticks = unit.def.attack_interval_ticks
	else:
		unit.state = SimUnit.State.MOVING
		var stop := unit.def.radius + target.def.radius + unit.def.attack_range * 0.9
		_move_towards(unit, target.pos, stop)


func _advance_or_idle(unit: SimUnit) -> void:
	var direction: float = _team_advance.get(unit.team, 0.0)
	if direction == 0.0:
		unit.state = SimUnit.State.IDLE
		return
	unit.state = SimUnit.State.MOVING
	_move_towards(unit, unit.pos + Vector2(direction * 1000.0, 0.0), 0.0)


## Moves one tick towards [param point]; returns true when within [param stop_distance].
func _move_towards(unit: SimUnit, point: Vector2, stop_distance: float) -> bool:
	var offset := point - unit.pos
	var distance := offset.length()
	if distance <= stop_distance:
		return true
	var step_len := unit.def.speed / float(TICK_RATE)
	if distance - stop_distance <= step_len:
		unit.pos = clamp_to_field(unit.pos + offset / distance * (distance - stop_distance))
		_grid.move(unit.id, unit.pos)
		return true
	unit.pos = clamp_to_field(unit.pos + offset / distance * step_len)
	_grid.move(unit.id, unit.pos)
	return false


## Nearest living enemy within sight; ties broken by lower id for determinism.
func _find_target(unit: SimUnit) -> SimUnit:
	_query.clear()
	_grid.query_radius(unit.pos, unit.def.sight_range, _query)
	var best: SimUnit = null
	var best_dist := INF
	for other_id in _query:
		var other: SimUnit = _by_id[other_id]
		if other.team == unit.team or not other.is_alive():
			continue
		var dist := unit.pos.distance_squared_to(other.pos)
		if dist > unit.def.sight_range * unit.def.sight_range:
			continue
		if dist < best_dist or (dist == best_dist and best != null and other.id < best.id):
			best = other
			best_dist = dist
	return best


func _attack(attacker: SimUnit, target: SimUnit, gap: float) -> void:
	events.append(SimEvent.create(SimEvent.Type.ATTACK, attacker, target))
	if _rng.randf() > CombatRules.hit_chance(attacker.def, gap):
		events.append(SimEvent.create(SimEvent.Type.MISS, attacker, target))
		return
	var damage := CombatRules.compute_damage(attacker.def, target.def)
	target.hp = maxi(0, target.hp - damage)
	events.append(SimEvent.create(SimEvent.Type.HIT, attacker, target, damage))
	if target.hp == 0:
		target.state = SimUnit.State.DEAD
		events.append(SimEvent.create(SimEvent.Type.DIED, attacker, target))


## Pushes overlapping bodies apart. Pushes are computed first and applied after
## (order-independent, therefore deterministic and fair).
func _separate_bodies() -> void:
	var pushes: Array[Vector2] = []
	pushes.resize(units.size())
	pushes.fill(Vector2.ZERO)
	for i in units.size():
		var unit := units[i]
		if not unit.is_alive():
			continue
		_query.clear()
		_grid.query_radius(unit.pos, unit.def.radius * 2.0 + 4.0, _query)
		for other_id in _query:
			if other_id == unit.id:
				continue
			var other: SimUnit = _by_id[other_id]
			if not other.is_alive():
				continue
			var offset := unit.pos - other.pos
			var dist := offset.length()
			var overlap := unit.def.radius + other.def.radius - dist
			if overlap <= 0.0:
				continue
			var away := offset / dist if dist > 0.001 else Vector2(signf(unit.id - other.id), 0.0)
			pushes[i] += away * overlap * 0.5
	for i in units.size():
		if pushes[i] != Vector2.ZERO:
			var unit := units[i]
			unit.pos = clamp_to_field(unit.pos + pushes[i])
			_grid.move(unit.id, unit.pos)


func _remove_dead() -> void:
	var alive: Array[SimUnit] = []
	for unit in units:
		if unit.is_alive():
			alive.append(unit)
		else:
			_grid.remove(unit.id)
			_by_id.erase(unit.id)
	units = alive
