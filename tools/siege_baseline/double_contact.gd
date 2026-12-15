extends "res://tools/siege_baseline/contact_parity.gd"
## Actual Drum Keep from the full playable route; separate isolated purchase
## probes deliberately alter the ladder request and are not campaign evidence.
const MISSION := "drum_keep"
const SEED := 6624
var _split := {}


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if not NativeBridge.enabled or not NativeBridge.available():
		quit(2)
		return
	var result := {}
	if args == PackedStringArray(["--purchase"]):
		result = _purchase_probes()
	elif args == PackedStringArray(["--drum"]):
		result = _run_drum()
	else:
		printerr("Use --drum or --purchase")
		quit(2)
		return
	print("DOUBLE_LIVE ", JSON.stringify(result))
	quit(int(result.has("error")))


func _run_drum() -> Dictionary:
	_db = GameDB.load_default(20)
	var p := Trials.start_profile(_db, MISSION)
	if p == null or p.prepare(_db, MISSION) == null:
		return {"error": "story"}
	var save := StoryCodec.encode(p)
	var path := "res://tools/bench/scenarios/raven_keep_contact.json"
	var data: Dictionary = DataConvert.parse_json(FileAccess.get_file_as_string(path))
	data.name = MISSION
	data.battle.skip_to_tick = 1400
	data.battle.warmup_s = 0
	data.battle.measure_s = 25
	data.erase("journal")
	_ca = BenchConfig.parse(JSON.stringify(data), path.get_base_dir())
	_cb = BenchConfig.parse(JSON.stringify(data), path.get_base_dir())
	if not _ca.is_valid() or not _cb.is_valid():
		return {"error": "configuration", "details": _ca.errors}
	_ca.journal.seed = SEED
	_cb.journal.seed = SEED
	var row := _compare(MISSION, save)
	row.save_sha256 = save.sha256_text()
	row.split = _split
	return row


func _verify() -> Dictionary:
	var issue := super._verify()
	if not issue.is_empty():
		return issue
	var v := _right.world
	if (
		_w.tick == 0
		and (_w.rng_seed != SEED or _w.commander.oaths != AssaultDirector.Oath.DOUBLE_FRONT)
	):
		return {"error": "wrong campaign start"}
	if _w.tick in [1371, 1400]:
		var a := _flank(_w)
		var b := _flank(v)
		if a != b:
			return {"error": "projected split", "tick": _w.tick, "a": a, "b": b}
		_split[_w.tick] = a
		if (
			_w.tick == 1371
			and (
				a.origin != 11
				or (a.squads as Array).size() != 8
				or (a.machines as Array).size() != 6
				or a.kind != AssaultRuses.Kind.SPLIT
				or a.spending != [6855, 3420]
			)
		):
			return {"error": "wrong split", "tick": _w.tick, "a": a}
	return {}


static func _flank(w: SimWorld) -> Dictionary:
	var d := w.commander
	var r := d.ruses
	return {
		"kind": r.kind,
		"squads": Array(r.squads),
		"machines": Array(r.machines),
		"origin": r.origin,
		"destination": r.target,
		"turned": r.turned,
		"spending": [d.spent, d.west_spent]
	}


func _settle(id: String) -> Dictionary:
	if _w.tick != 2073 or _split.size() != 2:
		return {"error": "incomplete exposure", "tick": _w.tick}
	return super._settle(id)


func _purchase_probes() -> Dictionary:
	var result := {}
	var db := GameDB.load_default(20)
	for ladders: int in [1, 3]:
		var trace := _buy(db, ladders)
		if trace.has("error"):
			trace.ladders = ladders
			return trace
		result[ladders] = trace
	return {"purchase": result}


func _buy(db: GameDB, ladders: int) -> Dictionary:
	var p := Trials.start_profile(db, MISSION)
	if p == null or p.prepare(db, MISSION) == null or not CampaignBattle.begin(p.battle, false):
		return {"error": "setup"}
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(p.battle, db))
	w.native = null
	w.grid.target_mirror = null
	w.soldier_batch = null
	w.siege.traps.clear()
	w.commander.extra_ladders = ladders
	var owner := SiegeSession._begin_defense(w, GEN, true)
	var record := Checked.new()
	if owner == null or record.capture(w, GEN) != owner.snapshot():
		return {"error": "isolated purchase admission"}
	w.step()
	if not owner.step() or record.capture(w, GEN) != owner.snapshot():
		return {"error": "purchase parity", "tick": 1}
	var a: Array = []
	var flank := w.commander.alternate_front(w)
	for squad in w.allied_squads(1):
		if squad.assault_lane == flank:
			a.append(squad.def.id)
	var receipt := w.commander.spent
	if (
		flank != 11
		or (ladders == 1 and (receipt != 2285 or a != [&"spearman", &"rondashier", &"crossbowman"]))
	):
		return {"error": "partial purchase", "spent": receipt, "units": a}
	if ladders == 3 and (receipt != 2225 or not a.is_empty()):
		return {"error": "unfunded purchase", "spent": receipt, "units": a}
	return {"spent": receipt, "flank": flank, "units": a, "tick": 1}
