# gdlint: disable=max-returns
extends TestCase
## Explicit production menu/profile handoff, and an independent real P6 battle
## with a small fixed test retinue. No authored balance numbers are assumed.

const SCENE := "res://scenes/sandbox/battle_sandbox.tscn"
const SLOT := StrategicBattleFlow.SLOT
const RUN := StrategicBattleFlow.RUN_EXPANDED
const OLD_RUN := StrategicBattleFlow.RUN
const FIXTURE_RUN := "p6_battle_ui"

var _scene: BattleSession


func after_each() -> void:
	await _dispose()


func _dispose() -> void:
	if is_instance_valid(_scene):
		if _scene.runner != null:
			_scene.runner.join()
		_scene.queue_free()
		await frames(3)
	_scene = null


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


func _wait_until(done: Callable) -> bool:
	var deadline := Time.get_ticks_msec() + 30000
	while done.call() != true and Time.get_ticks_msec() < deadline:
		await _play(1)
	return done.call() == true


func _file_state(path: String) -> Dictionary:
	return {
		"exists": FileAccess.file_exists(path),
		"bytes":
		FileAccess.get_file_as_bytes(path) if FileAccess.file_exists(path) else PackedByteArray()
	}


func _map() -> StrategicMapScreen:
	return _scene._hud.menu.strategic_screen


## P3's shortened, fixed native fixture: real evacuated squads and cargo, not a
## synthetic manifest or a pretend full-length prologue run.
func _native_evacuation() -> Dictionary:
	var fixture := preload("res://tests/sim/test_native_evacuation_settlement.gd").new()
	var db := fixture.Lean.old_numbers(GameDB.load_default(SimWorld.TICK_RATE))
	var state := fixture._morning(db)
	if state != null:
		state = fixture._load_cargo(db, state)
	if state == null:
		failures.append_array(fixture.failures)
		return {}
	var retry := CampaignCodec.encode(state)
	assert_true(CampaignBattle.begin(state, false))
	var replay := CampaignBattle.scenario(state, db)
	var runner: SimRunner = fixture._begin(db, state, replay, 20451)
	if runner == null:
		failures.append_array(fixture.failures)
		return {}
	var world := runner.world
	var guard := DataConvert.to_int(world.supplies.deployment[fixture.ARCHER])
	fixture._run(runner, 60)
	var carriers := world.siege.scripted.resident_company_ids
	assert_eq(carriers.size(), 2)
	for i in 125:
		if (
			carriers.size() == 2
			and world.get_squad(carriers[0]) == null
			and world.get_squad(carriers[1]) == null
			and world.siege.scripted.away >= world.siege.scripted.needed()
		):
			break
		fixture._retreat_except(runner, replay, PackedInt32Array([guard]))
		fixture._run(runner, 40)
	fixture._open_east(runner)
	fixture._run(runner, 4800)
	assert_true(runner.live.settle(state, world))
	failures.append_array(fixture.failures)
	var raw := state.get_meta(StoryOperationPrologue.META, {}) as Dictionary
	var manifest := StoryOperationEvacuated.read(raw.get("evacuation"))
	assert_true(manifest != null)
	return {"db": db, "state": state, "retry": retry, "manifest": manifest}


func _adopt_native_receipt(evidence: Dictionary, run: String) -> bool:
	var manifest := evidence.get("manifest") as StoryOperationEvacuated
	if manifest == null:
		return false
	# Install only the fixture's own database for its genuine signed final day.
	# Production BattleSession opens the map using its regular base database.
	_scene._story.disable_strategic_prologue()
	var fixture_db := evidence["db"] as GameDB
	_scene._story.bind(fixture_db)
	var enabled := _scene._story.enable_strategic_prologue(run)
	assert_true(enabled, "native fixture prologue opens")
	if not enabled:
		return false
	while _scene._story.profile.decline(
		fixture_db.story, _scene._story.profile.prologue_scene(fixture_db.story)
	):
		pass
	var state := evidence["state"] as CampaignState
	_scene._story.profile.battle = state
	_scene._story.adopt(_scene._campaign, state, str(evidence["retry"]))
	assert_true(state.advance())
	_scene._story.sync(state, true)
	assert_eq(_scene._story.strategic_ending(), "evacuated")
	return await _wait_until(
		func() -> bool: return _scene._strategic.road != null and _map() != null and _map().visible
	)


