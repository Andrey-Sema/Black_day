extends "res://tests/sim/defense_scene_case.gd"
## Real formation UI feeds the same expedition setup that is replayed on Continue.

const STAGE_PROFILE := "expedition_engine_stage_test"
const MACHINE_WIDTH := 17
const Proof = preload("res://src/core/siege_proof.gd")

var db: GameDB


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)
	db.rules.director.siege_seconds = 0  # timed by the older term (test_siege_clock has the new one)


func after_each() -> void:
	if is_instance_valid(scene):
		scene.queue_free()
		await frames(3)
	BattleSave.remove(BattleSave.story_path(STAGE_PROFILE))


func test_all_eight_layouts_stage_the_same_kit_without_spending() -> void:
	var state := _state()
	var original := _world(state)
	var camp := StoryAssault.camp_area(original.siege.fortress)
	var at := camp.get_center()
	var ids := PackedInt32Array(original.supplies.deployment.values())
	var gold := state.gold
	var old_sites := _sites(original)
	var legacy := CampaignCodec.encode(state)
	assert_false(legacy.contains(ExpeditionEngineStage.KEY))
	for index in SquadPreset.LABELS.size():
		var stage := SquadPreset.assault_stage(original, ids, index, at)
		var applied := ExpeditionEngineStage.prepare(state, db, stage)
		if applied.is_empty():
			fail("Preset did not fit during Ridge morning: %d at %s" % [index, at])
			return
		var world := _world(state)
		var sites := _sites(world)
		assert_eq(sites, state.expedition_stage)
		assert_true(sites != old_sites, "the engine row moves real machines")
		assert_eq(world.siege.machines.size(), original.siege.machines.size())
		assert_eq(world.assault_player.engine_purchases, 0)
		var troop := world.get_squad(ids[0])
		if index == 0:  # Shielded line: guns behind the front infantry.
			assert_true(sites[0].x > troop.anchor.x)
		if index == 1:  # Siege column: all engines lead, ahead of the chosen squads.
			for id in ids:
				assert_true(sites[0].x < world.get_squad(id).anchor.x)
		assert_empty(world.validate())
		assert_eq(state.gold, gold)
		assert_empty(state.audit())
	var copy := CampaignCodec.decode(CampaignCodec.encode(state), db)
	assert_true(copy != null)
	if copy != null:
		assert_eq(copy.expedition_stage, state.expedition_stage)
		assert_eq(_sites(_world(copy)), state.expedition_stage)
	var unplanned := CampaignCodec.decode(legacy, db)
	assert_true(unplanned != null)
	if unplanned != null:
		assert_eq(_sites(_world(unplanned)), old_sites)


func test_bad_ground_camp_collisions_and_bad_phase_are_atomic() -> void:
	var state := _state()
	var world := _world(state)
	var camp := StoryAssault.camp_area(world.siege.fortress)
	var at := camp.get_center()
	var ids := PackedInt32Array(world.supplies.deployment.values())
	var stage := SquadPreset.assault_stage(world, ids, 1, at)
	assert_true(not ExpeditionEngineStage.prepare(state, db, stage).is_empty())
	var saved := CampaignCodec.encode(state)
	for invalid: Vector2 in [Vector2.ZERO, camp.position, camp.end, world.siege.keep.point]:
		var request := SquadPreset.assault_stage(world, ids, 1, invalid)
		assert_true(ExpeditionEngineStage.prepare(state, db, request).is_empty())
		assert_eq(CampaignCodec.encode(state), saved)
	var site := state.expedition_stage[0]
	assert_eq(ExpeditionPlan.buy(state, world, &"workshop", site), "The site is occupied.")
	assert_eq(CampaignCodec.encode(state), saved)
	var malformed := stage.duplicate(true)
	var engines: Array = malformed["engines"]
	engines[1] = engines[0]
	assert_true(ExpeditionEngineStage.prepare(state, db, malformed).is_empty())
	var copy := CampaignCodec.decode(saved, db)
	if copy != null:
		copy.expedition_stage[1] = copy.expedition_stage[0]
		assert_true(CampaignCodec.decode(CampaignCodec.encode(copy), db) == null)
	assert_true(CampaignBattle.begin(state, false))
	saved = CampaignCodec.encode(state)
	assert_true(ExpeditionEngineStage.prepare(state, db, stage).is_empty())
	assert_eq(CampaignCodec.encode(state), saved)


