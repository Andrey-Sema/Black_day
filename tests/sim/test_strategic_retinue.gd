# gdlint: disable=max-returns
extends TestCase

const RUN := "test_retinue"
const SLOT := "two_battles"
const NativeFixture = preload("res://tools/qa/story_operation_funded/fixture.gd")
const Store = preload("res://src/core/story_campaign_checkpoint.gd")
const Tx = preload("res://src/core/story_strategic_transactions.gd")


func after_each() -> void:
	for slot: String in [SLOT, "loss", "empty", "multiday", "legacy", "hostile"]:
		var path := ProjectSettings.globalize_path(Store.slot_path(RUN, slot))
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)


func _chapter(
	doomed := false,
	empty := false,
	opening_gold := 1000,
	multi := false,
	hostile := false,
	legacy := false
) -> StrategicChapter:
	var data: Dictionary = DataConvert.parse_json(
		FileAccess.get_file_as_string(StrategicChapter.PATH)
	)
	data["retinue"] = {"deployed": 5, "reserve": 3, "equipment_account": "base_kit"}
	data["stocks"]["base_kit"] = {"equipment": 1}
	data["stocks"]["wrong_kit"] = {"equipment": 1}
	data["stocks"]["player_gold"] = {"gold": opening_gold, "powder": 25}
	data["armies"][0]["party"] = [
		"militia",
		"militia",
		"militia",
		"militia",
		"militia",
		"militia",
		"militia",
		"militia",
		"militia"
	]
	for mission: String in data["permits"]:
		data["permits"][mission]["amounts"] = {"gold": 200, "powder": 10}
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
		var first: Dictionary = data["entries"][0]
		(first["calendar"][0] as Dictionary)["clock"] = 600
		(first["calendar"][0] as Dictionary)["marches"] = [
			{"at": 5, "from": "east", "kind": "halberdier", "men": 200}
		]
	if empty:
		data["armies"][0]["party"] = []
	if hostile:
		data["holdings"]["sites"][0]["controller"] = "union"
	if legacy:
		data.erase("retinue")
	if multi:
		var first: Dictionary = data["entries"][0]
		first["days"] = 3
		var third: Dictionary = (first["calendar"][0] as Dictionary).duplicate(true)
		third["day"] = 3
		(first["calendar"] as Array).append(third)
		data["permits"]["river_watch"]["minutes"] = 4320
	return StrategicChapter.parse(JSON.stringify(data), GameDB.load_default(SimWorld.TICK_RATE))


func _fight(campaign: StrategicCampaign) -> bool:
	var field := campaign.battle.world()
	var id := field.squads[0].id
	assert_true(
		campaign.queue_order(
			MoveCommand.create(
				field.tick + 1, PackedInt32Array([id]), field.siege.fortress.yard.get_center()
			)
		)
	)
	for i: int in 40:
		if campaign.battle.world().get_winner() != SimWorld.NO_WINNER:
			break
		campaign.battle.step(100)
	return campaign.finish_battle()


