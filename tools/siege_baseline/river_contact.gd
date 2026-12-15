extends "res://tools/siege_baseline/contact_parity.gd"
## Authored River Ash: keep officer identities across a Replay boundary.
## Also distinguish the supported battle from later maps at the same level.
const Day = preload("res://src/sim/siege/siege_session_day.gd")
const MISSION := "river_ash"
const SEED := 16198
const GATE := 9
const REPLAY_TICK := 686
const EVAC := {494: 0, 495: 2, 520: 5, 598: 15, 599: 16}
var _gate := false
var _milestones := {}


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if not NativeBridge.enabled or not NativeBridge.available():
		printerr("Matching native owner required")
		quit(2)
		return
	var row := {}
	if args == PackedStringArray(["--admission"]):
		row = _admission()
	elif args.is_empty() or args == PackedStringArray(["--gate9"]):
		_gate = not args.is_empty()
		row = _river()
	else:
		row = {"error": "unknown argument"}
	print("RIVER_QA ", JSON.stringify(row))
	quit(int(row.has("error")))


func _profile(id: String) -> StoryProfile:
	var p := Trials.start_profile(_db, id)
	if p == null or p.prepare(_db, id) == null:
		return null
	return p


func _admission() -> Dictionary:
	var pairs := {
		"river_ash": [22, true],
		"tidevault": [22, false],
		"tarn_orchards": [30, true],
		"hearthward": [30, false]
	}
	_db = GameDB.load_default(20)
	var rows := {}
	for id: String in pairs:
		var p := _profile(id)
		if p == null or not CampaignBattle.begin(p.battle, false):
			return {"error": "cannot prepare " + id}
		var w := BattleSetup.from_replay(_db, CampaignBattle.scenario(p.battle, _db))
		var save := StoryCodec.encode(p)
		var transaction := Day.new()
		var admitted := transaction.begin(p.battle, _db, GEN)
		var level := w.commander.escalation
		if [level, admitted] != pairs[id] or admitted != (transaction.session != null):
			return {"error": "wrong admission", "id": id, "level": level, "admitted": admitted}
		if w.tick != 0 or StoryCodec.encode(p) != save:
			return {"error": "changed before first tick", "id": id}
		if admitted and transaction.session._tick != 0:
			return {"error": "opened in wrong tick", "id": id}
		rows[id] = {"level": level, "native_admitted": admitted, "save_sha256": save.sha256_text()}
	return {"same_level_admission": rows}


func _river() -> Dictionary:
	_db = GameDB.load_default(20)
	var p := _profile(MISSION)
	if p == null:
		return {"error": "story"}
	var save := StoryCodec.encode(p)
	var path := "res://tools/bench/scenarios/raven_keep_contact.json"
	var cfg: Dictionary = DataConvert.parse_json(FileAccess.get_file_as_string(path))
	cfg.name = MISSION
	cfg.battle.skip_to_tick = REPLAY_TICK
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
	row.gate9 = _gate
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
		return {"error": "wrong initial river"}
	if _w.front.evacuated != v.front.evacuated:
		return {"error": "evacuation projection", "tick": t}
	if t in EVAC:
		if _w.front.evacuated != EVAC[t]:
			return {"error": "evacuation schedule", "tick": t}
		_milestones["evac_%d" % t] = _w.front.evacuated
	return _waves(v, t)


static func _starts(w: SimWorld) -> bool:
	return (
		w.rng_seed == SEED
		and w.front != null
		and w.front.weather == "wind"
		and w.front.objective == "evacuate"
		and w.commander.escalation == 22
		and w.siege.incidents.barn_gold == 1178
		and w.water != null
		and w.water.areas.size() == 2
		and w.siege.fortress.gates.size() == 3
	)


func _waves(v: SimWorld, t: int) -> Dictionary:
	if t == 1 and _gate and not v.siege.fortress.segment(GATE).passable():
		return {"error": "gate order not executed"}
	if t not in [1, REPLAY_TICK, 1371]:
		return {}
	var a := _watch(_w)
	var b := _watch(v)
	if a != b:
		return {"error": "projected officers or spending", "tick": t, "a": a, "b": b}
	if not _gate:
		var issue := _authored_wave(v, t, a)
		if not issue.is_empty():
			return issue
	_milestones["wave_%d" % t] = a
	return {}


static func _authored_wave(v: SimWorld, t: int, a: Dictionary) -> Dictionary:
	var spending := {1: [2790, 1495], REPLAY_TICK: [5650, 2865], 1371: [8550, 4360]}
	if a.spending != spending[t]:
		return {"error": "spending milestone", "tick": t, "observed": a}
	if t == REPLAY_TICK and a.escorts != [[15, 14], [17, 16], [40, 39], [42, 41]]:
		return {"error": "restored escort identity", "tick": t, "observed": a}
	if t == 1371:
		var harpies := v.get_squad(61)
		var wights := v.get_squad(62)
		if (
			harpies == null
			or harpies.def.id != &"harpy"
			or wights == null
			or wights.def.id != &"wight"
		):
			return {"error": "third wave harpy / DREAD roster"}
	return {}


static func _watch(w: SimWorld) -> Dictionary:
	var d := w.commander
	var escorts: Array = []
	for s in w.captain_squads:
		escorts.append([s.id, s.escort_id])
	return {"escorts": escorts, "spending": [d.spent, d.west_spent]}


func _settle(id: String) -> Dictionary:
	if _w.tick != (2599 if _gate else 2661) or _events != (3453 if _gate else 3896):
		return {"error": "incomplete exposure", "tick": _w.tick, "events": _events}
	if _w.front.evacuated != 16 or _milestones.size() != 8:
		return {"error": "incomplete evacuation", "tick": _w.tick}
	var row := super._settle(id)
	if not row.has("error") and row.orders != int(_gate):
		return {"error": "unexpected replay command count"}
	return row
