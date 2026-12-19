extends "res://tests/sim/defense_scene_case.gd"


func test_assault_flag_is_not_a_defense_flag() -> void:
	await _open(false)
	assert_eq(scene._campaign.state.phase, PHASE.ASSAULT)
	assert_true(scene.runner.live == null)
	assert_eq(scene.world.cpp_generation, 0)
	scene.queue_free()
	await frames(3)


func test_defense_orders_and_checkpoint() -> void:
	await _open(true)
	await _exercise()
	scene.queue_free()
	await frames(3)


func _exercise() -> void:
	var sim := scene.runner
	var w := scene.world
	if not NativeBridge.enabled or not NativeBridge.available():
		assert_true(sim.live == null)
		return
	if sim.live == null:
		fail("Raven Keep not admitted")
		return
	var before := SimPathProbe.sample(w)
	var wall := w.siege.fortress
	var east := wall.gate_index
	var west := -1
	for gate in wall.gates:
		if wall.west_section(gate.index):
			west = gate.index
			break
	assert_true(west >= 0)
	var actions: Array[SiegeCommand.Action] = [
		A.OPEN_GATE, A.LOWER_GRATE, A.RAISE_GRATE, A.CLOSE_GATE
	]
	var ticks: Array[int] = [2, 7, 13, 18]
	for j in actions.size():
		for side in 2:
			var id := west if side else east
			var t := ticks[j] + side
			sim.start(t - w.tick - 1)
			sim.collect()
			var cmd := SiegeCommand.create(t, actions[j], id)
			scene.call("_submit", cmd)
			assert_false(scene._submit_order(SiegeCommand.create(t, A.OPEN_GATE, east)))
			sim.start(1)
			sim.collect()
			await _frames(1)
			assert_eq(w.tick, t)
			var door := wall.segment(id)
			assert_eq(door.leaves_open, j != 3)
			assert_eq(door.grate_raised, j != 1)
	assert_eq(scene.replay.commands.size(), 8)
	assert_eq(sim.live.owner.frame().commands, 8)
	sim.start(1200 - w.tick)
	scene._save_battle()
	await _frames(3)
	assert_true(sim.live.stopped.is_empty(), sim.live.stopped)
	assert_eq(w.cpp_ticks, 1200)
	assert_empty(w.validate())
	var verdict := SimPathProbe.verdict(before, SimPathProbe.sample(w))
	assert_eq(verdict.sim_path, "cpp")
	assert_eq(verdict.sim_cpp_ticks, 1200)
	assert_eq(sim.live.display.stats()[&"delivered"], sim.live.display.cursor())
	assert_eq(sim.live.display.stats()[&"repeated_events"], 0)
	var path := BattleSave.story_path(PROFILE)
	var save := BattleSave.read(path)
	if save == null:
		fail("Missing defense checkpoint")
		return
	assert_true(save.checksum.begins_with(BattleSave.Proof.DEFENSE_DOMAIN))
	assert_true(save.fast_forward(BattleSetup.from_replay(scene.db, save.replay)))
	assert_true(scene._load_battle(path, true))
	await _frames(3)
	assert_true(scene.runner.live != null)
	assert_eq(scene.world.tick, 1200)
	assert_eq(scene.world.cpp_ticks, 1200)
	assert_eq(BattleSave.Proof.claim(scene.world), save.checksum)
	assert_true(scene.world.cpp_generation != w.cpp_generation)
	assert_false(BattleSave.exists(path))


func test_defense_day_raid_and_second_day() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	await _open(true)
	await _cycle()
	scene.queue_free()
	await frames(3)