## A prior real baseline route must exist even when CI places these tests in a
## different shard than the original P2/P3 fixtures. Never seed a fake old slot.
func _ensure_baseline() -> bool:
	var path := StoryCampaignCheckpoint.slot_path(OLD_RUN, SLOT)
	if FileAccess.file_exists(path):
		return true
	# A different P2 test in this same CI shard may have created only an
	# unfinished prologue using a different test DB. Start our independent
	# synthetic baseline receipt fixture cleanly *before* recording old bytes.
	# A previously committed strategic route is never deleted or replaced.
	BattleSave.remove(StoryFlow.STRATEGIC_DIRECTORY % OLD_RUN)
	BattleSave.remove(StoryFlow.strategic_battle_path(OLD_RUN))
	_scene._hud.menu.choose(&"strategic")
	var started := await _wait_until(
		func() -> bool:
			return _scene._story.strategic_prologue and _scene._story.profile.name == OLD_RUN
	)
	assert_true(started)
	if not started:
		return false
	var evidence := _native_evacuation()
	var ready := await _adopt_native_receipt(evidence, OLD_RUN)
	assert_true(ready, _scene._strategic.problem)
	if not ready:
		return false
	var previous := _scene._strategic.road
	assert_eq(previous.snapshot.run_id, OLD_RUN)
	assert_eq(previous.chapter.places().size(), 5)
	await _dispose()
	await _boot()
	return FileAccess.file_exists(path)


