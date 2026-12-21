extends TestCase
## Exercise the actual map, fresh save, command HUD, collection and morning.
const SCENE := "res://scenes/sandbox/battle_sandbox.tscn"
const PROFILE := "native_siege_preview18"
var scene: BattleSession


func _frames(n: int) -> void:
	for i in n:
		await tree.process_frame
		if is_instance_valid(scene) and DisplayServer.get_name() == "headless":
			scene.call("_on_frame_pre_draw")


func test_preview_load_order_and_automatic_dawn() -> void:
	await _exercise(false)


func test_real_multi_selection_restore_after_native_movement() -> void:
	await _exercise(true)


func test_opt_out_keeps_the_ordinary_feedback_path() -> void:
	await _exercise(false, false)


func _exercise(restore: bool, native_preview: bool = true) -> void:
	scene = (load(SCENE) as PackedScene).instantiate() as BattleSession
	scene.experimental_assault = native_preview
	scene._hud.options.native_battles = false  # Exercise the explicit preview opt-in and opt-out.
	scene._hud.menu.allow_quit = false
	tree.root.add_child(scene)
	await _frames(3)
	await _check_scene(restore)
	scene.queue_free()
	await frames(3)


func _check_scene(restore: bool) -> void:
	var hud := scene._hud
	hud.menu.hide()
	var story := scene._story
	story.open = true
	story.profile = StoryProfile.new()
	story.profile.name = PROFILE
	story.profile.completed = PackedStringArray([scene.db.story.start])
	story.dirty = true
	await _frames(2)
	hud.story._select("ridge_pass")
	hud.story._deploy.pressed.emit()
	await _frames(3)
	assert_true(scene.runner.live == null)
	scene.ticker.paused = true
	hud.campaign_panel._advance.pressed.emit()
	await _frames(3)
	if not scene.experimental_assault or not NativeBridge.enabled or not NativeBridge.available():
		_check_ordinary_feedback()
		return
	if scene.runner.live == null:
		fail("eligible assault did not start")
		return
	scene._save_battle()
	var path := BattleSave.story_path(PROFILE)
	if not scene._load_battle(path, true):
		fail("could not load tick zero")
		return
	await _frames(3)
	if scene.runner.live == null:
		fail("native owner unavailable after load")
		return
	var sim := scene.runner
	var w := scene.world
	assert_true(sim.live.display != null)
	assert_eq(sim.live.display.current_generation(), w.cpp_generation)
	assert_false(scene.has_node("SiegeDisplayStage"))
	var id := hud.engines.selected_engine()
	var wall := w.siege.fortress
	var point := BattleSpace.project(wall.center(wall.segments[wall.gate_index]), wall.height)
	hud.engines._aim.pressed.emit()
	_order_at(point)
	await _frames(3)
	assert_eq(scene.replay.commands.size(), 1)
	var origin := w.siege.get_machine(id).pos
	sim.start(20)
	sim.collect()
	await _frames(3)
	assert_eq(w.cpp_ticks, 20)
	assert_true(w.siege.get_machine(id).player_ordered)
	assert_true(origin != w.siege.get_machine(id).pos)
	if restore:
		await _orders_and_restore(w, path)
		return
	# _save_battle joins a worker but is not a drawn frame. A batch accepted before
	# serializing the save must still reach the ordinary scene on the next process.
	var delivered := sim.live.display.stats()[&"delivered"]
	var cursor := sim.live.display.cursor()
	sim.start(120)
	scene._save_battle()
	assert_true(sim.live.display.cursor() > cursor)
	assert_eq(sim.live.display.stats()[&"delivered"], delivered)
	await _frames(3)
	assert_eq(sim.live.display.stats()[&"delivered"], sim.live.display.cursor())
	assert_eq(sim.live.display.stats()[&"repeated_events"], 0)
	var save := BattleSave.read(path)
	if save == null:
		fail("missing save")
		return
	assert_true(save.fast_forward(BattleSetup.from_replay(scene.db, save.replay)))
	# Leave the timer untouched. Collect a single long job to test the
	# final snapshot, full event history and the campaign's one-shot receipt.
	sim.start(w.siege.assault_end - w.tick)
	while not sim.is_ready():
		await tree.process_frame
	await _frames(5)
	assert_true(sim.live.stopped.is_empty(), sim.live.stopped)
	assert_empty(w.validate())
	assert_eq(sim.live.applied, w.siege.assault_end)
	assert_eq(sim.live.display.latest().tick, w.siege.assault_end)
	assert_eq(sim.live.display.stats()[&"delivered"], sim.live.display.cursor())
	assert_eq(sim.live.display.stats()[&"backpressure"], 0)
	assert_true(sim.live.display.cursor() > 0)
	print(
		(
			"scene display: g=%d, %d events, tick=%d"
			% [w.cpp_generation, sim.live.display.cursor(), sim.live.display.latest().tick]
		)
	)
	assert_eq(scene._campaign.state.day, 2)
	assert_eq(scene._campaign.state.phase, CampaignState.Phase.MORNING)
	assert_true(scene.runner.live == null)
	assert_false(hud.campaign_panel._retry.visible)


