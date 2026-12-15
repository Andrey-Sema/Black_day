extends TestCase

const SiegeMirror = preload("res://src/core/siege_projection.gd")


func _row(unit: SimUnit, pos: Vector2, z: float, previous: Vector2) -> PackedFloat64Array:
	return PackedFloat64Array(
		[
			unit.id,
			unit.squad_id,
			0,
			unit.team,
			12,
			80,
			pos.x,
			pos.y,
			z,
			3,
			4,
			SimUnit.State.BRACING,
			-1,
			7,
			0,
			0,
			0,
			1,
			0,
			3,
			2,
			previous.x,
			previous.y
		]
	)


func test_live_projection_keeps_stationary_state_and_moves_the_grid() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var w := SimWorld.new(db, 3, Rect2(-500, -500, 1000, 1000))
	var squad := w.spawn_squad(&"militia", 0, Vector2.ZERO, Vector2.RIGHT, 2)
	assert_true(squad != null)
	if squad == null:
		return
	var a := squad.members[0]
	var b := squad.members[1]
	var origin := a.pos
	var destination := Vector2(-132, -140)
	var grid_row: Array[SimUnit] = []
	var previous := origin - Vector2(4, 7)
	var rows := _row(a, origin, 10, previous)
	rows.append_array(_row(b, destination, 0, b.pos))
	var mirror := w.grid.target_mirror
	if mirror != null:
		assert_true(mirror.flush())
	assert_true(SiegeMirror._actors(w, rows))
	assert_eq(a.pos, origin)
	assert_eq(a.z, 10.0)
	assert_eq(a.rampart_slot, origin)
	assert_eq(a.prev_pos, previous)
	assert_eq(a.velocity, Vector2(3, 4))
	assert_eq(a.hp, 12)
	assert_eq(a.cooldown_ticks, 7)
	w.grid.query_radius(destination, 1, grid_row)
	assert_eq(grid_row, [b])
	if mirror != null:
		assert_true(mirror.flush())
		var body := mirror.body(b.id)
		assert_eq(Vector2(body[0], body[1]), destination)
	# A vanished row is still removed from both worlds; an unchanged row keeps its identity.
	assert_true(SiegeMirror._actors(w, _row(b, destination, 0, destination)))
	assert_eq(w.get_unit(a.id), null)
	assert_eq(w.get_unit(b.id), b)
	assert_eq(w.grid.size(), 1)
	if mirror != null:
		assert_true(mirror.flush())
		assert_true(mirror.body(a.id).is_empty())