func test_expanded_entry_evacuates_and_reopens_only_its_own_profile() -> void:
	await _boot()
	var baseline := await _ensure_baseline()
	assert_true(baseline, "a verified previous route already exists")
	if not baseline:
		return
	var old_slot := StoryCampaignCheckpoint.slot_path(OLD_RUN, SLOT)
	var old_prologue := StoryFlow.STRATEGIC_DIRECTORY % OLD_RUN
	var expanded_slot := StoryCampaignCheckpoint.slot_path(RUN, SLOT)
	var expanded_prologue := StoryFlow.STRATEGIC_DIRECTORY % RUN
	var ordinary_name := _scene._story.profile.name
	var ordinary_path := StoryFlow.DIRECTORY % ordinary_name
	var old_before := _file_state(old_slot)
	var prologue_before := _file_state(old_prologue)
	var ordinary_before := _file_state(ordinary_path)
	assert_true(old_slot != expanded_slot and old_prologue != expanded_prologue)
	assert_true(_scene._hud.menu.has_item(&"strategic_expanded"))
	_scene._hud.menu.choose(&"strategic_expanded")
	var started := await _wait_until(
		func() -> bool:
			return _scene._story.strategic_prologue and _scene._story.profile.name == RUN
	)
	assert_true(started, "explicit expanded entry opens only its own fresh prologue")
	if not started:
		return
	assert_eq(_scene._strategic.run_id(), RUN)
	assert_false(_scene._strategic.existing_road(), "no prototype grant")
	assert_true(FileAccess.file_exists(expanded_prologue))
	assert_eq(_file_state(old_slot), old_before)
	assert_eq(_file_state(old_prologue), prologue_before)
	assert_eq(_file_state(ordinary_path), ordinary_before)
	# A fresh process/scene still selects the same separate prologue.
	var initial_profile := _file_state(expanded_prologue)
	await _dispose()
	await _boot()
	_scene._hud.menu.choose(&"strategic_expanded")
	started = await _wait_until(
		func() -> bool:
			return _scene._story.strategic_prologue and _scene._story.profile.name == RUN
	)
	assert_true(started, "unfinished expanded prologue resumes")
	if not started:
		return
	assert_eq(_file_state(expanded_prologue), initial_profile)

	var evidence := _native_evacuation()
	var manifest := evidence.get("manifest") as StoryOperationEvacuated
	if manifest == null:
		return
	assert_eq(manifest.gold, 745)
	assert_eq(manifest.powder, 11)
	var ready := await _adopt_native_receipt(evidence, RUN)
	assert_true(ready, _scene._strategic.problem)
	if not ready:
		return
	var road := _scene._strategic.road
	assert_eq(road.snapshot.run_id, RUN)
	assert_eq(road.snapshot.slot_id, SLOT)
	assert_eq(road.chapter.places().size(), 10)
	assert_eq(road.snapshot.evacuation_record(), manifest.write())
	assert_eq(road.gold(), manifest.gold)
	assert_eq(road.carried_powder(), manifest.powder)
	assert_eq(
		(road.snapshot.estate.rosters[road.chapter.army] as StrategicArmyRoster).write(),
		manifest.roster_for(road.chapter.army).write()
	)
	assert_false(_scene._story.strategic_prologue)
	assert_true(FileAccess.file_exists(expanded_slot))
	assert_eq(_file_state(old_slot), old_before)
	assert_eq(_file_state(old_prologue), prologue_before)
	assert_eq(_file_state(ordinary_path), ordinary_before)
	# A repeated (or wrongly scoped) handoff cannot grant cargo twice, or
	# replace progress made after the opening.
	var squad := DataConvert.to_int(road.retinue_offer()["roster"][0]["id"])
	assert_true(road.rename_retinue(squad, "Expanded QA"), road.problem)
	var progress := _file_state(expanded_slot)
	assert_false(_scene._strategic.evacuate(manifest, OLD_RUN))
	assert_eq(_file_state(expanded_slot), progress)
	assert_true(_scene._strategic.evacuate(manifest, RUN), _scene._strategic.problem)
	assert_eq(_file_state(expanded_slot), progress)
	await _dispose()
	await _boot()
	_scene._hud.menu.choose(&"strategic_expanded")
	ready = await _wait_until(
		func() -> bool: return _scene._strategic.road != null and _map() != null and _map().visible
	)
	assert_true(ready, _scene._strategic.problem)
	if not ready:
		return
	road = _scene._strategic.road
	assert_eq(road.snapshot.run_id, RUN)
	assert_eq(road.snapshot.evacuation_record(), manifest.write())
	assert_eq(road.gold(), manifest.gold)
	assert_eq(road.carried_powder(), manifest.powder)
	assert_eq(road.retinue_offer()["roster"][0]["name"], "Expanded QA")
	assert_eq(_file_state(expanded_slot), progress)
	assert_eq(_file_state(old_slot), old_before)
	assert_eq(_file_state(old_prologue), prologue_before)
	assert_eq(_file_state(ordinary_path), ordinary_before)
	# Both explicit title entries remain playable. In particular, a valid old
	# route opens its old five-node road rather than the expanded chapter.
	await _dispose()
	await _boot()
	_scene._hud.menu.choose(&"strategic")
	ready = await _wait_until(
		func() -> bool: return _scene._strategic.road != null and _map() != null and _map().visible
	)
	assert_true(ready, _scene._strategic.problem)
	if not ready:
		return
	assert_eq(_scene._strategic.road.snapshot.run_id, OLD_RUN)
	assert_eq(_scene._strategic.road.chapter.places().size(), 5)
	assert_eq(_file_state(old_slot), old_before)
	assert_eq(_file_state(expanded_slot), progress)
	assert_eq(_file_state(ordinary_path), ordinary_before)


func _dismiss_dialogue() -> void:
	var talk := _map().dialogue_host().get_node("StrategicTalk") as StrategicTalk
	var choices := talk.get("_options") as VBoxContainer
	for i in 20:
		if not talk.visible:
			break
		(choices.get_child(0) as Button).pressed.emit()
		await _play(2)
	assert_false(talk.visible)


