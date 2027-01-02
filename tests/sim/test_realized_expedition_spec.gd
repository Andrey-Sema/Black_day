extends TestCase
## Diagnostic scene projection: existing Iron Chapel with explicit supported shape0 only.
const IRON := "iron_chapel"
const GEN := 99100
const Lean = preload("res://tests/sim/lean_enemy.gd")
const Play = preload("res://tools/act1_play.gd")
const Spec = preload("res://src/sim/story/realized_expedition_spec.gd")
const Proof = preload("res://src/core/siege_proof.gd")
const SAVE := "user://test-realized-expedition-spec.json"


func _catalog(db: GameDB) -> StoryCatalog:
	var data: Dictionary = DataConvert.parse_json(FileAccess.get_file_as_string(StoryCatalog.PATH))
	var opening := FileAccess.get_file_as_string(StoryCatalog.PROLOGUE_PATH)
	for row: Dictionary in data["entries"]:
		if row["id"] == IRON:
			row.erase("castle")
			row[StoryCatalog.BATTLE_ROLE] = "assault"
			row["battle_geometry"] = {"field": "expedition", "shape": 0}
	return StoryCatalog.parse(JSON.stringify(data), db, opening)


func _prepare(db: GameDB, hire := false) -> CampaignState:
	var p := StoryProfile.new()
	p.prologue_done = db.story.prologue.duplicate()
	p.completed = PackedStringArray([db.story.start, StoryOpening.RIDGE])
	var s := p.prepare(db, IRON)
	assert_true(s != null and s.verified)
	if s == null:
		return null
	if hire:
		assert_eq(s.hire(db, &"pikeman"), "")
	assert_empty(s.audit())
	s = CampaignCodec.decode(CampaignCodec.encode(s), db, false, true)
	assert_true(s != null and s.verified, CampaignCodec.trouble)
	return s


func test_same_seed_is_not_the_same_signed_campaign_proposal() -> void:
	if not NativeBridge.available() or not NativeBridge.enabled:
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	db.story = _catalog(db)
	assert_empty(db.story.errors)
	var a := _prepare(db)
	var b := _prepare(db, true)
	if a == null or b == null:
		return
	assert_true(CampaignBattle.begin(a, false))
	assert_true(CampaignBattle.begin(b, false))
	var ra := CampaignBattle.scenario(a, db)
	var rb := CampaignBattle.scenario(b, db)
	assert_eq(ra.rng_seed, rb.rng_seed)
	assert_true(a.gold != b.gold)
	var source := BattleSetup.from_replay(db, ra)
	assert_true(source.siege != null)
	var before := CampaignCodec.encode(b)
	var wrong := SimRunner.new(source, false)
	assert_false(wrong.begin_assault(b, GEN), "different legal signed roster/economy, same seed")
	assert_eq(CampaignCodec.encode(b), before)
	assert_eq(source.tick, 0)
	# A diagnostic editor can recompute an unkeyed descriptor; that is not authority.
	var forged := Replay.from_json(ra.to_json())
	(forged.setup["campaign"] as Dictionary)["gold"] = a.gold - 1
	Spec.stamp(a, db, forged)
	var altered := BattleSetup.from_replay(db, forged)
	assert_true(altered.siege != null, "well-formed diagnostic proposal")
	assert_false(SimRunner.new(altered, false).begin_assault(a, GEN + 1))
	var physical := BattleSetup.from_replay(db, ra)
	physical.siege.fortress.gates[0].hp -= 1
	assert_false(SimRunner.new(physical, false).begin_assault(a, GEN + 2))
	# Geometry-only W6 replay without the new marker remains admit-able for the same state.
	var old := Replay.from_json(ra.to_json())
	(old.setup["campaign"] as Dictionary).erase(Spec.KEY)
	var existing := SimRunner.new(BattleSetup.from_replay(db, old), false)
	assert_true(existing.begin_assault(a, GEN + 3), SiegeRefusal.text())


