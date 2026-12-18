extends TestCase
## Selection and groups operate on the displayed positions of live, friendly squads.

const PROJECTION := Transform2D(Vector2.RIGHT, Vector2(0.0, 0.5), Vector2.ZERO)
const VISIBLE := Rect2(0, 0, 500, 300)

var _world: SimWorld
var _selection: Selection


func before_each() -> void:
	_world = SimWorld.new(load_db(), 1, Rect2(0, 0, 1200, 800))
	_selection = Selection.new(0)


func test_click_replaces_and_shift_click_toggles() -> void:
	var first := _spawn()
	var second := _spawn(Vector2(220, 160))
	var enemy := _spawn(Vector2(350, 180), &"pikeman", 1)

	_click(first)
	assert_eq(_selection.ids(), PackedInt32Array([first.id]))
	_click(second, true)
	assert_eq(_selection.ids(), PackedInt32Array([first.id, second.id]))
	_click(first, true)
	assert_eq(_selection.ids(), PackedInt32Array([second.id]))
	_click(enemy, true)
	assert_eq(_selection.ids(), PackedInt32Array([second.id]))
	_click(enemy)
	assert_true(_selection.ids().is_empty())


func test_box_toggles_each_squad_once() -> void:
	var first := _spawn()
	var second := _spawn(Vector2(220, 160))
	_spawn(Vector2(350, 180), &"pikeman", 1)

	_click(first)
	_selection.select_rect(_world.units, VISIBLE, PROJECTION, 1.0, true)
	assert_eq(_selection.ids(), PackedInt32Array([second.id]))
	_selection.select_rect(_world.units, VISIBLE, PROJECTION, 1.0, false)
	assert_eq(_selection.ids(), PackedInt32Array([first.id, second.id]))


func test_double_click_uses_type_team_and_visible_interpolated_positions() -> void:
	var first := _spawn()
	var second := _spawn(Vector2(220, 160))
	_spawn(Vector2(290, 160), &"swordsman")
	_spawn(Vector2(350, 180), &"pikeman", 1)
	_spawn(Vector2(700, 180))

	var point := PROJECTION * first.members[0].pos
	first.members[0].pos.x += 80.0
	_selection.select_at(_world.units, point, VISIBLE, PROJECTION, 0.0, false, true)
	assert_eq(_selection.ids(), PackedInt32Array([first.id, second.id]))
	_selection.select_at(_world.units, point, VISIBLE, PROJECTION, 0.0, true, false)
	_selection.select_at(_world.units, point, VISIBLE, PROJECTION, 0.0, true, true)
	assert_true(_selection.ids().is_empty())


func test_groups_recall_focus_prune_and_clear() -> void:
	var first := _spawn()
	var second := _spawn(Vector2(220, 160))

	_click(first)
	_click(second, true)
	_selection.assign_group(1)
	_click(second)
	_selection.assign_group(9)
	assert_false(_selection.recall_group(1, 1000))
	assert_eq(_selection.ids(), PackedInt32Array([first.id, second.id]))
	assert_true(_selection.recall_group(1, 1250))
	assert_false(_selection.recall_group(9, 1400))
	assert_eq(_selection.ids(), PackedInt32Array([second.id]))
	assert_false(_selection.recall_group(9, 1800))

	assert_false(_selection.recall_group(1, 1900))
	for member in first.members:
		Combat.apply_damage(_world, member, member.hp, Vector2.ZERO)
	_world.step()
	_selection.prune(_world)
	assert_eq(_selection.ids(), PackedInt32Array([second.id]))
	_click(second, true)
	_selection.recall_group(1, 2000)
	assert_eq(_selection.ids(), PackedInt32Array([second.id]))

	_selection.clear()
	assert_false(_selection.recall_group(1, 2200))
	assert_true(_selection.ids().is_empty())


## The pointer pick skips soldiers by the box half-width before building their box; it must
## find exactly the soldier a test of every box finds, edges included.
func test_pointer_pick_matches_a_test_of_every_box() -> void:
	_spawn(Vector2(100, 160))
	_spawn(Vector2(140, 200), &"gendarme")
	_spawn(Vector2(120, 240), &"archer", 1)
	_world.units[2].z = 40.0  # a soldier up on a wall
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var points: Array[Vector2] = []
	for unit in _world.units:
		var box := BattleSpace.body_rect(unit, PROJECTION * unit.pos - Vector2(0, unit.z * 0.75))
		points.append_array([box.position, box.end, box.get_center(), box.end - Vector2(0.01, 1)])
	for i in 300:
		points.append(Vector2(rng.randf_range(40, 260), rng.randf_range(20, 160)))
	for point in points:
		for team in 2:
			var fast := Selection.unit_at(_world.units, point, PROJECTION, 1.0, team)
			assert_eq(fast, _plain_pick(point, team), "point %s team %d" % [point, team])
			var both := Selection.units_at(_world.units, point, PROJECTION, 1.0, team)
			assert_eq(both[0], fast, "one pass for both sides: %s" % point)
			assert_eq(both[1], _plain_pick(point, 1 - team), "and the other side: %s" % point)
	# Soldiers on the move, drawn between ticks: the x test before the box reads the same x.
	for unit in _world.units:
		unit.prev_pos = unit.pos - Vector2(13.7, 4.1)
	for point in points:
		for team in 2:
			var moving := Selection.unit_at(_world.units, point, PROJECTION, 0.37, team)
			assert_eq(moving, _plain_pick(point, team, 0.37), "moving, point %s" % point)
			var both := Selection.units_at(_world.units, point, PROJECTION, 0.37, team)
			assert_eq(both[0], moving, "moving, both sides: %s" % point)
			assert_eq(both[1], _plain_pick(point, 1 - team, 0.37), "moving, other: %s" % point)


func _plain_pick(point: Vector2, team: int, alpha: float = 1.0) -> SimUnit:
	var closest: SimUnit
	var closest_distance := INF
	for unit in _world.units:
		var at := unit.pos if alpha == 1.0 else unit.prev_pos.lerp(unit.pos, alpha)
		var foot := PROJECTION * at - Vector2(0.0, unit.z * BattleSpace.HEIGHT)
		var body := BattleSpace.body_rect(unit, foot)
		if unit.team != team or not body.has_point(point):
			continue
		var distance := point.distance_squared_to(body.get_center())
		if distance < closest_distance:
			closest = unit
			closest_distance = distance
	return closest


func _spawn(
	anchor: Vector2 = Vector2(100, 160), type: StringName = &"pikeman", team: int = 0
) -> SimSquad:
	return _world.spawn_squad(type, team, anchor, Vector2.RIGHT)


func _click(squad: SimSquad, shift: bool = false) -> void:
	var point := PROJECTION * squad.members[0].pos
	_selection.select_at(_world.units, point, VISIBLE, PROJECTION, 1.0, shift, false)
