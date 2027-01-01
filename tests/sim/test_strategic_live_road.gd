extends TestCase
## The optional P5 path, with fixed scenario times and stock unrelated to balance.
## Every public decision here goes through the same guarded signed slot as the UI.

const RUN := "test_road"
const Store = preload("res://src/core/story_campaign_checkpoint.gd")
const Tx = preload("res://src/core/story_strategic_transactions.gd")
const Road = preload("res://src/core/story_strategic_transactions_road.gd")
const FOE := "union_riders"
const PLAYER := "column"
const GOLD_ACCOUNT := "player_gold"
const FOE_ACCOUNT := "union_gold"
const SLOTS: Array[String] = [
	"scout",
	"freight",
	"contact",
	"idle",
	"node",
	"goal",
	"seeded",
	"pursuit",
	"goal_fight",
	"goal_pause"
]
var _db: GameDB


func before_each() -> void:
	_db = GameDB.load_default(SimWorld.TICK_RATE)


func after_each() -> void:
	for slot: String in SLOTS:
		_remove(slot)


static func _remove(slot: String) -> void:
	var path := ProjectSettings.globalize_path(Store.slot_path(RUN, slot))
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)


func _source() -> Dictionary:
	var data: Dictionary = DataConvert.parse_json(
		FileAccess.get_file_as_string(StrategicChapter.PATH)
	)
	data.erase("retinue")
	data["stocks"][GOLD_ACCOUNT] = {"gold": 100, "powder": 3, "supplies": 1}
	data["stocks"][FOE_ACCOUNT] = {"gold": 20, "powder": 2}
	data["stocks"]["river_stock"] = {"powder": 19, "supplies": 7}
	data["live_road"] = {
		"pursuers": [FOE],
		"scout_minutes": 5,
		"scout_memory_minutes": 8,
		"pursuit_horizon_minutes": 20,
		"convoy_capacity": {"powder": 10, "supplies": 5},
	}
	for road: Dictionary in data["roads"]:
		road["minutes"] = 10
	data["orders"] = []
	return data


func _make(data: Dictionary) -> StrategicChapter:
	var chapter := StrategicChapter.parse(JSON.stringify(data), _db)
	assert_empty(chapter.errors)
	return chapter


func _open(data: Dictionary, slot: String) -> StrategicCampaign:
	var campaign := StrategicCampaign.begin(_make(data), RUN, slot)
	assert_true(campaign != null, "open signed slot " + slot)
	return campaign


static func _save_text(slot: String) -> String:
	return FileAccess.get_file_as_string(Store.slot_path(RUN, slot))


func test_scout_waits_for_its_result_and_shows_only_last_observation() -> void:
	var data := _source()
	var run := _open(data, "scout")
	if run == null:
		return
	assert_true(run.road_enabled())
	assert_true(run.road_intel().is_empty(), "pursuit orders are not sighted positions")
	assert_true(run.scout_road(), run.problem)
	assert_eq(run.road_scout()["due_minute"], 5)
	assert_false(run.scout_road(), "do not dispatch twice")
	assert_false(run.march("river_mill"), "scouts return to this position")
	assert_eq(run.advance(4), 4)
	var pending := run.snapshot.road_record()
	run = StrategicCampaign.load_slot(run.chapter, RUN, "scout")
	assert_true(run != null)
	if run == null:
		return
	assert_eq(run.snapshot.road_record(), pending)
	assert_true(run.road_intel().is_empty())
	assert_eq(run.advance(100), 1, "report cuts clock at the authored due minute")
	assert_eq(run.road_scout()["observation_minute"], 5)
	var heard: Dictionary = run.road_intel()[FOE]
	assert_eq(heard["node"], "river_mill")
	assert_eq(heard["source"], "scout")
	assert_eq(heard["age"], 0)
	assert_eq(heard["stale"], false)
	assert_eq(heard["eta_minutes"], -1)
	assert_eq(run.advance(8), 8)
	var stale: Dictionary = run.road_intel()[FOE]
	assert_eq(stale["node"], "river_mill")
	assert_eq(stale["age"], 8)
	assert_eq(stale["stale"], true)


