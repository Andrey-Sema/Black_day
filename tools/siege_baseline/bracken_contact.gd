extends "res://tools/siege_baseline/contact_parity.gd"
## Real evacuation: enjoy neither a scripted early passage nor an altered
## goal. Replay while villagers are still escaping, then check the receipt.
const MISSION := "bracken_rise"
const SEED := 9274
const Day = preload("res://src/sim/siege/siege_session_day.gd")
const COUNTS := {494: 0, 495: 2, 520: 5, 598: 15, 599: 16}
var _evacuated := {}


func _initialize() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		printerr("Matching native owner required")
		quit(2)
		return
	var row := _run_bracken()
	print("BRACKEN_LIVE ", JSON.stringify(row))
	quit(int(row.has("error")))


func _run_bracken() -> Dictionary:
	_db = GameDB.load_default(20)
	var p := Trials.start_profile(_db, MISSION)
	if p == null or p.prepare(_db, MISSION) == null:
		return {"error": "story"}
	var save := StoryCodec.encode(p)
	var path := "res://tools/bench/scenarios/raven_keep_contact.json"
	var cfg: Dictionary = DataConvert.parse_json(FileAccess.get_file_as_string(path))
	cfg.name = MISSION
	cfg.battle.skip_to_tick = 520
	cfg.battle.warmup_s = 0
	cfg.battle.measure_s = 60
	cfg.erase("journal")
	_ca = BenchConfig.parse(JSON.stringify(cfg), path.get_base_dir())
	_cb = BenchConfig.parse(JSON.stringify(cfg), path.get_base_dir())
	if not _ca.is_valid() or not _cb.is_valid():
		return {"error": "configuration"}
	_ca.journal.seed = SEED
	_cb.journal.seed = SEED
	var row := _compare(MISSION, save)
	row.save_sha256 = save.sha256_text()
	row.evacuated = _evacuated
	return row


func _verify() -> Dictionary:
	var issue := super._verify()
	if not issue.is_empty():
		return issue
	return _observe(_right.world)


func _observe(v: SimWorld) -> Dictionary:
	if _w.tick == 0 and not _mission_ready(v):
		return {"error": "wrong evacuation input"}
	if (
		_w.front.evacuated != v.front.evacuated
		or _w.front.objective_met(_w) != v.front.objective_met(v)
	):
		return {
			"error": "evacuation projection",
			"tick": _w.tick,
			"a": _w.front.evacuated,
			"b": v.front.evacuated
		}
	if _w.tick == 1 and not _initial_refugees(v):
		return {"error": "initial village groups"}
	if _w.tick in COUNTS:
		if _w.front.evacuated != COUNTS[_w.tick]:
			return {"error": "wrong natural timing", "tick": _w.tick}
		if not _remaining(_w) or not _remaining(v):
			return {"error": "evacuation bookkeeping", "tick": _w.tick}
		_evacuated[_w.tick] = v.front.evacuated
	return {}


static func _mission_ready(v: SimWorld) -> bool:
	return (
		v.front != null
		and v.front.objective == "evacuate"
		and not v.front.evac_started
		and v.commander.escalation == 14
		and v.siege.fortress.gates.size() == 5
		and v.siege.incidents.barn_gold == 884
		and v.rng_seed == SEED
	)


static func _initial_refugees(v: SimWorld) -> bool:
	for id: int in [25, 26]:
		var squad := v.get_squad(id)
		if squad == null or squad.def.id != &"refugees" or squad.members.size() != 8:
			return false
	return true


static func _remaining(w: SimWorld) -> bool:
	var count := 0
	for u in w.units:
		if u.def.id == &"refugees":
			count += 1
	return count + w.front.evacuated == 16


func _receipt_mismatch() -> Dictionary:
	var owner := _right.live.owner
	var terminal: Dictionary = owner._native.call(&"receipt", _generation, _w.tick)
	if terminal.get("evacuated") != 16:
		return {"ok": false}
	var isolated := BattleSetup.from_replay(_db, CampaignBattle.scenario(_b.battle, _db))
	terminal.evacuated = 17
	var excess := not Day.DefenseDay._camp(isolated, terminal, owner._types)
	terminal.winner = 0
	terminal.evacuated = 4
	var fraudulent_win := not Day.DefenseDay._camp(isolated, terminal, owner._types)
	terminal.erase("evacuated")
	var missing := not Day.DefenseDay._camp(isolated, terminal, owner._types)
	return {
		"ok": excess and fraudulent_win and missing,
		"above_population_refused": excess,
		"unmet_objective_win_refused": fraudulent_win,
		"missing_count_refused": missing
	}


func _settle(id: String) -> Dictionary:
	if _w.tick != 3185 or _evacuated.size() != COUNTS.size() or _w.front.evacuated != 16:
		return {"error": "incomplete evacuation exposure", "tick": _w.tick}
	var probe := _receipt_mismatch()
	if not probe.ok:
		return {"error": "evacuation receipt variants", "probe": probe}
	var row := super._settle(id)
	row.evacuation_receipt = probe
	return row
