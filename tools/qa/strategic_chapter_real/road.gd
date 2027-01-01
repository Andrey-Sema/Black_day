# gdlint: disable=max-returns
extends Node
## Developer-only continuation of one real, signed evacuation through the expanded
## map. No synthetic opening, seeded offsets, injected purse or direct world writes.
const Orders = preload("res://tools/qa/strategic_chapter_real/road_orders.gd")
const Diagnostics = preload("res://tools/strategic_survey_diagnostics.gd")
const NORTH := [
	"north_track", "river_post", "north_ridge", "quarry_post", "west_road", "reinhard_lands"
]
const SOUTH := [
	"south_track", "river_mill", "south_bank", "quarry_post", "west_road", "reinhard_lands"
]
const LIMIT_TICKS := 60000
const LIMIT_ACTIONS := 160
const ORDER_INTERVAL := 15 * SimWorld.TICK_RATE

var _run: String
var _slot: String
var _route: String
var _level: int
var _policy: String
var _index: int
var _missions: Array[String] = []


func _ready() -> void:
	var args := _args()
	_route = str(args.get("route", "north"))
	_level = -1
	_policy = "scripted"
	_index = 0
	_run = str(args.get("run", ""))
	_slot = str(args.get("slot", "road"))
	if (
		_route not in ["north", "south"]
		or not StoryCatalog.valid_id(_run)
		or not StoryCatalog.valid_id(_slot)
	):
		_log("ERROR", {"stage": "arguments", "problem": "invalid route/run/slot"})
		get_tree().quit(2)
		return
	_log(
		"INPUT",
		{
			"chapter_sha256": FileAccess.get_sha256(StrategicChapter.EXPANDED_PATH),
			"road_sha256": FileAccess.get_sha256(StrategicChapter.LIVE_ROAD_PATH),
			"survey_sha256": FileAccess.get_sha256("res://tools/qa/strategic_chapter_real/road.gd"),
			"policy_sha256":
			FileAccess.get_sha256("res://tools/qa/strategic_chapter_real/road_orders.gd"),
		}
	)
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var chapter := StrategicChapter.load_default(db, true)
	var started := Time.get_ticks_msec()
	if (
		not db.is_valid()
		or not chapter.valid()
		or not NativeBridge.enabled
		or not NativeBridge.available()
	):
		_log("ERROR", {"stage": "catalog/native", "problem": Array(chapter.errors)})
		get_tree().quit(2)
		return
	var ok := _play(chapter, db)
	_log("TOTAL", {"passed": int(ok), "requested": 1, "wall_ms": Time.get_ticks_msec() - started})
	get_tree().quit(0 if ok else 1)


func _args() -> Dictionary:
	var out := {}
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--") and "=" in arg:
			var parts := arg.substr(2).split("=", true, 1)
			out[parts[0]] = parts[1]
	return out


func _play(chapter: StrategicChapter, db: GameDB) -> bool:
	var campaign := StrategicCampaign.load_slot(chapter, _run, _slot)
	if campaign == null:
		return _error("slot", "actual signed evacuation slot refused")
	# Reopen the independent native prologue receipt as well as the signed map.
	# Exact army and resources must match the authenticated transfer, not constants.
	var flow := StoryFlow.new()
	flow.bind(db)
	if not flow.enable_strategic_prologue(_run):
		return _error("opening", "prologue profile refused")
	var manifest := flow.strategic_evacuation()
	var roster: StrategicArmyRoster = campaign.snapshot.estate.rosters.get(chapter.army)
	if manifest == null or roster == null or campaign.snapshot.evacuation == null:
		return _error("opening", "missing authenticated evacuation/army")
	var expected_roster := manifest.roster_for(chapter.army)
	if (
		campaign.snapshot.evacuation.write() != manifest.write()
		or campaign.gold() != manifest.gold
		or campaign.carried_powder() != manifest.powder
		or roster.write() != expected_roster.write()
		or campaign.snapshot.turn.minute() != 0
	):
		return _error("opening", "actual manifest opening mismatch")
	_log(
		"REAL_RESUME",
		{
			"run": _run,
			"slot": _slot,
			"gold": campaign.gold(),
			"powder": campaign.carried_powder(),
			"people": _men(campaign),
			"node": campaign.snapshot.turn.position(chapter.army)
		}
	)

	campaign.challenge = _level
	_missions.clear()
	var way := PackedStringArray(NORTH if _route == "north" else SOUTH)
	var expected: Array[String] = []
	for node: String in way:
		var mission := chapter.mission_at(node)
		if not mission.is_empty():
			expected.append(mission)
	var at := 0
	var started := Time.get_ticks_msec()
	for action in LIMIT_ACTIONS:
		if campaign.snapshot.pending_request() != null:
			if not _battle(campaign):
				return false
			continue
		var encounter := campaign.road_encounter()
		if not encounter.is_empty():
			if not campaign.choose_road_encounter(
				str(encounter["enemy"]), DataConvert.to_int(encounter["at_half"]), "bypass"
			):
				return _error("encounter", campaign.problem)
			_log("REAL_CONTACT", encounter)
			continue
		var offers := campaign.story_offers()
		if not offers.is_empty():
			var offer := offers[0]
			if offer.choices.is_empty() or not campaign.choose_story(offer.id, offer.choices[0]):
				return _error("story", campaign.problem)
			_log("REAL_STORY", {"event": offer.id, "choice": offer.choices[0]})
			continue
		if campaign.at_goal():
			if at < way.size() - 1 or _missions != expected:
				return _error(
					"route",
					(
						"goal reached with unexpected mission sequence: %s vs %s"
						% [_missions, expected]
					)
				)
			_log(
				"ROUTE",
				{
					"goal": true,
					"missions": _missions.duplicate(),
					"minute": campaign.snapshot.turn.minute(),
					"gold": campaign.gold(),
					"people": _men(campaign),
					"wall_ms": Time.get_ticks_msec() - started,
					"retinue": campaign.retinue_offer().get("roster", []),
					"base_offer": campaign.base_offer(),
					"training_candidate": _training_candidate(campaign),
					"run": _run,
					"slot": _slot
				}
			)
			return true
		var turn := campaign.snapshot.turn
		var marching := turn.is_marching(chapter.army)
		var here := str(turn.position(chapter.army).get("node", ""))
		while not marching and at < way.size() and here == way[at]:
			at += 1
		if at >= way.size():
			return _error("route", "all waypoints consumed before goal")
		if not marching and not campaign.march(way[at]):
			return _error("route", campaign.problem)
		# Never charge the remainder of a week after arriving at an intermediate waypoint.
		turn = campaign.snapshot.turn
		var remaining := turn.minutes_until_arrival(chapter.army, way[at])
		var step := remaining if remaining > 0 else 60
		if (
			campaign.advance(step) <= 0
			and campaign.road_encounter().is_empty()
			and campaign.snapshot.pending_request() == null
		):
			return _error("advance", campaign.problem)
	return _error("route", "action budget exceeded")


