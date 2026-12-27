extends TestCase


class QuietSession:
	extends BattleSession
	var logged: String

	func _log_native_error(message: String) -> void:
		logged = message


var db: GameDB


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)


func _drill() -> CampaignState:
	return StoryProfile.new().prepare(db, "bruno_drill")


func test_a_replay_cannot_quietly_change_the_written_battle() -> void:
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(_drill(), db))
	var rows: Array = []
	rows.resize(ScriptedBattle.MAX_MARCHES + 1)
	rows.fill([5, "east", "ram", 1])
	var invalid: Array[Dictionary] = [
		{"marches": rows},
		{"marches": [[5, "east", "ram", 0]]},
		{"marches": [[5, "east", "ram", 1001]]},
		{"marches": [[5, "east", "general", 2]]},
		{"marches": [[-1, "east", "ram", 1]]},
		{"marches": [[3.25, "east", "ram", 1]]},
		{"marches": [[50001, "east", "ram", 1]]},
		{"marches": [[2, "east", "ram", 1], [1, "south", "ram", 1]]},
		{"marches": [], "goal": "routt"},
		{"marches": [], "goal": "rout", "exit_at": 1},
		{"marches": [], "crowd": 0},
		{"marches": [], "grace": 5001},
	]
	for payload: Dictionary in invalid:
		assert_true(
			ScriptedBattle.read(payload, world) == null,
			"malformed replay payload: %s" % [str(payload).left(120)]
		)


func test_marches_at_the_same_second_keep_the_authors_order() -> void:
	var replay := CampaignBattle.scenario(_drill(), db)
	var campaign: Dictionary = replay.setup["campaign"]
	var rows: Array = []
	var expected: Array[int] = []
	for i in range(1, 30):
		rows.append([10, "east", "ram", i])
		expected.append(i)
	campaign[ScriptedBattle.KEY] = {"marches": rows}
	var signed_copy := Replay.from_dict(replay.to_dict())
	assert_true(signed_copy != null, "replay round trip")
	if signed_copy == null:
		return
	var world := BattleSetup.from_replay(db, signed_copy)
	assert_true(world.siege.scripted != null, "columns were loaded")
	if world.siege.scripted == null:
		return
	var counts: Array[int] = []
	for row: Array in world.siege.scripted.marches:
		counts.append(DataConvert.to_int(row[3]))
	assert_eq(counts, expected)


func test_invalid_explicit_script_aborts_instead_of_fighting_an_ordinary_siege() -> void:
	var state := _drill()
	assert_true(CampaignBattle.begin(state, false))
	var replay := CampaignBattle.scenario(state, db)
	var campaign: Dictionary = replay.setup["campaign"]
	campaign[ScriptedBattle.KEY] = {"marches": [[1, "east", "missing_kind", 1]]}
	var world := BattleSetup.from_replay(db, replay)
	assert_eq(world.siege.phase, SiegeBattle.Phase.FINISHED)
	assert_true(not world.diagnostics.is_empty(), "setup must report the invalid column")
	assert_eq(world.get_winner(), SimWorld.NO_WINNER, "setup cannot determine an outcome")
	var before := CampaignCodec.encode(state)
	assert_false(CampaignBattle.settle(state, world), "a bad script is not a result")
	assert_eq(CampaignCodec.encode(state), before, "gold, roster and campaign phase are unchanged")


func test_an_author_cannot_write_an_impossible_column() -> void:
	var row := {"at": 5, "from": "east", "kind": "general", "men": 2}
	assert_false(ScriptedBattle.terms_valid({"marches": [row]}, db))
	row = {"at": 5, "from": "east", "kind": "ram", "men": 1001}
	assert_false(ScriptedBattle.terms_valid({"marches": [row]}, db))
	row = {"at": 5.5, "from": "east", "kind": "ram", "men": 1}
	assert_false(ScriptedBattle.terms_valid({"marches": [row]}, db))
	row["at"] = 5
	assert_true(ScriptedBattle.terms_valid({"marches": [row]}, db))


