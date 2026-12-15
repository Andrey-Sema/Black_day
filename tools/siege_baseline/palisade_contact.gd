extends "res://tools/siege_baseline/contact_parity.gd"
## Both genuine double-perimeter maps: restore between entry and exit of
## the slowing band. Extra gate tapes do not substitute for natural paths.
const Day = preload("res://src/sim/siege/siege_session_day.gd")
const CARGO := "cargo_wall"
const CROSS := "tarn_crossroads"
const CHECKPOINT := 700
const CARGO_SPEED := {690: [365, 0.45], 737: [361, 1.0], 800: [355, 1.0]}
const CROSS_SPEED := {674: [369, 0.45], 711: [341, 1.0], 800: [316, 1.0]}
var _cargo := false
var _gate := false
var _milestones := {}


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if not NativeBridge.enabled or not NativeBridge.available():
		printerr("Matching native owner required")
		quit(2)
		return
	if (
		args.size() not in [1, 2]
		or args[0] not in ["--cargo", "--cross"]
		or (args.size() == 2 and args[1] != "--gate")
	):
		printerr("Use --cargo or --cross, optionally --gate")
		quit(2)
		return
	_cargo = args[0] == "--cargo"
	_gate = args.size() == 2
	var row := _palisade()
	print("PALISADE_QA ", JSON.stringify(row))
	quit(int(row.has("error")))


func _palisade() -> Dictionary:
	_db = GameDB.load_default(20)
	var id := CARGO if _cargo else CROSS
	var p := Trials.start_profile(_db, id)
	if p == null or p.prepare(_db, id) == null:
		return {"error": "story"}
	var save := StoryCodec.encode(p)
	var path := "res://tools/bench/scenarios/raven_keep_contact.json"
	var cfg: Dictionary = DataConvert.parse_json(FileAccess.get_file_as_string(path))
	cfg.name = id
	cfg.battle.skip_to_tick = CHECKPOINT
	cfg.battle.warmup_s = 0
	cfg.battle.measure_s = 30
	cfg.erase("journal")
	_ca = BenchConfig.parse(JSON.stringify(cfg), path.get_base_dir())
	_cb = BenchConfig.parse(JSON.stringify(cfg), path.get_base_dir())
	if not _ca.is_valid() or not _cb.is_valid():
		return {"error": "fixture"}
	for c: BenchConfig in [_ca, _cb]:
		c.journal.seed = 47319 if _cargo else 41516
		if _gate:
			var order := SiegeCommand.create(1, SiegeCommand.Action.OPEN_GATE, _gate_id())
			c.journal.commands.append(order)
			c.journal.digest = (
				JSON.stringify({"seed": c.journal.seed, "orders": [order.to_dict()]}).sha256_text()
			)
	var row := _compare(id, save)
	row.gate = _gate_id() if _gate else 0
	row.seed = _ca.journal.seed
	row.milestones = _milestones
	row.save_sha256 = save.sha256_text()
	return row


func _verify() -> Dictionary:
	var issue := super._verify()
	if not issue.is_empty():
		return issue
	var t := _w.tick
	var v := _right.world
	if t == 0 and (not _starts(_w) or not _starts(v)):
		return {"error": "wrong perimeter or gate"}
	if _gate and t == 1 and not v.siege.fortress.segment(_gate_id()).passable():
		return {"error": "open command did not take effect"}
	var expected := CARGO_SPEED if _cargo else CROSS_SPEED
	if not _gate and (t in expected or t == CHECKPOINT):
		return _movement(v, t, expected)
	return {}


func _movement(v: SimWorld, t: int, expected: Dictionary) -> Dictionary:
	var id := 151 if _cargo else 107
	var a := _w.get_unit(id)
	var b := v.get_unit(id)
	if a == null or b == null or a.hp != b.hp or a.pos != b.pos:
		return {"error": "lost actor across the band", "unit": id, "tick": t}
	var speed := _w.front.layout_speed(a.pos)
	if speed != v.front.layout_speed(b.pos):
		return {"error": "wrong slowdown in projected world", "tick": t}
	if t == CHECKPOINT:
		if speed != 0.45:
			return {"error": "checkpoint must be inside the band", "speed": speed}
	elif [a.hp, speed] != expected[t]:
		return {"error": "wrong slowdown boundary", "tick": t, "unit": id}
	if t == 800 and a.pos.x >= (1200 if _cargo else 1160):
		return {"error": "restored actor did not move clear of the band", "x": a.pos.x}
	_milestones[t] = [id, a.pos.x, a.pos.y, a.hp, speed]
	return {}


func _starts(w: SimWorld) -> bool:
	var f := w.front
	if (
		w.rng_seed != _ca.journal.seed
		or f == null
		or f.terrain != ("port" if _cargo else "plain")
		or f.weather != "wind"
		or f.layout != "double"
		or w.siege.fortress.gates.size() != 4
		or w.siege.fortress.segment(_gate_id()).passable()
	):
		return false
	if _cargo:
		return f.objective == "gates" and w.water != null and w.water.areas.size() == 1
	var camp := w.siege.get_machine(1)
	return (
		f.objective == "sortie"
		and f.camp_id == 1
		and camp != null
		and camp.hp == 225
		and w.water == null
		and w.siege.fortress.segment(9).passable()
		and w.siege.incidents.barn_gold == 0
	)


func _gate_id() -> int:
	return 9 if _cargo else 16


func _settle(id: String) -> Dictionary:
	var expected: Array = (
		([1404, 1558] if _gate else [1434, 1195])
		if _cargo
		else ([1643, 1882] if _gate else [1811, 2506])
	)
	if [_w.tick, _events] != expected:
		return {"error": "incomplete exposure", "tick": _w.tick, "events": _events}
	if not _gate and _milestones.size() != 4:
		return {"error": "no natural traversal"}
	if not _cargo:
		if not _camp_check():
			return {"error": "wrong sortie receipt"}
		_milestones.camp = [225, "above_max_and_negative_refused"]
	var row := super._settle(id)
	if not row.has("error") and row.orders != int(_gate):
		return {"error": "unexpected replay command count"}
	return row


func _camp_check() -> bool:
	var owner := _right.live.owner
	var r: Dictionary = owner._native.call(&"receipt", _generation, _w.tick)
	if r.get("sortie_hp") != 225 or r.has("evacuated") or r.has("barn_taken"):
		return false
	var isolated := BattleSetup.from_replay(_db, CampaignBattle.scenario(_b.battle, _db))
	if not Day.DefenseDay._camp(isolated, r, owner._types):
		return false
	for hp: int in [226, -1]:
		r.sortie_hp = hp
		if Day.DefenseDay._camp(isolated, r, owner._types):
			return false
	return true
