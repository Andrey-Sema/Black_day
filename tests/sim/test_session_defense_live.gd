extends TestCase
## Actual campaign UI, worker, display consumption and replay on Raven Keep.
const SCENE := "res://scenes/sandbox/battle_sandbox.tscn"
const PROFILE := "native_defense_test"
const A = SiegeCommand.Action
const PHASE = CampaignState.Phase
var scene: BattleSession


func _frames(n: int) -> void:
	for i in n:
		await tree.process_frame
		if is_instance_valid(scene) and DisplayServer.get_name() == "headless":
			scene.call("_on_frame_pre_draw")


func _open(native: bool, mission := "raven_keep") -> void:
	scene = (load(SCENE) as PackedScene).instantiate() as BattleSession
	scene.experimental_defense = native
	scene.experimental_assault = true  # This flag alone must never select defense.
	scene._hud.menu.allow_quit = false
	tree.root.add_child(scene)
	await _frames(3)
	var hud := scene._hud
	hud.menu.hide()
	scene._story.open = true
	scene._story.profile = StoryProfile.new()
	scene._story.profile.name = PROFILE
	if mission == "salt_road":
		scene._story.profile.completed.append("raven_keep")
	elif mission == "white_mill":
		scene._story.profile.completed = PackedStringArray(["raven_keep", "salt_road"])
	elif mission not in ["raven_keep", "iron_pass"]:
		const Veteran = preload("res://tests/sim/test_session_defense_pale.gd")
		scene._story.profile.completed = PackedStringArray(Veteran.predecessors(mission))
	elif mission == "iron_pass":
		var route := preload("res://tests/sim/test_session_defense_iron.gd").ROUTE
		scene._story.profile.completed = PackedStringArray(route)
	scene._story.dirty = true
	await _frames(2)
	hud.story._select(mission)
	hud.story._deploy.pressed.emit()
	await _frames(3)
	assert_true(scene.runner.live == null)
	scene.ticker.paused = true
	await _advance()


func _advance() -> void:
	scene._hud.campaign_panel._advance.pressed.emit()
	await _frames(3)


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
	await _open(true, "marrow_gate")
	await _campaign_checkpoint("Marrow Gate", 2108, 360)
	scene.queue_free()
	await frames(3)


func test_orchard_live_second_retinue_and_reserve() -> void:
	await _open(true, "tarn_orchards")
	await _campaign_checkpoint("Tarn Orchards", 1729, 1371)
	scene.queue_free()
	await frames(3)


func _airborne(w: SimWorld) -> Dictionary:
	var rows := {}
	var species := {&"wyvern": 0, &"harpy": 0}
	for u in w.units:
		if u.hp <= 0 or not u.def.flyer:
			continue
		assert_true(u.velocity.length_squared() > 0)
		species[u.def.id] += 1
		rows[u.id] = [u.def.id, u.squad_id, u.hp, u.pos, u.velocity]
	assert_eq(species, {&"wyvern": 4, &"harpy": 6})
	return rows


func test_cross_live_sortie() -> void:
	await _open(true, "tarn_crossroads")
	await _campaign_checkpoint("Tarn Crossroads", 1811, 700)
	scene.queue_free()


func test_cargo_live_palisade() -> void:
	await _open(true, "cargo_wall")
	await _campaign_checkpoint("Cargo Wall", 1434, 700)
	scene.queue_free()


func test_ferry_live_barn_ride() -> void:
	await _open(true, "ferrymen_bank")
	await _campaign_checkpoint("Ferrymen Bank", 1838, 585)
	scene.queue_free()