# Exercise the real frame's ordinary event-routing code with a known, very visible cue.
# Gameplay/renderer fidelity still needs the windowed Release sanity check.
func _check_ordinary_feedback() -> void:
	assert_true(scene.runner.live == null)
	assert_eq(scene.world.cpp_generation, 0)
	assert_false(scene.has_node("SiegeDisplayStage"))
	var hit := SimEvent.new()
	hit.type = SimEvent.Type.HIT
	hit.amount = 321
	hit.from = Vector2(115, 80)
	hit.to = Vector2(122, 82)
	hit.target_z = 12.0
	scene.runner._job_events.append(hit)
	var filters := func(effect: BattleFeedback.Effect) -> bool: return effect.amount == hit.amount
	scene.call("_process", 0.0)
	var shown := scene._feedback._effects.filter(filters)
	assert_eq(shown.size(), 1)
	if not shown.is_empty():
		var spark := shown[0] as BattleFeedback.Effect
		assert_eq(spark.point, BattleSpace.project(hit.to, hit.target_z) - Vector2(0, 18))
	scene.call("_process", 0.0)
	assert_eq(scene._feedback._effects.filter(filters).size(), 1)


func _order_at(point: Vector2) -> void:
	for down: bool in [true, false]:
		var mouse := InputEventMouseButton.new()
		mouse.button_index = MOUSE_BUTTON_RIGHT
		mouse.position = scene.get_global_transform_with_canvas() * point
		mouse.pressed = down
		scene.call("_unhandled_input", mouse)


