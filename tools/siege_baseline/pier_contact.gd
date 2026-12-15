extends "res://tools/siege_baseline/contact_parity.gd"
## Real player order extends Saltbreak until wave three. A private receipt
## probe must not mistake live western gates for the eastern objective.
const Day = preload("res://src/sim/siege/siege_session_day.gd")
const MISSION := "saltbreak_pier"
const SEED := 46137
const GATE := 9
const CHECKPOINT := 686
const WAVES := {1: [9760, 3900], 686: [18390, 6870], 1371: [26625, 9840]}
var _milestones := {}


func _initialize() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		printerr("Matching native owner required")
		quit(2)
		return
	var row := _pier()
	print("PIER_LIVE ", JSON.stringify(row))
	quit(int(row.has("error")))


func _pier() -> Dictionary:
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
	cfg.battle.measure_s = 30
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
		return {"error": "unexpected original Pier"}
	if t == 1 and not v.siege.fortress.segment(GATE).passable():
		return {"error": "gate order was not applied"}
	if t in WAVES:
		var a := _wave(_w)
		var b := _wave(v)
		if a != b or b.spending != WAVES[t]:
			return {"error": "wave milestone", "tick": t, "a": a, "b": b}
		if (
			t == CHECKPOINT
			and b.escorts != [[15, &"drill_captain", 14], [17, &"drill_captain", 16]]
		):
			return {"error": "restored drill officers", "tick": t, "observed": b}
		_milestones[t] = b
	return {}


static func _starts(w: SimWorld) -> bool:
	return (
		w.rng_seed == SEED
		and w.front != null
		and w.front.weather == "wind"
		and w.front.objective == "gates"
		and w.commander.escalation == 20
		and w.siege.incidents.barn_gold == 972
		and w.siege.fortress.gates.size() == 4
		and w.water != null
		and w.water.areas.size() == 3
	)


static func _wave(w: SimWorld) -> Dictionary:
	var escorts: Array = []
	for s in w.captain_squads:
		escorts.append([s.id, s.def.id, s.escort_id])
	return {"escorts": escorts, "spending": [w.commander.spent, w.commander.west_spent]}


func _receipt_mismatch() -> Dictionary:
	var owner := _right.live.owner
	var r: Dictionary = owner._native.call(&"receipt", _generation, _w.tick)
	if r.has("evacuated") or r.has("sortie_hp") or r.winner != 1:
		return {"error": "receipt objective mismatched"}
	var invalid := r.duplicate(true)
	invalid.winner = 0
	var wall: PackedInt64Array = invalid.walls
	wall[9] = 0
	wall[16] = 0
	wall[53] = 1
	wall[60] = 1
	invalid.walls = wall
	var bad := _private_read(invalid)
	# Separate control: the same HP packet but with one eastern gate
	# standing. Receipt consistency, not a simulated victory.
	wall[16] = 1
	invalid.walls = wall
	var good := _private_read(invalid)
	if bad != [true, false, false] or good != [true, true, true]:
		return {"error": "terminal gates guard", "negative": bad, "control": good}
	return {"west_only_win_refused": true, "one_east_consistent": true}


func _private_read(r: Dictionary) -> Array[bool]:
	var world := BattleSetup.from_replay(_db, CampaignBattle.scenario(_b.battle, _db))
	var day := _right.live.transaction
	if not day._army(world, r) or not Day._fort(world, r):
		return [false, false, false]
	return [
		true, world.front.objective_met(world), Day.DefenseDay.restore(world, r, day.session._types)
	]


func _settle(id: String) -> Dictionary:
	if _w.tick != 1426 or _events != 1785 or _milestones.size() != 3:
		return {"error": "incomplete third-wave exposure", "tick": _w.tick, "events": _events}
	var probe := _receipt_mismatch()
	if probe.has("error"):
		return probe
	var row := super._settle(id)
	if not row.has("error") and row.orders != 1:
		return {"error": "unexpected replay command count"}
	row.gate_receipt = probe
	return row