func _ride_to_barn() -> void:
	var sim := scene.runner
	var w := scene.world
	var ids := PackedInt32Array([10])
	var barn := w.siege.incidents.barn_spot
	assert_eq(w.get_squad(10).def.id, &"captain")
	assert_false(scene._submit_order(MoveCommand.create(1, ids, barn)))
	scene.call("_submit", SiegeCommand.create(1, A.OPEN_GATE, 9))
	sim.start(1)
	sim.collect()
	await _frames(1)
	assert_false(scene._submit_order(MoveCommand.create(2, PackedInt32Array([5]), barn)))
	assert_false(scene._submit_order(MoveCommand.create(2, ids, barn + Vector2(1, 0))))
	scene.call("_submit", MoveCommand.create(2, ids, barn))
	sim.start(583)
	sim.collect()
	await _frames(1)
	assert_eq(w.tick, 584)
	assert_false(w.siege.incidents.barn_taken)
	assert_eq(w.supplies.found_gold, 0)
	assert_eq(scene.replay.commands.size(), 2)
	assert_eq(sim.live.owner.frame().commands, 2)


func test_watch_live_gate() -> void:
	await _open(true, "floodgate_watch")
	await _campaign_checkpoint("Floodgate Watch", 1669, 926)
	scene.queue_free()


func test_bridge_live_gate() -> void:
	await _open(true, "tarn_bridge")
	await _campaign_checkpoint("Tarn Bridge", 1585, 700)
	scene.queue_free()


func test_harbor_live_evacuation() -> void:
	await _open(true, "harbor_refuge")
	await _campaign_checkpoint("Harbor Refuge", 1509, 520)
	scene.queue_free()


func test_pier_live_drill_company() -> void:
	await _open(true, "saltbreak_pier")
	await _campaign_checkpoint("Saltbreak Pier", 1365, 686)
	scene.queue_free()


func test_causeway_live_reserve_before_wheel() -> void:
	await _open(true, "troll_causeway")
	await _campaign_checkpoint("Troll Causeway", 4652, 360)
	scene.queue_free()
	await frames(3)


func test_river_live_after_retinues() -> void:
	await _open(true, "river_ash")
	await _campaign_checkpoint("River of Ash", 2661, 686)
	scene.queue_free()
	await frames(3)


func test_quay_live_after_airborne_arrivals() -> void:
	await _open(true, "silver_quay")
	await _campaign_checkpoint("Silver Quay", 4628, 1371)
	scene.queue_free()
	await frames(3)


func test_evac_live_partial_crossing() -> void:
	await _open(true, "bracken_rise")
	await _campaign_checkpoint("Bracken Rise", 3185, 520)
	scene.queue_free()
	await frames(3)


func test_ford_live_between_marshal_and_echelon() -> void:
	await _open(true, "hushed_gates")
	await _campaign_checkpoint("Hushed Gates", 2232, 1400)
	scene.queue_free()
	await frames(3)


func test_chalk_live_before_faction_reserve() -> void:
	await _open(true, "chalk_port")
	await _campaign_checkpoint("Chalk Port", 2318, 360)
	scene.queue_free()
	await frames(3)


func test_oath_brass_wheel_checkpoint() -> void:
	await _open(true, "brass_gate")
	await _campaign_checkpoint("Brass Gate", 2049, 360)
	scene.queue_free()
	await frames(3)


func test_oath_daybreak_reserve_checkpoint() -> void:
	await _open(true, "daybreak")
	await _campaign_checkpoint("Daybreak", 2104, 360)
	scene.queue_free()
	await frames(3)


func test_double_torch_checkpoint() -> void:
	await _open(true, "torch_vale")
	await _campaign_checkpoint("Torch Vale", 2109)
	scene.queue_free()
	await frames(3)


func test_double_drum_split_checkpoint() -> void:
	await _open(true, "drum_keep")
	await _campaign_checkpoint("Drum Keep", 2073)
	scene.queue_free()
	await frames(3)


func test_bell_shield_captain_at_pending_reserve_checkpoint() -> void:
	await _open(true, "bellfoundry")
	await _campaign_checkpoint("Bellfoundry", 2442, 360)
	scene.queue_free()
	await frames(3)


func test_ash_citadel_pending_reserve_checkpoint() -> void:
	await _open(true, "ash_citadel")
	await _campaign_checkpoint("Ash Citadel", 2274, 1045)
	scene.queue_free()
	await frames(3)