func test_the_shipped_script_and_missing_script_keep_their_meaning() -> void:
	var replay := CampaignBattle.scenario(_drill(), db)
	var campaign: Dictionary = replay.setup["campaign"]
	var world := BattleSetup.from_replay(db, replay)
	var script := world.siege.scripted
	assert_true(script != null)
	if script == null:
		return
	assert_eq(script.goal, ScriptedBattle.Goal.STAND)
	assert_eq(script.crowd, 300)
	assert_eq(script.marches.size(), 6)
	assert_eq(script.marches[1], [40 * SimWorld.TICK_RATE, 0, &"ladder", 1])
	campaign.erase(ScriptedBattle.KEY)
	world = BattleSetup.from_replay(db, replay)
	assert_eq(world.siege.phase, SiegeBattle.Phase.ASSAULT)
	assert_true(world.siege.scripted == null)


func test_the_scene_never_ticks_or_saves_an_invalid_script() -> void:
	var state := _drill()
	assert_true(CampaignBattle.begin(state, false))
	var replay := CampaignBattle.scenario(state, db)
	var setup: Dictionary = replay.setup["campaign"]
	setup[ScriptedBattle.KEY] = {"marches": [], "goal": "convoy"}
	var scene := _session(state, BattleSetup.from_replay(db, replay))
	scene.replay = replay
	var locale := TranslationServer.get_locale()
	TranslationServer.set_locale("ru")
	scene.runner = scene._make_runner()
	assert_true(scene.runner.live == null, "startup does not admit another battle")
	assert_eq(scene.logged, BattleSession.SCRIPT_LOAD_FAILED)
	assert_true(scene._native_error_label.visible)
	assert_eq(
		scene._native_error_label.text, "Сюжетный бой не удалось загрузить. Результат не записан."
	)
	TranslationServer.set_locale(locale)
	scene._schedule_ticks(1)
	scene._on_frame_pre_draw()
	scene.runner.collect()
	assert_eq(scene.world.tick, 0)
	assert_eq(scene.runner.backlog(), 0)
	var existed := BattleSave.exists()
	var previous := FileAccess.get_file_as_string(BattleSave.PATH) if existed else ""
	scene._save_battle()
	assert_eq(BattleSave.exists(), existed, "invalid scene must not create or remove a save")
	if existed:
		assert_eq(
			FileAccess.get_file_as_string(BattleSave.PATH), previous, "existing save unchanged"
		)
	scene.free()


func test_continue_does_not_replace_the_preparations_or_consume_an_invalid_save() -> void:
	const PROFILE := "invalid_script_contract"
	var profile := StoryProfile.new()
	profile.name = PROFILE
	var original := profile.prepare(db, "bruno_drill")
	var valid_world := BattleSetup.from_replay(db, CampaignBattle.scenario(original, db))
	var scene := _session(original, valid_world)
	scene._story.bind(db)
	scene._story.profile = profile
	var state := _drill()
	assert_true(CampaignBattle.begin(state, false))
	var replay := CampaignBattle.scenario(state, db)
	var setup: Dictionary = replay.setup["campaign"]
	setup[ScriptedBattle.KEY] = {"marches": [[5, "east", "ram", 1001]]}
	var invalid := BattleSetup.from_replay(db, replay)
	var path := BattleSave.story_path(PROFILE)
	assert_eq(
		BattleSave.write(invalid, replay, 0, CampaignCodec.encode(state), "", path, PROFILE), OK
	)
	var before := CampaignCodec.encode(original)
	var saved := FileAccess.get_file_as_string(path)
	var candidate := BattleSave.read(path)
	assert_true(candidate != null, "a readable save wrapper")
	if candidate != null:
		var decoded := CampaignCodec.decode(candidate.campaign, db, true)
		assert_true(scene._valid_save(candidate, decoded, true), "save routing is correct")
	assert_false(scene._load_battle(path, true))
	assert_true(scene.world == valid_world)
	assert_true(scene._campaign.state == original)
	assert_eq(CampaignCodec.encode(scene._campaign.state), before)
	assert_eq(FileAccess.get_file_as_string(path), saved, "the rejected save is not consumed")
	BattleSave.remove(path)
	scene.free()


func _session(state: CampaignState, world: SimWorld) -> QuietSession:
	var scene := QuietSession.new()
	scene.add_child(scene._hud)
	scene.add_child(scene._soldiers)
	scene.add_child(scene._feedback)
	scene.add_child(scene._hover)
	tree.root.add_child(scene)
	scene._hud.build(InputConfig.new())
	scene.db = db
	scene.world = world
	scene._campaign.state = state
	scene._story.open = false
	scene._hud.menu.hide()
	scene.ticker.paused = false
	return scene