func _battle(campaign: StrategicCampaign) -> bool:
	var mission := campaign.snapshot.pending_request().mission_id
	var before := _men(campaign)
	var offer := campaign.retinue_offer()
	var recruited := false
	if not DataConvert.to_bool(offer.get("enabled")):
		return _error("retinue", "funded chapter requires a 5+3 offer")
	if not DataConvert.to_bool(offer.get("can_prepare")):
		if not campaign.recruit():
			return _error("retinue", campaign.problem)
		recruited = true
		offer = campaign.retinue_offer()
	var plan: Dictionary = offer.get("defaults", {})
	_select_retinue(campaign, offer, plan)
	_log("REAL_PLAN", {"mission": mission, "plan": plan})
	if not campaign.configure_retinue(
		PackedInt32Array(plan.get("deployed", []) as Array),
		PackedInt32Array(plan.get("reserve", []) as Array),
		DataConvert.to_int(plan.get("gold")),
		DataConvert.to_int(plan.get("powder")),
		str(plan.get("source", ""))
	):
		return _error("prepare", campaign.problem)
	SiegeRefusal.clear()
	if not campaign.fight(1):
		_log("ADMISSION", Diagnostics.probe(campaign, _level))
		return _error("admission:" + mission, campaign.problem)
	var world := campaign.battle.world()
	var observed_seed := world.rng_seed
	var state := campaign.battle.presentation_state()
	var battle_role := "assault" if state.story_assault else "stand"
	if world.siege.scripted != null and not state.story_assault:
		battle_role = ScriptedBattle.GOALS[world.siege.scripted.goal]
	var stats := {"accepted": 0, "refused": 0, "last_refusal": "", "dropped": 0}
	var sent: Dictionary[int, bool] = {}
	var next_order := 0
	var started := Time.get_ticks_msec()
	while world.get_winner() == SimWorld.NO_WINNER and world.tick < LIMIT_TICKS:
		if _policy == "scripted" and world.tick >= next_order:
			Orders.apply(campaign, battle_role, sent, stats)
			next_order = (
				world.tick
				+ (
					5 * SimWorld.TICK_RATE
					if battle_role == "convoy" or (battle_role == "assault" and not sent.has(-50))
					else ORDER_INTERVAL
				)
			)
		var step := mini(StoryOperationBattle.MAX_STEP, LIMIT_TICKS - world.tick)
		if _policy == "scripted":
			step = mini(step, maxi(1, next_order - world.tick))
		var tick := world.tick
		campaign.battle.step(step)
		if (
			world.tick <= tick
			or world.cpp_failed
			or world.cpp_ticks != world.tick
			or not campaign.battle.problem.is_empty()
		):
			return _error(
				"native:" + mission,
				"%s tick=%d native=%d" % [campaign.battle.problem, world.tick, world.cpp_ticks]
			)
	if world.get_winner() == SimWorld.NO_WINNER:
		return _error("deadline:" + mission, "no native terminal verdict at %d" % world.tick)
	var tick_count := world.tick
	var winner := world.get_winner()
	stats["dropped"] = campaign.battle.presentation_runner().live.dropped
	stats["last_drop"] = campaign.battle.presentation_runner().live.last_drop
	var verdict_ms := Time.get_ticks_msec() - started
	var keep_hp := world.siege.keep.hp
	var gate_hp := world.siege.fortress.segments[world.siege.fortress.gate_index].hp
	if not campaign.conclude():
		return _error("receipt:" + mission, campaign.problem)
	var quote := {}
	if campaign.has_pending_defeat():
		quote = campaign.defeat_quote()
		if quote.is_empty() or not campaign.retreat(str(quote.get("token", ""))):
			return _error("retreat:" + mission, campaign.problem)
	var receipt := campaign.snapshot.receipt
	if receipt == null or receipt.request.mission_id != mission or receipt.ticks != tick_count:
		return _error("receipt:" + mission, "mismatched authenticated result")
	_missions.append(mission)
	_log(
		"BATTLE",
		{
			"mission": mission,
			"role": battle_role,
			"actual_seed": observed_seed,
			"ending": receipt.ending,
			"native_ticks": tick_count,
			"winner": winner,
			"keep_hp": keep_hp,
			"gate_hp": gate_hp,
			"before": before,
			"after": _men(campaign),
			"plan": plan,
			"recruited": recruited,
			"remaining_gold": campaign.gold(),
			"retreat": not quote.is_empty(),
			"retreat_quote": quote,
			"funding": receipt.funding_evidence(),
			"orders": stats,
			"wall_ms": verdict_ms,
		}
	)
	if DataConvert.to_int(stats["dropped"]) > 0:
		return _error("dropped_orders:" + mission, "native owner rolled back accepted orders")
	return true