func _campaign_checkpoint(mission: String, terminal: int, checkpoint := 1400) -> void:
	var sim := scene.runner
	var w := scene.world
	if not NativeBridge.enabled or not NativeBridge.available():
		assert_true(sim.live == null)
		return
	if sim.live == null:
		fail(mission + " not admitted")
		return
	var start := SimPathProbe.sample(w)
	if mission == "Ferrymen Bank":
		await _ride_to_barn()
	sim.start(checkpoint - w.tick)
	scene._save_battle()
	await _frames(3)
	var path := BattleSave.story_path(PROFILE)
	var save := BattleSave.read(path)
	if save == null:
		fail(mission + " checkpoint not found")
		return
	assert_true(save.checksum.begins_with(BattleSave.Proof.DEFENSE_DOMAIN))
	var replayed := BattleSetup.from_replay(scene.db, save.replay)
	assert_true(save.fast_forward(replayed))
	assert_eq(w.cpp_ticks, checkpoint)
	if mission == "Tarn Crossroads":
		assert_eq(w.siege.get_machine(w.front.camp_id).hp, 225)
		assert_eq(w.siege.incidents.barn_gold, 0)
		assert_eq(w.commander.captain_kinds, [&"drill_captain", &"drill_captain"])
		assert_eq(w.get_unit(107).pos, replayed.get_unit(107).pos)
		assert_eq(w.front.layout_speed(w.get_unit(107).pos), 0.45)
	if mission == "Cargo Wall":
		var body := w.get_unit(151)
		assert_eq(body.pos, replayed.get_unit(151).pos)
		assert_eq(w.front.layout_speed(body.pos), 0.45)
		# Continue the actual saved replay across the inner edge while
		# the native worker advances independently from the same tick.
		sim.start(100)
		for i in 100:
			replayed.step()
		while not sim.is_ready():
			await tree.process_frame
		await _frames(3)
		assert_eq(w.cpp_ticks, 800)
		assert_eq(w.get_unit(151).pos, replayed.get_unit(151).pos)
		assert_true(w.get_unit(151).pos.x < 1200.0)
		assert_eq(w.get_unit(151).hp, 355)
		assert_eq(w.front.layout_speed(w.get_unit(151).pos), 1.0)
		assert_eq(w.commander.captain_kinds, [&"shield_captain", &"drill_captain"])
	if mission == "Ferrymen Bank":
		assert_true(w.siege.incidents.barn_taken)
		assert_eq(w.supplies.found_gold, 1004)
		assert_eq(w.front.evacuated, 12)
		assert_eq(replayed.front.evacuated, w.front.evacuated)
		assert_true(replayed.siege.incidents.barn_taken)
		assert_eq(replayed.supplies.found_gold, w.supplies.found_gold)
		assert_eq(w.commander.captain_kinds, [&"drill_captain", &"shield_captain"])
	if mission == "Tarn Bridge":
		assert_eq(w.siege.incidents.barn_gold, 0)
		assert_false(w.siege.incidents.barn_taken)
		assert_eq(w.commander.captain_kinds, [&"shield_captain", &"drill_captain"])
		for id: int in [15, 17]:
			assert_eq(w.get_squad(id).escort_id, id - 1)
			assert_eq(w.get_squad(id).escort_id, replayed.get_squad(id).escort_id)
	if mission == "Harbor Refuge":
		assert_true(w.front.evac_started)
		assert_eq(w.front.evacuated, 5)
		assert_eq(replayed.front.evacuated, w.front.evacuated)
		assert_eq(w.commander.captain_kinds, [&"shield_captain", &"shield_captain"])
		for id: int in [15, 17]:
			var captain := w.get_squad(id)
			assert_eq(captain.escort_id, id - 1)
			assert_eq(captain.escort_id, replayed.get_squad(id).escort_id)
	if mission == "Floodgate Watch":
		assert_false(w.commander.raid)
		assert_eq(w.front.weather, "night")
		assert_eq(replayed.get_squad(6).target_squad_id, -1)
		assert_eq(w.get_squad(6).target_squad_id, replayed.get_squad(6).target_squad_id)
		assert_false(w.siege.incidents.barn_taken)
		assert_eq(w.siege.incidents.barn_gold, 0)
	if mission == "Saltbreak Pier" or mission == "Floodgate Watch":
		assert_eq(w.commander.captain_waves, PackedInt32Array([0, 0]))
		for id: int in [15, 17]:
			var captain := w.get_squad(id)
			assert_eq(captain.def.id, &"drill_captain")
			assert_eq(captain.escort_id, id - 1)
			assert_eq(captain.escort_id, replayed.get_squad(id).escort_id)
		assert_eq(w.commander.spent, replayed.commander.spent)
		assert_eq(w.commander.west_spent, replayed.commander.west_spent)
	if mission == "Troll Causeway":
		assert_eq(w.commander.captain_waves, PackedInt32Array([0, 0]))
		assert_eq(w.get_squad(14).escort_id, 13)
		assert_eq(w.get_squad(16).escort_id, 15)
		assert_eq(w.siege.get_machine(w.front.camp_id).hp, 225)
		assert_eq(w.commander.ruses.reserve_at, 361)
		assert_eq(w.commander.ruses.reserve_gold, 893)
		assert_eq(w.commander.ruses.reserve_gold, replayed.commander.ruses.reserve_gold)
	if mission == "River of Ash":
		assert_eq(w.front.evacuated, 16)
		assert_eq(w.commander.captain_waves, PackedInt32Array([0, 0, 1, 1]))
		for id: int in [15, 17, 40, 42]:
			var captain := w.get_squad(id)
			assert_eq(captain.def.id, &"war_captain")
			assert_eq(captain.escort_id, id - 1)
			assert_eq(captain.ability_ready, replayed.get_squad(id).ability_ready)
			assert_eq(w.get_squad(id - 1).def.id, &"troll")
	if mission == "Silver Quay":
		assert_eq(w.front.evacuated, 16)
		# Western wyvern 43 fell before the third wave.
		assert_eq(_airborne(w), _airborne(replayed))
	if mission == "Tarn Orchards":
		assert_eq(w.commander.captain_waves, PackedInt32Array([0, 0, 1, 1]))
		assert_eq(w.get_squad(42).escort_id, 41)
		assert_eq(w.get_squad(44).escort_id, 43)
		assert_eq(w.get_squad(42).look, EnemyCaptains.faction_look(w))
		assert_eq(w.commander.ruses.kind, AssaultRuses.Kind.RESERVE)
		assert_eq(w.commander.ruses.reserve_at, 1731)
		assert_eq(w.commander.ruses.reserve_gold, 1602)
		assert_eq(w.commander.ruses.machines, PackedInt32Array([26, 27, 28, 29, 30]))
	if mission == "Bracken Rise":
		assert_true(w.front.evac_started)
		assert_eq(w.front.evacuated, 5)
		assert_eq(w.get_squad(25).def.id, &"refugees")
		assert_eq(w.get_squad(26).def.id, &"refugees")
		assert_eq(w.commander.captain_kinds, [&"war_captain"])
		assert_eq(w.get_squad(15).escort_id, 14)
	if mission == "Marrow Gate":
		assert_eq(w.commander.captain_kinds, [&"war_captain"])
		assert_eq(w.get_squad(15).escort_id, 14)
		assert_eq(w.get_squad(15).ability_ready, 0)
		assert_eq(w.commander.ruses.reserve_at, 361)
		assert_eq(w.commander.spent, 1510)
	if mission == "Brass Gate":
		assert_eq(w.commander.captain_kinds, [&"war_captain", &"drill_captain"])
		assert_eq(w.get_squad(15).escort_id, 14)
		assert_eq(w.get_squad(17).escort_id, 16)
		assert_eq(w.commander.ruses.kind, AssaultRuses.Kind.WHEEL)
		assert_eq(w.commander.ruses.target, 7)
	if mission == "Daybreak":
		assert_eq(w.commander.captain_kinds, [&"drill_captain", &"war_captain"])
		assert_eq(w.captain_squads.size(), 1)
		assert_eq(w.commander.ruses.reserve_at, 361)
		assert_eq(w.commander.spent, 1620)
	if mission == "Torch Vale":
		assert_eq(w.commander.captain_kinds, [&"shield_captain"])
		assert_eq(w.commander.spent, 6510)
	if mission == "Drum Keep":
		assert_eq(w.commander.ruses.kind, AssaultRuses.Kind.SPLIT)
		assert_eq(w.commander.ruses.origin, 11)
		assert_false(w.commander.ruses.turned)
		assert_eq(w.commander.ruses.machines.size(), 6)
		assert_eq(w.commander.ruses.squads.size(), 8)
		assert_eq(w.commander.spent, 6855)
	if mission == "Bellfoundry":
		assert_eq(w.commander.captain_kinds, [&"shield_captain"])
		assert_eq(w.captain_squads.size(), 1)
		assert_eq(w.get_squad(15).escort_id, 14)
		assert_eq(w.commander.ruses.reserve_at, 361)
		assert_eq(w.commander.ruses.reserve_gold, 634)
		assert_eq(w.commander.spent, 1390)
	if mission == "Ash Citadel":
		assert_eq(w.commander.ruses.kind, AssaultRuses.Kind.RESERVE)
		assert_eq(w.commander.ruses.reserve_gold, 652)
		assert_eq(w.commander.ruses.reserve_at, 1046)
		assert_eq(w.commander.spent, 3620)
	if mission == "Needle Fort":
		assert_eq(w.siege.ring_turrets.towers.size(), 7)
		assert_eq(w.siege.catapult_quota.fielded, 1)
		assert_eq(w.siege.get_machine(14).profile.id, &"ballista")
		assert_eq(w.siege.get_machine(22).profile.id, &"ballista")
	if mission == "Pale Bridge":
		assert_eq(w.siege.catapult_quota.fielded, 1)
		assert_eq(w.siege.get_machine(7).profile.id, &"catapult")
		assert_eq(w.siege.get_machine(13).profile.id, &"ballista")
		assert_eq(w.siege.get_machine(20).profile.id, &"ballista")
	if mission == "Iron Pass":
		assert_eq(w.get_squad(42).formation, FormationDef.Kind.LOOSE)
		assert_eq(w.front.camp_id, 1)
		assert_eq(w.siege.ring_turrets.towers.size(), 9)
		assert_false(w.player_captain_fell)
	if mission == "Salt Road":
		assert_eq(w.commander.captain_kinds, [&"drill_captain"])
		assert_eq(w.captain_squads.size(), 1)
		assert_eq(w.get_squad(14).escort_id, 13)
	assert_empty(w.validate())
	sim.start(w.siege.assault_end - w.tick)
	while not sim.is_ready():
		await tree.process_frame
	await _frames(4)
	var verdict := SimPathProbe.verdict(start, SimPathProbe.sample(w))
	assert_true(sim.live.stopped.is_empty(), sim.live.stopped)
	assert_eq(verdict.sim_path, "cpp")
	assert_eq(verdict.sim_cpp_ticks, terminal)
	if mission == "Ferrymen Bank":
		assert_true(w.siege.incidents.barn_taken)
		assert_eq(w.supplies.found_gold, 1113)
	if mission in ["Harbor Refuge", "Ferrymen Bank"]:
		assert_eq(w.front.evacuated, 16)
	if mission == "Iron Pass":
		assert_true(w.player_captain_fell)
	assert_eq(sim.live.display.stats()[&"delivered"], sim.live.display.cursor())
	assert_eq(sim.live.display.stats()[&"repeated_events"], 0)
	assert_eq(scene._campaign.state.phase, PHASE.DEFEAT)
	assert_empty(w.validate())