func _march(node: String) -> bool:
	var screen := _map()
	await _dismiss_dialogue()
	var marker := screen.board.place_button(node)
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
		await _dismiss_dialogue()
		if (
			str(
				screen.campaign.snapshot.turn.position(screen.campaign.chapter.army).get("node", "")
			)
			== node
		):
			return true
		if screen._week.disabled:
			break
		screen._week.pressed.emit()
		assert_true(await _wait_until(func() -> bool: return not screen._skip.active))
	fail("the real map cannot reach " + node)
	return false


func _recruit(campaign: StrategicCampaign) -> int:
	var binding := _map()._retinue
	var quote := campaign.recruit_quote()
	assert_true(binding.base_button.visible)
	assert_true(DataConvert.to_bool(quote.get("ok")), str(quote))
	binding.base_button.pressed.emit()
	await _play(2)
	var button := binding.base._recruit_button
	assert_true(button != null and not button.disabled)
	if button == null or button.disabled:
		return 0
	var before := campaign.gold()
	button.pressed.emit()
	await _play(3)
	assert_eq(campaign.gold(), before - DataConvert.to_int(quote["gold"]))
	assert_false(binding.base.visible)
	return DataConvert.to_int(quote["squad"])


func _small_retinue(doomed_rout: bool = false) -> StrategicChapter:
	var data: Dictionary = DataConvert.parse_json(
		FileAccess.get_file_as_string(StrategicChapter.EXPANDED_PATH)
	)
	data["live_road"] = DataConvert.parse_json(
		FileAccess.get_file_as_string(StrategicChapter.LIVE_ROAD_PATH)
	)
	data["armies"][0]["party"] = ["militia"]
	data["stocks"]["player_gold"]["gold"] = 1000
	if doomed_rout:
		# A fixed overwhelming rout fixture, not a production balance judgment.
		# Keep the P6 mission ID, native objective, map and permit provenance.
		data["permits"]["road_bandits"]["amounts"] = {"gold": 100, "powder": 0}
		for row: Dictionary in data["entries"]:
			if row["id"] == "road_bandits":
				row["calendar"] = [
					{
						"day": 1,
						"clock": 600,
						"goal": "rout",
						"vanguard": 0,
						"crowd": 100,
						"marches": [{"at": 5, "from": "east", "kind": "halberdier", "men": 200}]
					}
				]
	return StrategicChapter.parse(JSON.stringify(data), _scene.db)


## Hold a real borrowed owner until a signed defeat is presented by the scene.
func _finish_rout(campaign: StrategicCampaign) -> bool:
	_scene.ticker.paused = true
	_scene.runner.join()
	_scene.runner.drop_backlog()
	for i in 140:
		if campaign.battle.world().get_winner() != SimWorld.NO_WINNER:
			break
		campaign.battle.step(100)
	return await _wait_until(
		func() -> bool: return campaign.has_pending_defeat() and _scene._strategic_outcome.visible
	)


