# gdlint: disable=max-returns
extends Node
## Developer-only native survey through the signed strategic campaign, not a
## manual-play claim. Run each route/difficulty/policy in an isolated profile:
## godot --headless --path . res://tools/strategic_survey.tscn -- \
##   --route=north --level=0 --policy=idle --count=20
## --policy=scripted uses sparse public orders, no bot oracle, no direct world writes.
## --chapter/--road allow an off-tree authoring draft without touching game data.
## Pairs use equal seed offsets; every BATTLE line is a real signed verdict.
const Orders = preload("res://tools/strategic_survey_orders.gd")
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
const SEED_STRIDE := 1009

var _run: String
var _route: String
var _level: int
var _policy: String
var _index: int
var _missions: Array[String] = []


func _ready() -> void:
	var args := _args()
	_route = str(args.get("route", "north"))
	_level = str(args.get("level", "0")).to_int()
	_policy = str(args.get("policy", "idle"))
	var count := str(args.get("count", "20")).to_int()
	var start := str(args.get("start", "0")).to_int()
	if (
		_route not in ["north", "south"]
		or _level not in [-1, 0]
		or _policy not in ["idle", "scripted"]
	):
		print("SURVEY invalid route/level/policy")
		get_tree().quit(2)
		return
	if count < 1 or count > 20 or start < 0 or start + count > 20:
		print("SURVEY invalid seed interval")
		get_tree().quit(2)
		return
	var chapter_path := str(args.get("chapter", StrategicChapter.EXPANDED_PATH))
	var raw: Variant = DataConvert.parse_json(FileAccess.get_file_as_string(chapter_path))
	var road_path := str(args.get("road", StrategicChapter.LIVE_ROAD_PATH))
	if not raw is Dictionary or not (raw as Dictionary).get("entries") is Array:
		get_tree().quit(2)
		return
	if FileAccess.file_exists(road_path):
		raw["live_road"] = DataConvert.parse_json(FileAccess.get_file_as_string(road_path))
	_log(
		"INPUT",
		{
			"chapter_sha256": FileAccess.get_sha256(chapter_path),
			"road_sha256": FileAccess.get_sha256(road_path),
			"survey_sha256": FileAccess.get_sha256("res://tools/strategic_survey.gd"),
			"policy_sha256": FileAccess.get_sha256("res://tools/strategic_survey_orders.gd"),
			"diagnostics_sha256":
			FileAccess.get_sha256("res://tools/strategic_survey_diagnostics.gd")
		}
	)
	_run = "p6_survey_%d" % OS.get_process_id()
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var ok := 0
	var started := Time.get_ticks_msec()
	for index in range(start, start + count):
		_index = index
		var chapter := _seeded(raw as Dictionary, db, index)
		if chapter.valid() and _play(chapter):
			ok += 1
		elif not chapter.valid():
			_log("ERROR", {"stage": "catalog", "problem": Array(chapter.errors)})
	_log(
		"TOTAL",
		{
			"passed": ok,
			"requested": count,
			"first_seed": start,
			"wall_ms": Time.get_ticks_msec() - started
		}
	)
	get_tree().quit(0 if ok == count else 1)


func _args() -> Dictionary:
	var out := {}
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--") and "=" in arg:
			var parts := arg.substr(2).split("=", true, 1)
			out[parts[0]] = parts[1]
	return out


func _seeded(raw: Dictionary, db: GameDB, index: int) -> StrategicChapter:
	var recipe := raw.duplicate(true)
	for row: Dictionary in recipe["entries"]:
		row["seed"] = DataConvert.to_int(row["seed"]) + index * SEED_STRIDE
	return StrategicChapter.parse(JSON.stringify(recipe), db)


func _play(chapter: StrategicChapter) -> bool:
	var slot := "%s_l%d_%s_%d" % [_route, _level + 1, _policy, _index]
	var campaign := StrategicCampaign.begin(chapter, _run, slot)
	if campaign == null:
		return _error("slot", "campaign refused")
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
			continue
		var offers := campaign.story_offers()
		if not offers.is_empty():
			var offer := offers[0]
			if offer.choices.is_empty() or not campaign.choose_story(offer.id, offer.choices[0]):
				return _error("story", campaign.problem)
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
					"wall_ms": Time.get_ticks_msec() - started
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