func test_convoy_load_and_unload_moves_existing_stock_only() -> void:
	var data := _source()
	data["armies"][0]["node"] = "river_post"
	var run := _open(data, "freight")
	if run == null:
		return
	assert_eq(run.road_convoy()["can_transfer"], true)
	var opening := run.snapshot
	var stale := Road.step(
		opening, {"kind": "transfer", "resource": "powder", "amount": 3, "load": true}
	)
	assert_true(stale != null)
	assert_true(run.transfer_road_convoy("powder", 7, true), run.problem)
	assert_true(run.transfer_road_convoy("supplies", 4, true), run.problem)
	var after_loading := _save_text("freight")
	assert_true(Store.save_strategic_slot(RUN, "freight", stale) != OK, "refuse stale action")
	assert_false(run.transfer_road_convoy("powder", 1, true), "capacity enforced")
	assert_false(run.transfer_road_convoy("gold", 1, true), "gold is not cargo")
	assert_false(run.transfer_road_convoy("powder", -1, true), "no negative transfer")
	assert_eq(_save_text("freight"), after_loading)
	assert_eq(run.gold(), 100)
	var view := run.road_convoy()
	assert_eq(view["carried"], {"powder": 10, "supplies": 5})
	assert_eq(view["stock"], {"powder": 12, "supplies": 3})
	assert_true(run.transfer_road_convoy("powder", 4, false), run.problem)
	view = run.road_convoy()
	assert_eq(view["carried"], {"powder": 6, "supplies": 5})
	assert_eq(view["stock"], {"powder": 16, "supplies": 3})
	var reopened := StrategicCampaign.load_slot(run.chapter, RUN, "freight")
	assert_true(reopened != null and reopened.road_convoy() == view)
	assert_true(run.march("river_mill"), run.problem)
	assert_eq(run.road_convoy()["can_transfer"], false, "a queued march is not at the warehouse")
	assert_false(run.transfer_road_convoy("powder", 1, false))


func test_confirmed_road_withdrawal_captures_exact_cargo_once() -> void:
	var data := _source()
	data["goal"] = "river_mill"
	data["orders"] = [
		{"id": "cross", "minute": 3, "army": FOE, "route": ["river_mill", "west_fork"]}
	]
	var run := _open(data, "contact")
	if run == null:
		return
	var people: Dictionary = run.snapshot.estate.rosters[PLAYER].write()
	assert_true(run.march("river_mill"), run.problem)
	assert_eq(run.advance(100), 7)
	var offer := run.road_encounter()
	assert_eq(offer.get("at_half"), 13)
	assert_eq(offer.get("from"), "west_fork")
	assert_eq(offer.get("to"), "river_mill")
	assert_eq(offer.get("choices"), ["bypass", "withdraw"])
	assert_eq(offer.get("cargo_lost"), {"powder": 3, "supplies": 1})
	var before := _save_text("contact")
	assert_eq(run.advance(10), 0)
	assert_false(run.choose_road_encounter(FOE, 14, "withdraw"))
	assert_false(run.choose_road_encounter(FOE, 13, "battle"), "no invented edge battlefield")
	assert_eq(_save_text("contact"), before)
	run = StrategicCampaign.load_slot(run.chapter, RUN, "contact")
	assert_true(run != null and run.road_encounter() == offer)
	if run == null:
		return
	assert_true(run.choose_road_encounter(FOE, 13, "withdraw", "west_fork"), run.problem)
	assert_true(run.road_encounter().is_empty())
	var treasury := run.snapshot.estate.treasury
	assert_eq(treasury.balance(GOLD_ACCOUNT, "powder"), 0)
	assert_eq(treasury.balance(GOLD_ACCOUNT, "supplies"), 0)
	assert_eq(treasury.balance(FOE_ACCOUNT, "powder"), 5)
	assert_eq(treasury.balance(FOE_ACCOUNT, "supplies"), 1)
	assert_eq(run.gold(), 100)
	assert_eq(run.snapshot.estate.rosters[PLAYER].write(), people)
	var settled := _save_text("contact")
	assert_false(run.choose_road_encounter(FOE, 13, "withdraw", "west_fork"))
	assert_eq(_save_text("contact"), settled)


