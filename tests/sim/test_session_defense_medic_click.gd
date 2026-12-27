extends "res://tests/sim/defense_scene_case.gd"
## An allied General on the ground may be drawn over a field rampart's hit box.
const GENERAL := 10
const MEDICS := 11


func _under_pointer(ids: PackedInt32Array, point: Vector2) -> SimCommand:
	var selection := Selection.new(0)
	selection.select_ids(ids)
	var gesture := OrderGesture.new()
	gesture.press(point, point)
	return gesture.release(scene.world, selection, BattleOrders.new(), point, point, false, 1.0)


func _click(point: Vector2) -> void:
	var canvas := scene.get_global_transform_with_canvas() * point
	for pressed: bool in [true, false]:
		var mouse := InputEventMouseButton.new()
		mouse.button_index = MOUSE_BUTTON_RIGHT
		mouse.position = canvas
		mouse.pressed = pressed
		var input := BattleSandboxInput.BattleInput.new(mouse)
		(scene.get("_battle_input") as Object).call("_handle_pointer", &"order", input)


func test_medics_click_the_general_not_the_wall_behind_him() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	await _open(true)
	var w := scene.world
	var hero := w.get_squad(GENERAL).members[0]
	var medics := w.get_squad(MEDICS)
	var ids := PackedInt32Array([MEDICS])
	assert_eq(medics.def.id, &"medic")
	assert_true(hero.def.has_tag(&"hero"))
	assert_eq(hero.z, 0.0)
	var foot := BattleSpace.project(hero.pos)
	var behind := SiegePicking.pick_garrison_wall(w.siege, foot)
	assert_true(behind >= FieldRamparts.BASE, "fixture: the General overlaps a field wall")
	var torso := BattleSpace.body_rect(hero, foot).get_center()
	var clicked := _under_pointer(ids, torso) as MoveCommand
	assert_true(clicked != null and clicked.point.is_equal_approx(hero.pos), "aim at his feet")
	var blank := foot + Vector2(35.0, 0.0)
	assert_eq(SiegePicking.pick_garrison_wall(w.siege, blank), behind, "same wall's bare walk")
	var mount := _under_pointer(ids, blank) as SiegeCommand
	assert_true(mount != null and mount.operation == A.MOUNT and mount.target == behind)
	var infantry := _under_pointer(PackedInt32Array([2, MEDICS]), foot) as SiegeCommand
	assert_true(
		infantry != null and infantry.operation == A.MOUNT and infantry.target == behind,
		"a mixed formation keeps ordinary wall controls"
	)
	scene.selection.select_ids(ids)
	_click(foot)
	assert_eq(scene.replay.commands.size(), 1, "pointer move accepted")
	var order := scene.replay.commands.back() as MoveCommand
	assert_true(order != null and order.point.is_equal_approx(hero.pos), "not a wall mount")
	if order != null:
		scene.runner.start(470)
		scene.runner.collect()
		await _frames(1)
		assert_eq(w.cpp_ticks, 470)
		assert_eq(medics.wall_section, -1)
		assert_true(scene.runner.live.stopped.is_empty(), scene.runner.live.stopped)
		var reach := INF
		for medic in medics.members:
			if medic.z == hero.z:
				reach = minf(reach, medic.pos.distance_to(hero.pos))
		assert_true(reach < w.db.rules.troops.medic_range, "medics can reach treatment range")
	scene.queue_free()
	await frames(2)
