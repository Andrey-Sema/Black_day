extends "res://tools/siege_baseline/contact_parity.gd"
## A live named marshal on two authored maps, both with a real save/restore.
## A terminal receipt cannot substitute an officer or claim a false death.
const Day = preload("res://src/sim/siege/siege_session_day.gd")
const STORM := "storm_breakwater"
const LOCK := "last_lock"
const GATE := 9
const SQUAD := 13
const ACTOR := 73
var _storm := false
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
		or args[0] not in ["--storm", "--lock"]
		or (args.size() == 2 and args[1] != "--gate")
	):
		printerr("Use --storm or --lock, optionally --gate")
		quit(2)
		return
	_storm = args[0] == "--storm"
	_gate = args.size() == 2
	var row := _marshal()
	print("MARSHAL_QA ", JSON.stringify(row))
	quit(int(row.has("error")))


func _marshal() -> Dictionary:
	_db = GameDB.load_default(20)
	var id := STORM if _storm else LOCK
	var p := Trials.start_profile(_db, id)
	if p == null or p.prepare(_db, id) == null:
		return {"error": "story"}
	var save := StoryCodec.encode(p)
	var path := "res://tools/bench/scenarios/raven_keep_contact.json"
	var cfg: Dictionary = DataConvert.parse_json(FileAccess.get_file_as_string(path))
	cfg.name = id
	cfg.battle.skip_to_tick = 1100 if _storm else 1125
	cfg.battle.warmup_s = 0
	cfg.battle.measure_s = 10
	cfg.erase("journal")
	_ca = BenchConfig.parse(JSON.stringify(cfg), path.get_base_dir())
	_cb = BenchConfig.parse(JSON.stringify(cfg), path.get_base_dir())
	if not _ca.is_valid() or not _cb.is_valid():
		return {"error": "fixture"}
	for c: BenchConfig in [_ca, _cb]:
		c.journal.seed = 47713 if _storm else 41910
		if _gate:
			var order := SiegeCommand.create(1, SiegeCommand.Action.OPEN_GATE, GATE)
			c.journal.commands.append(order)
			c.journal.digest = (
				JSON.stringify({"seed": c.journal.seed, "orders": [order.to_dict()]}).sha256_text()
			)
	var row := _compare(id, save)
	row.gate = GATE if _gate else 0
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
		return {"error": "wrong marshal branch"}
	if t == 1:
		if _gate and not v.siege.fortress.segment(GATE).passable():
			return {"error": "gate order did not execute"}
		if not _leaders(v) or not _leaders(_w):
			return {"error": "officers or named target"}
		_milestones.first = [SQUAD, ACTOR, 969, [[16, 15], [18, 17]]]
	if not _gate and t in ([1094, 1100, 1150, 1200] if _storm else [1125, 1325]):
		return _route(v, t)
	return {}


func _starts(w: SimWorld) -> bool:
	var f := w.front
	return (
		w.rng_seed == _ca.journal.seed
		and f != null
		and f.weather == ("wind" if _storm else "clear")
		and f.layout == "double"
		and f.objective == "commander"
		and f.boss
		and f.boss_squad == -1
		and w.water != null
		and w.water.areas.size() == (1 if _storm else 2)
		and w.siege.incidents.barn_gold == (1516 if _storm else 0)
		and w.siege.fortress.gates.size() == 4
	)


func _leaders(w: SimWorld) -> bool:
	var a := w.get_squad(16)
	var b := w.get_squad(18)
	var marshal := w.get_squad(SQUAD)
	var body := w.get_unit(ACTOR)
	var kind := &"drill_captain" if _storm else &"shield_captain"
	return (
		w.front.boss_squad == SQUAD
		and marshal != null
		and marshal.def.id == &"imperial_marshal"
		and body != null
		and body.squad_id == SQUAD
		and body.hp == 969
		and a != null
		and a.def.id == kind
		and a.escort_id == 15
		and b != null
		and b.def.id == kind
		and b.escort_id == 17
	)


func _route(v: SimWorld, t: int) -> Dictionary:
	var a := _w.get_unit(ACTOR)
	var b := v.get_unit(ACTOR)
	if a == null or b == null or a.hp != 969 or a.hp != b.hp or a.pos != b.pos:
		return {"error": "marshal position after replay", "tick": t}
	var speed := _w.front.layout_speed(a.pos)
	var wet := _w.water.wet(a.pos, 0.0)
	if wet or speed != v.front.layout_speed(b.pos):
		return {"error": "marshal bank or projection", "tick": t}
	if _storm:
		var slow := t in [1094, 1100]
		if speed != (0.45 if slow else 1.0) or (t == 1150 and a.pos.x >= 1288):
			return {"error": "storm band", "tick": t}
	elif not _ford_route(t, a.pos, speed):
		return {"error": "last lock dry passage", "tick": t}
	_milestones[t] = [ACTOR, a.pos.x, a.pos.y, a.hp, speed, wet]
	return {}


static func _ford_route(t: int, p: Vector2, speed: float) -> bool:
	if t == 1125:
		return p.x > 1288 and p.x < 1332 and p.y > 544 and p.y < 672 and speed == 1.0
	return p.x < 1217


func _settle(id: String) -> Dictionary:
	var expected: Array = (
		([1452, 1687] if _gate else [1466, 1286])
		if _storm
		else ([1751, 2487] if _gate else [1693, 1764])
	)
	if [_w.tick, _events] != expected:
		return {"error": "incomplete exposure", "tick": _w.tick, "events": _events}
	if not _receipt():
		return {"error": "invalid or falsely accepted marshal receipt"}
	_milestones.receipt = ["live_marshal_13", "wrong_id", "false_death", "illicit_win_rejected"]
	var row := super._settle(id)
	if not row.has("error") and row.orders != int(_gate):
		return {"error": "unexpected replay command count"}
	return row


func _receipt() -> bool:
	var owner := _right.live.owner
	var r: Dictionary = owner._native.call(&"receipt", _generation, _w.tick)
	if (
		r.winner != 1
		or r.get("boss_squad") != SQUAD
		or r.get("boss_fell", true)
		or r.has("evacuated")
		or r.has("sortie_hp")
		or (not _storm and r.has("barn_taken"))
	):
		return false
	var day := _right.live.transaction
	var isolated := BattleSetup.from_replay(_db, CampaignBattle.scenario(_b.battle, _db))
	if not day._army(isolated, r):
		return false
	for change: Dictionary in [{"boss_squad": 16}, {"boss_fell": true}, {"winner": 0}]:
		var copy := r.duplicate(true)
		copy.merge(change, true)
		if Day.DefenseDay._camp(isolated, copy, owner._types):
			return false
	return Day.DefenseDay._camp(isolated, r, owner._types)