func test_two_real_fights_deploy_selected_five_and_keep_three_reserve() -> void:
	var chapter := _chapter()
	assert_empty(chapter.errors)
	var campaign := StrategicCampaign.begin(chapter, RUN, SLOT)
	assert_true(campaign != null)
	if campaign == null:
		return
	assert_true(campaign.march("river_post"))
	assert_eq(campaign.advance(600), 600)
	var offer := campaign.retinue_offer()
	assert_true(DataConvert.to_bool(offer["can_prepare"]))
	var defaults: Dictionary = offer["defaults"]
	var active := PackedInt32Array(defaults["deployed"] as Array)
	var reserve := PackedInt32Array(defaults["reserve"] as Array)
	assert_eq(active.size(), 5)
	assert_eq(reserve.size(), 3)
	assert_true(campaign.rename_retinue(active[0], "Fixture Company"), campaign.problem)
	assert_false(
		DataConvert.to_bool(campaign.training_quote(active[0]).get("ok")), "no training on road"
	)
	assert_false(campaign.fight(1), "fresh P8 battle requires a real choice")
	assert_false(campaign.configure_retinue(active + reserve, PackedInt32Array(), 50, 6, "carried"))
	assert_false(campaign.configure_retinue(active, reserve, 201, 6, "carried"))
	assert_true(campaign.configure_retinue(active, reserve, 123, 6, "carried"), campaign.problem)
	var plan := campaign.snapshot.estate.retinue_plan.duplicate(true)
	campaign = StrategicCampaign.load_slot(chapter, RUN, SLOT)
	assert_true(campaign != null)
	if campaign == null:
		return
	assert_eq(campaign.snapshot.estate.retinue_plan, plan)
	assert_true(campaign.fight(11), campaign.problem)
	if campaign.battle == null:
		return
	assert_eq(campaign.battle.presentation_state().roster.size(), 5)
	assert_eq(campaign.gold(), 877)
	assert_eq(campaign.carried_powder(), 19)
	campaign.battle.step(100)
	assert_true(campaign.suspend(), campaign.problem)
	campaign = StrategicCampaign.load_slot(chapter, RUN, SLOT)
	assert_true(
		campaign != null and campaign.fight(12), campaign.problem if campaign != null else ""
	)
	if campaign == null or campaign.battle == null:
		return
	assert_eq(campaign.battle.world().tick, 100)
	assert_eq(campaign.snapshot.estate.retinue_plan, plan)
	assert_eq(campaign.gold(), 877)
	assert_true(_fight(campaign), campaign.problem)
	assert_true(campaign.snapshot.receipt != null)
	if campaign.snapshot.receipt == null:
		return
	assert_eq(campaign.snapshot.receipt.strategic.originals().size(), 5)
	var xp := campaign.snapshot.receipt.strategic.experience()
	assert_eq(xp.size(), 5)
	assert_eq(
		campaign.carried_powder(),
		19 + DataConvert.to_int(campaign.snapshot.receipt.funding_evidence()["powder_return"])
	)
	assert_eq(campaign.snapshot.estate.treasury.balance("river_stock", "powder"), 60)
	for id: int in active:
		assert_true(DataConvert.to_int(xp[id]) > 0)
	var rows := campaign.snapshot.estate.rosters["column"].squads()
	assert_eq(rows.size(), 9)
	for row: Dictionary in rows:
		if row["id"] not in active:
			assert_eq(row["xp"], 0)
	assert_true(campaign.march("quarry_post"))
	assert_eq(campaign.advance(720), 720)
	var carried_before := campaign.carried_powder()
	assert_true(campaign.configure_retinue(active, reserve, 77, 4, "site"), campaign.problem)
	assert_true(campaign.fight(12), campaign.problem)
	if campaign.battle == null:
		return
	assert_true(_fight(campaign), campaign.problem)
	assert_true(campaign.snapshot.story.fact("quarry_stand_held"))
	assert_eq(campaign.carried_powder(), carried_before)
	assert_eq(
		campaign.snapshot.estate.treasury.balance("quarry_stock", "powder"),
		56 + DataConvert.to_int(campaign.snapshot.receipt.funding_evidence()["powder_return"])
	)
	assert_eq(campaign.snapshot.estate.rosters["column"].squads().size(), 9)
	var second_xp := campaign.snapshot.receipt.strategic.experience()
	assert_true(DataConvert.to_int(second_xp[active[0]]) > DataConvert.to_int(xp[active[0]]))
	assert_true(campaign.march("reinhard_lands"))
	assert_eq(campaign.advance(960), 960)
	assert_true(campaign.at_goal())
	var before_training := campaign.gold()
	var quote := campaign.training_quote(active[0])
	assert_true(DataConvert.to_bool(quote.get("ok")), str(quote))
	_reject_wrong_equipment_account(campaign, active[0])
	assert_true(campaign.start_training(active[0]), campaign.problem)
	assert_eq(campaign.gold(), before_training - DataConvert.to_int(quote["gold"]))
	assert_eq(campaign.snapshot.estate.treasury.balance("base_kit", "equipment"), 0)
	assert_false(campaign.start_training(active[0]), "same job cannot pay twice")
	assert_false(campaign.march("quarry_post"), "training company stays at base")
	var saved := campaign.snapshot.write()
	campaign = StrategicCampaign.load_slot(chapter, RUN, SLOT)
	assert_true(campaign != null and campaign.snapshot.write() == saved)
	if campaign == null:
		return
	var target := campaign.snapshot.turn.minute() + 6 * StrategicTurn.DAY_MINUTES
	while campaign.snapshot.turn.minute() < target:
		var moved := campaign.advance(target - campaign.snapshot.turn.minute())
		assert_true(moved > 0, campaign.problem)
		if moved <= 0:
			return
	assert_true(campaign.snapshot.estate.training_active())
	assert_true(campaign.advance(StrategicTurn.DAY_MINUTES) > 0)
	assert_false(campaign.snapshot.estate.training_active())
	var final := campaign.snapshot.estate.rosters["column"].squads()
	for row: Dictionary in final:
		if row["id"] == active[0]:
			assert_eq(row["kind"], "swordsman")
			assert_eq((row["options"] as Dictionary)["name"], "Fixture Company")
			assert_eq(row["xp"], second_xp[active[0]])
	assert_eq(campaign.snapshot.estate.treasury.base_spends().size(), 1)
	assert_false(campaign.start_training(active[1]), "no second kit was granted")


