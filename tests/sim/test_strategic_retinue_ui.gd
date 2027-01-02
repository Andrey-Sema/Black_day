extends TestCase
## Real menu map, preparation controls and native bridge, then funded base training.

const SCENE := "res://scenes/sandbox/battle_sandbox.tscn"
const RUN := "p8_retinue_ui"
var _scene: BattleSession


func after_each() -> void:
	if is_instance_valid(_scene):
		_scene.runner.join()
		_scene.queue_free()
		_scene = null
	await frames(3)


func _choice(panel: StrategicRetinuePanel, id: int, role: int) -> void:
	var control := panel._choices[id]
	control.select(role)
	control.item_selected.emit(role)


func _boot() -> void:
	_scene = (load(SCENE) as PackedScene).instantiate() as BattleSession
	_scene._hud.menu.allow_quit = false
	tree.root.add_child(_scene)
	await _play(4)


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


func _chapter(doomed: bool = false, empty: bool = false) -> StrategicChapter:
	var data: Dictionary = DataConvert.parse_json(
		FileAccess.get_file_as_string(StrategicChapter.PATH)
	)
	data["retinue"] = {"deployed": 5, "reserve": 3, "equipment_account": "retinue_test_stock"}
	data["armies"][0]["party"] = [
		"militia",
		"militia",
		"spearman",
		"archer",
		"archer",
		"swordsman",
		"spearman",
		"archer",
		"archer",
		"militia"
	]
	if empty:
		data["armies"][0]["party"] = []
	data["stocks"]["player_gold"]["gold"] = 0 if empty else 1000
	data["stocks"]["retinue_test_stock"] = {"equipment": 1}
	var goal_site := false
	for site: Dictionary in data["holdings"]["sites"]:
		if site["node"] == "reinhard_lands":
			site["stock"] = "retinue_test_stock"
			goal_site = true
	if not goal_site:
		(data["holdings"]["sites"] as Array).append(
			{
				"id": "retinue_test_base",
				"node": "reinhard_lands",
				"title": "player",
				"controller": "player",
				"stock": "retinue_test_stock",
				"yields": []
			}
		)
	for mission: String in data["permits"]:
		data["permits"][mission]["amounts"] = {"gold": 100, "powder": 10}
	for row: Dictionary in data["entries"]:
		row["calendar"] = [
			{
				"day": 1,
				"clock": 60,
				"vanguard": 0,
				"crowd": 100,
				"marches": [{"at": 55, "from": "east", "kind": "militia", "men": 4}]
			}
		]
	if doomed:
		data["entries"][0]["calendar"][0]["clock"] = 600
		data["entries"][0]["calendar"][0]["marches"] = [
			{"at": 5, "from": "east", "kind": "halberdier", "men": 200}
		]
	return StrategicChapter.parse(JSON.stringify(data), _scene.db)


func _dismiss_dialogue(screen: StrategicMapScreen) -> void:
	var talk := screen.dialogue_host().get_node("StrategicTalk") as StrategicTalk
	var choices := talk.get("_options") as VBoxContainer
	for i in 12:
		if not talk.visible:
			break
		(choices.get_child(0) as Button).pressed.emit()
		await _play(2)
	assert_false(talk.visible)


func _march(screen: StrategicMapScreen) -> void:
	await _dismiss_dialogue(screen)
	if not StrategicMapPreview.moving(screen.campaign):
		screen.board.place_button("reinhard_lands").pressed.emit()
		await _play(2)
		assert_false(screen._confirm.disabled)
		screen._confirm.pressed.emit()
	for i in 12:
		await _dismiss_dialogue(screen)
		if screen.campaign.snapshot.pending_request() != null or screen.campaign.at_goal():
			break
		await _skip_week(screen)