func test_mouse_and_touch_stage_real_native_engines_then_signed_continue() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		if "--require-native" in OS.get_cmdline_user_args():
			fail("C++ extension required")
		return
	await _open_ridge()
	if not scene._preparing_expedition():
		fail("Ridge campaign morning not active")
		return
	var camp := StoryAssault.camp_area(scene.world.siege.fortress)
	var click := camp.get_center()
	scene._camera.center_on(BattleSpace.project(click))
	await _frames(2)
	var state := scene._campaign.state
	var officer := _add_equipped_officer(state)
	var ids := PackedInt32Array(scene.world.supplies.deployment.values())
	scene.selection.select_ids(ids)
	await _choose(0, click, false)
	var rear := state.expedition_stage.duplicate()
	if rear.size() != StoryAssault.KIT.size():
		fail("Actual mouse input did not stage the engine row: " + scene._campaign.notice)
		return
	assert_eq(_sites(scene.world), rear)
	assert_eq(scene.replay.commands.size(), 0)
	scene._hud.mobile_controls = true
	await _frames(1)
	scene.selection.select_ids(ids)
	await _choose(1, click, true)
	var lead := state.expedition_stage.duplicate()
	assert_eq(lead.size(), StoryAssault.KIT.size())
	assert_true(lead[0].x < rear[0].x)
	assert_eq(_sites(scene.world), lead)
	assert_eq(scene.replay.commands.size(), 0)
	await _advance()
	if scene.runner.live == null:
		fail("Native assault owner refused the staged campaign")
		return
	assert_eq(scene.world.tick, 0)
	assert_true(scene.world.supplies.officer_matches.has(officer.id))
	assert_false(scene.world.supplies.officer_deployment_failed)
	var figure: int = scene.world.supplies.officer_matches.get(officer.id, -1)
	assert_false(scene._hud.squad_tray._by_id.has(figure))
	var native := _native_sites(scene.runner)
	assert_eq(native, lead, "C++ imported the exact four chosen physical sites")
	var ram := scene.world.siege.machines[0]
	scene._hud.engines.requested.emit(ram.id, ram.target_section)
	await _frames(2)
	scene.runner.start(24)
	scene.runner.collect()
	await _frames(2)
	assert_eq(scene.world.cpp_ticks, 24)
	assert_eq(scene.runner.live.owner.frame().commands, 1)
	assert_true(_native_sites(scene.runner)[0].x < native[0].x)
	assert_empty(scene.world.validate())
	var checksum := Proof.claim(scene.world)
	assert_false(checksum.is_empty())
	scene._save_battle()
	var path := BattleSave.story_path(STAGE_PROFILE)
	var save := BattleSave.read(path)
	if save == null:
		fail("Signed native Continue file absent")
		return
	assert_eq(save.checksum, checksum)
	assert_true(scene._load_battle(path, true))
	await _frames(2)
	assert_eq(scene.world.cpp_ticks, 24)
	assert_eq(Proof.claim(scene.world), checksum)
	assert_eq(scene._campaign.state.expedition_stage, lead)
	assert_true(scene.world.supplies.officer_matches.has(officer.id))
	var item := scene._campaign.state.captains.equipment.equipped(officer.id, &"ring_1")
	assert_true(item != null)
	if item != null:
		assert_eq(item.kind, &"ring_bastion_signet")