func test_native_paid_hires_disperse_after_retinue_receipt() -> void:
	var db := NativeFixture.Assault.load_db()
	var state := NativeFixture.Assault.prepare(db)
	var full := StrategicArmyRoster.capture("column", state, 1)
	var ids := PackedInt32Array()
	var reserves := PackedInt32Array()
	for row: Dictionary in full.squads():
		if ids.size() < 5:
			ids.append(DataConvert.to_int(row["id"]))
		elif reserves.size() < 3:
			reserves.append(DataConvert.to_int(row["id"]))
	var request := StoryOperationRequest.make(
		"hire_retinue", "column", NativeFixture.Assault.ID, "target", 1
	)
	var plan := StrategicRetinuePlan.create(
		request, full, ids, reserves, 500, 0, "carried", {"deployed": 5, "reserve": 3}
	)
	assert_false(plan.is_empty())
	var selected := full.subset(Array(ids), 1)
	var bridge := StoryOperationBattle.new()
	assert_true(
		bridge.begin_funded(
			request,
			state,
			db,
			81,
			RUN,
			"hire_retinue",
			{
				"gold": 500,
				"powder": 0,
				"roster": selected,
				"plan_digest": StrategicRetinuePlan.digest(plan)
			}
		),
		bridge.problem
	)
	if bridge.world() == null:
		return
	bridge.step(1)
	assert_true(bridge.queue(AssaultPlayerCommand.hire(2, &"militia")))
	var loss := NativeFixture.finish(bridge, NativeFixture.Assault.MAX_TICKS)
	assert_true(loss != null and not loss.succeeded())
	if loss == null:
		return
	var hires := loss.strategic.paid_recruits()
	assert_eq(hires.size(), 1)
	assert_true(
		(
			(
				DataConvert.to_int(hires[0][3])
				+ DataConvert.to_int(hires[0][4])
				+ DataConvert.to_int(hires[0][5])
			)
			> 0
		)
	)
	var returned := full.after_retinue(loss, plan, 2, 2, true)
	assert_true(returned != null)
	if returned == null:
		return
	assert_eq(
		returned.write()["next_id"],
		full.write()["next_id"],
		"local recruits don't become permanent IDs"
	)
	assert_eq(loss.funding_evidence()["gold_spent"], 100)