func test_compiled_identity_rejects_tamper_but_preserves_old_map_and_morning_drafts() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	db.story = _catalog(db)
	var state := _prepare(db)
	if state == null:
		return
	var preview := CampaignBattle.scenario(state, db)
	var morning: Dictionary = preview.setup["campaign"]
	assert_false(morning.has(Spec.KEY), "working morning placements are still editable")
	var preview_world := BattleSetup.from_replay(db, preview)
	assert_true(preview_world.siege != null and preview_world.siege.fortress.ring.shape_id == 0)
	var preview_identity: Dictionary = DataConvert.parse_json(
		str(preview_world.get_meta(Spec.SOURCE))
	)
	_stage(db, state, preview_world)
	assert_true(CampaignBattle.begin(state, false))
	var replay := CampaignBattle.scenario(state, db)
	var config: Dictionary = replay.setup["campaign"]
	var frozen: Dictionary = config[Spec.KEY]
	assert_eq(frozen["version"], 1)
	assert_eq(frozen["mission"], IRON)
	assert_eq(frozen["day"], state.day)
	assert_eq(frozen["phase"], CampaignState.Phase.ASSAULT)
	assert_eq(frozen["seed"], replay.rng_seed)
	assert_eq(frozen["shape"], 0)
	assert_eq(frozen["field"], "expedition")
	assert_eq(frozen["topology"], preview_identity["topology"])
	assert_eq(DataConvert.to_int(preview_identity["phase"]), CampaignState.Phase.MORNING)
	var original := BattleSetup.from_replay(db, Replay.from_json(replay.to_json()))
	assert_true(original.siege != null, str(original.drain_diagnostics()))
	if original.siege == null:
		return
	assert_true(original.has_meta(Spec.SOURCE))
	var plain := Replay.from_json(replay.to_json())
	var old: Dictionary = plain.setup["campaign"]
	old.erase(Spec.KEY)
	var legacy := BattleSetup.from_replay(db, plain)
	assert_true(legacy.siege != null, str(legacy.drain_diagnostics()))
	if legacy.siege == null:
		return
	assert_eq(legacy.checksum(), original.checksum())
	assert_eq(SiegeLayout.capture(legacy.siege), SiegeLayout.capture(original.siege))
	for edit: Dictionary in [
		{"version": 2},
		{"version": "1"},
		{"mission": "ridge_pass"},
		{"day": true},
		{"phase": 0},
		{"seed": replay.rng_seed + 1},
		{"shape": 2},
		{"field": []},
		{"topology": "wrong"},
		{"author": "wrong"},
		{"proposal": "wrong"},
		{"extra": true}
	]:
		var changed := _copy_edit(replay, edit)
		assert_eq(BattleSetup.from_replay(db, changed).siege, null, str(edit))
	for edit: Dictionary in [
		{"battle_geometry": {"field": "expedition", "shape": 2}},
		{"water": []},
		{"gold": state.gold - 1}
	]:
		var changed := Replay.from_json(replay.to_json())
		(changed.setup["campaign"] as Dictionary).merge(edit, true)
		assert_eq(BattleSetup.from_replay(db, changed).siege, null, str(edit))
	for edit: Dictionary in [
		{"story_assault": false},
		{"story_assault": "true"},
		{"expedition_field_v1": false},
		{"raid": true},
		{"layout": "ford"},
		{"layout": []},
		{"water": []},
		{"terrain": "ford"},
		{"expedition_preparing": true}
	]:
		var changed := Replay.from_json(replay.to_json())
		changed.setup.merge(edit, true)
		var rejected := BattleSetup.from_replay(db, changed)
		assert_eq(rejected.siege, null, str(edit))
		assert_true(rejected.has_meta(ScriptedBattle.INVALID), str(edit))
	var wrong_awareness := Replay.from_json(replay.to_json())
	wrong_awareness.setup["awareness"] = 1
	assert_eq(BattleSetup.from_replay(db, wrong_awareness).siege, null)
	var author: Dictionary = db.story.nodes[IRON]
	author["battle_geometry"] = {"field": "expedition", "shape": 2}
	assert_eq(BattleSetup.from_replay(db, replay).siege, null)


