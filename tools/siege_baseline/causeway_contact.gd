extends "res://tools/siege_baseline/contact_parity.gd"
## Authored rainy sortie; preserve the reserve, ongoing bulwark effect and
## WHEEL ability not firing prematurely when only flyers reach the gate.
const MISSION := "troll_causeway"
const SEED := 17352
const GATE := 16
const CHECKPOINT := 360
const EARLY := {360: [1880, 1495, 893], 361: [2655, 1495, 0]}
var _gate := false
var _milestones := {}


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if (
		not NativeBridge.enabled
		or not NativeBridge.available()
		or (not args.is_empty() and args != PackedStringArray(["--gate16"]))
	):
		printerr("Matching native owner required; only optional argument is --gate16")
		quit(2)
		return
	_gate = not args.is_empty()
	var row := _causeway()
	print("CAUSEWAY_QA ", JSON.stringify(row))
	quit(int(row.has("error")))


func _causeway() -> Dictionary:
	_db = GameDB.load_default(20)
	var p := Trials.start_profile(_db, MISSION)
	if p == null or p.prepare(_db, MISSION) == null:
		return {"error": "story"}
	var save := StoryCodec.encode(p)
	var path := "res://tools/bench/scenarios/raven_keep_contact.json"
	var cfg: Dictionary = DataConvert.parse_json(FileAccess.get_file_as_string(path))
	cfg.name = MISSION
	cfg.battle.skip_to_tick = CHECKPOINT
	cfg.battle.warmup_s = 0
	cfg.battle.measure_s = 60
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
	row.gate16 = _gate
	row.milestones = _milestones
	row.save_sha256 = save.sha256_text()
	return row


func _verify() -> Dictionary:
	var issue := super._verify()
	if not issue.is_empty():
		return issue
	var v := _right.world
	var t := _w.tick
	if t == 0 and (not _starts(_w) or not _starts(v)):
		return {"error": "wrong initial causeway"}
	if _gate and t == 1 and not v.siege.fortress.segment(GATE).passable():
		return {"error": "gate was not opened"}
	if t in EARLY:
		return _reserve(v, t)
	if not _gate:
		return _witness(v, t)
	return {}


func _reserve(v: SimWorld, t: int) -> Dictionary:
	var a := _w.commander
	var b := v.commander
	var expected := [a.spent, a.west_spent, a.ruses.reserve_gold]
	var actual := [b.spent, b.west_spent, b.ruses.reserve_gold]
	if actual != expected or (not _gate and actual != EARLY[t]):
		return {"error": "reserve spending", "tick": t, "a": expected, "b": actual}
	if t == 361 and not _gate:
		var units: Array = []
		for id: int in [28, 29, 30]:
			var s := v.get_squad(id)
			units.append(s.def.id if s != null else &"")
		if units != [&"troll", &"troll", &"wight"]:
			return {"error": "reserve composition", "roster": units}
		_milestones.reserve_units = units
	_milestones["reserve_%d" % t] = actual
	return {}


func _witness(v: SimWorld, t: int) -> Dictionary:
	if t == 1704:
		var shock: Array[int] = []
		for id: int in [16, 28, 29]:
			var a := _w.get_squad(id)
			var b := v.get_squad(id)
			if a == null or b == null or a.shock != b.shock:
				return {"error": "shock projection", "id": id, "tick": t}
			shock.append(b.shock)
		if shock != [24, 11, 14]:
			return {"error": "bulwark shock", "tick": t, "shock": shock}
		_milestones.shock_1704 = shock
	if t in [1782, 1898, 1899]:
		var r := v.commander.ruses
		if r.kind != AssaultRuses.Kind.WHEEL or r.turned != (t == 1899):
			return {"error": "wrong WHEEL trigger", "tick": t}
		_milestones["wheel_%d" % t] = r.turned
	return {}


static func _starts(w: SimWorld) -> bool:
	var camp := w.siege.get_machine(1)
	return (
		w.rng_seed == SEED
		and w.front != null
		and w.front.weather == "rain"
		and w.front.objective == "sortie"
		and w.front.camp_id == 1
		and camp != null
		and camp.hp == 225
		and w.commander.escalation == 23
		and w.siege.incidents.barn_gold == 940
		and w.water != null
		and w.water.areas.size() == 2
		and w.siege.fortress.segment(9).passable()
		and not w.siege.fortress.segment(GATE).passable()
	)


func _settle(id: String) -> Dictionary:
	if _w.tick != (4502 if _gate else 4652) or _events != (5175 if _gate else 5532):
		return {"error": "incomplete exposure", "tick": _w.tick, "events": _events}
	if not _gate:
		var term: Dictionary = _right.live.owner._native.call(&"receipt", _generation, _w.tick)
		if term.has("evacuated") or term.get("sortie_hp") != 225 or _milestones.size() != 7:
			return {"error": "sortie receipt", "tick": _w.tick}
		_milestones.sortie_hp = 225
	var row := super._settle(id)
	if not row.has("error") and row.orders != int(_gate):
		return {"error": "unexpected replay command count"}
	return row
