extends TestCase
## A battle saved in the middle loads to the same tick and the same world (checksum), and an
## edited save does not load.

const PATH: String = "user://test-battle-save.json"
const SCENE: String = "res://scenes/sandbox/battle_sandbox.tscn"

var sandbox: Node


func _battle(db: GameDB) -> Array:
	var replay := BattleSetup.commander_replay(21, 1, 0)
	var world := BattleSetup.from_replay(db, replay)
	var ids := PackedInt32Array()
	for squad in world.squads:
		if squad.team == 0:
			ids.append(squad.id)
			break
	var order := MoveCommand.create(30, ids, world.bounds.get_center())
	assert_true(world.queue_command(order))
	replay.record(order)
	for i in 240:
		world.step()
	return [world, replay]


func test_a_saved_battle_loads_to_the_same_world() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var battle := _battle(db)
	var world: SimWorld = battle[0]
	var replay: Replay = battle[1]
	assert_eq(BattleSave.write(world, replay, 1, "", "", PATH), OK)
	var save := BattleSave.read(PATH)
	assert_true(save != null)
	assert_eq(save.tick, 240)
	assert_eq(save.scenario, 1)
	var restored := BattleSetup.from_replay(db, save.replay)
	assert_true(save.fast_forward(restored), "same tick, same checksum")
	assert_eq(restored.checksum(), world.checksum())
	BattleSave.remove(PATH)
	assert_false(BattleSave.exists(PATH))


func test_an_edited_save_does_not_load() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var battle := _battle(db)
	BattleSave.write(battle[0] as SimWorld, battle[1] as Replay, 1, "", "", PATH)
	var text := FileAccess.get_file_as_string(PATH).replace("240", "241")
	var file := FileAccess.open(PATH, FileAccess.WRITE)
	file.store_string(text)
	file.close()
	assert_true(BattleSave.read(PATH) == null, "the seal catches the edit")
	BattleSave.remove(PATH)


func test_pause_save_then_continue_from_the_title_menu() -> void:
	const NAME := "single_save_check"
	BattleSave.remove()
	_forget_profile(NAME)
	var options := GameOptions.load_local()
	options.story_profile = NAME
	options.save_local()
	sandbox = (load(SCENE) as PackedScene).instantiate()
	var hud: BattleHud = sandbox.get("_hud")
	hud.menu.allow_quit = false
	tree.root.add_child(sandbox)
	await play(3)
	hud.menu.choose(&"commander")
	await play(40)
	hud.menu.open(GameMenu.Mode.PAUSE)
	hud.menu.choose(&"save")
	var saved_tick := (sandbox.get("world") as SimWorld).tick
	var saved_sum := (sandbox.get("world") as SimWorld).checksum()
	assert_true(BattleSave.exists(), "the pause menu saved the battle")
	hud.menu.choose(&"story")
	await play(3)
	sandbox.set("scenario", 3)  # something else is open meanwhile
	sandbox.call("_new_battle")
	await play(3)
	hud.menu.open(GameMenu.Mode.MAIN, true)
	hud.menu.choose(&"continue")
	var world: SimWorld = sandbox.get("world")
	assert_eq(sandbox.get("scenario"), 1)
	assert_eq(world.tick, saved_tick, "the saved battle is back")
	assert_eq(world.checksum(), saved_sum, "exactly as it was")
	assert_false(BattleSave.exists(), "the save is used up")
	await play(10)
	assert_true(world.tick > saved_tick, "and it goes on")
	sandbox.queue_free()
	await frames(3)
	_forget_profile(NAME)


func play(count: int) -> void:
	for i in count:
		await tree.process_frame
		if is_instance_valid(sandbox):
			sandbox.call("_on_frame_pre_draw")


func _boot() -> BattleHud:
	sandbox = (load(SCENE) as PackedScene).instantiate()
	var hud: BattleHud = sandbox.get("_hud")
	hud.menu.allow_quit = false
	tree.root.add_child(sandbox)
	return hud


func _close() -> void:
	sandbox.queue_free()
	await frames(3)


func _forget_profile(name: String) -> void:
	BattleSave.remove(BattleSave.story_path(name))
	var path := StoryFlow.DIRECTORY % name
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	SaveJournal.forget(path)
	var options := GameOptions.load_local()
	options.story_profile = "default"
	options.save_local()


