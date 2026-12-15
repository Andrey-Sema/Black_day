extends "res://tools/siege_baseline/contact_parity.gd"
## Two ordinary commands, the actual purse and an unrelated Lucky Find.
## MOVE is exercised by Replay here, not added to the public bench schema.
const MISSION := "ferrymen_bank"
const SEED := 40334
const GATE := 9
const CHECKPOINT := 585
var _ride := false
var _milestones := {}


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if (
		not NativeBridge.enabled
		or not NativeBridge.available()
		or (not args.is_empty() and args != PackedStringArray(["--ride"]))
	):
		printerr("Matching native owner required; use optional --ride")
		quit(2)
		return
	_ride = not args.is_empty()
	var row := _ferry()
	print("FERRY_QA ", JSON.stringify(row))
	quit(int(row.has("error")))


func _ferry() -> Dictionary:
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
	cfg.erase("journal")
	_ca = BenchConfig.parse(JSON.stringify(cfg), path.get_base_dir())
	_cb = BenchConfig.parse(JSON.stringify(cfg), path.get_base_dir())
	if not _ca.is_valid() or not _cb.is_valid() or not _prepare_journal(p):
		return {"error": "fixture"}
	var row := _compare(MISSION, save)
	row.seed = SEED
	row.ride = _ride
	row.milestones = _milestones
	row.save_sha256 = save.sha256_text()
	return row


func _prepare_journal(p: StoryProfile) -> bool:
	for cfg: BenchConfig in [_ca, _cb]:
		cfg.journal.seed = SEED
	if not _ride:
		return true
	if not CampaignBattle.begin(p.battle, false):
		return false
	var w := BattleSetup.from_replay(_db, CampaignBattle.scenario(p.battle, _db))
	var captain := w.get_squad(10)
	var spot := w.siege.incidents.barn_spot
	if captain == null or captain.def.id != &"captain" or spot != Vector2(2070, 1618):
		return false
	var commands := [
		SiegeCommand.create(1, SiegeCommand.Action.OPEN_GATE, GATE),
		MoveCommand.create(2, PackedInt32Array([captain.id]), spot)
	]
	var tape: Array[Dictionary] = []
	for cmd: SimCommand in commands:
		tape.append(cmd.to_dict())
	for cfg: BenchConfig in [_ca, _cb]:
		# Explicitly compile legal, scripted input for this one fixture. It
		# still submits both commands to SimRunner and persists them in Replay.
		cfg.journal.commands.assign(commands)
		cfg.journal.digest = JSON.stringify({"seed": SEED, "orders": tape}).sha256_text()
	return true


func _verify() -> Dictionary:
	var issue := super._verify()
	if not issue.is_empty():
		return issue
	var v := _right.world
	var t := _w.tick
	if t == 0 and (not _start_ferry(v) or not _start_ferry(_w)):
		return {"error": "wrong initial ferry"}
	var a := _current(_w)
	var b := _current(v)
	if a.slice(0, 3) != b.slice(0, 3) or (not _ride and a[0]):
		return {"error": "ferry receipt projection", "tick": t, "a": a, "b": b}
	if _ride:
		return _check_ride(v, t, a)
	return _check_natural(t, a)


func _check_natural(t: int, row: Array) -> Dictionary:
	var evac := {494: 0, 495: 2, 585: 12, 598: 15, 599: 16}
	if t in evac:
		if row[2] != evac[t] or (t == 585 and row[1] != 0):
			return {"error": "natural evacuation", "tick": t, "row": row}
		_milestones[t] = row
	return {}


func _check_ride(v: SimWorld, t: int, row: Array) -> Dictionary:
	if t == 1 and not v.siege.fortress.segment(GATE).passable():
		return {"error": "gate order did not take effect"}
	if t in [509, 510]:
		var a := _w.get_squad(10)
		# Flags are internal state in SiegeCheckedState, not display columns.
		if a == null or bool(a.talk_flags & BattleTalk.SEEN_ENGINE) != (t == 510):
			return {"error": "tent sight flag", "tick": t}
		_milestones["talk_%d" % t] = a.talk_flags
	return _check_finance(t, row)


func _check_finance(t: int, row: Array) -> Dictionary:
	var expected := {
		584: [false, 0, 12, 0],
		585: [true, 1004, 12, 0],
		598: [true, 1004, 16, 0],
		1382: [true, 1004, 16, 0],
		1383: [true, 1113, 16, 2583]
	}
	if t in expected:
		if row != expected[t]:
			return {"error": "wrong collection or Lucky Find", "tick": t, "row": row}
		_milestones[t] = row
	return {}


static func _start_ferry(w: SimWorld) -> bool:
	return (
		w.rng_seed == SEED
		and w.front != null
		and w.front.weather == "fog"
		and w.front.objective == "evacuate"
		and w.commander.escalation == 27
		and w.siege.incidents.barn_gold == 1004
		and w.siege.incidents.barn_spot == Vector2(2070, 1618)
		and w.siege.fortress.gates.size() == 4
		and w.water != null
		and w.water.areas.size() == 4
	)


static func _current(w: SimWorld) -> Array:
	return [
		w.siege.incidents.barn_taken,
		w.supplies.found_gold,
		w.front.evacuated,
		w.siege.incidents.find_ready_at
	]


func _settle(id: String) -> Dictionary:
	if _w.tick != (1838 if _ride else 1758) or _events != (1880 if _ride else 1708):
		return {"error": "incomplete ferry exposure", "tick": _w.tick, "events": _events}
	var owner := _right.live.owner
	var receipt: Dictionary = owner._native.call(&"receipt", _generation, _w.tick)
	if receipt.get("evacuated") != 16 or receipt.get("barn_taken") != _ride:
		return {"error": "terminal purse or evacuation"}
	if _ride and receipt.get("found_gold") != 1113:
		return {"error": "wrong final found gold"}
	var row := super._settle(id)
	if not row.has("error") and row.orders != (2 if _ride else 0):
		return {"error": "unexpected replay command count"}
	return row
