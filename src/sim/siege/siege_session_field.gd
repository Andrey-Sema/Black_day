extends RefCounted
## The defenders' own field walls on the C++ owner (native/src/battle_field_walls.cpp): sent
## before the battle's first tick, read back every tick and once more at dawn.

const FORMAT := 1
const ROW := 2


## True when there is nothing to send, or the owner took every standing wall.
static func offer(kernel: Object, w: SimWorld) -> bool:
	var walls := w.siege.works.walls
	if walls.is_empty():
		return true
	var ramparts := w.siege.fortress.field_walks
	if w.commander == null or ramparts == null or not kernel.has_method(&"field_walls"):
		return false
	var plan := w.db.rules.stratagems
	var level := clampi(w.commander.difficulty, 0, plan.breaker_engines.size() - 1)
	var data := PackedFloat64Array(
		[
			FORMAT,
			ramparts.height,
			ramparts.half_width(),
			w.siege.catalog.number("field_wall_strike_damage"),
			plan.breaker_engines[level],
			plan.breaker_walls,
			plan.shield_break
		]
	)
	for wall in walls:
		var out := ramparts.outward(ramparts.segment(FieldRamparts.first_module(wall)))
		data.append_array(
			PackedFloat64Array(
				[
					wall.id,
					wall.hp,
					wall.max_hp,
					wall.level,
					int(wall.across),
					wall.center.x,
					wall.center.y,
					out.x,
					out.y
				]
			)
		)
	return kernel.call(&"field_walls", data)


## Applies [param rows] (id, health) of every wall the battle began with; a fallen one is
## cleared away, as FieldWorks does.
static func apply(works: FieldWorks, rows: Array[int]) -> bool:
	if rows.size() % ROW:
		return false
	var health: Dictionary[int, int] = {}
	var positive := 0
	for at in range(0, rows.size(), ROW):
		var id := rows[at]
		var hp := rows[at + 1]
		if id < 1 or hp < 0 or health.has(id):
			return false
		health[id] = hp
		positive += int(hp > 0)
	# Validate EVERY standing wall before mutating one of them. Projection may still
	# include old fallen walls, but an unknown live wall cannot appear in this stream.
	var standing := 0
	for wall in works.walls:
		var hp: int = health.get(wall.id, -1)
		if hp < 0 or hp > wall.max_hp:
			return false
		standing += int(hp > 0)
	if standing != positive:
		return false
	var fallen := false
	for i in range(works.walls.size() - 1, -1, -1):
		var wall := works.walls[i]
		wall.hp = health[wall.id]
		if wall.hp == 0:
			works.walls.remove_at(i)
			fallen = true
	if fallen:
		works.revision += 1
	return true


## The dawn receipt must account for every wall that stood in the morning.
static func settle(works: FieldWorks, receipt: Dictionary) -> bool:
	var raw: Variant = receipt.get("field_walls", PackedInt64Array())
	if not raw is PackedInt64Array:
		return false
	var rows: PackedInt64Array = raw
	return rows.size() == ROW * works.walls.size() and apply(works, _integers(rows))


## A drawn tick: walls that fell on earlier ticks are gone from the world and still in the rows.
static func project(works: FieldWorks, state: Dictionary) -> bool:
	if not state.has("field_walls"):
		return works.walls.is_empty()
	var raw: Variant = state["field_walls"]
	if not raw is PackedFloat64Array:
		return false
	var rows: PackedFloat64Array = raw
	var out: Array[int] = []
	for value in rows:
		var whole := SquadCommand.read_int(value)
		if whole < 0:
			return false
		out.append(whole)
	return apply(works, out)


## A squad's place in the receipt: the ground, the castle or a wall still standing at dawn.
static func station(wall: SiegeFortress, site: int) -> bool:
	return site == -1 or (site >= 0 and wall.segment(site) != null)


static func _integers(rows: PackedInt64Array) -> Array[int]:
	var out: Array[int] = []
	for value in rows:
		out.append(value)
	return out
