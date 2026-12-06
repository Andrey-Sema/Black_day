extends "res://tests/sim/test_night_raid_camera.gd"
## Diagnostic only: hold one worker beyond six frames, without changing the game world.


func test_space_under_a_held_simulation_frame() -> void:
	await _open_night_raid()
	if _battle == null or _battle.runner == null:
		fail("could not open the authored night raid")
		return
	var input: BattleSandboxInput = _battle.get("_battle_input")
	_battle.runner.collect()
	_battle.runner.drop_backlog()
	var blocker := Semaphore.new()
	var task := WorkerThreadPool.add_task(func() -> void: blocker.wait(), false, "pause diagnostic")
	_battle.runner.set("_task_id", task)
	var before := _battle.ticker.paused
	var held_before := _battle.runner.held_frames
	_tap(KEY_SPACE)
	await frames(6)
	var paused_during_hold := _battle.ticker.paused
	var held := _battle.runner.held_frames - held_before
	var pending: Array = input.get("_pending_input")
	var queued := pending.size()
	blocker.post()
	_battle.runner.collect()
	await frames(2)
	var after := _battle.ticker.paused
	print(JSON.stringify({
		"before_was_paused": before, "held_frames": held, "pending_events": queued,
		"paused_during_hold": paused_during_hold, "paused_after_release": after
	}))
	assert_false(before)
	assert_true(held >= 5)
	assert_true(after)
	var immediate := "--expect-immediate" in OS.get_cmdline_user_args()
	assert_eq(paused_during_hold, immediate)
	assert_eq(queued, 0 if immediate else 1)
	_battle.queue_free()
	await frames(3)