func _stage(db: GameDB, state: CampaignState, world: SimWorld) -> void:
	var ids := PackedInt32Array(world.supplies.deployment.values())
	var at := StoryAssault.camp_area(world.siege.fortress).get_center()
	var stage := SquadPreset.assault_stage(world, ids, 1, at)
	var gold := state.gold
	assert_false(ExpeditionEngineStage.prepare(state, db, stage).is_empty(), "legal morning draft")
	assert_eq(state.gold, gold)


func _copy_edit(replay: Replay, edit: Dictionary) -> Replay:
	var copy := Replay.from_json(replay.to_json())
	var config: Dictionary = copy.setup["campaign"]
	(config[Spec.KEY] as Dictionary).merge(edit, true)
	return copy


func test_signed_continue_replays_actual_orders_and_settles_one_frozen_proposal() -> void:
	if not NativeBridge.available() or not NativeBridge.enabled:
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	db.story = _catalog(db)
	var state := _prepare(db)
	if state == null:
		return
	_stage(db, state, BattleSetup.from_replay(db, CampaignBattle.scenario(state, db)))
	var retry := CampaignCodec.encode(state)
	state = CampaignCodec.decode(retry, db, false, true)
	assert_true(state != null and state.verified)
	if state == null:
		return
	assert_true(CampaignBattle.begin(state, false))
	var replay := CampaignBattle.scenario(state, db)
	# This is the existing real menu option applied after scenario construction.
	replay.setup["awareness"] = false
	var world := BattleSetup.from_replay(db, replay)
	assert_true(world.siege != null and not world.talk.awareness_effects)
	var runner := SimRunner.new(world, false)
	if not runner.begin_assault(state, GEN + 10):
		fail(SiegeRefusal.text())
		return
	var squad := world.allied_squads(1)[0]
	var cmd := AttackMoveCommand.create(1, PackedInt32Array([squad.id]), world.siege.keep.point)
	assert_true(runner.queue_command(cmd), runner.refusal)
	if not runner.refusal.is_empty():
		return
	replay.record(cmd)
	runner.start(100)
	runner.collect()
	assert_eq(world.tick, 100)
	assert_eq(world.cpp_ticks, 100)
	assert_false(world.cpp_failed)
	var reopened := _signed_continue(db, runner, replay, state, retry)
	if reopened.is_empty():
		return
	var copy: SimRunner = reopened[0]
	var restored: CampaignState = reopened[1]
	_finish(copy)
	_finish(runner)
	assert_eq(Proof.claim(copy.world), Proof.claim(world))
	assert_eq(copy.world.get_winner(), world.get_winner())
	assert_true(world.get_winner() in [0, 1])
	var original := CampaignCodec.encode(restored)
	var authored: Dictionary = db.story.nodes[IRON]
	var old: Variant = authored["battle_geometry"]
	authored["battle_geometry"] = {"field": "expedition", "shape": 2}
	assert_false(copy.live.settle(restored, copy.world), "changed author may not silently settle")
	assert_eq(CampaignCodec.encode(restored), original)
	authored["battle_geometry"] = old
	assert_true(copy.live.settle(restored, copy.world), SiegeRefusal.text())
	assert_true(runner.live.settle(state, world), SiegeRefusal.text())
	assert_eq(CampaignCodec.encode(restored), CampaignCodec.encode(state))
	assert_empty(restored.audit())
	assert_true(restored.verified)
	var settled := CampaignCodec.encode(restored)
	assert_false(copy.live.settle(restored, copy.world), "exactly once")
	assert_eq(CampaignCodec.encode(restored), settled)
	print(
		"Realized expedition: ",
		world.tick,
		" C++ ticks; winner=",
		world.get_winner(),
		"; actual signed Continue, terminal checksum and once-only settlement"
	)