func test_a_same_minute_contact_is_saved_and_passage_is_not_charged() -> void:
	var data := _source()
	data["armies"][1]["node"] = "west_fork"
	var run := _open(data, "idle")
	if run == null:
		return
	var before := _save_text("idle")
	assert_eq(run.advance(10), 0, "contact interrupts at the current minute")
	assert_true(before != _save_text("idle"), "zero elapsed may commit a real contact")
	var offer := run.road_encounter()
	assert_eq(offer.get("node"), "west_fork")
	assert_eq(offer.get("at_half"), 0)
	assert_false("battle" in (offer.get("choices", []) as Array))
	assert_true(run.choose_road_encounter(FOE, 0, "bypass"), run.problem)
	assert_eq(run.carried_powder(), 3)
	assert_eq(run.advance(3), 3)
	assert_true(run.road_encounter().is_empty(), "no repeat while still in contact")


func test_a_node_contact_uses_the_existing_permit() -> void:
	var data := _source()
	data["armies"][0]["node"] = "river_post"
	data["permits"]["river_watch"]["amounts"] = {"gold": 17, "powder": 5}
	data["armies"][1]["node"] = "west_fork"
	data["orders"] = [
		{"id": "approach", "minute": 2, "army": FOE, "route": ["west_fork", "river_post"]}
	]
	var run := _open(data, "node")
	if run == null:
		return
	assert_eq(run.advance(100), 12)
	var offer := run.road_encounter()
	assert_eq(offer.get("node"), "river_post")
	assert_true("battle" in (offer.get("choices", []) as Array))
	assert_false(run.choose_road_encounter(FOE, 24, "bypass"))
	assert_eq(offer.get("withdraw_to"), ["west_fork"], "unfought hold is not a safe exit")
	assert_false(run.choose_road_encounter(FOE, 24, "withdraw", "quarry_post"))
	assert_true(run.choose_road_encounter(FOE, 24, "battle"), run.problem)
	var request := run.snapshot.pending_request()
	assert_true(request != null)
	if request == null:
		return
	assert_eq(request.mission_id, "river_watch")
	assert_eq(request.node_id, "river_post")
	assert_true(run.road_encounter().is_empty())
	assert_eq(run.gold(), 100, "native admission has not reserved a purse yet")
	run = StrategicCampaign.load_slot(run.chapter, RUN, "node")
	assert_true(run != null and request.same_as(run.snapshot.pending_request()))
	if run == null or not NativeBridge.enabled or not NativeBridge.available():
		return
	assert_true(run.fight(107), run.problem)
	if run.battle == null:
		return
	assert_eq(run.gold(), 83, "only the declared native admission reserves funds")
	run.battle.step(20)
	assert_eq(run.battle.world().cpp_ticks, 20)
	assert_true(run.suspend(), run.problem)


func test_optional_envelope_and_strict_policy() -> void:
	var data := _source()
	var live := _make(data).open(RUN, "format")
	assert_true(live != null)
	if live == null:
		return
	var encoded := Store.encode_strategic(RUN, "format", live)
	var wire: Dictionary = DataConvert.parse_json(encoded)
	var payload: Dictionary = wire["payload"]
	assert_eq(DataConvert.to_int(payload["version"]), Store.LIVE_ROAD_VERSION)
	assert_true(Store.decode_strategic(encoded, RUN, "format", live.turn.road_map()) != null)
	var tampered := live.write()
	(tampered["live_road"] as Dictionary)["due_minute"] = -5
	assert_true(StoryStrategicSnapshot.read(live.turn.road_map(), tampered) == null)
	tampered = live.write()
	tampered.erase("live_road")
	assert_true(StoryStrategicSnapshot.read(live.turn.road_map(), tampered) == null)
	for bad: Variant in [null, {"typo": true}, {"pursuers": ["nonexistent"]}]:
		data["live_road"] = bad
		assert_false(StrategicChapter.parse(JSON.stringify(data), _db).valid())
	data.erase("live_road")
	var old := _make(data).open(RUN, "old")
	assert_true(old != null)
	if old != null:
		assert_false(old.write().has("live_road"))
		assert_true(old.turn.encounter_rules().is_empty())


func test_goal_stops_at_a_contact_until_the_player_resolves_it() -> void:
	var data := _source()
	data["armies"][0]["node"] = "quarry_post"
	data["armies"][1]["node"] = "reinhard_lands"
	var run := _open(data, "goal")
	if run == null:
		return
	assert_true(run.march("reinhard_lands"), run.problem)
	assert_eq(run.advance(100), 10)
	assert_eq(run.road_encounter().get("node"), "reinhard_lands")
	assert_false(run.at_goal(), "contact must be resolved before reaching the goal")
	assert_true(run.choose_road_encounter(FOE, 20, "bypass"), run.problem)
	assert_true(run.at_goal())