func test_native_first_loss_retreat_then_paid_replenish_at_controlled_site() -> void:
	var chapter := _chapter(true)
	assert_empty(chapter.errors)
	var campaign := StrategicCampaign.begin(chapter, RUN, "loss")
	assert_true(campaign != null and campaign.march("river_post"))
	if campaign == null:
		return
	assert_eq(campaign.advance(600), 600)
	var offer := campaign.retinue_offer()
	var defaults: Dictionary = offer["defaults"]
	var ids := PackedInt32Array(defaults["deployed"] as Array)
	assert_true(campaign.configure_retinue(ids, PackedInt32Array(), 100, 0, "carried"))
	assert_true(campaign.fight(91), campaign.problem)
	if campaign.battle == null:
		return
	for i: int in 140:
		if campaign.battle.world().get_winner() != SimWorld.NO_WINNER:
			break
		campaign.battle.step(100)
	assert_true(campaign.finish_battle(), campaign.problem)
	assert_true(campaign.has_pending_defeat())
	if not campaign.has_pending_defeat():
		return
	var quote := campaign.defeat_quote()
	assert_eq(quote["people_open"], 8)
	var plan := campaign.snapshot.estate.retinue_plan.duplicate(true)
	var gold_before_retry := campaign.gold()
	assert_false(campaign.configure_retinue(ids, PackedInt32Array(), 0, 0, "site"))
	assert_true(campaign.retry_battle(94), campaign.problem)
	if campaign.battle == null:
		return
	assert_eq(campaign.snapshot.estate.retinue_plan, plan)
	assert_eq(campaign.gold(), gold_before_retry)
	assert_false(campaign.can_withdraw())
	for i: int in 140:
		if campaign.battle.world().get_winner() != SimWorld.NO_WINNER:
			break
		campaign.battle.step(100)
	assert_true(campaign.finish_battle(), campaign.problem)
	assert_true(campaign.has_pending_defeat())
	assert_false(campaign.retreat(str(quote["token"])))
	assert_true(campaign.retreat(str(campaign.defeat_quote()["token"])), campaign.problem)
	assert_false(DataConvert.to_bool(campaign.recruit_quote().get("ok")), "hostile lost post")
	assert_true(campaign.march("quarry_post"), campaign.problem)
	assert_eq(campaign.advance(720), 720)
	var recruit := campaign.recruit_quote()
	assert_true(DataConvert.to_bool(recruit.get("ok")), str(recruit))
	var gold := campaign.gold()
	assert_true(campaign.recruit_retinue(), campaign.problem)
	assert_eq(campaign.gold(), gold - DataConvert.to_int(recruit["gold"]))
	assert_eq(campaign.snapshot.estate.treasury.base_spends().size(), 1)
	assert_true(campaign.snapshot.pending_request() != null, "cannot bypass unfought battle")
	assert_eq(campaign.snapshot.estate.treasury.active_count(), 0)
	var next := campaign.retinue_offer()
	var picked: Dictionary = next["defaults"]
	assert_true(
		campaign.configure_retinue(
			PackedInt32Array(picked["deployed"] as Array),
			PackedInt32Array(picked["reserve"] as Array),
			0,
			0,
			"site"
		)
	)
	assert_true(campaign.fight(92), campaign.problem)
	if campaign.battle == null:
		return
	assert_true(_fight(campaign), campaign.problem)
	assert_true(campaign.snapshot.story.fact("quarry_stand_held"))