func _signed_continue(
	db: GameDB, runner: SimRunner, replay: Replay, state: CampaignState, retry: String
) -> Array:
	var world := runner.world
	assert_eq(BattleSave.write(world, replay, 0, CampaignCodec.encode(state), retry, SAVE), OK)
	# An edited inner replay must not be accepted as a signed battle merely because
	# its unkeyed descriptor can be recomputed. The enclosing seal binds the payload.
	var content := FileAccess.get_file_as_string(SAVE)
	var outer: Dictionary = DataConvert.parse_json(content)
	var payload: Dictionary = DataConvert.parse_json(str(outer["payload"]))
	var setup: Dictionary = (payload["replay"] as Dictionary)["setup"]
	var config: Dictionary = setup["campaign"]
	(config[Spec.KEY] as Dictionary)["version"] = 2
	outer["payload"] = JSON.stringify(payload)
	var file := FileAccess.open(SAVE, FileAccess.WRITE)
	file.store_string(JSON.stringify(outer))
	file.close()
	assert_eq(BattleSave.read(SAVE), null, "the signed envelope detects the altered proposal")
	file = FileAccess.open(SAVE, FileAccess.WRITE)
	file.store_string(content)
	file.close()
	var saved := BattleSave.read(SAVE)
	assert_true(saved != null and saved.latest)
	if saved == null:
		return []
	var restored := CampaignCodec.decode(saved.campaign, db, true, true)
	assert_true(restored != null and restored.verified)
	if restored == null:
		return []
	var copy := SimRunner.new(BattleSetup.from_replay(db, saved.replay), false)
	if not copy.begin_assault(restored, GEN + 11):
		fail(SiegeRefusal.text())
		return []
	var orders := BattleWitness.taken_orders(saved.replay)
	assert_eq(orders.size(), 1)
	assert_true(copy.live.restore(copy.world, saved.tick, orders, saved.checksum))
	assert_eq(Proof.claim(copy.world), Proof.claim(world))
	assert_false(copy.world.talk.awareness_effects)
	return [copy, restored]


func _finish(runner: SimRunner) -> void:
	var w := runner.world
	while w.tick < w.siege.assault_end + 2400 and w.get_winner() == SimWorld.NO_WINNER:
		runner.start(100)
		runner.collect()
		if runner.last_tick_count <= 0 or w.cpp_failed:
			break
	assert_false(w.cpp_failed)
	assert_eq(w.cpp_ticks, w.tick)
	assert_eq(runner.live.dropped, 0)
	assert_empty(w.validate())
	assert_eq(runner.live.stopped, "")


func test_authored_expedition_wins_after_verified_multiday_settlement() -> void:
	if not NativeBridge.available() or not NativeBridge.enabled:
		return
	# 0.41.0 takes the chapel on the first day; the numbers of 0.40.0 need the inherited front.
	var db := Lean.old_numbers(GameDB.load_default(SimWorld.TICK_RATE))
	db.story = _catalog(db)
	var player := Play.new(db)
	player.assist = false
	player.test_daily_gold = false
	player.test_retry_gold = false
	var profile := player._story_with_works(IRON)
	var state := profile.prepare(db, IRON)
	assert_true(state != null and state.verified)
	if state == null:
		return
	var report := Play.Scene.new()
	# The ordinary paid assault bot uses real commands, no supplied gold or rules overrides.
	# _battle checks every tick stayed native, replays the accepted journal and settles.
	while state.phase == CampaignState.Phase.MORNING and report.battles < state.duration:
		state = CampaignCodec.decode(CampaignCodec.encode(state), db, false, true)
		assert_true(state != null and state.verified)
		if state == null:
			return
		profile.battle = state
		var failure := player._battle(state, false, report)
		assert_eq(failure, "")
		assert_empty(state.audit())
		assert_true(state.verified)
		if not failure.is_empty():
			return
		print(
			"Authored expedition day result: next day=",
			state.day,
			" phase=",
			state.phase,
			" completed native battles=",
			report.battles
		)
	assert_eq(state.phase, CampaignState.Phase.VICTORY)
	assert_true(report.battles >= 2, "the inherited front is exercised")
	assert_true(profile.record_victory(db))
	assert_false(profile.record_victory(db))
	var restored := StoryCodec.decode(StoryCodec.encode(profile), db)
	assert_true(restored != null and restored.verified, "signed story victory reopens")
	if restored != null:
		assert_eq(restored.battle.phase, CampaignState.Phase.VICTORY)
		assert_empty(restored.battle.audit())


