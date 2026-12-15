extends "res://tools/siege_baseline/contact_parity.gd"
## Floodgate is a daytime campaign turn with night visibility, not a raid.
## Compare the authored result and use a separate one-field sight control.
const MISSION := "floodgate_watch"
const SEED := 40925
const CHECKPOINT := 926
var _observed := {}


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if not NativeBridge.enabled or not NativeBridge.available():
		printerr("Matching native owner required")
		quit(2)
		return
	_db = GameDB.load_default(20)
	var row := {}
	if args.is_empty():
		row = _watch()
	elif args == PackedStringArray(["--sight-control"]):
		row = _control()
	else:
		row = {"error": "unknown argument"}
	print("WATCH_QA ", JSON.stringify(row))
	quit(int(row.has("error")))


func _profile() -> StoryProfile:
	var p := Trials.start_profile(_db, MISSION)
	return p if p != null and p.prepare(_db, MISSION) != null else null


func _watch() -> Dictionary:
	var p := _profile()
	if p == null:
		return {"error": "story"}
	var save := StoryCodec.encode(p)
	var path := "res://tools/bench/scenarios/raven_keep_contact.json"
	var cfg: Dictionary = DataConvert.parse_json(FileAccess.get_file_as_string(path))
	cfg.name = MISSION
	cfg.battle.skip_to_tick = CHECKPOINT
	cfg.battle.warmup_s = 0
	cfg.battle.measure_s = 30
	cfg.erase("journal")
	_ca = BenchConfig.parse(JSON.stringify(cfg), path.get_base_dir())
	_cb = BenchConfig.parse(JSON.stringify(cfg), path.get_base_dir())
	if not _ca.is_valid() or not _cb.is_valid():
		return {"error": "fixture"}
	_ca.journal.seed = SEED
	_cb.journal.seed = SEED
	var row := _compare(MISSION, save)
	row.seed = SEED
	row.sight = _observed
	row.save_sha256 = save.sha256_text()
	return row


func _verify() -> Dictionary:
	var issue := super._verify()
	if not issue.is_empty():
		return issue
	var v := _right.world
	var a := _w
	if a.tick == 0 and (not _starts(a) or not _starts(v)):
		return {"error": "unrecognized night without raid"}
	if a.tick in [925, CHECKPOINT]:
		var soldier := a.get_squad(6)
		var mirror := v.get_squad(6)
		if soldier == null or mirror == null or soldier.def.id != &"archer":
			return {"error": "unexpected watcher"}
		if soldier.target_squad_id != mirror.target_squad_id:
			return {"error": "wrong projected sight", "tick": a.tick}
		if a.tick == CHECKPOINT and soldier.target_squad_id != -1:
			return {"error": "night watcher acquired a target"}
		_observed[a.tick] = soldier.target_squad_id
	return {}


static func _starts(w: SimWorld) -> bool:
	return (
		w.rng_seed == SEED
		and w.front != null
		and w.front.weather == "night"
		and w.front.visibility() == 0.71
		and w.front.objective == "gates"
		and w.commander.escalation == 29
		and not w.commander.raid
		and w.siege.incidents.barn_gold == 0
		and w.water != null
		and w.water.areas.size() == 4
	)


func _control() -> Dictionary:
	var p := _profile()
	if p == null or not CampaignBattle.begin(p.battle, false):
		return {"error": "sight fixture"}
	var w := BattleSetup.from_replay(_db, CampaignBattle.scenario(p.battle, _db))
	var original := _db.rules.weather
	var weather := RulesCatalog.Weather.new()
	weather.pass_speed = original.pass_speed
	weather.ford_speed = original.ford_speed
	weather.port_speed = original.port_speed
	weather.rain_misfire_chance = original.rain_misfire_chance
	weather.low_visibility = 0.999
	w.native = null
	w.grid.target_mirror = null
	w.soldier_batch = null
	var real_weather := SiegeSession._begin_defense(w, GEN, true)
	w.front.weather_rules = weather
	var bright_weather := SiegeSession._begin_defense(w, GEN, true)
	if real_weather == null or bright_weather == null:
		return {"error": "separate night-sight control owner"}
	var issue := _advance_control(w, real_weather, bright_weather)
	if not issue.is_empty():
		return issue
	if w.get_squad(6).target_squad_id != 26 or original.low_visibility != 0.71:
		return {"error": "wrong target in sight control"}
	return {"private_visibility": 0.999, "first_divergence": 926, "squad": 6, "target": 26}


static func _advance_control(w: SimWorld, a: SiegeSession, b: SiegeSession) -> Dictionary:
	var rec := Checked.new()
	for t in range(1, CHECKPOINT + 1):
		w.step()
		if not a.step() or not b.step() or rec.capture(w, GEN) != b.snapshot():
			return {"error": "bright control C++ mismatch", "tick": t}
		if (a.snapshot() == b.snapshot()) != (t < CHECKPOINT):
			return {"error": "wrong first sight divergence", "tick": t}
	return {}


func _settle(id: String) -> Dictionary:
	if _w.tick != 1669 or _events != 1120 or _observed.size() != 2:
		return {"error": "incomplete night exposure", "tick": _w.tick, "events": _events}
	return super._settle(id)
