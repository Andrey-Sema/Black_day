extends "res://tools/siege_baseline/contact_parity.gd"
## Fog, water, three enemy waves, evacuation, and a real gate command.
## Check the keep on both sides of the routed-unit and general-death edges.
const MISSION := "silver_quay"
const SEED := 13890
const GATE := 9
const REPLAY_TICK := 1371
const HOLD := {4097: 0, 4098: 1, 4397: 300, 4398: 300}
const EVAC := {494: 0, 495: 2, 520: 5, 598: 15, 599: 16}
var _gate := false
var _milestones := {}
var _flight := {}


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if (
		not NativeBridge.enabled
		or not NativeBridge.available()
		or (not args.is_empty() and args != PackedStringArray(["--gate9"]))
	):
		printerr("Matching native owner required; only optional argument is --gate9")
		quit(2)
		return
	_gate = not args.is_empty()
	var row := _quay()
	print("QUAY_LIVE ", JSON.stringify(row))
	quit(int(row.has("error")))


func _quay() -> Dictionary:
	_db = GameDB.load_default(20)
	var p := Trials.start_profile(_db, MISSION)
	if p == null or p.prepare(_db, MISSION) == null:
		return {"error": "story"}
	var save := StoryCodec.encode(p)
	var path := "res://tools/bench/scenarios/raven_keep_contact.json"
	var cfg: Dictionary = DataConvert.parse_json(FileAccess.get_file_as_string(path))
	cfg.name = MISSION
	cfg.battle.skip_to_tick = REPLAY_TICK
	cfg.battle.warmup_s = 0
	cfg.battle.measure_s = 60
	cfg.journal = {"seed": SEED, "orders": []}
	if _gate:
		cfg.journal.orders = [
			{
				"tick": 1,
				"type": "siege",
				"operation": SiegeCommand.Action.OPEN_GATE,
				"target": GATE,
				"profile": "",
				"squad_ids": []
			}
		]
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
	row.save_sha256 = save.sha256_text()
	row.milestones = _milestones
	row.flights = _flight
	return row


func _verify() -> Dictionary:
	var issue := super._verify()
	if not issue.is_empty():
		return issue
	var v := _right.world
	var t := _w.tick
	if t == 0 and (not _quay_start(_w) or not _quay_start(v)):
		return {"error": "wrong starting port"}
	if _w.front.evacuated != v.front.evacuated:
		return {"error": "projected evacuation", "tick": t}
	if not _gate and t in EVAC:
		if _w.front.evacuated != EVAC[t]:
			return {"error": "evacuation timing", "tick": t}
		_milestones["evac_%d" % t] = _w.front.evacuated
	var flight := _sample_flight(v, t)
	if not flight.is_empty():
		return flight
	return _holds(v, t)


func _sample_flight(v: SimWorld, t: int) -> Dictionary:
	var a := _air(_w)
	var b := _air(v)
	if a != b:
		return {"error": "projected aerial squad", "tick": t, "a": a, "b": b}
	for kind: String in ["wyvern", "harpy"]:
		for id: int in a[kind]:
			if not _flight.has(kind):
				_flight[kind] = []
			if id not in _flight[kind]:
				(_flight[kind] as Array).append(id)
	if a.wet[0] + a.wet[1] > 0 and not _milestones.has("first_wet"):
		_milestones.first_wet = [t, a.wet]
	if t == REPLAY_TICK:
		if not _gate:
			var members := [
				_member_count(_w, a.wyvern as Array), _member_count(_w, a.harpy as Array)
			]
			var projected := [
				_member_count(v, b.wyvern as Array), _member_count(v, b.harpy as Array)
			]
			if members != [4, 6] or projected != members:
				return {"error": "missing real aerial wing", "tick": t, "members": members}
			a.active_members = members
		_milestones["air_%d" % t] = a
	if not _gate and t == 745 and _w.get_squad(7).target_squad_id != -1:
		return {"error": "fog target", "tick": t}
	if not _gate and t == 1036 and _w.get_squad(4).resolve != 106:
		return {"error": "terror penalty", "tick": t}
	return {}


func _holds(v: SimWorld, t: int) -> Dictionary:
	if _gate and t == 1 and not v.siege.fortress.segment(GATE).passable():
		return {"error": "open gate not applied", "tick": 1}
	if _gate and t in HOLD:
		var a := [_w.siege.keep.held_ticks, _w.player_captain_fell]
		var b := [v.siege.keep.held_ticks, v.player_captain_fell]
		if a != b or a != [HOLD[t], t == 4398]:
			return {"error": "keep capture order", "tick": t, "a": a, "b": b}
		_milestones["keep_%d" % t] = a
	return {}


static func _air(w: SimWorld) -> Dictionary:
	var row := {"wyvern": [], "harpy": [], "wet": [0, 0]}
	for s in w.squads:
		var kind := s.def.id
		if kind not in [&"wyvern", &"harpy"] or s.members.is_empty():
			continue
		(row[kind] as Array).append(s.id)
		var col := 0 if kind == &"wyvern" else 1
		for u in s.members:
			if u.z > 0.0 and w.water.wet(u.pos, 0.0):
				row.wet[col] += 1
	return row


static func _member_count(w: SimWorld, ids: Array) -> int:
	var count := 0
	for id: int in ids:
		count += w.get_squad(id).members.size()
	return count


static func _quay_start(w: SimWorld) -> bool:
	return (
		w.rng_seed == SEED
		and w.front != null
		and w.front.weather == "fog"
		and w.front.objective == "evacuate"
		and w.commander.escalation == 19
		and w.siege.incidents.barn_gold == 1358
		and w.siege.fortress.gates.size() == 4
		and w.water != null
		and w.water.areas.size() == 1
	)


func _settle(id: String) -> Dictionary:
	if _w.tick != (4398 if _gate else 4628) or _events != (6153 if _gate else 6306):
		return {"error": "incomplete exposure", "tick": _w.tick, "events": _events}
	if not _gate and (_w.front.evacuated != 16 or not _milestones.has("air_1371")):
		return {"error": "incomplete control evacuation", "tick": _w.tick}
	var row := super._settle(id)
	if not row.has("error") and row.orders != int(_gate):
		return {"error": "unexpected replay command count"}
	return row
