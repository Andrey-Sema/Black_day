extends "res://tests/sim/defense_scene_case.gd"
## Real Raven Keep deployment, pointer ground orders and a signed checkpoint.
const SIX := ["market", "smithy", "house", "tenement", "barracks", "infirmary"]
const ARCHERS := 5
const GENERAL := 10
var side: int
var posted: int = -1


func _advance() -> void:
	var w := scene.world
	var wall := w.siege.fortress
	var parts := wall.segments.duplicate()
	parts.append_array(wall.ring.pieces)
	var best: SiegeSegment
	var distance := INF
	for part: SiegeSegment in parts:
		if part.gate or part.bare or part.captured or part.hp <= 0:
			continue
		if CastleSides.of_section(wall, part.index) != side:
			continue
		if WallPlaces.plan(w, w.get_squad(ARCHERS), part.index, false).is_empty():
			continue
		var at := wall.center(part).distance_squared_to(CastleSides.middle(wall, side))
		if at < distance:
			best = part
			distance = at
	if best != null:
		posted = best.index
		scene._campaign.post(w, PackedInt32Array([ARCHERS]), wall.center(best), best.index)
		await _frames(2)
	await super._advance()


func _click(point: Vector2) -> void:
	var canvas := scene.get_global_transform_with_canvas() * BattleSpace.project(point)
	for pressed: bool in [true, false]:
		var mouse := InputEventMouseButton.new()
		mouse.button_index = MOUSE_BUTTON_RIGHT
		mouse.position = canvas
		mouse.pressed = pressed
		var input := BattleSandboxInput.BattleInput.new(mouse)
		(scene.get("_battle_input") as Object).call("_handle_pointer", &"order", input)


func _ticks(number: int) -> void:
	scene.runner.start(number)
	scene.runner.collect()
	await _frames(1)


func _check_descent(castle_side: int, mixed: bool) -> void:
	side = castle_side
	posted = -1
	await _open(true, "raven_keep", SIX)
	var w := scene.world
	var sim := scene.runner
	var squad := w.get_squad(ARCHERS)
	var general := w.get_squad(GENERAL)
	var wall := w.siege.fortress
	var label := CastleSides.NAMES[side]
	if posted < 0 or squad.wall_section < 0 or sim.live == null:
		fail(label + ": no C++ opening or missing garrison")
		scene.queue_free()
		await frames(2)
		return
	assert_eq(CastleSides.of_section(wall, squad.wall_section), side, label)
	assert_true(
		not scene._submit_order(
			SiegeCommand.create(1, A.MOUNT, posted, PackedInt32Array([GENERAL]))
		),
		label + ": the campaign General is mounted, not a rampart unit"
	)
	var destination := WallGarrison.foot(wall, wall.segment(squad.wall_section), 120.0)
	if mixed:
		scene.selection.select_ids(PackedInt32Array([GENERAL, ARCHERS]))
		_click(destination)
		await _ticks(1)
		assert_eq(general.order, SimSquad.Order.MOVE, label)
		assert_eq(squad.wall_section, posted, label + ": mixed selection preserves the wall post")
	var count := scene.replay.commands.size()
	scene.selection.select_ids(PackedInt32Array([ARCHERS]))
	_click(destination)
	assert_eq(scene.replay.commands.size(), count + 1, label + ": pointer move accepted")
	assert_true(scene.replay.commands.back() is MoveCommand, label)
	await _ticks(4)
	assert_eq(squad.wall_section, -1, label)
	assert_true(squad.wall_modules.is_empty(), label)
	for member in squad.members:
		assert_eq(member.z, 0.0, label)
		assert_true(wall.holds(Rect2(member.pos, Vector2.ONE)), label + ": courtyard landing")
	assert_true(sim.live.stopped.is_empty(), sim.live.stopped)
	assert_eq(w.cpp_ticks, w.tick, label)
	assert_empty(w.validate())
	scene._save_battle()
	_saves_dismount(squad, label)
	scene.queue_free()
	await frames(2)


func _saves_dismount(squad: SimSquad, label: String) -> void:
	var save := BattleSave.read(BattleSave.story_path(PROFILE))
	assert_true(save != null, label + ": signed checkpoint")
	if save == null:
		return
	var rebuilt := BattleSetup.from_replay(scene.db, save.replay)
	var resumed := SimRunner.new(rebuilt, false)
	var generation := scene.runner.live.owner._generation
	if not resumed.begin_defense(scene._campaign.state, generation):
		fail(label + ": the continued battle is not admitted to C++")
		return
	assert_true(
		resumed.live.restore(
			rebuilt, save.tick, BattleWitness.taken_orders(save.replay), save.checksum
		),
		label + ": signed C++ replay"
	)
	var restored := rebuilt.get_squad(ARCHERS)
	assert_eq(restored.wall_section, -1, label)
	assert_eq(restored.anchor, squad.anchor, label)
	assert_eq(restored.order_point, squad.order_point, label)
	assert_eq(rebuilt.cpp_ticks, scene.world.cpp_ticks, label)


func test_north_and_south_walks_allow_replayable_courtyard_descent() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	await _check_descent(CastleSides.NORTH, true)
	await _check_descent(CastleSides.SOUTH, true)


func test_east_and_west_walks_keep_the_same_descent_contract() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	await _check_descent(CastleSides.EAST, false)
	await _check_descent(CastleSides.WEST, false)
