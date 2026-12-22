extends "res://tests/sim/defense_scene_case.gd"
## Interacts with the bottom squad controls on real defense and assault scenes.

const FORMATION_GROUND := Vector2(620, 1000)


func after_each() -> void:
	if is_instance_valid(scene):
		scene.queue_free()
		await frames(3)


func test_native_roster_mouse_drag_group_order_and_signed_save() -> void:
	if not _native_available():
		return
	await _open(
		true, "raven_keep", ["market", "smithy", "house", "tenement", "barracks", "infirmary"]
	)
	if not _owner():
		return
	await _advance_ticks()
	await _frames(3)
	var tray := scene._hud.squad_tray
	var ids := PackedInt32Array([10, 11])
	assert_true(tray.is_visible_in_tree())
	assert_true(tray._by_id.size() > 3)
	if not tray._by_id.has(ids[0]) or not tray._by_id.has(ids[1]):
		fail("Raven starter squads not shown")
		return
	await _mouse_drag(tray._by_id[ids[0]], tray._by_slot[1])
	await _mouse_drag(tray._by_id[ids[1]], tray._by_slot[1])
	await _frames(2)
	assert_eq(scene.selection.group_layout().members(1), ids)
	assert_eq(scene.selection.ids(), ids)
	var size := scene.replay.commands.size()
	_order(Vector2(655.25, 730.5))
	await _frames(2)
	assert_eq(scene.replay.commands.size(), size + 1, scene._campaign.notice)
	if scene.replay.commands.size() == size + 1:
		var move := scene.replay.commands.back() as MoveCommand
		assert_true(move != null)
		if move != null:
			assert_eq(move.squad_ids, ids)
	await _advance_ticks()
	assert_eq(scene.runner.live.owner.frame().commands, size + 1)
	assert_true(scene.world.cpp_ticks > 0)
	scene._save_battle()
	var save := BattleSave.read(BattleSave.story_path(PROFILE))
	assert_true(save != null)
	if save != null:
		assert_eq(save.group_layout.members(1), ids)
		assert_true(scene._load_battle(BattleSave.story_path(PROFILE), true), "real Continue")
		await _frames(2)
		assert_eq(scene.selection.group_layout().members(1), ids)


func test_touch_drag_combines_two_fallback_squads_and_preset_places_both() -> void:
	await _open(false)
	scene._hud.mobile_controls = true
	await _frames(2)
	assert_true(scene.runner.live == null)
	var ids := PackedInt32Array([1, 2])
	var tray := scene._hud.squad_tray
	if not tray._by_id.has(ids[0]) or not tray._by_id.has(ids[1]):
		fail("Fallback starter squads not shown")
		return
	_drag(tray, ids[1], tray._by_id[ids[0]], true)
	await _frames(2)
	assert_eq(scene.selection.group_layout().members(1), ids)
	assert_eq(scene.selection.ids(), ids)
	assert_eq(tray._presets.get_popup().item_count, 10)
	tray._presets.get_popup().id_pressed.emit(0)
	await _frames(2)
	_order(FORMATION_GROUND)
	await _frames(2)
	var moved := PackedInt32Array()
	for command: SimCommand in scene.replay.commands:
		if command is MoveCommand:
			moved.append_array((command as MoveCommand).squad_ids)
	assert_eq(moved, ids)
	await _advance_ticks()
	for id: int in ids:
		assert_eq(scene.world.get_squad(id).order, SimSquad.Order.MOVE)
	assert_true(scene.world.cpp_ticks == 0)