func test_end_week_stops_at_arrival_before_a_later_known_chase() -> void:
	var data := _source()
	data["goal"] = "river_mill"
	data["armies"][1]["node"] = "west_fork"
	data["live_road"]["pursuit_delay_minutes"] = 4
	var run := _open(data, "goal_pause")
	if run == null:
		return
	assert_true(run.march("river_mill"), run.problem)
	assert_eq(run.advance(1), 0)
	assert_true(run.choose_road_encounter(FOE, 0, "bypass"), run.problem)
	assert_eq(run.advance(StrategicTurn.WEEK_MINUTES), 10)
	assert_eq(run.snapshot.turn.minute(), 10)
	assert_true(run.road_encounter().is_empty(), "pursuers still on the road")
	assert_true(run.at_goal())
	run = StrategicCampaign.load_slot(run.chapter, RUN, "goal_pause")
	assert_true(run != null and run.at_goal())
	if run == null:
		return
	assert_eq(run.advance(StrategicTurn.WEEK_MINUTES), 4, "calendar can resume from the goal")
	assert_eq(run.road_encounter().get("node"), "river_mill")
	assert_false(run.at_goal())


func test_goal_at_an_authored_operation_is_not_yet_complete() -> void:
	var data := _source()
	data["goal"] = "river_post"
	var run := _open(data, "goal_fight")
	if run == null:
		return
	assert_true(run.march("river_post"), run.problem)
	assert_eq(run.advance(100), 10)
	assert_true(run.snapshot.pending_request() != null)
	assert_false(run.at_goal())


func test_witnessed_chase_is_one_observed_road_and_the_estimate_expires() -> void:
	var data := _source()
	data["armies"][1]["node"] = "west_fork"
	data["live_road"]["pursuit_delay_minutes"] = 4
	var run := _open(data, "pursuit")
	if run == null:
		return
	assert_true(run.road_intel().is_empty())
	assert_true(run.march("river_mill"), run.problem)
	assert_eq(run.advance(1), 0)
	assert_true(run.choose_road_encounter(FOE, 0, "bypass"), run.problem)
	var known: Dictionary = run.road_intel()[FOE]
	assert_false(known.has("pursuit_to"), "no witness until the player actually leaves")
	run = StrategicCampaign.load_slot(run.chapter, RUN, "pursuit")
	assert_true(run != null)
	if run == null:
		return
	assert_eq(run.snapshot.turn.position(PLAYER), {"node": "west_fork"})
	assert_true(
		run.snapshot.turn.is_marching(PLAYER), "bypass preserves a queued zero-minute march"
	)
	var saved := _save_text("pursuit")
	assert_false(run.march("river_mill"), "advance the existing order, do not reissue it")
	assert_eq(_save_text("pursuit"), saved)
	assert_eq(run.advance(1), 1)
	known = run.road_intel()[FOE]
	assert_eq(known.get("pursuit_to"), "river_mill")
	assert_eq(known.get("pursuit_age"), 1)
	assert_eq(known.get("eta_minutes"), 13)
	run = StrategicCampaign.load_slot(run.chapter, RUN, "pursuit")
	assert_true(run != null)
	if run == null:
		return
	var persisted: Dictionary = run.road_intel()[FOE]
	assert_eq(persisted, known)
	assert_eq(run.advance(7), 7)
	assert_eq(run.snapshot.turn.position(FOE).get("to"), "river_mill", "one actual chase edge")
	var expired: Dictionary = run.road_intel()[FOE]
	assert_false(expired.has("pursuit_to"))
	assert_eq(expired["node"], "west_fork", "map still shows the last known node")
	assert_eq(expired["stale"], true)
	assert_eq(expired["eta_minutes"], -1)


func test_seeded_turns_conserve_people_and_resources_00_to_24() -> void:
	_sequences(0)


func test_seeded_turns_conserve_people_and_resources_25_to_49() -> void:
	_sequences(25)