func test_empty_zero_gold_waits_for_actual_dawn_before_friendly_replenishment() -> void:
	var chapter := _chapter(false, true, 0)
	assert_empty(chapter.errors)
	var campaign := StrategicCampaign.begin(chapter, RUN, "empty")
	assert_true(campaign != null)
	if campaign == null:
		return
	assert_eq(campaign.gold(), 0)
	assert_false(
		campaign.march("river_post"),
		"cannot travel into a pending battle without real recruit funds"
	)
	assert_false(campaign.recruit_retinue(), "no friendly supply site here")
	assert_eq(campaign.advance(1440), 1440)
	assert_true(campaign.gold() > 0)
	assert_true(campaign.march("river_post"), campaign.problem)
	assert_eq(campaign.advance(600), 600)
	assert_true(campaign.snapshot.pending_request() != null)
	var quote := campaign.recruit_quote()
	assert_true(DataConvert.to_bool(quote.get("ok")), str(quote))
	assert_true(campaign.recruit_retinue(), campaign.problem)
	assert_eq(campaign.snapshot.estate.treasury.base_spends().size(), 1)
	var rows := campaign.snapshot.estate.rosters["column"].squads()
	assert_eq(rows.size(), 1)
	assert_true(
		campaign.configure_retinue(
			PackedInt32Array([rows[0]["id"]]), PackedInt32Array(), 0, 0, "carried"
		)
	)
	assert_true(campaign.fight(93), campaign.problem)
	if campaign.battle == null:
		return
	assert_true(_fight(campaign), campaign.problem)
	assert_true(campaign.snapshot.story.fact("river_watch_held"))


func test_multiday_retinue_carries_observed_experience_between_native_days() -> void:
	var chapter := _chapter(false, false, 1000, true)
	assert_empty(chapter.errors)
	var campaign := StrategicCampaign.begin(chapter, RUN, "multiday")
	assert_true(campaign != null and campaign.march("river_post"))
	if campaign == null:
		return
	assert_eq(campaign.advance(600), 600)
	var pick: Dictionary = campaign.retinue_offer()["defaults"]
	var ids := PackedInt32Array(pick["deployed"] as Array)
	assert_true(
		campaign.configure_retinue(
			ids, PackedInt32Array(pick["reserve"] as Array), 100, 0, "carried"
		)
	)
	assert_true(campaign.fight(101), campaign.problem)
	if campaign.battle == null:
		return
	for i: int in 40:
		if campaign.battle.world().get_winner() != SimWorld.NO_WINNER:
			break
		campaign.battle.step(100)
	assert_true(campaign.advance_battle_day(102), campaign.problem)
	if campaign.battle == null:
		return
	assert_eq(campaign.battle.local_day(), 3)
	var opening_xp := {}
	for row: Dictionary in campaign.battle.presentation_state().roster:
		opening_xp[DataConvert.to_int(row["id"])] = row["xp"]
		assert_true(DataConvert.to_int(row["xp"]) > 0)
	assert_true(_fight(campaign), campaign.problem)
	if campaign.snapshot.receipt == null:
		return
	assert_true(campaign.snapshot.receipt.strategic.multiday())
	var xp := campaign.snapshot.receipt.strategic.experience()
	assert_false(xp.is_empty())
	for id: int in xp:
		assert_true(opening_xp.has(id))
		assert_true(DataConvert.to_int(xp[id]) > DataConvert.to_int(opening_xp.get(id)))


func _reject_wrong_equipment_account(campaign: StrategicCampaign, id: int) -> void:
	var before := campaign.snapshot
	var candidate := Tx.base_action(before, id, false)
	assert_true(candidate != null)
	if candidate == null:
		return
	var wrong := StrategicTreasury.read(before.estate.treasury.write())
	var state := candidate.estate.base_state.active()
	assert_true(
		wrong.spend_base(
			str(state["id"]),
			{"gold": "player_gold", "equipment": "wrong_kit"},
			{
				"gold": DataConvert.to_int(state["gold"]),
				"equipment": DataConvert.to_int(state["equipment"])
			}
		)
	)
	candidate.estate.treasury = wrong
	assert_true(candidate.write().is_empty(), "signed quote rejects the wrong real kit account")