func test_expanded_rout_defeat_retreat_and_paid_muster_in_real_scene() -> void:
	await _boot()
	var chapter := _small_retinue(true)
	assert_empty(chapter.errors)
	var campaign := StrategicCampaign.begin(chapter, FIXTURE_RUN, "rout")
	assert_true(campaign != null)
	if campaign == null:
		return
	_scene._hud.menu.show_strategic(campaign)
	await _play(3)
	await _dismiss_dialogue()
	var original := DataConvert.to_int(campaign.retinue_offer()["roster"][0]["id"])
	var new_squad := await _recruit(campaign)
	assert_true(new_squad > original, "muster creates a genuinely new squad")
	if new_squad <= original:
		return
	assert_true(await _march("north_track"))
	var request := campaign.snapshot.pending_request()
	assert_true(request != null)
	if request == null:
		return
	assert_eq(request.mission_id, "road_bandits")
	var screen := _map()
	await _dismiss_dialogue()
	screen._fight.pressed.emit()
	await _play(2)
	var panel := screen._retinue.preparation
	assert_true(panel.visible)
	for id: int in panel._choices:
		var control := panel._choices[id] as OptionButton
		var role := (
			StrategicRetinuePanel.DEPLOY if id == new_squad else StrategicRetinuePanel.RESERVE
		)
		control.select(role)
		control.item_selected.emit(role)
	panel._gold.value = 100
	panel._source.select(0)
	panel._source.item_selected.emit(0)
	panel._powder.value = 0
	assert_false(panel._confirm.disabled)
	var before_battle := campaign.gold()
	panel._confirm.pressed.emit()
	var opened := await _wait_until(func() -> bool: return _scene._road_view)
	assert_true(opened, campaign.problem)
	if not opened:
		return
	_scene.ticker.paused = true
	_scene.runner.join()
	_scene.runner.drop_backlog()
	assert_eq(_scene.runner, campaign.battle.presentation_runner())
	assert_eq(_scene._campaign.state.story_id, "road_bandits")
	assert_eq(campaign.gold(), before_battle - 100)
	assert_eq(_scene._campaign.state.roster.size(), 1)
	assert_false(_scene._strategic.select_route(true), "an admitted owner cannot switch routes")
	assert_eq(_scene._strategic.road, campaign)
	# Deliberately withhold orders against the fixed overwhelming test force.
	# The real native result, not an assumed timeout, drives the production quote.
	var decided := await _finish_rout(campaign)
	assert_true(decided, "weak fixed rout did not produce a native defeat: %s" % campaign.problem)
	if not decided:
		return
	var outcome := _scene._strategic_outcome
	var quote := campaign.defeat_quote()
	assert_true(outcome._retreat.is_visible_in_tree() and outcome._retry.is_visible_in_tree())
	assert_eq(outcome._token, quote["token"])
	assert_true(DataConvert.to_int(quote["gold_lost"]) >= 50)
	assert_true(outcome._summary.text.contains(str(quote["gold_lost"])))
	var first_token := str(quote["token"])
	var escrow_balance := campaign.gold()
	outcome._retry.pressed.emit()
	opened = await _wait_until(
		func() -> bool:
			return (
				_scene._road_view
				and not campaign.has_pending_defeat()
				and not _scene._strategic_modal_open()
				and campaign.battle != null
			)
	)
	assert_true(opened, "the same P6 native rout cannot retry: %s" % campaign.problem)
	if not opened:
		return
	assert_eq(campaign.gold(), escrow_balance, "retry does not pay a second reserve")
	assert_eq(_scene.runner, campaign.battle.presentation_runner())
	assert_false(campaign.can_withdraw())
	decided = await _finish_rout(campaign)
	assert_true(decided, campaign.problem)
	if not decided:
		return
	quote = campaign.defeat_quote()
	assert_true(str(quote["token"]) != first_token)
	assert_eq(outcome._token, quote["token"])
	assert_true(outcome._summary.text.contains(str(quote["gold_lost"])))
	var before_retreat := campaign.gold()
	outcome._retreat.pressed.emit()
	var settled := await _wait_until(
		func() -> bool:
			return (
				not campaign.has_pending_defeat()
				and not _scene._road_view
				and outcome._confirm.is_visible_in_tree()
			)
	)
	assert_true(settled, campaign.problem)
	if not settled:
		return
	assert_eq(campaign.gold(), before_retreat + DataConvert.to_int(quote["gold_return"]))
	outcome._confirm.pressed.emit()
	await _play(3)
	assert_true(_map().visible)
	assert_true(await _march("west_fork"))
	var again := await _recruit(campaign)
	assert_true(again > new_squad, "a second paid muster never resurrects the lost squad ID")


