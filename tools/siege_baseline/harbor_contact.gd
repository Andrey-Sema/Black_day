extends "res://tools/siege_baseline/contact_parity.gd"
## Authored fog refuge on a three-part river port. A private unchanged
## weather label with altered sight distinguishes actual targeting from art.
const Day = preload("res://src/sim/siege/siege_session_day.gd")
const MISSION := "harbor_refuge"
const SEED := 46334
const GATE := 9
const CHECKPOINT := 520
const EVAC := {494: 0, 495: 2, 520: 5, 598: 15, 600: 16}
var _gate := false
var _milestones := {}


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if not NativeBridge.enabled or not NativeBridge.available():
		printerr("Matching native owner required")
		quit(2)
		return
	var row := {}
	_db = GameDB.load_default(20)
	if args == PackedStringArray(["--sight-control"]):
		row = _sight_control()
	elif args.is_empty() or args == PackedStringArray(["--gate9"]):
		_gate = not args.is_empty()
		row = _harbor()
	else:
		row = {"error": "unknown argument"}
	print("HARBOR_QA ", JSON.stringify(row))
	quit(int(row.has("error")))


func _profile() -> StoryProfile:
	var p := Trials.start_profile(_db, MISSION)
	return p if p != null and p.prepare(_db, MISSION) != null else null


func _harbor() -> Dictionary:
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
	if _gate:
		cfg.journal = {
			"seed": SEED,
			"orders":
			[
				{
					"tick": 1,
					"type": "siege",
					"operation": SiegeCommand.Action.OPEN_GATE,
					"target": GATE,
					"profile": "",
					"squad_ids": []
				}
			]
		}
	else:
		cfg.erase("journal")
	_ca = BenchConfig.parse(JSON.stringify(cfg), path.get_base_dir())
	_cb = BenchConfig.parse(JSON.stringify(cfg), path.get_base_dir())
	if not _ca.is_valid() or not _cb.is_valid():
		return {"error": "configuration"}
	if not _gate:
		_ca.journal.seed = SEED
		_cb.journal.seed = SEED
	var row := _compare(MISSION, save)
	row.seed = SEED
	row.gate9 = _gate
	row.milestones = _milestones
	row.save_sha256 = save.sha256_text()
	return row


func _verify() -> Dictionary:
	var issue := super._verify()
	if not issue.is_empty():
		return issue
	var t := _w.tick
	var v := _right.world
	if t == 0 and (not _starts(v) or not _starts(_w)):
		return {"error": "unexpected refuge"}
	if _w.front.evacuated != v.front.evacuated:
		return {"error": "refugee projection", "tick": t}
	if not _gate and t in EVAC:
		if _w.front.evacuated != EVAC[t]:
			return {"error": "evacuation schedule", "tick": t}
		_milestones["evac_%s" % t] = _w.front.evacuated
	return _observe(v, t)


func _observe(v: SimWorld, t: int) -> Dictionary:
	if t == 1:
		if _gate:
			if not v.siege.fortress.segment(GATE).passable():
				return {"error": "gate order not executed"}
		else:
			var a := _w.get_squad(1)
			var b := v.get_squad(1)
			if a == null or b == null or a.shock != 14 or a.shock != b.shock:
				return {"error": "fog omen shock"}
			var escorts: Array = []
			for officer in v.captain_squads:
				escorts.append([officer.id, officer.def.id, officer.escort_id])
			if escorts != [[15, &"shield_captain", 14], [17, &"shield_captain", 16]]:
				return {"error": "wrong shield retinues", "observed": escorts}
			_milestones.shock = [14, escorts]
	if t == 472 and not _gate:
		var a := _w.get_squad(40)
		var b := v.get_squad(40)
		if a == null or b == null or a.def.id != &"musketeer" or a.target_squad_id != -1:
			return {"error": "unexpected real fog target"}
		if b.target_squad_id != a.target_squad_id:
			return {"error": "projected real fog target"}
		_milestones.sight_t472 = [v.front.visibility(), b.id, b.target_squad_id]
	return {}


static func _starts(w: SimWorld) -> bool:
	return (
		w.rng_seed == SEED
		and w.front != null
		and w.front.weather == "fog"
		and w.front.visibility() == 0.71
		and w.front.objective == "evacuate"
		and w.commander.escalation == 21
		and w.siege.incidents.barn_gold == 1110
		and w.siege.fortress.gates.size() == 4
		and w.water != null
		and w.water.areas.size() == 3
	)


func _sight_control() -> Dictionary:
	var p := _profile()
	if p == null or not CampaignBattle.begin(p.battle, false):
		return {"error": "cannot start sight control"}
	var w := BattleSetup.from_replay(_db, CampaignBattle.scenario(p.battle, _db))
	var original := _db.rules.weather
	var weather := RulesCatalog.Weather.new()
	weather.pass_speed = original.pass_speed
	weather.ford_speed = original.ford_speed
	weather.port_speed = original.port_speed
	weather.rain_misfire_chance = original.rain_misfire_chance
	weather.low_visibility = 0.999
	w.front.weather_rules = weather
	w.native = null
	w.grid.target_mirror = null
	w.soldier_batch = null
	var owner := SiegeSession._begin_defense(w, GEN, true)
	if owner == null:
		return {"error": "private sight control refused"}
	var issue := _advance_sight_control(w, owner)
	if not issue.is_empty():
		return issue
	var musketeer := w.get_squad(40)
	if musketeer == null or musketeer.target_squad_id != 12 or original.low_visibility != 0.71:
		return {"error": "wrong sight control target or mutated catalog"}
	return {"control_visibility": weather.low_visibility, "squad": 40, "target": 12, "ticks": 472}


static func _advance_sight_control(w: SimWorld, owner: SiegeSession) -> Dictionary:
	var recorder := Checked.new()
	for t in range(473):
		if t > 0:
			w.step()
			if not owner.step():
				return {"error": "control owner step", "tick": t}
		if recorder.capture(w, GEN) != owner.snapshot():
			return {"error": "control snapshot divergent", "tick": t}
		if t == 1 and w.get_squad(1).shock != 14:
			return {"error": "control has different initial shock"}
	return {}


func _settle(id: String) -> Dictionary:
	if _w.tick != (1447 if _gate else 1509) or _events != (1741 if _gate else 1349):
		return {"error": "incomplete exposure", "tick": _w.tick, "events": _events}
	if not _gate:
		var owner := _right.live.owner
		var r: Dictionary = owner._native.call(&"receipt", _generation, _w.tick)
		if r.get("evacuated") != 16 or _w.front.evacuated != 16:
			return {"error": "invalid authentic evacuation"}
		var isolated := BattleSetup.from_replay(_db, CampaignBattle.scenario(_b.battle, _db))
		r.winner = 0
		r.evacuated = isolated.front.front_rules.evacuate_required - 1
		if Day.DefenseDay._camp(isolated, r, owner._types):
			return {"error": "fraudulent evacuation victory"}
		_milestones.insufficient_evacuation_win_refused = true
	var row := super._settle(id)
	if not row.has("error") and row.orders != int(_gate):
		return {"error": "unexpected replay command count"}
	return row
