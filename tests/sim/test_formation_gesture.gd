extends TestCase
## Route actual right mouse events through the battlefield, not directly to FormLineCommand.

const SCENE := "res://scenes/sandbox/battle_sandbox.tscn"

var _battle: BattleSession
var _has_display := DisplayServer.get_name() != "headless"


func test_battlefield_mouse_drag_records_custom_frontage() -> void:
	_battle = (load(SCENE) as PackedScene).instantiate() as BattleSession
	_battle._hud.options.window_mode = GameOptions.WindowMode.WINDOWED
	_battle._hud.options.confine_cursor = false
	tree.root.add_child(_battle)
	if _has_display:
		tree.root.size = Vector2i(1280, 720)
	await _play(3)
	_battle._hud.menu.hide()
	_battle._story.open = false
	_battle.scenario = 3
	_battle.call("_new_battle")
	_battle.ticker.paused = true
	await _play(3)

	var ids: PackedInt32Array = []
	for kind: StringName in [&"swordsman", &"arquebusier"]:
		for squad in _battle.world.squads:
			if squad.team == 0 and squad.def.id == kind:
				ids.append(squad.id)
				break
	assert_eq(ids.size(), 2)
	if ids.size() == 2:
		_battle.selection.select_ids(ids)
		var center := tree.root.get_visible_rect().get_center()
		var short := await _drag(center + Vector2(0, -14), center + Vector2(0, 14))
		var wide := await _drag(center + Vector2(0, -80), center + Vector2(0, 80))
		assert_true(short != null and wide != null, "both drags recorded to replay")
		if short != null and wide != null:
			var compact := FormationPlan.drawn_line(
				_battle.world, ids, short.start, short.end, short.queued, short.resize
			)
			var spread := FormationPlan.drawn_line(
				_battle.world, ids, wide.start, wide.end, wide.queued, wide.resize
			)
			assert_eq(compact.size(), 2)
			assert_eq(spread.size(), 2)
			assert_true(short.resize and wide.resize, "mouse invokes ground frontage")
			if compact.size() == 2 and spread.size() == 2:
				for i in compact.size():
					assert_true(compact[i].files < spread[i].files)
	_battle.queue_free()
	await frames(3)


func _drag(from: Vector2, to: Vector2) -> FormLineCommand:
	var count := _battle.replay.commands.size()
	var gestures: BattleSandboxInput = _battle.get("_battle_input")
	_mouse(from, true)
	await _play(2)
	assert_true(gestures.is_dragging(), "button down arms the gesture")
	var motion := InputEventMouseMotion.new()
	_pointer(motion, to)
	await _play(2)
	_mouse(to, false)
	await _play(3)
	assert_false(gestures.is_dragging(), "releasing finishes the gesture")
	return (
		_battle.replay.commands.back() as FormLineCommand
		if _battle.replay.commands.size() > count
		else null
	)


func _mouse(at: Vector2, down: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_RIGHT
	event.pressed = down
	_pointer(event, at)


func _pointer(event: InputEventMouse, at: Vector2) -> void:
	event.position = tree.root.get_stretch_transform() * at
	event.global_position = event.position
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _play(count: int) -> void:
	for i in count:
		await tree.process_frame
		if not _has_display and is_instance_valid(_battle):
			_battle.call("_on_frame_pre_draw")