func _men(campaign: StrategicCampaign) -> int:
	var total := 0
	var roster: StrategicArmyRoster = campaign.snapshot.estate.rosters.get(campaign.chapter.army)
	if roster != null:
		for squad: Dictionary in roster.squads():
			total += DataConvert.to_int(squad["fit"]) + (squad["wounded"] as Array).size()
	return total


func _error(stage: String, problem: String) -> bool:
	_log("ERROR", {"stage": stage, "problem": problem})
	return false


func _log(kind: String, row: Dictionary) -> void:
	row["route"] = _route
	row["level"] = _level
	row["seed_index"] = _index
	row["policy"] = _policy
	print("SURVEY %s %s" % [kind, JSON.stringify(row)])


## Actual row selection, from the presented retinue only. Strong ground reserve and
## nonpowder ranged companies when available; use existing policy's paid gold cap.
func _select_retinue(campaign: StrategicCampaign, offer: Dictionary, plan: Dictionary) -> void:
	var melee: Array[Dictionary] = []
	var ranged: Array[Dictionary] = []
	var other: Array[Dictionary] = []
	var db := campaign.chapter.db
	for row: Dictionary in offer.get("roster", []):
		if DataConvert.to_bool(row.get("training_locked")) or DataConvert.to_int(row["fit"]) <= 0:
			continue
		var defn := db.get_unit(StringName(str(row["kind"])))
		if defn.has_tag(&"hero") or defn.has_tag(&"healer") or defn.has_tag(&"specialist"):
			other.append(row)
		elif defn.is_ranged():
			ranged.append(row)
		else:
			melee.append(row)
	var by_strength := func(a: Dictionary, b: Dictionary) -> bool:
		var left := DataConvert.to_int(a["fit"]) * DataConvert.to_int(a["tier"])
		var right := DataConvert.to_int(b["fit"]) * DataConvert.to_int(b["tier"])
		return (
			left > right
			if left != right
			else DataConvert.to_int(a["id"]) < DataConvert.to_int(b["id"])
		)
	melee.sort_custom(by_strength)
	ranged.sort_custom(by_strength)
	other.sort_custom(by_strength)
	var primary: Array[int] = []
	var reserves: Array[int] = []
	for _i in mini(3, melee.size()):
		primary.append(DataConvert.to_int(melee.pop_front()["id"]))
	for _i in mini(2, ranged.size()):
		primary.append(DataConvert.to_int(ranged.pop_front()["id"]))
	var rest: Array[Dictionary] = []
	rest.append_array(melee)
	rest.append_array(ranged)
	rest.append_array(other)
	rest.sort_custom(by_strength)
	while primary.size() < 5 and not rest.is_empty():
		primary.append(DataConvert.to_int(rest.pop_front()["id"]))
	while reserves.size() < 3 and not rest.is_empty():
		reserves.append(DataConvert.to_int(rest.pop_front()["id"]))
	if not primary.is_empty():
		plan["deployed"] = primary
		plan["reserve"] = reserves


func _training_candidate(campaign: StrategicCampaign) -> Dictionary:
	for row: Dictionary in campaign.retinue_offer().get("roster", []):
		var id := DataConvert.to_int(row.get("id"))
		var quote := campaign.training_quote(id)
		if DataConvert.to_bool(quote.get("ok")):
			return {
				"id": id, "fit": row["fit"], "xp": row["xp"], "kind": row["kind"], "quote": quote
			}
	return {}