func test_assault_roster_only_shows_the_player_troops_and_marks_engine_instructions() -> void:
	if not _native_available():
		return
	scene = (load(SCENE) as PackedScene).instantiate() as BattleSession
	scene.experimental_assault = true
	scene._hud.menu.allow_quit = false
	tree.root.add_child(scene)
	await _frames(3)
	scene._hud.menu.hide()
	scene._story.profile = StoryProfile.new()
	scene._story.profile.name = "squad_tray_ridge"
	scene._story.profile.completed = PackedStringArray([scene.db.story.start])
	scene._story.request("deploy", "ridge_pass")
	await _frames(3)
	scene.ticker.paused = true
	await _advance()
	await _frames(2)
	if not _owner():
		return
	assert_true(scene.world.attacker_controlled)
	var tray := scene._hud.squad_tray
	assert_true(tray.visible)
	var ids := PackedInt32Array(tray._by_id.keys())
	assert_true(ids.size() >= 2)
	for id: int in ids:
		assert_eq(scene.world.get_squad(id).team, 1)
	assert_true(tray._presets.get_popup().is_item_disabled(9))
	if ids.size() >= 2:
		_drag(tray, ids[1], tray._by_id[ids[0]], false)
		await _frames(2)
		assert_eq(scene.selection.ids(), ids.slice(0, 2))
		# The expedition takes its ordinary opening tick before accepting tactical orders.
		await _advance_ticks()
		var size := scene.replay.commands.size()
		scene._hud.squad_tray.preset_chosen.emit(2)
		await _frames(2)
		var first := scene.world.get_squad(ids[0])
		var second := scene.world.get_squad(ids[1])
		var point := (first.anchor + second.anchor) * 0.5 + Vector2(0, 50)
		_order(point)
		await _frames(2)
		assert_eq(scene.replay.commands.size(), size + 2, tray._notice.text)
		if scene.replay.commands.size() == size + 2:
			await _advance_ticks()
			assert_eq(scene.runner.live.owner.frame().commands, size + 2)


## Replay real viewport mouse events, including a mouse-up outside the source card.
func _mouse_drag(card: Button, target: Button) -> void:
	var from := card.get_global_transform_with_canvas() * (card.size * 0.5)
	var point := target.get_global_transform_with_canvas() * (target.size * 0.5)
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	_send_mouse(press, from)
	await _frames(1)
	var drag := InputEventMouseMotion.new()
	drag.button_mask = MOUSE_BUTTON_MASK_LEFT
	_send_mouse(drag, point)
	await _frames(1)
	var up := InputEventMouseButton.new()
	up.button_index = MOUSE_BUTTON_LEFT
	_send_mouse(up, point)
	await _frames(1)


func _send_mouse(event: InputEventMouse, point: Vector2) -> void:
	event.position = tree.root.get_stretch_transform() * point
	event.global_position = event.position
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _drag(tray: SquadTray, id: int, target: Button, touch: bool) -> void:
	var card: Button = tray._by_id[id]
	var point := target.get_global_transform_with_canvas() * (target.size * 0.5)
	if touch:
		var press := InputEventScreenTouch.new()
		press.index = 2
		press.position = card.size * 0.5
		press.pressed = true
		card.gui_input.emit(press)
		var drag := InputEventScreenDrag.new()
		drag.index = 2
		drag.position = point
		tray._input(drag)
		var up := InputEventScreenTouch.new()
		up.index = 2
		up.position = point
		tray._input(up)
	else:
		var press := InputEventMouseButton.new()
		press.button_index = MOUSE_BUTTON_LEFT
		press.position = card.size * 0.5
		press.pressed = true
		card.gui_input.emit(press)
		var drag := InputEventMouseMotion.new()
		drag.position = point
		tray._input(drag)
		var up := InputEventMouseButton.new()
		up.button_index = MOUSE_BUTTON_LEFT
		up.position = point
		tray._input(up)


func _order(point: Vector2) -> void:
	var input: BattleSandboxInput = scene.get("_battle_input")
	var pixel := scene.get_global_transform_with_canvas() * BattleSpace.project(point)
	input._handle_order(pixel, true, false)
	input._handle_order(pixel, false, false)


func _advance_ticks() -> void:
	scene.runner.start(1)
	scene.runner.collect()
	await _frames(1)
	assert_empty(scene.world.validate())


func _native_available() -> bool:
	if NativeBridge.enabled and NativeBridge.available():
		return true
	if "--require-native" in OS.get_cmdline_user_args():
		fail("C++ extension required")
	return false


func _owner() -> bool:
	if scene.runner.live == null:
		fail("Expected native owner: " + SimRoute.refusal(scene.world, true))
		return false
	return true