func test_seeded_turns_conserve_people_and_resources_50_to_74() -> void:
	_sequences(50)


func test_seeded_turns_conserve_people_and_resources_75_to_99() -> void:
	_sequences(75)


func _sequences(start: int) -> void:
	for seed: int in range(start, start + 25):
		_run_sequence(seed)
		_remove("seeded")


func _run_sequence(seed: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 41250 + seed
	var data := _source()
	data["armies"][0]["node"] = "river_mill"
	(data["holdings"]["sites"] as Array).append(
		{
			"id": "test_store",
			"node": "river_mill",
			"title": "player",
			"controller": "player",
			"stock": "test_stock",
			"yields": []
		}
	)
	data["stocks"]["test_stock"] = {"powder": 19, "supplies": 7}
	data["armies"][1]["node"] = "west_fork"
	var delay := rng.randi_range(1, 8)
	data["orders"] = [
		{"id": "cross", "minute": delay, "army": FOE, "route": ["west_fork", "river_mill"]}
	]
	for road: Dictionary in data["roads"]:
		road["minutes"] = rng.randi_range(11, 23)
	var run := _open(data, "seeded")
	if run == null:
		return
	var baseline := _totals(run)
	var roster := run.snapshot.estate.rosters[PLAYER].write()
	_move_stock(run, rng)
	var wants_scout := (rng.randi() % 2) == 0
	if wants_scout:
		assert_true(run.scout_road(), run.problem)
		assert_eq(run.advance(100), 5)
		var report: Dictionary = run.road_intel().get(FOE, {})
		assert_eq(report.get("source"), "scout")
	else:
		assert_true(run.road_intel().is_empty(), "unseen before contact")
	assert_true(run.march("west_fork"), run.problem)
	var one_step := Tx.advance(run.snapshot, 100)
	for i in 32:
		if not run.road_encounter().is_empty():
			break
		run.advance(rng.randi_range(1, 6))
	assert_true(one_step != null, "whole step " + str(seed))
	if one_step == null:
		return
	assert_true(one_step.write() == run.snapshot.write(), "partitioned sequence " + str(seed))
	var offer := run.road_encounter()
	assert_true(not offer.is_empty(), "expected cross " + str(seed))
	if offer.is_empty():
		return
	var reopened := StrategicCampaign.load_slot(run.chapter, RUN, "seeded")
	assert_true(reopened != null and reopened.road_encounter() == offer, "reopen " + str(seed))
	if reopened == null:
		return
	run = reopened
	var choice := "withdraw" if (rng.randi() % 2) == 0 else "bypass"
	var at_half := DataConvert.to_int(offer["at_half"])
	var before := _save_text("seeded")
	assert_false(run.choose_road_encounter(FOE, at_half + 1, choice), "wrong token")
	assert_eq(_save_text("seeded"), before, "refusal leaves exact bytes")
	assert_true(run.choose_road_encounter(FOE, at_half, choice), run.problem)
	assert_eq(_totals(run), baseline, "gold/powder/supplies across every account")
	assert_eq(run.snapshot.estate.rosters[PLAYER].write(), roster, "no travel-created people")
	var finalized := _save_text("seeded")
	assert_false(run.choose_road_encounter(FOE, at_half, choice), "no replay")
	assert_eq(_save_text("seeded"), finalized)


func _move_stock(run: StrategicCampaign, rng: RandomNumberGenerator) -> void:
	for resource: String in ["powder", "supplies"]:
		var view := run.road_convoy()
		var can_load := mini(
			DataConvert.to_int(view["stock"][resource]),
			(
				DataConvert.to_int(view["capacity"][resource])
				- DataConvert.to_int(view["carried"][resource])
			)
		)
		var loaded := rng.randi_range(1, can_load)
		assert_true(run.transfer_road_convoy(resource, loaded, true), run.problem)
		var unloaded := rng.randi_range(1, loaded)
		assert_true(run.transfer_road_convoy(resource, unloaded, false), run.problem)


static func _totals(run: StrategicCampaign) -> Dictionary:
	var result := {"gold": 0, "powder": 0, "supplies": 0, "equipment": 0}
	var treasury := run.snapshot.estate.treasury
	for account: String in treasury.write()["seed_balances"]:
		for resource: String in result:
			result[resource] += treasury.balance(account, resource)
	return result
