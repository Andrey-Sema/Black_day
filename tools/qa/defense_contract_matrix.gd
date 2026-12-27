extends SceneTree
## Small ownership stress matrix. Uses the actual campaign admission, tick, replay and
## settlement entry points, never a mirrored defense. Success means the observed stages
## match the manifest, not that the defender won. Test funding is labelled per case.
## godot --headless --path . -s res://tools/qa/defense_contract_matrix.gd -- [--case=NAME]

const Play = preload("res://tools/act1_play.gd")
const ReplayCheck = preload("res://tools/act1_defense_replay.gd")
const CASES: Array[Dictionary] = [
	{"id": "normal-reserve", "scene": "raven_keep", "challenge": 0},
	{"id": "easy-barn", "scene": "bellfoundry", "challenge": -1},
	{"id": "normal-short-route", "scene": "pale_bridge", "challenge": 0, "shift": -1},
	{
		"id": "hard-day-and-raid",
		"scene": "salt_road",
		"challenge": 1,
		"days": 3,
		"enemy_percent": 30,
		"raid": true,
	},
	{"id": "foreign-seed-control", "scene": "raven_keep", "challenge": 0, "bad_seed": true},
]

var _generation: int = 88000


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var requested := ""
	if args.size() == 1 and args[0].begins_with("--case=") and args[0].length() > 7:
		requested = args[0].trim_prefix("--case=")
	elif not args.is_empty():
		printerr("usage: defense_contract_matrix.gd -- [--case=NAME]")
		quit(2)
		return
	var checked := 0
	var passed := 0
	for fixture: Dictionary in CASES:
		if not requested.is_empty() and fixture["id"] != requested:
			continue
		checked += 1
		var problem := _case(fixture)
		if problem.is_empty():
			passed += 1
		else:
			printerr("%s: %s" % [fixture["id"], problem])
	if checked == 0:
		printerr("unknown matrix case: " + requested)
		quit(2)
		return
	print("Defense contract matrix: %d/%d case expectations met" % [passed, checked])
	quit(0 if checked == passed else 1)


func _case(fixture: Dictionary) -> String:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	if not db.is_valid():
		return "game data is invalid"
	var pct := DataConvert.to_int(fixture.get("enemy_percent", 100))
	if pct != 100:
		# The same thin-purse test technique as test_session_story_routes.gd. It
		# reaches a later morning without claiming it is ordinary balance.
		var rules := db.rules.director
		for level in rules.challenge_budget_percent.size():
			rules.challenge_budget_percent[level] = maxi(
				1, rules.challenge_budget_percent[level] * pct / 100
			)
		db.rules.events.hard_enemy_gold = db.rules.events.hard_enemy_gold * pct / 100
	var scene := str(fixture["scene"])
	var state := Play.new(db)._story_from_predecessor(scene).prepare(db, scene)
	if state == null:
		return "the campaign did not prepare the scene"
	ChallengeLevel.choose(state, DataConvert.to_int(fixture["challenge"]))
	state.days_before = maxi(0, state.days_before + DataConvert.to_int(fixture.get("shift", 0)))
	StoryBot.prepare(db, state)
	if DataConvert.to_bool(fixture.get("bad_seed", false)):
		# Intentionally foreign identity, not a refusal of a valid campaign.
		state.seed_value += 1
		var report := _battle(db, state, false)
		_print_row(fixture, report)
		return _check_rejection(report)
	return _play_case(db, state, fixture)


func _play_case(db: GameDB, state: CampaignState, fixture: Dictionary) -> String:
	var days := DataConvert.to_int(fixture.get("days", 1))
	var raided := false
	for index in days:
		var report := _battle(db, state, false)
		_print_row(fixture, report)
		if not _completed(report):
			return "day %d did not complete on C++" % state.day
		if index + 1 == days:
			break
		if state.phase != CampaignState.Phase.NIGHT:
			return "the fixture did not reach the next night"
		if CampaignBattle.raid_due(state):
			raided = true
			report = _battle(db, state, true)
			_print_row(fixture, report)
			if not _completed(report):
				return "night %d did not complete on C++" % state.day
		state.ransom()
		if not state.advance():
			return "the campaign did not advance after settlement"
		StoryBot.prepare(db, state)
	return (
		"the fixture did not reach a night raid"
		if fixture.get("raid", false) and not raided
		else ""
	)


func _battle(db: GameDB, state: CampaignState, raid: bool) -> Dictionary:
	var row := {
		"day": state.day,
		"phase": "raid" if raid else "daylight",
		"admission": "not_run",
		"execution": "not_run",
		"replay": "not_run",
		"settlement": "not_run",
		"outcome": "none",
		"tick": 0,
		"native_ticks": 0,
		"detail": "",
	}
	if not CampaignBattle.begin(state, raid):
		row["detail"] = "the campaign did not begin the battle"
		return row
	var source := CampaignBattle.scenario(state, db)
	var world := BattleSetup.from_replay(db, source)
	if world == null:
		row["detail"] = "the campaign did not build a world"
		return row
	var runner := SimRunner.new(world, false)
	_generation += 1
	SiegeRefusal.clear()
	if not runner.begin_defense(state, _generation):
		row["admission"] = "refused"
		row["detail"] = SimRoute.refusal(world, true)
		return row
	row["admission"] = "admitted"
	return _exercise(db, state, source, runner, row)


func _exercise(
	db: GameDB, state: CampaignState, source: Replay, runner: SimRunner, row: Dictionary
) -> Dictionary:
	var world := runner.world
	var problem := Play.new(db)._run(
		runner, world.siege.assault_end + Play.SLACK_TICKS, null, null, null
	)
	row["tick"] = world.tick
	row["native_ticks"] = world.cpp_ticks
	if not problem.is_empty() or world.cpp_failed or world.cpp_ticks != world.tick:
		row["execution"] = "incomplete"
		row["detail"] = problem if not problem.is_empty() else "not all ticks used the C++ owner"
		return row
	var problems := world.validate()
	if not problems.is_empty():
		row["execution"] = "invalid_world"
		row["detail"] = problems[0]
		return row
	row["execution"] = "completed"
	row["outcome"] = "held" if world.get_winner() == 0 else "lost"
	_generation += 1
	problem = ReplayCheck.verify(state, source, world, _generation)
	row["replay"] = "verified" if problem.is_empty() else "failed"
	if not problem.is_empty():
		row["detail"] = problem
		return row
	if not runner.live.settle(state, world):
		row["settlement"] = "refused"
		row["detail"] = "the campaign refused the native receipt"
		return row
	row["settlement"] = "applied"
	return row


static func _completed(row: Dictionary) -> bool:
	return (
		row["admission"] == "admitted"
		and row["execution"] == "completed"
		and row["replay"] == "verified"
		and row["settlement"] == "applied"
	)


static func _check_rejection(row: Dictionary) -> String:
	if (
		row["admission"] == "refused"
		and "campaign seed " in str(row["detail"])
		and row["tick"] == 0
		and row["native_ticks"] == 0
		and row["execution"] == "not_run"
		and row["replay"] == "not_run"
		and row["settlement"] == "not_run"
	):
		return ""
	return "the identity guard did not refuse the foreign seed at t0"


static func _print_row(fixture: Dictionary, row: Dictionary) -> void:
	for field: String in ["id", "scene", "challenge", "shift", "enemy_percent", "bad_seed"]:
		if fixture.has(field):
			row[field] = fixture[field]
	row["enemy_percent"] = fixture.get("enemy_percent", 100)
	print("DEFENSE_MATRIX " + JSON.stringify(row))
