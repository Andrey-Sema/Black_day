extends "res://tools/siege_baseline/contact_parity.gd"
## Tarn Bridge day one: separate genuine battle traces from four deliberately
## chosen geometry sweeps. No barn objective or loot receipt is permitted.
const Day = preload("res://src/sim/siege/siege_session_day.gd")
const MISSION := "tarn_bridge"
const SEED := 40137
const GATE := 9
const CHECKPOINT := 700
const FROM := [Vector2(1200, 500), Vector2(1200, 700), Vector2(1300, 608), Vector2(1300, 608)]
const TO := [Vector2(1221, 500), Vector2(1221, 700), Vector2(1300, 540), Vector2(1300, 676)]
const BANK := [
	Vector2(1212.75, 500), Vector2(1212.75, 700), Vector2(1300, 548.25), Vector2(1300, 667.75)
]
var _gate := false
var _milestones := {}


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if not NativeBridge.enabled or not NativeBridge.available():
		printerr("Matching native owner required")
		quit(2)
		return
	_db = GameDB.load_default(20)
	var row := {}
	if args == PackedStringArray(["--geometry"]):
		row = _geometry()
	elif args.is_empty() or args == PackedStringArray(["--gate9"]):
		_gate = not args.is_empty()
		row = _bridge()
	else:
		row = {"error": "unknown argument"}
	print("BRIDGE_QA ", JSON.stringify(row))
	quit(int(row.has("error")))


func _profile() -> StoryProfile:
	var p := Trials.start_profile(_db, MISSION)
	return p if p != null and p.prepare(_db, MISSION) != null else null


func _bridge() -> Dictionary:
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
		return {"error": "unexpected bridge"}
	for w: SimWorld in [_w, v]:
		if w.siege.incidents.barn_gold or w.siege.incidents.barn_taken:
			return {"error": "phantom barn or payout", "tick": t}
	return _observe(v, t)


func _observe(v: SimWorld, t: int) -> Dictionary:
	if _gate and t == 1 and not v.siege.fortress.segment(GATE).passable():
		return {"error": "gate order not executed"}
	if t in [1, 686, CHECKPOINT, 1371]:
		var a := _wave(_w)
		var b := _wave(v)
		var east := {1: 8070 if _gate else 8045, 1371: 24105 if _gate else 24460}
		if a != b or (t in east and a.spending[0] != east[t]):
			return {"error": "wave spending or escorts", "tick": t, "a": a, "b": b}
		if not _gate and t == CHECKPOINT:
			var expected := [[15, &"shield_captain", 14], [17, &"drill_captain", 16]]
			if b.escorts != expected:
				return {"error": "restored escort identity", "observed": b}
		_milestones[t] = b
	return {}


static func _starts(w: SimWorld) -> bool:
	return (
		w.rng_seed == SEED
		and w.front != null
		and w.front.objective == "gates"
		and w.commander.escalation == 26
		and w.siege.fortress.gates.size() == 4
		and w.water != null
		and w.water.areas.size() == 4
	)


static func _wave(w: SimWorld) -> Dictionary:
	var escorts: Array = []
	for s in w.captain_squads:
		escorts.append([s.id, s.def.id, s.escort_id])
	return {
		"escorts": escorts,
		"spending": [w.commander.spent, w.commander.west_spent],
		"ruse": w.commander.ruses.kind
	}


func _geometry() -> Dictionary:
	var p := _profile()
	if p == null or not CampaignBattle.begin(p.battle, false):
		return {"error": "cannot prepare private geometry"}
	var w := BattleSetup.from_replay(_db, CampaignBattle.scenario(p.battle, _db))
	if not _starts(w):
		return {"error": "expected authored width and four areas"}
	var cuts: Array = []
	for i in 4:
		var row := _cut(w, i)
		if row.has("error"):
			return row
		cuts.append(row)
	if w.water.blocked(Vector2(1200, 608), Vector2(1400, 608), 4.0):
		return {"error": "real bridge crossing must remain open"}
	return {"geometry_reference_only": cuts, "crossing_open": true}


static func _cut(w: SimWorld, i: int) -> Dictionary:
	var source: Vector2 = FROM[i]
	var target: Vector2 = TO[i]
	var limit: Vector2 = BANK[i]
	if (
		not w.water.blocked(source, target, 4.0)
		or w.water.step(source, target, 4.0) != limit
		or w.water.dry(target, 4.0) != limit
		or w.water.goal(source, target, 4.0) != limit
	):
		return {"error": "wrong authored water limit", "area": i}
	var piece := w.water.areas[i]
	w.water.areas.remove_at(i)
	var unblocked := not w.water.blocked(source, target, 4.0)
	var refused := SiegeSession._begin_defense(w, GEN, true) == null
	w.water.areas.insert(i, piece)
	if not unblocked or not refused:
		return {"error": "wrong removed-zone control", "area": i}
	return {"area": i, "bank": [limit.x, limit.y], "absent_unblocks_and_refuses": true}


func _settle(id: String) -> Dictionary:
	if _w.tick != (1536 if _gate else 1585) or _events != (1840 if _gate else 1404):
		return {"error": "incomplete exposure", "tick": _w.tick, "events": _events}
	var owner := _right.live.owner
	var term: Dictionary = owner._native.call(&"receipt", _generation, _w.tick)
	if term.has("barn_taken"):
		return {"error": "phantom barn in receipt"}
	var day := _right.live.transaction
	var isolated := BattleSetup.from_replay(_db, CampaignBattle.scenario(_b.battle, _db))
	term.barn_taken = true
	if (
		not day._army(isolated, term)
		or not Day._fort(isolated, term)
		or Day.DefenseDay.restore(isolated, term, owner._types)
	):
		return {"error": "wrong barn receipt validation"}
	_milestones.phantom_payout_receipt_refused = true
	var row := super._settle(id)
	if not row.has("error") and row.orders != int(_gate):
		return {"error": "unexpected replay command count"}
	return row