func _orders_and_restore(w: SimWorld, path: String) -> void:
	var army := w.allied_squads(1)
	var ids := PackedInt32Array([army[4].id, army[0].id, army[2].id])
	var point := army[0].anchor + Vector2(-183.375, 63.125)
	var start := army[0].anchor
	scene.selection.select_ids(ids)
	await _frames(2)
	_order_at(BattleSpace.project(point))
	await _frames(2)
	assert_eq(scene.replay.commands.size(), 2)
	scene.runner.start(14)
	scene.runner.collect()
	await _frames(2)
	assert_true(army[0].anchor != start)
	assert_eq(army[0].order, SimSquad.Order.MOVE)
	var before := scene.runner.live.owner.snapshot()
	scene._hud.action_requested.emit(&"stance_aggressive")
	await _frames(2)
	assert_eq(scene.replay.commands.size(), 3)
	assert_eq(w._pending.size(), 1)
	assert_true(scene.runner.live.owner.snapshot() == before)
	scene.runner.start(1)
	scene.runner.collect()
	for id in ids:
		assert_eq(w.get_squad(id).stance, SimSquad.Stance.AGGRESSIVE)
	scene._hud.action_requested.emit(&"attack_move")
	await _frames(1)
	_order_at(BattleSpace.project(point + Vector2(-48.125, 61.375)))
	await _frames(2)
	assert_eq(scene.replay.commands.size(), 4)
	scene.runner.start(12)
	scene.runner.collect()
	await _frames(2)
	assert_eq(army[0].order, SimSquad.Order.ATTACK_MOVE)
	assert_eq(w.cpp_ticks, 47)
	scene._hud.action_requested.emit(&"formation_loose")
	await _frames(2)
	scene.runner.start(3)
	scene.runner.collect()
	assert_eq(scene.replay.commands.size(), 5)
	for id in ids:
		assert_eq(w.get_squad(id).formation, FormationDef.Kind.LOOSE)
	var foe := w.allied_squads(0)[0].members[0]
	var foot := BattleSpace.project(foe.pos, foe.z)
	_order_at(BattleSpace.body_rect(foe, foot).get_center())
	await _frames(2)
	scene.runner.start(2)
	scene.runner.collect()
	assert_eq(scene.replay.commands.size(), 6)
	assert_true(scene.replay.commands.back() is AttackCommand)
	for id in ids:
		assert_eq(w.get_squad(id).order, SimSquad.Order.ATTACK)
		assert_true(w.get_squad(id).order_target_id > 0)
	Input.action_press(&"add_to_selection")
	_order_at(BattleSpace.project(point))
	Input.action_release(&"add_to_selection")
	await _frames(2)
	assert_eq(scene.replay.commands.size(), 7)
	scene.runner.start(3)
	scene.runner.collect()
	for id in ids:
		assert_eq(w.get_squad(id).order_queue.size(), 1)
	assert_eq(w.cpp_ticks, 55)
	assert_empty(w.validate())
	var before_save_cursor := scene.runner.live.display.cursor()
	assert_true(before_save_cursor > 0)
	scene._save_battle()
	var save := BattleSave.read(path)
	assert_true(save != null)
	if save == null:
		return
	var expected := BattleSetup.from_replay(scene.db, save.replay)
	assert_true(save.fast_forward(expected))
	if not scene._load_battle(path, true):
		fail("could not resume a native movement save")
		return
	assert_true(scene.world != w)
	if scene.runner.live == null:
		fail("native save resumed without its owner")
		return
	var resumed := scene.world
	assert_eq(resumed.tick, 55)
	for id in ids:
		assert_eq(resumed.get_squad(id).order_queue.size(), 1)
		assert_eq(resumed.get_squad(id).stance, SimSquad.Stance.AGGRESSIVE)
	assert_eq(resumed.cpp_ticks, 55)
	assert_true(resumed.cpp_generation > w.cpp_generation)
	var display := scene.runner.live.display
	assert_eq(display.current_generation(), resumed.cpp_generation)
	assert_eq(display.cursor(), before_save_cursor)
	assert_true(display.latest() == null, "historical state must not be redelivered")
	assert_eq(display.stats()[&"delivered"], 0, "no history after verified replay")
	assert_eq(scene.replay.commands.size(), 7)
	assert_eq(BattleSave.Proof.claim(resumed), save.checksum)
	assert_empty(resumed.validate())
	assert_eq(scene.runner.collect().size(), 0)
	scene.runner.start(3)
	scene.runner.collect()
	for i in 3:
		expected.step()
	assert_eq(resumed.cpp_ticks, 58)
	assert_true(BattleSave.Proof.matches(expected, BattleSave.Proof.claim(resumed)))
	# Disabling opt-in before loading uses the original replay, never a second
	# solver during the preceding native job.
	scene._save_battle()
	# Successful resume consumes its file. Use two normal writes so neither
	# route relies on a stale journal entry left by the other.
	var fallback := path + ".gd_reference"
	assert_eq(
		BattleSave.write(
			resumed,
			scene.replay,
			0,
			CampaignCodec.encode(scene._campaign.state),
			scene._campaign.retry,
			fallback,
			PROFILE
		),
		OK
	)
	scene.experimental_assault = false
	assert_true(scene._load_battle(fallback, true))
	await _frames(2)
	assert_true(scene.runner.live == null)
	assert_eq(scene.world.tick, 58)
	assert_eq(scene.world.checksum(), expected.checksum())
	assert_false(scene.has_node("SiegeDisplayStage"))

	# After a second load in the same scene the input log still belongs to the
	# original world. Cancel the Shift route with an ordinary HUD retreat.
	scene.experimental_assault = true
	if not scene._load_battle(path, true) or scene.runner.live == null:
		fail("late reload not owned by C++")
		return
	await _frames(2)
	var sim := scene.runner
	var current := scene.world
	scene.selection.select_ids(ids)
	await _frames(2)
	scene._hud.action_requested.emit(&"retreat")
	await _frames(2)
	assert_eq(scene.replay.commands.size(), 8)
	sim.start(1)
	sim.collect()
	for id in ids:
		assert_eq(current.get_squad(id).order_queue.size(), 0)
		assert_eq(current.get_squad(id).order, SimSquad.Order.RETREAT)
	scene._hud.action_requested.emit(&"stance_defensive")
	await _frames(2)
	assert_eq(scene.replay.commands.size(), 9)
	sim.start(1)
	sim.collect()
	assert_eq(current.cpp_ticks, 60)
	for id in ids:
		assert_eq(current.get_squad(id).stance, SimSquad.Stance.DEFENSIVE)
	assert_true(expected.queue_command(scene.replay.commands[7]))
	expected.step()
	assert_true(expected.queue_command(scene.replay.commands[8]))
	sim.start(current.siege.assault_end - current.tick)
	while not sim.is_ready():
		await tree.process_frame
	await _frames(5)
	while expected.tick < current.cpp_ticks and expected.get_winner() == SimWorld.NO_WINNER:
		expected.step()
	assert_true(sim.live.stopped.is_empty(), sim.live.stopped)
	assert_eq(current.cpp_ticks, current.siege.assault_end)
	assert_true(BattleSave.Proof.matches(expected, BattleSave.Proof.claim(current)))
	assert_eq(scene._campaign.state.day, 2)
	assert_eq(scene._campaign.state.phase, CampaignState.Phase.MORNING)
	assert_true(scene.runner.live == null)
