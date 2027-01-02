extends TestCase

const ReportAssertions = preload("res://tests/sim/fixtures/strategic_report_assertions.gd")
## Production scene entry and borrowed native presentation, not a second test renderer.

const SCENE := "res://scenes/sandbox/battle_sandbox.tscn"
const RUN := "p2_view_fixture"
const MISSION := "union_siege"
const OutcomeLayout = preload("res://src/ui/strategic_retinue_layout.gd")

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


## A UI frame can be held while the native runner still owns the world. Wait for
## observable transitions, never an arbitrary number of presentation frames.
func _wait_until(done: Callable) -> bool:
	var deadline := Time.get_ticks_msec() + 30000
	while done.call() != true and Time.get_ticks_msec() < deadline:
		await _play(1)
	return done.call() == true


func _emblem(outcome: StrategicBattleOutcome, key: String) -> void:
	var expected := OutcomeLayout.art(key)
	if expected == null:
		expected = OutcomeLayout.art("risk")
	assert_true(outcome._outcome_icon.texture == expected)
	assert_eq(outcome._outcome_icon.visible, expected != null)


func _chapter(doomed: bool = false) -> StrategicChapter:
	var data: Dictionary = DataConvert.parse_json(
		FileAccess.get_file_as_string(StrategicChapter.PATH)
	)
	data.erase("retinue")  # The M1 native bridge fixture, independent of authored P8 plans.
	data["stocks"]["player_gold"]["gold"] = 1000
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
		data["armies"][0]["party"] = ["archer"]
		for row: Dictionary in data["entries"]:
			row["calendar"][0]["clock"] = 600
			row["calendar"][0]["marches"] = [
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


func _open_battle(campaign: StrategicCampaign) -> void:
	var menu := _scene._hud.menu
	menu.show_strategic(campaign)
	await _play(3)
	var screen := menu.strategic_screen
	await _dismiss_dialogue(screen)
	var fight := screen.get("_fight") as Button
	assert_false(fight.disabled)
	fight.pressed.emit()
	assert_true(
		await _wait_until(func() -> bool: return _scene._road_view), _scene._strategic.problem
	)
	if _scene._road_view:
		# The scene may already have scheduled another batch before the test
		# pauses the clock. Join the in-flight job and discard unstarted backlog
		# before reading the worker-owned fixture or sending manual tick budgets.
		_scene.ticker.paused = true
		_scene.runner.join()
		_scene.runner.drop_backlog()
		await _play(2)
		assert_false(_scene.runner.is_running())
		assert_eq(_scene.runner, campaign.battle.presentation_runner())
		assert_eq(_scene.world, campaign.battle.world())
		assert_eq(_scene.replay, campaign.battle.presentation_replay())
		assert_true(_scene.runner.live != null)


func _ticks(count: int) -> void:
	var target := _scene.world.tick + count
	for i in count:
		if _scene.world.tick >= target or not _scene._road_view:
			break
		if _scene._strategic_modal_open():
			break
		_scene.runner.schedule(8)
		_scene.call("_on_frame_pre_draw")
		_scene.runner.join()
		await _play(2)


func test_title_opens_isolated_prologue_and_requires_cargo_choice() -> void:
	await _boot()
	var normal := _scene._story.profile.name
	# Original eight-day signed fixture; the split route has separate native tests.
	_scene.db.story.strategic_sieges.clear()
	_scene._hud.menu.choose(&"strategic")
	await _play(3)
	assert_true(_scene._story.strategic_prologue)
	assert_eq(_scene._story.profile.name, StrategicBattleFlow.RUN)
	assert_false(_scene._strategic.existing_road(), "no prototype grant")
	assert_false(_scene._hud.story._profile_button.visible)
	assert_false(_scene._hud.story._map_frame.visible)
	# Fixture history: previous prologue events declined and seven quiet days rested.
	# The final preparations and cargo choice are actual production buttons.
	while _scene._story.profile.decline(
		_scene.db.story, _scene._story.profile.prologue_scene(_scene.db.story)
	):
		pass
	_scene._story.dirty = true
	await _play(3)
	_scene._hud.story._select(MISSION)
	assert_false(_scene._hud.story._deploy.disabled)
	_scene._hud.story._deploy.pressed.emit()
	await _play(4)
	var state := _scene._campaign.state
	assert_eq(state.story_id, MISSION)
	while state.day < state.duration:
		SceneCalendar.rest(state)
		state.advance()
	_scene._story.sync(state, true)
	_scene.call("_rebuild", FrameHistory.Event.CAMPAIGN)
	await _play(3)
	var gold := state.gold
	var powder := state.powder
	_scene._hud.campaign_panel._advance.pressed.emit()
	await _play(3)
	assert_true(_scene._cargo_panel.visible)
	assert_true(_scene._strategic_modal_open())
	assert_eq(state.gold, gold)
	assert_eq(state.powder, powder)
	assert_eq(_scene._cargo_panel._gold.value, 0.0)
	assert_eq(_scene._cargo_panel._powder.value, 0.0)
	_scene._cargo_panel._back.pressed.emit()
	await _play(2)
	assert_false(_scene._cargo_panel.visible)
	assert_true(state.evacuation_cargo.is_empty())
	_scene._hud.campaign_panel._advance.pressed.emit()
	await _play(3)
	_scene._cargo_panel._gold.value = mini(3, gold)
	_scene._cargo_panel._powder.value = mini(2, powder)
	_scene._cargo_panel._confirm.pressed.emit()
	await _play(4)
	state = _scene._campaign.state
	assert_false(_scene._cargo_panel.visible)
	assert_eq(state.gold, gold - mini(3, gold))
	assert_eq(state.powder, powder - mini(2, powder))
	assert_false(state.evacuation_cargo.is_empty())
	_scene._story.disable_strategic_prologue()
	assert_eq(_scene._story.profile.name, normal)


func _assert_bridge_order(before: int, squad_id: int) -> void:
	# Held frames do not flush actions: wait for the exact recorded native
	# acceptance, not a fixed number of draws on a busy CI worker.
	var accepted := await _wait_until(
		func() -> bool: return _scene.runner.is_ready() and _scene.replay.commands.size() > before
	)
	assert_true(accepted, "the bridge accepted the pending HUD action")
	assert_eq(_scene.replay.commands.size(), before + 1, "exactly one bridge order")
	if not accepted or _scene.replay.commands.size() != before + 1:
		return
	var order := _scene.replay.commands[before] as SetStanceCommand
	assert_true(order != null)
	if order == null:
		return
	assert_eq(order.stance, SimSquad.Stance.HOLD_GROUND)
	assert_eq(order.squad_ids, PackedInt32Array([squad_id]))
	assert_eq(order.queued_at, _scene.world.tick, "first completed frame accepts the order")
	assert_eq(order.tick, order.queued_at + 1)


func test_real_map_battle_order_save_process_reopen_and_outcome() -> void:
	await _boot()
	var chapter := _chapter()
	assert_empty(chapter.errors)
	var campaign := StrategicCampaign.begin(chapter, RUN, "victory")
	assert_true(campaign != null)
	if campaign == null:
		return
	# The fixture starts at the river; route and pointer controls have P1 tests.
	assert_true(campaign.march("river_post"), campaign.problem)
	campaign.advance(600)
	await _open_battle(campaign)
	if not _scene._road_view:
		return
	assert_eq(campaign.gold(), 900)
	var squads := _scene.world.allied_squads(0)
	assert_true(not squads.is_empty())
	_scene.selection.select_ids(PackedInt32Array([squads[0].id]))
	var before := _scene.replay.commands.size()
	_scene._hud.action_requested.emit(&"stance_hold")
	await _assert_bridge_order(before, squads[0].id)
	await _ticks(32)
	# Save pins the owner's completed native tick, not an earlier rendered
	# tick. Establish the exact paused boundary before taking the expected value.
	_scene.runner.join()
	_scene.runner.drop_backlog()
	await _play(1)
	assert_false(_scene.runner.is_running())
	var tick := _scene.world.tick
	assert_true(tick >= 32)
	_scene._hud.menu.open(GameMenu.Mode.PAUSE)
	assert_false(_scene._hud.menu.has_item(&"restart"))
	_scene._hud.menu.choose(&"save")
	assert_true(await _wait_until(func() -> bool: return not _scene._road_view), campaign.problem)
	assert_false(_scene._road_view, campaign.problem)
	assert_true(campaign.battle == null)
	assert_eq(campaign.snapshot.active_tick, tick)
	var proof := campaign.snapshot.active_binding()
	await _dispose()
	await _boot()
	chapter = _chapter()
	campaign = StrategicCampaign.load_slot(chapter, RUN, "victory")
	assert_true(campaign != null)
	if campaign == null:
		return
	assert_eq(campaign.snapshot.active_binding(), proof)
	await _open_battle(campaign)
	if not _scene._road_view:
		return
	assert_true(_scene.world.tick >= tick)
	assert_eq(_scene.replay.commands.size(), before + 1)
	assert_eq(campaign.gold(), 900)
	# Inject a refusal into the presentation owner to check routing only. This is
	# not a claim that an engine fault occurred; the save remains a genuine native pin.
	# Pause prevents new budget, but previously scheduled ticks can still be dispatched
	# by pre_draw. Join and clear the backlog before writing a worker-owned test field.
	_scene.ticker.paused = true
	_scene.runner.join()
	_scene.runner.drop_backlog()
	var refused_owner := _scene.runner.get_instance_id()
	_scene.runner.live.stopped = EXPECTED_ERROR + " P2 test refusal"
	var offered := await _wait_until(
		func() -> bool: return _scene._strategic_outcome._recover.is_visible_in_tree()
	)
	assert_true(offered, "refusal offers recovery")
	assert_true(_scene._strategic_modal_open(), "refusal holds the modal")
	assert_eq(campaign.snapshot.active_binding(), proof)
	assert_eq(campaign.gold(), 900)
	if not offered:
		return
	_scene._strategic_outcome._recover.pressed.emit()
	var restored := await _wait_until(
		func() -> bool:
			return (
				_scene._road_view
				and _scene.runner != null
				and _scene.runner.get_instance_id() != refused_owner
				and not _scene._strategic_modal_open()
			)
	)
	assert_true(restored, "restore opens a new owner: %s" % campaign.problem)
	if not restored:
		return
	assert_true(_scene._road_view, campaign.problem)
	_scene.ticker.paused = true
	_scene.runner.join()
	assert_eq(_scene.runner, campaign.battle.presentation_runner())
	assert_eq(_scene.runner.live.stopped, "", "recovered owner has no native refusal")
	assert_eq(campaign.snapshot.active_binding(), proof)
	assert_eq(campaign.gold(), 900)
	assert_eq(_scene.replay.commands.size(), before + 1)
	await _ticks(1400)
	assert_true(_scene._strategic_outcome.visible, campaign.problem)
	assert_false(campaign.has_pending_defeat())
	assert_true(campaign.battle == null)
	assert_eq(campaign.gold(), 1140)
	var outcome := _scene._strategic_outcome
	_emblem(outcome, "outcome_victory")
	var evidence := campaign.snapshot.receipt.funding_evidence()
	assert_true(
		outcome._detail.text.contains(
			tr("Gold committed: %d · spent: %d") % [evidence["gold_open"], evidence["gold_spent"]]
		)
	)
	assert_true(
		outcome._detail.text.contains(
			(
				tr("Powder committed: %d · used: %d · lost: %d")
				% [evidence["powder_open"], evidence["powder_spent"], evidence["powder_lost"]]
			)
		)
	)
	assert_true(
		outcome._summary.text.contains(
			(
				tr("Gold returned: %d · powder returned: %d")
				% [evidence["gold_return"], evidence["powder_return"]]
			)
		)
	)
	ReportAssertions.victory(self, campaign, outcome)
	var result_record := campaign.snapshot.write()
	assert_eq(StrategicBattleOutcome._result_emblem(campaign, {"token": "uncommitted"}), "risk")
	outcome.show_result(campaign, {"token": "uncommitted"})
	assert_false(outcome._summary.visible, "a stale settlement cannot claim confirmed returns")
	assert_eq(outcome._title.text, tr("Strategic result unavailable"))
	outcome.show_refusal()
	_emblem(outcome, "risk")
	outcome.secret_ending()
	_emblem(outcome, "risk")
	outcome.show_result(campaign)
	_emblem(outcome, "outcome_victory")
	assert_eq(
		campaign.snapshot.write(), result_record, "emblems and modal resets are presentation only"
	)
	_scene._strategic_outcome._confirm.pressed.emit()
	await _play(4)
	assert_false(_scene._road_view)
	assert_true(_scene._hud.menu.strategic_screen.visible)
	assert_eq(campaign.mission_at("river_post"), "")


func test_pending_defeat_reopens_exact_quote_retry_and_retreat() -> void:
	await _boot()
	var chapter := _chapter(true)
	var campaign := StrategicCampaign.begin(chapter, RUN, "loss")
	assert_true(campaign != null)
	if campaign == null:
		return
	assert_true(campaign.march("river_post"))
	campaign.advance(600)
	assert_true(campaign.fight(50), campaign.problem)
	# Real native result, accelerated by the bridge in headless instead of waiting minutes.
	for i in 140:
		if campaign.battle.world().get_winner() != SimWorld.NO_WINNER:
			break
		campaign.battle.step(100)
	assert_true(campaign.finish_battle(), campaign.problem)
	assert_true(campaign.has_pending_defeat())
	var quote := campaign.defeat_quote()
	assert_eq(quote.get("gold_lost"), 50)
	assert_eq(campaign.gold(), 900)
	await _dispose()
	await _boot()
	chapter = _chapter(true)
	campaign = StrategicCampaign.load_slot(chapter, RUN, "loss")
	assert_true(campaign != null)
	if campaign == null:
		return
	assert_eq(campaign.defeat_quote(), quote)
	_scene._strategic.road = campaign
	_scene.call("_show_road_map")
	await _play(3)
	var outcome := _scene._strategic_outcome
	assert_true(outcome.visible and outcome._retry.visible and outcome._retreat.visible)
	assert_eq(outcome._token, quote["token"])
	assert_false(outcome._retreat.disabled)
	assert_true(
		outcome._detail.text.contains(
			(
				tr("At risk: %d gold, %d powder, %d people")
				% [quote["gold_open"], quote["powder_open"], quote["people_open"]]
			)
		)
	)
	assert_true(
		outcome._detail.text.contains(
			(
				tr("If you retreat: %d gold and %d powder returned")
				% [quote["gold_return"], quote["powder_return"]]
			)
		)
	)
	assert_false(
		outcome._detail.text.contains(
			(
				tr("Gold returned: %d · powder returned: %d")
				% [quote["gold_return"], quote["powder_return"]]
			)
		)
	)
	_emblem(outcome, "risk")
	assert_eq(StrategicBattleOutcome._result_emblem(campaign, quote), "risk")
	outcome._retry.pressed.emit()
	await _play(3)
	assert_true(_scene._road_view, campaign.problem)
	if not _scene._road_view:
		return
	_scene.ticker.paused = true
	_scene.runner.join()
	assert_eq(campaign.gold(), 900)
	assert_false(campaign.can_withdraw(), "retry cannot undo the committed risk")
	assert_false(campaign.has_pending_defeat())
	# Complete the second native attempt at headless test speed; outcome is UI-driven.
	for i in 140:
		if _scene.world.get_winner() != SimWorld.NO_WINNER:
			break
		campaign.battle.step(100)
	await _play(4)
	assert_true(outcome.visible)
	assert_true(campaign.has_pending_defeat())
	var next := campaign.defeat_quote()
	assert_true(str(next["token"]) != str(quote["token"]))
	assert_eq(outcome._token, next["token"])
	assert_eq(next["gold_lost"], 50)
	outcome._retreat.pressed.emit()
	await _play(4)
	assert_false(campaign.has_pending_defeat())
	assert_false(_scene._road_view)
	assert_true(outcome._confirm.visible)
	_emblem(outcome, "outcome_retreat")
	assert_true(
		outcome._summary.text.contains(
			(
				tr("Gold returned: %d · powder returned: %d")
				% [next["gold_return"], next["powder_return"]]
			)
		)
	)
	assert_true(
		outcome._detail.text.contains(
			(
				tr("Retreat losses: %d gold, %d powder, %d people")
				% [next["gold_lost"], next["powder_lost"], next["people_lost"]]
			)
		)
	)
	assert_true(
		outcome._detail.text.contains(
			(
				tr("Extra retreat losses: %d people, %d gold, %d powder")
				% [next["people_extra_lost"], next["gold_extra_lost"], next["powder_extra_lost"]]
			)
		)
	)
	ReportAssertions.retreat(self, campaign, outcome, next)
	assert_true(outcome._detail.text.contains(tr("Current control: %s") % tr("Union")))
	assert_true(outcome._detail.text.contains(tr("Legal owner: %s") % tr("Our holdings")))
	assert_eq(StrategicBattleOutcome._result_emblem(campaign, next), "outcome_retreat")
	assert_eq(StrategicBattleOutcome._result_emblem(campaign, quote), "risk")
	var altered := next.duplicate(true)
	altered["gold_extra_lost"] = DataConvert.to_int(altered["gold_extra_lost"]) + 1
	assert_eq(StrategicBattleOutcome._result_emblem(campaign, altered), "risk")
	assert_eq(StrategicBattleOutcome._result_emblem(campaign, {}), "risk")
	assert_true(campaign.snapshot.story.fact("river_watch_lost"))
	assert_eq(campaign.snapshot.estate.holdings.controller_of("river_site"), "union")


# Native battle fixture shared with P3; its shortened final day and lean test balance
# are deliberately not production timing/balance. The actual signed receipt is handed
# to the production scene, not a fabricated victorious profile.
func test_verified_evacuation_opens_only_exact_survivors_and_cargo() -> void:
	await _boot()
	var fixture := preload("res://tests/sim/test_native_evacuation_settlement.gd").new()
	var db := fixture.Lean.old_numbers(GameDB.load_default(SimWorld.TICK_RATE))
	var state := fixture._morning(db)
	if state == null:
		failures.append_array(fixture.failures)
		return
	state = fixture._load_cargo(db, state)
	if state == null:
		failures.append_array(fixture.failures)
		return
	var retry := CampaignCodec.encode(state)
	assert_true(CampaignBattle.begin(state, false))
	var replay := CampaignBattle.scenario(state, db)
	var runner: SimRunner = fixture._begin(db, state, replay, 20451)
	if runner == null:
		failures.append_array(fixture.failures)
		return
	var w := runner.world
	var guard := DataConvert.to_int(w.supplies.deployment[fixture.ARCHER])
	fixture._run(runner, 60)
	var carriers := w.siege.scripted.resident_company_ids
	assert_eq(carriers.size(), 2)
	for i in 125:
		if (
			carriers.size() == 2
			and w.get_squad(carriers[0]) == null
			and w.get_squad(carriers[1]) == null
			and w.siege.scripted.away >= w.siege.scripted.needed()
		):
			break
		fixture._retreat_except(runner, replay, PackedInt32Array([guard]))
		fixture._run(runner, 40)
	fixture._open_east(runner)
	fixture._run(runner, 4800)
	assert_true(runner.live.settle(state, w))
	failures.append_array(fixture.failures)
	var raw := state.get_meta(StoryOperationPrologue.META, {}) as Dictionary
	var manifest := StoryOperationEvacuated.read(raw.get("evacuation"))
	assert_true(manifest != null)
	if manifest == null:
		return
	assert_eq(manifest.gold, 745)
	assert_eq(manifest.powder, 11)
	# The fixture's authored short final day belongs to its database. The real
	# StoryFlow persists that exact receipt, then production UI opens its map.
	_scene._story.bind(db)
	BattleSave.remove(StoryFlow.STRATEGIC_DIRECTORY % StrategicBattleFlow.RUN)
	assert_true(_scene._story.enable_strategic_prologue(StrategicBattleFlow.RUN))
	while _scene._story.profile.decline(db.story, _scene._story.profile.prologue_scene(db.story)):
		pass
	_scene._story.profile.battle = state
	_scene._story.adopt(_scene._campaign, state, retry)
	assert_true(state.advance())
	_scene._story.sync(state, true)
	assert_eq(_scene._story.strategic_ending(), "evacuated")
	assert_true(_scene._story.profile.completed.is_empty())
	await _play(4)
	var road := _scene._strategic.road
	assert_true(road != null and _scene._hud.menu.strategic_screen.visible)
	if road == null:
		return
	assert_eq(road.snapshot.evacuation_record(), manifest.write())
	assert_eq(road.gold(), manifest.gold)
	assert_eq(road.carried_powder(), manifest.powder)
	assert_eq(
		road.snapshot.estate.rosters[road.chapter.army].write(),
		manifest.roster_for(road.chapter.army).write()
	)
	assert_false(_scene._story.strategic_prologue)
	await _dispose()
	await _boot()
	_scene._hud.menu.choose(&"strategic")
	await _play(4)
	assert_true(_scene._hud.menu.strategic_screen.visible)
	assert_eq(_scene._strategic.road.snapshot.evacuation_record(), manifest.write())


func test_road_battle_leaves_the_ordinary_tutorial_alone() -> void:
	await _boot()
	var chapter := _chapter()
	assert_empty(chapter.errors)
	var campaign := StrategicCampaign.begin(chapter, RUN, "road_tutorial")
	assert_true(campaign != null)
	if campaign == null:
		return
	assert_true(campaign.march("river_post"), campaign.problem)
	campaign.advance(600)
	var hud := _scene._hud
	hud.options.tutorial_done = false
	hud.guide.restart()
	# A step that is relevant in both morning and battle, so either erroneous stage
	# would display it. Do not signal finished or alter the on-disk options profile.
	var step := 1
	hud.guide.step = step
	await _open_battle(campaign)
	if not _scene._road_view:
		return
	assert_eq(_scene._teaching_stage(), Tutorial.Stage.NONE)
	assert_false(hud.guide.visible, "the ordinary tutorial surfaced over a road battle")
	assert_false(hud.tutorial.visible)
	assert_false(hud.first_sight.visible)
	assert_eq(hud.guide.step, step)
	assert_false(hud.options.tutorial_done)

	# Completing the full tutorial normally enables a second, shorter first-day guide.
	# This must be excluded from the road's borrowed day-one world as well.
	hud.options.tutorial_done = true
	hud.guide.done = true
	await _play(3)
	assert_false(hud.tutorial.visible, "the ordinary day-one tip surfaced over a road battle")
