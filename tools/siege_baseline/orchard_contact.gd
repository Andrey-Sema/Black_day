extends "res://tools/siege_baseline/contact_parity.gd"
## Play the real one-gate order, then restore just before the reserve is
## paid. The no-order battle ends at t1729 and cannot cover this release.
const MISSION := "tarn_orchards"
const SEED := 41319
const CHECKPOINT := 1730
const GATE := 9
const KINDS := [&"shield_captain", &"drill_captain", &"shield_captain", &"shield_captain"]
const WAVES := [0, 0, 1, 1]
var _milestones := {}


func _initialize() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		printerr("Matching native owner required")
		quit(2)
		return
	var row := _orchard()
	print("ORCHARD_LIVE ", JSON.stringify(row))
	quit(int(row.has("error")))


func _orchard() -> Dictionary:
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
	cfg.battle.measure_s = 2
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
	_ca = BenchConfig.parse(JSON.stringify(cfg), path.get_base_dir())
	_cb = BenchConfig.parse(JSON.stringify(cfg), path.get_base_dir())
	if not _ca.is_valid() or not _cb.is_valid():
		return {"error": "configuration"}
	var row := _compare(MISSION, save)
	row.seed = SEED
	row.save_sha256 = save.sha256_text()
	row.milestones = _milestones
	return row


func _verify() -> Dictionary:
	var issue := super._verify()
	if not issue.is_empty():
		return issue
	var t := _w.tick
	var v := _right.world
	if t == 0:
		if not _starts(_w) or not _starts(v):
			return {"error": "wrong initial map"}
		return {}
	if t in [1, 686, 1371, CHECKPOINT, 1731]:
		var a := _wave(_w)
		var b := _wave(v)
		if a != b or a.kinds != KINDS or a.waves != WAVES:
			return {"error": "projected officers or reserve", "tick": t, "a": a, "b": b}
		if not _expected(v, t, a):
			return {"error": "officer, gate or reserve", "tick": t, "a": a}
		_milestones[t] = a
	return {}


static func _starts(w: SimWorld) -> bool:
	return (
		w.rng_seed == SEED
		and w.front != null
		and w.front.objective == "hold"
		and w.commander.escalation == 30
		and w.commander.oaths == AssaultDirector.HARD_OATHS
		and w.siege.incidents.barn_gold == 1403
		and not w.siege.fortress.segment(GATE).passable()
	)


static func _wave(w: SimWorld) -> Dictionary:
	var d := w.commander
	var r := d.ruses
	var living: Array = []
	for s in w.captain_squads:
		living.append([s.id, s.def.id, s.escort_id])
	return {
		"kinds": d.captain_kinds.duplicate(),
		"waves": Array(d.captain_waves),
		"living": living,
		"spending": [d.spent, d.west_spent],
		"reserve": [r.reserve_gold, r.reserve_at],
		"ruse": r.kind
	}


static func _expected(v: SimWorld, t: int, a: Dictionary) -> bool:
	match t:
		1:
			return (
				v.siege.fortress.segment(GATE).passable()
				and a.spending[0] == 5245
				and a.living == [[15, &"shield_captain", 14], [17, &"drill_captain", 16]]
				and a.ruse == AssaultRuses.Kind.WHEEL
			)
		686:
			return (a.living as Array).size() >= 2
		1371, CHECKPOINT:
			return (
				a.spending == [14160, 7520]
				and a.reserve == [1653, 1731]
				and a.ruse == AssaultRuses.Kind.RESERVE
			)
		1731:
			return a.spending == [15790, 7520] and a.reserve[0] == 0
	return false


func _settle(id: String) -> Dictionary:
	if _w.tick != 1778 or _events != 2430 or _milestones.size() != 5:
		return {"error": "incomplete reserve exposure", "tick": _w.tick, "events": _events}
	var result := super._settle(id)
	if not result.has("error") and result.orders != 1:
		return {"error": "incorrect replay command count"}
	return result