func test_p8_source_refuses_old_slot_and_hostile_site_stock() -> void:
	var legacy := _chapter(false, false, 1000, false, false, true)
	var old := StrategicCampaign.begin(legacy, RUN, "legacy")
	assert_true(old != null)
	if old == null:
		return
	var bytes := FileAccess.get_file_as_string(Store.slot_path(RUN, "legacy"))
	var chapter := _chapter(false, false, 1000, false, true)
	assert_empty(chapter.errors)
	assert_true(StrategicCampaign.load_slot(chapter, RUN, "legacy") == null)
	assert_eq(FileAccess.get_file_as_string(Store.slot_path(RUN, "legacy")), bytes)
	var campaign := StrategicCampaign.begin(chapter, RUN, "hostile")
	assert_true(campaign != null and campaign.march("river_post"))
	if campaign == null:
		return
	assert_eq(campaign.advance(600), 600)
	var offer := campaign.retinue_offer()
	assert_eq(offer["powder_site"], 0)
	var default: Dictionary = offer["defaults"]
	var active := PackedInt32Array(default["deployed"] as Array)
	var reserve := PackedInt32Array(default["reserve"] as Array)
	assert_false(campaign.configure_retinue(active, reserve, 0, 1, "site"))
	assert_true(campaign.configure_retinue(active, reserve, 0, 1, "carried"))


func test_real_native_wounds_from_selected_originals_merge_without_paid_recruits() -> void:
	var db := NativeFixture.Assault.load_db()
	var state := NativeFixture.Assault.prepare(db)
	var full := StrategicArmyRoster.capture("column", state, 1)
	var ids := PackedInt32Array([1, 2, 3, 8, 10])
	var reserves := PackedInt32Array()
	for row: Dictionary in full.squads():
		if row["id"] not in ids and reserves.size() < 3:
			reserves.append(DataConvert.to_int(row["id"]))
	var request := StoryOperationRequest.make(
		"wounded_retinue", "column", NativeFixture.Assault.ID, "target", 1
	)
	var plan := StrategicRetinuePlan.create(
		request,
		full,
		ids,
		reserves,
		NativeFixture.FIRST_RESERVE,
		0,
		"carried",
		{"deployed": 5, "reserve": 3}
	)
	var selected := full.subset(Array(ids), 1)
	var bridge := StoryOperationBattle.new()
	assert_true(
		bridge.begin_funded(
			request,
			state,
			db,
			110,
			RUN,
			"wounded_retinue",
			{
				"gold": NativeFixture.FIRST_RESERVE,
				"powder": 0,
				"roster": selected,
				"plan_digest": StrategicRetinuePlan.digest(plan)
			}
		),
		bridge.problem
	)
	if bridge.world() == null:
		return
	var bot := NativeFixture.Bot.new(CampaignBattle.scenario(state, db))
	while (
		bridge.world().tick < NativeFixture.Assault.MAX_TICKS
		and bridge.world().get_winner() == SimWorld.NO_WINNER
	):
		var before := bridge.world().tick
		NativeFixture.paid_tick(bridge, bot)
		if bridge.world().tick <= before:
			fail("native owner did not advance")
			return
	var result := bridge.take_result()
	assert_true(result != null)
	if result == null:
		return
	var wounded := 0
	var facts := result.strategic.originals()
	for id: int in facts:
		var fact: Array = facts[id]
		wounded += DataConvert.to_int(fact[4])
	assert_true(result.succeeded())
	assert_eq(wounded, 3, "actual native selected combat wounds")
	var carried := full.after_retinue(result, plan, 2, 2, not result.succeeded())
	assert_true(carried != null)
	if carried == null:
		return
	var chosen_facts := (
		facts if result.succeeded() else StoryOperationRetreat.adjusted_originals(result)
	)
	var actual := 0
	for row: Dictionary in carried.squads():
		var id: int = row["id"]
		if not chosen_facts.has(id):
			continue
		var fact: Array = chosen_facts[id]
		actual += (row["wounded"] as Array).count(4)
		assert_eq(
			(row["wounded"] as Array).count(4),
			DataConvert.to_int(fact[4]) + DataConvert.to_int(fact[5])
		)
	assert_eq(actual, 3, "three confirmed wounded return to the map")
	assert_eq(carried.write()["next_id"], full.write()["next_id"])
