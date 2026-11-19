class_name BattleSetup
extends RefCounted
## Reproducible battle setups shared by the sandbox, tests and the balance simulator.

const FIELD: Rect2 = Rect2(0.0, 0.0, 3200.0, 640.0)


## Two armies in blocks facing each other. [param army] maps unit id -> count.
static func open_field(
	db: GameDB, rng_seed: int, left_army: Dictionary, right_army: Dictionary
) -> SimWorld:
	var world := SimWorld.new(db, rng_seed, FIELD)
	_place_army(world, 0, left_army, FIELD.position.x + 700.0, 1.0)
	_place_army(world, 1, right_army, FIELD.end.x - 700.0, -1.0)
	world.set_team_advance(0, 1.0)
	world.set_team_advance(1, -1.0)
	return world


## Equal gold for both sides; used by the balance simulator.
static func army_for_gold(db: GameDB, unit_id: StringName, gold: int) -> Dictionary:
	var cost := maxi(1, db.get_unit(unit_id).cost_gold)
	return {unit_id: maxi(1, gold / cost)}


static func _place_army(
	world: SimWorld, team: int, army: Dictionary, front_x: float, facing: float
) -> void:
	var rows := 8
	var column := 0
	var ids: Array = army.keys()
	ids.sort()
	for unit_id: StringName in ids:
		var count: int = army[unit_id]
		var def := world.db.get_unit(unit_id)
		var spacing := def.radius * 2.4
		for i in count:
			var row := i % rows
			var col := column + i / rows
			var x := front_x - facing * col * spacing
			var y := FIELD.get_center().y + (row - rows / 2.0 + 0.5) * spacing
			world.spawn_unit(unit_id, team, Vector2(x, y))
		column += ceili(count / float(rows)) + 1
