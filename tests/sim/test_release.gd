extends TestCase

const Progress = preload("res://src/core/platform_progress.gd")
const Lean = preload("res://tests/sim/lean_enemy.gd")
const ACHIEVEMENTS: String = "user://test-stage12-achievements.json"


func test_touch_distinguishes_tap_formation_drag_and_camera() -> void:
	var gesture := TouchGesture.new()
	gesture.feed(_touch(0, Vector2(20, 20), true))
	assert_eq(gesture.feed(_touch(0, Vector2(21, 22), false)), TouchGesture.Kind.TAP)
	gesture.feed(_touch(0, Vector2(20, 20), true))
	assert_eq(gesture.feed(_touch(0, Vector2(95, 64), false)), TouchGesture.Kind.DRAG)
	assert_eq(gesture.start, Vector2(20, 20))
	assert_eq(gesture.end, Vector2(95, 64))
	gesture.feed(_touch(0, Vector2(20, 20), true))
	gesture.feed(_touch(1, Vector2(80, 20), true))
	var drag := InputEventScreenDrag.new()
	drag.index = 1
	drag.position = Vector2(100, 20)
	assert_eq(gesture.feed(drag), TouchGesture.Kind.CAMERA)
	assert_true(gesture.zoom > 1.0)
	assert_eq(gesture.feed(_touch(1, drag.position, false)), TouchGesture.Kind.NONE)
	assert_eq(gesture.feed(_touch(0, Vector2(20, 20), false)), TouchGesture.Kind.NONE)


func test_reverse_siege_can_be_won_with_attacker_orders() -> void:
	# This exact seed is a mechanics witness, not a live balance target.
	var db := Lean.release_0417(GameDB.load_default(SimWorld.TICK_RATE))
	var replay := AssaultPractice.replay(1201)
	var world := BattleSetup.from_replay(db, replay)
	assert_true(world.attacker_controlled)
	var gate: SiegeSegment = world.siege.fortress.segments[world.siege.fortress.gate_index]
	var target := Vector2(world.bounds.position.x + 60.0, gate.center())
	for squad in world.squads:
		if squad.team == 1:
			# Attack-move: a plain move obeys to the letter and walks past a defender squad by
			# the keep (it stood in the way of the storm in 0.17.0's bigger battles).
			var command := AttackMoveCommand.create(0, [squad.id], target)
			assert_eq(command.validate(world), "")
			command.apply(world)
			replay.record(command)
	for i in 3900:
		if world.get_winner() != SimWorld.NO_WINNER:
			break
		world.step()
	assert_eq(world.get_winner(), 1)
	assert_empty(world.validate())
	var restored := Replay.from_json(replay.to_json())
	assert_true(BattleSetup.from_replay(db, restored).attacker_controlled)
	assert_eq(restored.commands.size(), 18)  # one move order per storming squad


func test_achievement_persists_and_rejects_unknown_or_duplicate_ids() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(ACHIEVEMENTS))
	var progress := Progress.new(ACHIEVEMENTS)
	progress._ready()
	assert_true(progress.award("BREACHER"))
	assert_true(not progress.award("BREACHER"))
	assert_true(not progress.award("UNKNOWN"))
	var loaded := Progress.new(ACHIEVEMENTS)
	loaded._ready()
	assert_eq(loaded.unlocked, PackedStringArray(["BREACHER"]))
	progress.free()
	loaded.free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(ACHIEVEMENTS))


func _touch(index: int, position: Vector2, pressed: bool) -> InputEventScreenTouch:
	var result := InputEventScreenTouch.new()
	result.index = index
	result.position = position
	result.pressed = pressed
	return result
