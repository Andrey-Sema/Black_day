extends TestCase
## Independent production scene admission slice for the actual P6 assault.
## A fixed test party starts at the approach; this is not a full route playthrough.

const SCENE := "res://scenes/sandbox/battle_sandbox.tscn"
const RUN := "p6_assault_ui"

var _scene: BattleSession


func after_each() -> void:
	if is_instance_valid(_scene):
		if _scene.runner != null:
			_scene.runner.join()
		_scene.queue_free()
		await frames(3)
	_scene = null


func _play(count: int) -> void:
	for i in count:
		await tree.process_frame
		if is_instance_valid(_scene) and DisplayServer.get_name() == "headless":
			_scene.call("_on_frame_pre_draw")


## A full week now commits at most one dawn per real frame. Wait for the
## actual stop (week boundary, battle, dialogue or refusal), not a fixed delay.
func _skip_week(screen: StrategicMapScreen) -> void:
	screen._week.pressed.emit()
	for i in 10:
		await _play(1)
		if not screen._skip.active:
			return
	fail("Week skip did not stop within ten process frames")


func _wait_until(done: Callable) -> bool:
	var deadline := Time.get_ticks_msec() + 30000
	while done.call() != true and Time.get_ticks_msec() < deadline:
		await _play(1)
	return done.call() == true


func _fixture() -> StrategicChapter:
	var data: Dictionary = DataConvert.parse_json(
		FileAccess.get_file_as_string(StrategicChapter.EXPANDED_PATH)
	)
	data["live_road"] = DataConvert.parse_json(
		FileAccess.get_file_as_string(StrategicChapter.LIVE_ROAD_PATH)
	)
	data["armies"][0]["node"] = "river_post"
	data["armies"][0]["party"] = ["swordsman", "swordsman", "spearman", "archer", "archer"]
	data["stocks"]["player_gold"]["gold"] = 1000
	data["permits"]["ridge_assault"]["amounts"] = {"gold": 100, "powder": 0}
	return StrategicChapter.parse(JSON.stringify(data), _scene.db)


func _dialogue(screen: StrategicMapScreen) -> void:
	var talk := screen.dialogue_host().get_node("StrategicTalk") as StrategicTalk
	var choices := talk.get("_options") as VBoxContainer
	for i in 20:
		if not talk.visible:
			break
		(choices.get_child(0) as Button).pressed.emit()
		await _play(2)
	assert_false(talk.visible)


func _road(screen: StrategicMapScreen) -> bool:
	await _dialogue(screen)
	var marker := screen.board.place_button("north_ridge")
	assert_true(marker != null)
	if marker == null:
		return false
	marker.pressed.emit()
	await _play(2)
	assert_false(screen._confirm.disabled, screen.campaign.problem)
	if screen._confirm.disabled:
		return false
	screen._confirm.pressed.emit()
	for i in 8:
		await _dialogue(screen)
		if screen.campaign.snapshot.pending_request() != null:
			return true
		if screen._week.disabled:
			break
		await _skip_week(screen)
	return false


func _prepare(screen: StrategicMapScreen) -> bool:
	await _dialogue(screen)
	screen._fight.pressed.emit()
	await _play(2)
	var panel := screen._retinue.preparation
	assert_true(panel.visible)
	if not panel.visible:
		return false
	assert_eq(panel._selected(StrategicRetinuePanel.DEPLOY).size(), 5)
	assert_eq(panel._powder.max_value, 0.0)
	panel._gold.value = 100
	panel._source.select(0)
	panel._source.item_selected.emit(0)
	assert_false(panel._confirm.disabled)
	if panel._confirm.disabled:
		return false
	panel._confirm.pressed.emit()
	return await _wait_until(func() -> bool: return _scene._road_view)


func test_expanded_assault_is_a_real_native_attacking_scene_and_accepts_an_order() -> void:
	_scene = (load(SCENE) as PackedScene).instantiate() as BattleSession
	_scene._hud.menu.allow_quit = false
	tree.root.add_child(_scene)
	await _play(4)
	var chapter := _fixture()
	assert_empty(chapter.errors)
	var campaign := StrategicCampaign.begin(chapter, RUN, "ridge")
	assert_true(campaign != null)
	if campaign == null:
		return
	_scene._hud.menu.show_strategic(campaign)
	await _play(3)
	var screen := _scene._hud.menu.strategic_screen
	var arrived := await _road(screen)
	assert_true(arrived, campaign.problem)
	if not arrived:
		return
	assert_eq(campaign.snapshot.pending_request().mission_id, "ridge_assault")
	var opened := await _prepare(screen)
	assert_true(opened, campaign.problem)
	if not opened:
		return
	_scene.ticker.paused = true
	_scene.runner.join()
	_scene.runner.drop_backlog()
	await _play(2)
	assert_true(_scene._campaign.state.story_assault)
	assert_true(_scene.world.attacker_controlled)
	assert_true(_scene.world.assault_player != null)
	assert_eq(_scene._campaign.state.story_id, "ridge_assault")
	assert_eq(_scene.selection._team, 1)
	assert_eq(_scene.runner, campaign.battle.presentation_runner())
	assert_true(_scene.runner.live != null and _scene.runner.live.stopped.is_empty())
	assert_true(_scene._hud.status.text.contains(UiText.t("expedition")))
	assert_true(_scene._hud.bar.has_tab(&"army"))
	assert_false(_scene._hud.bar.has_tab(&"keep"))
	assert_false(_scene._hud.bar.has_tab(&"walls"))
	assert_eq(campaign.gold(), 900)
	var squads := _scene.world.allied_squads(1)
	assert_true(not squads.is_empty())
	if squads.is_empty():
		return
	_scene.selection.select_ids(PackedInt32Array([squads[0].id]))
	var before := _scene.replay.commands.size()
	_scene._hud.action_requested.emit(&"stance_hold")
	var ordered := await _wait_until(func() -> bool: return _scene.replay.commands.size() > before)
	assert_true(ordered)
	assert_eq(_scene.replay.commands.size(), before + 1)
	var tick := _scene.world.tick
	_scene.runner.schedule(8)
	_scene.call("_on_frame_pre_draw")
	_scene.runner.join()
	await _play(2)
	assert_true(_scene.world.tick > tick)
	assert_eq(_scene.runner.live.stopped, "")
	assert_false(_scene._strategic_modal_open())