func test_a_story_campaign_battle_saves_and_continues_after_restarting() -> void:
	const NAME := "save_check"
	_forget_profile(NAME)
	var hud := _boot()
	await play(3)
	var db: GameDB = sandbox.get("db")
	var story: StoryFlow = sandbox.get("_story")
	var campaign: CampaignFlow = sandbox.get("_campaign")
	hud.menu.choose(&"story")
	story.request("profile", NAME)
	story.request("deploy", db.story.start)
	await play(4)
	campaign.receive("hire", "archer")
	campaign.receive("advance", "")
	await play(20)
	assert_eq(campaign.state.phase, CampaignState.Phase.ASSAULT)
	var day := campaign.state.day
	hud.menu.open(GameMenu.Mode.PAUSE)
	hud.menu.choose(&"main")
	var world: SimWorld = sandbox.get("world")
	var saved_tick := world.tick
	var saved_sum := world.checksum()
	var path := BattleSave.story_path(NAME)
	assert_true(BattleSave.exists(path), "leaving for the main menu saves the active profile")
	var standalone := BattleSetup.endless_replay(813, 0, 0)
	var old := BattleSetup.from_replay(db, standalone)
	assert_eq(BattleSave.write(old, standalone, 4, "", ""), OK)
	await _close()

	hud = _boot()
	await play(3)
	story = sandbox.get("_story")
	campaign = sandbox.get("_campaign")
	assert_eq(story.profile.name, NAME, "the title remembers the selected story profile")
	hud.menu.choose(&"continue")
	world = sandbox.get("world")
	assert_eq(sandbox.get("scenario"), 0, "an old standalone battle is not the campaign")
	assert_eq(world.tick, saved_tick)
	assert_eq(world.checksum(), saved_sum)
	assert_eq(campaign.state.story_id, db.story.start)
	assert_eq(campaign.state.day, day)
	assert_true(story.profile.battle == campaign.state, "the profile follows the restored battle")
	assert_false(BattleSave.exists(path), "only the matched and verified save is consumed")
	assert_true(BattleSave.exists(), "the standalone save remains available")
	await play(10)
	assert_true(world.tick > saved_tick, "the day goes on")
	hud.story.requested.emit("open", "")
	await play(3)
	hud.story.requested.emit("menu", "")
	assert_true(hud.menu.visible, "the act map has a way back to the title")
	var buttons: Dictionary = hud.menu.get("_buttons")
	assert_eq(hud.menu.page, GameMenu.FIRST_PAGE)
	var standalone_button := buttons[&"continue_standalone"] as Button
	assert_true(standalone_button.is_visible_in_tree(), "both saves are reachable from the title")
	standalone_button.pressed.emit()
	assert_eq(sandbox.get("scenario"), 4, "an explicit option still resumes the standalone save")
	assert_true(BattleSave.exists(path), "opening another mode leaves the campaign save in place")
	await _close()
	BattleSave.remove()
	_forget_profile(NAME)


func test_map_resume_ignores_a_foreign_profile_and_a_divergent_replay() -> void:
	const NAME := "map_save_check"
	_forget_profile(NAME)
	var hud := _boot()
	await play(3)
	var story: StoryFlow = sandbox.get("_story")
	var campaign: CampaignFlow = sandbox.get("_campaign")
	var db: GameDB = sandbox.get("db")
	hud.menu.choose(&"story")
	story.request("profile", NAME)
	story.request("deploy", db.story.start)
	await play(4)
	var morning := CampaignCodec.encode(campaign.state)
	campaign.receive("advance", "")
	await play(12)
	# play() may finish by dispatching a native tick. Join it before snapshotting, like Save.
	var runner: SimRunner = sandbox.get("runner")
	runner.collect()
	var world: SimWorld = sandbox.get("world")
	var replay: Replay = sandbox.get("replay")
	var encoded := CampaignCodec.encode(campaign.state)
	var path := BattleSave.story_path(NAME)
	assert_eq(
		BattleSave.write(world, replay, 0, encoded, morning, path, "other"),
		OK,
		"the valid foreign-profile fixture was written"
	)
	await _close()

	hud = _boot()
	await play(3)
	hud.menu.choose(&"story")
	hud.story.requested.emit("deploy", db.story.start)
	await play(3)
	campaign = sandbox.get("_campaign")
	assert_eq(campaign.state.phase, CampaignState.Phase.MORNING, "foreign save is ignored")
	assert_true(BattleSave.exists(path), "a foreign save is not removed")
	var divergent := BattleSetup.from_replay(db, replay)
	divergent.step()  # the save's record is well signed, but describes a different replay
	var wrong := BattleSetup.commander_replay(321, 0, 0)
	wrong.setup = replay.setup.duplicate(true)  # keep correct campaign identifiers
	assert_eq(BattleSave.write(divergent, wrong, 0, encoded, morning, path, NAME), OK)
	await _close()

	hud = _boot()
	await play(3)
	hud.menu.choose(&"story")
	hud.story.requested.emit("deploy", db.story.start)
	await play(3)
	campaign = sandbox.get("_campaign")
	assert_eq(campaign.state.phase, CampaignState.Phase.MORNING, "bad replay falls back safely")
	assert_true(BattleSave.exists(path), "a broken replay is not removed either")
	await _close()
	_forget_profile(NAME)
