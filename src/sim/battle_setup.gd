class_name BattleSetup
extends RefCounted
## Reproducible battle setups shared by the sandbox, tests and the balance simulator.
## Armies are Dictionary { unit_id: number_of_squads }.

const FIELD: Rect2 = Rect2(0.0, 0.0, 3200.0, 640.0)
const FRONT_OFFSET: float = 700.0
const LINE_GAP: float = 12.0
const ROW_GAP: float = 30.0


static func open_field(
	db: GameDB, rng_seed: int, left_army: Dictionary, right_army: Dictionary
) -> SimWorld:
	var world := SimWorld.new(db, rng_seed, FIELD)
	deploy(world, 0, left_army, FIELD.position.x + FRONT_OFFSET, Vector2.RIGHT)
	deploy(world, 1, right_army, FIELD.end.x - FRONT_OFFSET, Vector2.LEFT)
	world.set_team_advance(0, 1.0)
	world.set_team_advance(1, -1.0)
	return world


## Rebuilds the battle a replay was recorded in (setup = {"left", "right", "left_holds"}).
static func from_replay(db: GameDB, replay: Replay) -> SimWorld:
	var left := _army_from_json(replay.setup.get("left", {}))
	var right := _army_from_json(replay.setup.get("right", {}))
	var world := open_field(db, replay.rng_seed, left, right)
	var holds: Variant = replay.setup.get("left_holds", false)
	if holds is bool and holds:
		world.set_team_advance(0, 0.0)
	return world


## Army as JSON-friendly data ({"pikeman": 4}), the inverse of _army_from_json().
static func army_to_json(army: Dictionary) -> Dictionary:
	var out := {}
	for unit_id: Variant in army:
		out[str(unit_id)] = DataConvert.to_int(army[unit_id])
	return out


static func _army_from_json(raw: Variant) -> Dictionary:
	var out := {}
	if raw is Dictionary:
		var data: Dictionary = raw
		for key: Variant in data:
			out[StringName(str(key))] = DataConvert.to_int(data[key])
	return out


## How many squads of [param unit_id] [param gold] buys (at least one; empty if unknown).
static func army_for_gold(db: GameDB, unit_id: StringName, gold: int) -> Dictionary:
	if not db.has_unit(unit_id):
		return {}
	var cost := maxi(1, db.get_unit(unit_id).cost_gold)
	return {unit_id: maxi(1, gold / cost)}


## Deploys like a field army: melee in the front line with cavalry on its flanks, shooters
## in the line behind. Lines wrap into extra rows when wider than the field.
static func deploy(
	world: SimWorld, team: int, army: Dictionary, front_x: float, facing: Vector2
) -> void:
	var ids: Array = army.keys()
	ids.sort()
	var infantry: Array[StringName] = []
	var cavalry: Array[StringName] = []
	var shooters: Array[StringName] = []
	for unit_id: StringName in ids:
		if not world.db.has_unit(unit_id):
			world.report("deploy: unknown unit id '%s' skipped" % unit_id)
			continue
		var def := world.db.get_unit(unit_id)
		var bucket := (
			shooters if def.is_ranged() else (cavalry if def.has_tag(&"cavalry") else infantry)
		)
		for i in DataConvert.to_int(army[unit_id]):
			bucket.append(unit_id)
	var front: Array[StringName] = []
	var half := cavalry.size() / 2
	front.append_array(cavalry.slice(0, half))
	front.append_array(infantry)
	front.append_array(cavalry.slice(half))
	var depth := _place_line(world, team, front, front_x, facing)
	_place_line(world, team, shooters, front_x - facing.x * (depth + ROW_GAP), facing)


## Places squads side by side along the depth axis; returns the depth used.
static func _place_line(
	world: SimWorld, team: int, line: Array[StringName], front_x: float, facing: Vector2
) -> float:
	var rows: Array[Array] = [[]]
	var row_width := 0.0
	for unit_id in line:
		var def := world.db.get_unit(unit_id)
		var width := _squad_width(def) + LINE_GAP
		var current: Array = rows.back()
		if row_width + width > FIELD.size.y and not current.is_empty():
			current = []
			rows.append(current)
			row_width = 0.0
		current.append(unit_id)
		row_width += width
	var x := front_x
	var used := 0.0
	for row in rows:
		if row.is_empty():
			continue
		var total := 0.0
		var row_depth := 0.0
		for unit_id: StringName in row:
			var def := world.db.get_unit(unit_id)
			total += _squad_width(def) + LINE_GAP
			row_depth = maxf(row_depth, float(def.ranks) * def.radius * SimSquad.SPACING_FACTOR)
		var y := FIELD.get_center().y - (total - LINE_GAP) * 0.5
		for unit_id: StringName in row:
			var def := world.db.get_unit(unit_id)
			var width := _squad_width(def)
			world.spawn_squad(unit_id, team, Vector2(x, y + width * 0.5), facing)
			y += width + LINE_GAP
		x -= facing.x * (row_depth + ROW_GAP)
		used += row_depth + ROW_GAP
	return used


static func _squad_width(def: UnitDef) -> float:
	var files := ceili(float(def.squad_size) / float(def.ranks))
	return float(files) * def.radius * SimSquad.SPACING_FACTOR