func _cycle() -> void:
	for i in 3:
		if i == 2:
			await _advance()
			assert_eq(scene._campaign.state.day, 2)
			assert_eq(scene._campaign.state.phase, PHASE.MORNING)
		if i > 0:
			await _advance()
		var w := scene.world
		var sim := scene.runner
		if sim.live == null:
			fail("No native owner at phase %d" % i)
			return
		var before := SimPathProbe.sample(w)
		sim.start(w.siege.assault_end)
		while not sim.is_ready():
			await tree.process_frame
		await _frames(4)
		var verdict := SimPathProbe.verdict(before, SimPathProbe.sample(w))
		assert_true(sim.live.stopped.is_empty(), sim.live.stopped)
		assert_eq(verdict.sim_path, "cpp")
		assert_eq(verdict.sim_cpp_ticks, [6285, 3257, 1521][i])
		assert_eq(sim.live.display.stats()[&"delivered"], sim.live.display.cursor())
		assert_eq(sim.live.display.stats()[&"repeated_events"], 0)
		assert_eq(scene._campaign.state.phase, PHASE.NIGHT if i < 2 else PHASE.DEFEAT)
		assert_empty(w.validate())
		if i < 2:
			assert_true(scene.runner.live == null, "No owner during truce")
		else:
			# The defeat screen keeps the terminal scene and must not tick twice.
			assert_eq(sim.live.winner, 1)
			assert_false(sim.live.settle(scene._campaign.state, w))


func test_white_mill_scene_and_checkpoint() -> void:
	await _open(true, "white_mill")
	await _campaign_checkpoint("White Mill", 3255)
	scene.queue_free()
	await frames(3)


func test_salt_road_scene_and_checkpoint() -> void:
	await _open(true, "salt_road")
	await _campaign_checkpoint("Salt Road", 3907)
	scene.queue_free()
	await frames(3)


func test_iron_pass_scene_and_checkpoint() -> void:
	await _open(true, "iron_pass")
	await _campaign_checkpoint("Iron Pass", 2457)
	scene.queue_free()
	await frames(3)


func test_pale_bridge_scene_and_checkpoint() -> void:
	await _open(true, "pale_bridge")
	await _campaign_checkpoint("Pale Bridge", 2447)
	scene.queue_free()
	await frames(3)


func test_needle_fort_scene_and_checkpoint() -> void:
	await _open(true, "needle_fort")
	await _campaign_checkpoint("Needle Fort", 2170)
	scene.queue_free()
	await frames(3)


func test_marrow_checkpoint_before_reserve() -> void:
	await _play_day("marrow_gate", "Marrow Gate", 2108, 360)
	await frames(3)


func test_orchard_live_second_retinue_and_reserve() -> void:
	await _play_day("tarn_orchards", "Tarn Orchards", 1729, 1371)
	await frames(3)


func test_drowned_road_live_pair_and_summon() -> void:
	await _play_day("fen_sunken_road", "The Drowned Road", 3452, 1159)


func test_reed_live_columns_and_officers() -> void:
	await _play_day("reed_refuge", "Reed Refuge", 3419, 520)


func test_crown_live_perimeter_and_officers() -> void:
	await _play_day("crown_gate", "Crown Gate", 2095, 1000)


func test_dawn_live_tunnel_on_section_twelve() -> void:
	await _play_day("dawn_outwork", "Dawn Outwork", 1732, 1340)


func test_ashwatch_live_independent_diggers() -> void:
	await _play_day("ashwatch_pass", "Ashwatch Pass", 1705, 1339)


func test_snowbound_live_frozen_crossing() -> void:
	await _play_day("snowbound_road", "Snowbound Road", 1722, 1268)


func test_burnt_live_west_then_east() -> void:
	await _play_day("burnt_gatehouse", "Burnt Gatehouse", 1717, 1269)


func test_hearth_live_second_company() -> void:
	await _play_day("hearthward", "Hearthward", 1517, 1272)


func test_citadel_live_ram_fall() -> void:
	await _play_day("dawn_citadel", "Dawn Citadel", 1725, 925)


func test_bank_live_night_crossing() -> void:
	await _play_day("hollow_bank", "Hollow Bank", 2592, 826)