func test_paid_camp_and_stage_dawn_survive_native_battle_receipt() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		if "--require-native" in OS.get_cmdline_user_args():
			fail("C++ extension required")
		return
	var state := _state()
	var morning := _world(state)
	var camp := StoryAssault.camp_area(morning.siege.fortress)
	var shop := camp.end - Vector2(100.0, 100.0)
	assert_eq(ExpeditionPlan.buy(state, morning, &"workshop", shop), "")
	var request := SquadPreset.assault_stage(morning, PackedInt32Array(), 1, camp.get_center())
	assert_true(not ExpeditionEngineStage.prepare(state, db, request).is_empty())
	var sites := state.expedition_stage.duplicate()
	assert_true(CampaignBattle.begin(state, false))
	var world := _world(state)
	var runner := SimRunner.new(world, false)
	if not runner.begin_assault(state, 4101):
		fail("Native Ridge D1 refused")
		return
	for i in range(120):
		if world.get_winner() != SimWorld.NO_WINNER or world.cpp_failed:
			break
		runner.start(48)
		runner.collect()
	assert_eq(world.get_winner(), 0, runner.live.stopped)
	assert_true(runner.live.settle(state, world))
	assert_eq(state.day, 2)
	assert_eq(state.phase, PHASE.MORNING)
	assert_eq(state.expedition_stage, sites)
	assert_true(state.expedition_works.is_empty())
	var copy := CampaignCodec.decode(CampaignCodec.encode(state), db)
	if copy == null:
		fail("Native receipt did not produce valid signed D2 preparations")
		return
	assert_eq(_world(copy).assault_player.field_camp.at(&"workshop"), shop)
	assert_true(CampaignBattle.begin(copy, false))
	var tomorrow := _world(copy)
	var day_two := SimRunner.new(tomorrow, false)
	if not day_two.begin_assault(copy, 4102):
		fail("Native Ridge D2 refused")
		return
	assert_eq(_native_sites(day_two), sites)
	assert_empty(copy.audit())
	assert_empty(tomorrow.validate())


func _add_equipped_officer(state: CampaignState) -> PlayerCaptain:
	var officer := PlayerCaptain.new()
	officer.id = 1
	officer.kind = &"garrison"
	officer.origin_rank = 2
	officer.squad_id = DataConvert.to_int(state.roster[0]["id"])
	state.captains.owned[officer.id] = officer
	state.captains.next_id = 2
	var equipment := state.captains.equipment
	var serial := equipment._receive(&"ring_bastion_signet")
	assert_eq(equipment.equip(state, scene.db, officer.id, &"ring_1", serial), "")
	return officer


func _state() -> CampaignState:
	var profile := StoryProfile.new()
	profile.completed.append(db.story.start)
	return profile.prepare(db, "ridge_pass")


func _world(state: CampaignState) -> SimWorld:
	return BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))


func _sites(world: SimWorld) -> PackedVector2Array:
	var sites := PackedVector2Array()
	for i in StoryAssault.KIT.size():
		assert_eq(world.siege.machines[i].profile.id, StoryAssault.KIT[i])
		sites.append(world.siege.machines[i].pos)
	return sites


func _native_sites(runner: SimRunner) -> PackedVector2Array:
	var raw: PackedFloat64Array = runner.live._feed.state().get("machines", PackedFloat64Array())
	var result := PackedVector2Array()
	for i in mini(StoryAssault.KIT.size(), raw.size() / MACHINE_WIDTH):
		result.append(Vector2(raw[i * MACHINE_WIDTH + 3], raw[i * MACHINE_WIDTH + 4]))
	return result


func _open_ridge() -> void:
	scene = (load(SCENE) as PackedScene).instantiate() as BattleSession
	scene.experimental_assault = true
	scene._hud.menu.allow_quit = false
	tree.root.add_child(scene)
	await _frames(3)
	scene._hud.menu.hide()
	scene._story.profile = StoryProfile.new()
	scene._story.profile.name = STAGE_PROFILE
	scene._story.profile.completed = PackedStringArray([scene.db.story.start])
	scene._story.request("deploy", "ridge_pass")
	await _frames(3)
	scene.ticker.paused = true


func _choose(index: int, at: Vector2, touch: bool) -> void:
	var tray := scene._hud.squad_tray
	assert_false(tray._presets.get_popup().is_item_disabled(index))
	tray._presets.get_popup().id_pressed.emit(index)
	await _frames(1)
	var at_view := scene.get_global_transform_with_canvas() * BattleSpace.project(at)
	var at_input := tree.root.get_stretch_transform() * at_view
	for down: bool in [true, false]:
		if touch:
			var finger := InputEventScreenTouch.new()
			finger.index = 3
			finger.position = at_input
			finger.pressed = down
			Input.parse_input_event(finger)
		else:
			var button := InputEventMouseButton.new()
			button.button_index = MOUSE_BUTTON_RIGHT
			button.position = at_input
			button.global_position = at_input
			button.pressed = down
			Input.parse_input_event(button)
		Input.flush_buffered_events()
		await _frames(1)
	await _frames(3)