func _open_battle(
	screen: StrategicMapScreen, selected: PackedInt32Array, reserve: PackedInt32Array
) -> void:
	screen._fight.pressed.emit()
	await _play(2)
	var panel := screen._retinue.preparation
	assert_true(panel.visible)
	if (
		selected.size() > 1
		and (
			str((_row(screen.campaign, selected[0])["options"] as Dictionary).get("name", ""))
			. is_empty()
		)
	):
		var editor := panel._names[selected[0]]
		editor.edit.pressed.emit()
		editor.field.text = "QA retinue"
		editor.save.pressed.emit()
		await _play(2)
		assert_eq(
			(_row(screen.campaign, selected[0])["options"] as Dictionary).get("name"), "QA retinue"
		)
	for id: int in panel._choices:
		_choice(
			panel,
			id,
			(
				StrategicRetinuePanel.DEPLOY
				if id in selected
				else (
					StrategicRetinuePanel.RESERVE
					if id in reserve
					else StrategicRetinuePanel.UNASSIGNED
				)
			)
		)
	panel._gold.value = 83
	panel._source.select(1)
	panel._source.item_selected.emit(1)
	panel._powder.value = 5
	assert_false(panel._confirm.disabled)
	panel._confirm.pressed.emit()
	await _play(4)
	assert_true(_scene._road_view, screen.campaign.problem)
	if _scene._road_view:
		_scene.ticker.paused = true
		_scene.runner.join()


func _finish_native(campaign: StrategicCampaign) -> void:
	if campaign.battle == null:
		fail("no admitted native battle")
		return
	# Command and owner are actual ordinary combat scene, but native steps are
	# accelerated with the bridge to avoid waiting two real minutes in headless.
	_scene.ticker.paused = true
	_scene.runner.join()
	_scene.runner.drop_backlog()
	for i in 40:
		if campaign.battle.world().get_winner() != SimWorld.NO_WINNER:
			break
		campaign.battle.step(100)
	await _play(4)
	assert_true(_scene._strategic_outcome.visible, campaign.problem)
	assert_false(campaign.has_pending_defeat())
	assert_true(campaign.battle == null)
	assert_true(_scene._strategic_outcome._detail.text.contains("QA retinue"))
	_scene._strategic_outcome._confirm.pressed.emit()
	await _play(4)


func _row(campaign: StrategicCampaign, id: int) -> Dictionary:
	var roster: StrategicArmyRoster = campaign.snapshot.estate.rosters[campaign.chapter.army]
	for row: Dictionary in roster.squads():
		if row["id"] == id:
			return row
	return {}


