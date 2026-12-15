extends "res://tools/siege_baseline/contact_parity.gd"
## Coastal sortie: live port layout, deferred infantry, moat and checkpoint.
const MISSION := "chalk_port"
const SEED := 12736
var _milestones := {}


func _initialize() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		printerr("Matching native owner required")
		quit(2)
		return
	var row := _run_chalk()
	print("CHALK_LIVE ", JSON.stringify(row))
	quit(int(row.has("error")))


func _run_chalk() -> Dictionary:
	_db = GameDB.load_default(20)
	var p := Trials.start_profile(_db, MISSION)
	if p == null or p.prepare(_db, MISSION) == null:
		return {"error": "story"}
	var save := StoryCodec.encode(p)
	var path := "res://tools/bench/scenarios/raven_keep_contact.json"
	var cfg: Dictionary = DataConvert.parse_json(FileAccess.get_file_as_string(path))
	cfg.name = MISSION
	cfg.battle.skip_to_tick = 360
	cfg.battle.warmup_s = 0
	cfg.battle.measure_s = 70
	cfg.erase("journal")
	_ca = BenchConfig.parse(JSON.stringify(cfg), path.get_base_dir())
	_cb = BenchConfig.parse(JSON.stringify(cfg), path.get_base_dir())
	if not _ca.is_valid() or not _cb.is_valid():
		return {"error": "configuration"}
	_ca.journal.seed = SEED
	_cb.journal.seed = SEED
	var row := _compare(MISSION, save)
	row.save_sha256 = save.sha256_text()
	row.milestones = _milestones
	return row


func _verify() -> Dictionary:
	var issue := super._verify()
	if not issue.is_empty():
		return issue
	return _observe(_right.world)


func _observe(v: SimWorld) -> Dictionary:
	match _w.tick:
		0:
			if not _coast(_w) or not _coast(v):
				return {"error": "wrong coastal start"}
			_milestones.coast = [4, 3, "wind", "sortie"]
		1, 360, 361:
			return _supply(v, _w.tick)
		615:
			var a := _w.get_unit(91)
			var b := v.get_unit(91)
			if (
				a == null
				or b == null
				or a.slow_until != 655
				or b.slow_until != 655
				or a.slow_factor != 0.52
				or not is_equal_approx(a.slow_factor, b.slow_factor)
			):
				return {"error": "moat slowing", "tick": _w.tick}
			_milestones.moat = [91, b.slow_until, b.slow_factor]
		1371:
			var r := _w.commander.ruses
			var b := v.commander.ruses
			if r.kind != AssaultRuses.Kind.WHEEL or b.kind != r.kind or r.target != b.target:
				return {"error": "third wave wheel", "tick": _w.tick}
			_milestones.wheel = [r.origin, r.target]
	return {}


static func _coast(w: SimWorld) -> bool:
	return (
		w.front != null
		and w.front.weather == "wind"
		and w.front.objective == "sortie"
		and w.siege.fortress.gates.size() == 4
		and w.water != null
		and w.water.areas.size() == 3
		and w.front.camp_id == 1
		and w.commander.escalation == 18
		and w.rng_seed == SEED
	)


func _supply(v: SimWorld, t: int) -> Dictionary:
	var d := _w.commander
	var e := v.commander
	var state := [d.spent, d.west_spent, d.ruses.reserve_gold, d.ruses.reserve_at]
	if state != [e.spent, e.west_spent, e.ruses.reserve_gold, e.ruses.reserve_at]:
		return {"error": "reserve projection", "tick": t}
	if t == 361:
		if state[0] != 2275 or state[2] != 0:
			return {"error": "reserve spend", "tick": t}
		for id: int in [24, 25]:
			var a := _w.get_squad(id)
			var b := v.get_squad(id)
			if (
				a == null
				or b == null
				or a.def.id != &"imperial_guard"
				or a.assault_lane != 9
				or b.def.id != a.def.id
			):
				return {"error": "reserve composition", "tick": t, "id": id}
	elif state[0] != 1705 or state[1] != 1215 or state[3] != 361:
		return {"error": "opening budget", "tick": t}
	_milestones[t] = state
	return {}


func _settle(id: String) -> Dictionary:
	var a := _w.siege.get_machine(1)
	var b := _right.world.siege.get_machine(1)
	if _w.tick != 2318 or a == null or b == null or a.hp != 225 or b.hp != a.hp:
		return {"error": "camp / outcome", "tick": _w.tick}
	var row := super._settle(id)
	row.camp_hp = a.hp
	return row