func after_each() -> void:
	BattleSave.remove(SAVE)


func test_legacy_ranged_proposal_retains_its_signed_identity() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	db.story = _catalog(db)
	var old := db.for_legacy_ranged()
	var state := _prepare(old)
	if state == null or not CampaignBattle.begin(state, false):
		fail("legacy authored campaign must begin")
		return
	var recording := CampaignBattle.scenario(state, old)
	assert_false(recording.setup.has(BattleSetup.RANGED_BALANCE))
	var world := BattleSetup.from_replay(db, Replay.from_json(recording.to_json()))
	assert_true(world.siege != null)
	if world.siege == null:
		return
	# Restore uses the archived catalogue and must reconstruct the same proposal identity.
	var proposal := CampaignBattle.scenario(state, world.db)
	assert_eq(proposal.setup, recording.setup)
	assert_true(Spec.same_source(world, BattleSetup.from_replay(world.db, proposal)))
	if NativeBridge.available() and NativeBridge.enabled:
		var runner := SimRunner.new(world, false)
		assert_true(runner.begin_assault(state, GEN + 19), SiegeRefusal.text())
		if runner.live != null:
			runner.start(20)
			runner.collect()
			assert_eq(world.cpp_ticks, 20)


func test_split_defence_catalog_keeps_legacy_expedition_author_digest() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	assert_true(db.is_valid(), str(db.load_errors))
	var opening: Dictionary = DataConvert.parse_json(
		FileAccess.get_file_as_string(StoryCatalog.PROLOGUE_PATH)
	)
	var authored := FileAccess.get_file_as_string(StoryCatalog.PATH)
	assert_true(opening.has("strategic_sieges"))
	opening.erase("strategic_sieges")
	var old := StoryCatalog.parse(authored, db, JSON.stringify(opening))
	assert_empty(old.errors)
	# Exact original descriptor input, not a reconstructed new scope.
	var original := (
		Spec
		. _digest(
			{
				"nodes": old.nodes,
				"order": old.order,
				"stages": old.stages,
				"start": old.start,
				"finale": old.finale,
				"prologue": old.prologue,
				"research": old.research,
				"relics": old.relics,
				"specialties": old.specialties,
				"opponents": Array(old.act_opponents),
			}
		)
	)
	assert_eq(Spec._author(old), original)
	assert_eq(Spec._author(db.story), original)
	# A changed ordinary mission must still invalidate the fingerprint.
	var ordinary := db.story.nodes[IRON].duplicate(true)
	db.story.nodes[IRON]["budget"] = DataConvert.to_int(ordinary["budget"]) + 1
	assert_true(Spec._author(db.story) != original)
	db.story.nodes[IRON] = ordinary
	# Forged scopes cannot exclude an ordinary mission or change either alternate
	# defence into an assault. They must fail closed, not stamp a usable descriptor.
	db.story.strategic_sieges[1] = IRON
	assert_eq(Spec._author(db.story), "")
	db.story.strategic_sieges[1] = StoryCatalog.SECOND_WOYENS
	db.story.order.append(StoryCatalog.SECOND_WOYENS)
	assert_eq(Spec._author(db.story), "")
	db.story.order.pop_back()
	db.story.nodes[StoryCatalog.SECOND_WOYENS][StoryCatalog.BATTLE_ROLE] = "assault"
	assert_eq(Spec._author(db.story), "")