func test_two_actual_native_battles_with_chosen_retinue_then_base_training() -> void:
	await _boot()
	var chapter := _chapter()
	assert_empty(chapter.errors)
	var campaign := StrategicCampaign.begin(chapter, RUN, "two_battles")
	assert_true(campaign != null)
	if campaign == null:
		return
	var rows := (campaign.snapshot.estate.rosters[chapter.army] as StrategicArmyRoster).squads()
	assert_eq(rows.size(), 10)
	var deployed := PackedInt32Array()
	var reserve := PackedInt32Array()
	for i in 5:
		deployed.append(DataConvert.to_int(rows[i]["id"]))
	for i in range(5, 8):
		reserve.append(DataConvert.to_int(rows[i]["id"]))
	var militia := deployed[0]
	var second_militia := deployed[1]
	var left := DataConvert.to_int(rows[9]["id"])
	var initial_left := _row(campaign, left)
	var initial_xp := DataConvert.to_int(_row(campaign, militia)["xp"])
	_scene._hud.menu.show_strategic(campaign)
	await _play(3)
	var screen := _scene._hud.menu.strategic_screen
	for i in 2:
		await _march(screen)
		assert_true(campaign.snapshot.pending_request() != null)
		var before := campaign.gold()
		await _open_battle(screen, deployed, reserve)
		if not _scene._road_view:
			return
		assert_eq(campaign.gold(), before - 83, "the chosen gold only")
		assert_eq(_scene.runner, campaign.battle.presentation_runner())
		assert_eq(_scene._campaign.state.roster.size(), 5)
		var offer := campaign.retinue_offer()
		var plan: Dictionary = offer["pending_plan"]
		assert_eq(PackedInt32Array(plan["deployed"] as Array), deployed)
		assert_eq(PackedInt32Array(plan["reserve"] as Array), reserve)
		assert_eq(plan["gold"], 83)
		assert_eq(plan["powder"], 5)
		assert_eq(plan["source"], "site")
		var squads := _scene.world.allied_squads(0)
		var order_count := _scene.replay.commands.size()
		_scene.selection.select_ids(PackedInt32Array([squads[0].id]))
		_scene._hud.action_requested.emit(&"stance_hold")
		await _play(3)
		assert_eq(_scene.replay.commands.size(), order_count + 1)
		await _finish_native(campaign)
		assert_eq(_row(campaign, left), initial_left, "unassigned company stays unchanged")
		screen = _scene._hud.menu.strategic_screen
		assert_false(campaign.snapshot.estate.rosters[chapter.army].squads().is_empty())
	assert_true(DataConvert.to_int(_row(campaign, militia)["xp"]) > initial_xp)
	await _march(screen)
	assert_true(campaign.at_goal())
	await _dismiss_dialogue(screen)
	var binding := screen._retinue
	assert_true(binding.base_button.visible, "goal's actual experimental base")
	binding.base_button.pressed.emit()
	await _play(2)
	assert_true(binding.base.visible)
	var original_size := screen.size
	screen.size = Vector2(740, 380)
	screen.layout_safe(Rect2(Vector2(24, 20), Vector2(692, 344)))
	await _play(3)
	var area := Rect2(screen.get_global_rect().position + Vector2(24, 20), Vector2(692, 344))
	assert_true(area.encloses(binding.base._back.get_global_rect()), "base back clears phone notch")
	screen.size = original_size
	screen.layout_safe(Rect2(Vector2.ZERO, original_size))
	await _play(2)
	var training := binding.base._train_buttons.get(militia) as Button
	assert_true(training != null and not training.disabled)
	if training == null or training.disabled:
		return
	var quote := campaign.training_quote(militia)
	assert_true(DataConvert.to_bool(quote.get("ok")), str(quote))
	var before_training := _row(campaign, militia)
	var before_gold := campaign.gold()
	assert_eq(campaign.base_offer()["equipment_available"], 1)
	training.pressed.emit()
	await _play(3)
	assert_false(binding.base.visible, "training rejected: %s / %s" % [campaign.problem, quote])
	var active := campaign.base_offer().get("active", {}) as Dictionary
	assert_false(active.is_empty(), "training transaction did not create an active job")
	if active.is_empty():
		return
	assert_eq(campaign.gold(), before_gold - DataConvert.to_int(quote["gold"]))
	assert_eq(campaign.base_offer()["equipment_available"], 0)
	assert_eq(active["due"], quote["due"])
	assert_eq(active["squad"], militia)
	for i in 3:
		if str(_row(campaign, militia)["kind"]) == "swordsman":
			break
		await _skip_week(screen)
	var promoted := _row(campaign, militia)
	assert_eq(promoted["kind"], "swordsman")
	assert_eq(promoted["id"], militia)
	assert_eq(promoted["xp"], before_training["xp"])
	assert_eq((promoted["options"] as Dictionary).get("name"), "QA retinue")
	var remaining: Array[int] = []
	var healed := 0
	for day: int in before_training["wounded"]:
		if day <= campaign.snapshot.turn.day():
			healed += 1
		else:
			remaining.append(day)
	assert_eq(promoted["wounded"], remaining)
	assert_eq(promoted["fit"], DataConvert.to_int(before_training["fit"]) + healed)
	assert_eq(campaign.base_offer()["equipment_available"], 0)
	var second_quote := campaign.training_quote(second_militia)
	assert_false(DataConvert.to_bool(second_quote.get("ok")))
	assert_eq(second_quote.get("problem"), "base_equipment")
	var final_balance := campaign.gold()
	binding.base_button.pressed.emit()
	await _play(2)
	var second_button := binding.base._train_buttons.get(second_militia) as Button
	assert_true(second_button != null and second_button.disabled)
	assert_eq(campaign.gold(), final_balance)
	assert_true(screen._army.text.contains("QA retinue"))
	assert_true(DataConvert.to_int(_row(campaign, militia)["xp"]) > initial_xp)
	assert_eq(_row(campaign, left), initial_left)


