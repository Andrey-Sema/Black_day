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
	BattleSave.remove()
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


func play(count: int) -> void:
	for i in count:
		await tree.process_frame
		if is_instance_valid(sandbox):
			sandbox.call("_on_frame_pre_draw")


func test_a_story_campaign_battle_saves_and_continues() -> void:
	BattleSave.remove()
	sandbox = (load(SCENE) as PackedScene).instantiate()
	var hud: BattleHud = sandbox.get("_hud")
	hud.menu.allow_quit = false
	tree.root.add_child(sandbox)
	await play(3)
	hud.menu.visible = false
	var story: StoryFlow = sandbox.get("_story")
	var campaign: CampaignFlow = sandbox.get("_campaign")
	story.request("profile", "save_check")
	story.request("deploy", "raven_keep")
	await play(4)
	campaign.receive("hire", "archer")
	campaign.receive("advance", "")
	await play(40)
	assert_eq(campaign.state.phase, CampaignState.Phase.ASSAULT)
	var day := campaign.state.day
	hud.menu.open(GameMenu.Mode.PAUSE)
	hud.menu.choose(&"main")
	var world: SimWorld = sandbox.get("world")
	var saved_tick := world.tick
	var saved_sum := world.checksum()
	assert_true(BattleSave.exists(), "leaving for the main menu saves the battle")
	hud.menu.choose(&"story")
	await play(3)
	hud.menu.open(GameMenu.Mode.MAIN, true)
	hud.menu.choose(&"continue")
	world = sandbox.get("world")
	assert_eq(world.tick, saved_tick)
	assert_eq(world.checksum(), saved_sum)
	assert_eq(campaign.state.story_id, "raven_keep")
	assert_eq(campaign.state.day, day)
	assert_true(story.profile.battle == campaign.state, "the profile follows the restored battle")
	await play(10)
	assert_true(world.tick > saved_tick, "the day goes on")
	sandbox.queue_free()
	await frames(3)