func test_expanded_escort_accepts_order_and_native_save_resume() -> void:
	await _boot()
	var chapter := _small_retinue()
	assert_empty(chapter.errors)
	var campaign := StrategicCampaign.begin(chapter, FIXTURE_RUN, "escort")
	assert_true(campaign != null)
	if campaign == null:
		return
	_scene._hud.menu.show_strategic(campaign)
	await _play(3)
	assert_true(await _march("south_track"))
	var request := campaign.snapshot.pending_request()
	assert_true(request != null)
	if request == null:
		return
	assert_eq(request.mission_id, "road_escort")
	var screen := _map()
	await _dismiss_dialogue()
	screen._fight.pressed.emit()
	await _play(2)
	var panel := screen._retinue.preparation
	assert_true(panel.visible)
	panel._gold.value = 70
	panel._source.select(0)
	panel._source.item_selected.emit(0)
	panel._powder.value = 0
	assert_eq(panel._selected(StrategicRetinuePanel.DEPLOY).size(), 1)
	assert_false(panel._confirm.disabled)
	var initial_gold := campaign.gold()
	panel._confirm.pressed.emit()
	var opened := await _wait_until(func() -> bool: return _scene._road_view)
	assert_true(opened, campaign.problem)
	if not opened:
		return
	_scene.ticker.paused = true
	_scene.runner.join()
	_scene.runner.drop_backlog()
	assert_eq(_scene.runner, campaign.battle.presentation_runner())
	assert_eq(campaign.gold(), initial_gold - 70)
	assert_eq(_scene._campaign.state.story_id, "road_escort")
	assert_true(_scene.world.opening != null)
	if _scene.world.opening == null:
		return
	assert_eq(_scene.world.opening.kind, "escort")
	assert_eq(_scene.world.siege.scripted.goal, ScriptedBattle.Goal.CONVOY)
	var squads := _scene.world.allied_squads(0)
	assert_true(not squads.is_empty())
	if squads.is_empty():
		return
	_scene.selection.select_ids(PackedInt32Array([squads[0].id]))
	var order_count := _scene.replay.commands.size()
	_scene._hud.action_requested.emit(&"stance_hold")
	assert_true(
		await _wait_until(func() -> bool: return _scene.replay.commands.size() > order_count)
	)
	assert_eq(_scene.replay.commands.size(), order_count + 1)
	for i in 8:
		_scene.runner.schedule(4)
		_scene.call("_on_frame_pre_draw")
		_scene.runner.join()
		await _play(2)
	_scene.runner.join()
	_scene.runner.drop_backlog()
	var tick := _scene.world.tick
	assert_true(tick >= 32)
	_scene._hud.menu.open(GameMenu.Mode.PAUSE)
	_scene._hud.menu.choose(&"save")
	var parked := await _wait_until(
		func() -> bool: return not _scene._road_view and campaign.battle == null
	)
	assert_true(parked, campaign.problem)
	if not parked:
		return
	assert_eq(campaign.snapshot.active_tick, tick)
	var proof := campaign.snapshot.active_binding()
	await _dispose()
	await _boot()
	chapter = _small_retinue()
	campaign = StrategicCampaign.load_slot(chapter, FIXTURE_RUN, "escort")
	assert_true(campaign != null)
	if campaign == null:
		return
	assert_eq(campaign.snapshot.active_binding(), proof)
	_scene._hud.menu.show_strategic(campaign)
	await _play(3)
	screen = _map()
	await _dismiss_dialogue()
	screen._fight.pressed.emit()
	opened = await _wait_until(func() -> bool: return _scene._road_view)
	assert_true(opened, campaign.problem)
	if not opened:
		return
	_scene.ticker.paused = true
	_scene.runner.join()
	assert_eq(_scene.runner, campaign.battle.presentation_runner())
	assert_eq(_scene.runner.live.stopped, "")
	assert_true(_scene.world.tick >= tick)
	assert_eq(_scene.replay.commands.size(), order_count + 1)
	assert_eq(campaign.gold(), initial_gold - 70)
	assert_eq(campaign.snapshot.active_binding(), proof)
	assert_true(_scene.world.opening != null and _scene.world.opening.kind == "escort")