func test_chosen_retinue_defeat_quote_preserves_reserve_through_retry_and_retreat() -> void:
	await _boot()
	var chapter := _chapter(true)
	assert_empty(chapter.errors)
	var campaign := StrategicCampaign.begin(chapter, RUN, "retreat")
	assert_true(campaign != null)
	if campaign == null:
		return
	var roster := (campaign.snapshot.estate.rosters[chapter.army] as StrategicArmyRoster).squads()
	var selected := DataConvert.to_int(roster[0]["id"])
	var untouched := DataConvert.to_int(roster[1]["id"])
	var kept := _row(campaign, untouched)
	var risk := DataConvert.to_int(roster[0]["fit"])
	var reserve := PackedInt32Array([untouched])
	var balance := campaign.gold()
	_scene._hud.menu.show_strategic(campaign)
	await _play(3)
	var screen := _scene._hud.menu.strategic_screen
	await _march(screen)
	await _open_battle(screen, PackedInt32Array([selected]), reserve)
	if not _scene._road_view:
		return
	assert_eq(campaign.gold(), balance - 83)
	var outcome := _scene._strategic_outcome
	for attempt in 2:
		_scene.runner.join()
		_scene.runner.drop_backlog()
		for i in 140:
			if campaign.battle.world().get_winner() != SimWorld.NO_WINNER:
				break
			campaign.battle.step(100)
		await _play(4)
		assert_true(campaign.has_pending_defeat(), campaign.problem)
		if not campaign.has_pending_defeat():
			return
		var quote := campaign.defeat_quote()
		assert_eq(quote["people_open"], risk)
		assert_eq(quote["gold_open"], 83)
		assert_eq(quote["powder_open"], 5)
		assert_eq(quote["gold_lost"], maxi(42, DataConvert.to_int(quote["gold_native_lost"])))
		assert_eq(quote["powder_lost"], maxi(3, DataConvert.to_int(quote["powder_native_lost"])))
		assert_eq(_row(campaign, untouched), kept)
		assert_true(outcome.visible)
		if attempt == 0:
			outcome._retry.pressed.emit()
			await _play(3)
			assert_true(_scene._road_view and campaign.battle != null, campaign.problem)
			if campaign.battle == null:
				return
			_scene.ticker.paused = true
			_scene.runner.join()
			assert_eq(campaign.gold(), balance - 83)
			assert_false(campaign.can_withdraw())
		else:
			outcome._retreat.pressed.emit()
			await _play(4)
			assert_false(campaign.has_pending_defeat())
			assert_false(_scene._road_view)
			assert_eq(_row(campaign, untouched), kept)


func test_empty_column_waits_for_real_income_and_recruits_at_friendly_post() -> void:
	await _boot()
	var chapter := _chapter(false, true)
	assert_empty(chapter.errors)
	var campaign := StrategicCampaign.begin(chapter, RUN, "empty")
	assert_true(campaign != null)
	if campaign == null:
		return
	_scene._hud.menu.show_strategic(campaign)
	await _play(3)
	var screen := _scene._hud.menu.strategic_screen
	await _dismiss_dialogue(screen)
	assert_eq(campaign.gold(), 0)
	screen.board.place_button("river_post").pressed.emit()
	await _play(2)
	var before := campaign.snapshot.write()
	assert_true(screen._confirm.disabled, "show the authoritative refusal before a march attempt")
	assert_true(screen._route.text.contains(tr("No fit squads.")))
	screen._confirm.pressed.emit()
	await _play(2)
	assert_false(StrategicMapPreview.moving(campaign))
	assert_eq(campaign.snapshot.write(), before)
	assert_false(screen._week.disabled)
	await _skip_week(screen)
	await _dismiss_dialogue(screen)
	assert_true(campaign.gold() > 0)
	screen.board.place_button("river_post").pressed.emit()
	await _play(2)
	screen._confirm.pressed.emit()
	for i in 4:
		await _dismiss_dialogue(screen)
		if campaign.snapshot.pending_request() != null:
			break
		await _skip_week(screen)
	assert_true(campaign.snapshot.pending_request() != null)
	assert_true(screen._retinue.base_button.visible)
	screen._retinue.base_button.pressed.emit()
	await _play(2)
	var recruited := screen._retinue.base._recruit_button
	assert_true(recruited != null and not recruited.disabled, campaign.problem)
	if recruited == null or recruited.disabled:
		return
	var gold := campaign.gold()
	var price := DataConvert.to_int(campaign.recruit_quote()["gold"])
	recruited.pressed.emit()
	await _play(3)
	assert_eq(campaign.gold(), gold - price)
	assert_true(campaign.snapshot.pending_request() != null)
	screen._fight.pressed.emit()
	await _play(2)
	assert_true(screen._retinue.preparation.visible)
	assert_false(screen._retinue.preparation._confirm.disabled)
	assert_eq(screen._retinue.preparation._selected(StrategicRetinuePanel.DEPLOY).size(), 1)
