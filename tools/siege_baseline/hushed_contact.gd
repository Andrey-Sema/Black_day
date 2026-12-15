extends "res://tools/siege_baseline/contact_parity.gd"
## Real ford defense, living named objective, exact Replay and isolated
## negative receipt variants. No mutations to either compared battle.
const MISSION := "hushed_gates"
const SEED := 15044
const Day = preload("res://src/sim/siege/siege_session_day.gd")
var _milestones := {}


func _initialize() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		printerr("Matching native owner required")
		quit(2)
		return
	var row := _run_hushed()
	print("HUSHED_LIVE ", JSON.stringify(row))
	quit(int(row.has("error")))


func _run_hushed() -> Dictionary:
	_db = GameDB.load_default(20)
	var p := Trials.start_profile(_db, MISSION)
	if p == null or p.prepare(_db, MISSION) == null:
		return {"error": "story"}
	var save := StoryCodec.encode(p)
	var path := "res://tools/bench/scenarios/raven_keep_contact.json"
	var cfg: Dictionary = DataConvert.parse_json(FileAccess.get_file_as_string(path))
	cfg.name = MISSION
	cfg.battle.skip_to_tick = 1400
	cfg.battle.warmup_s = 0
	cfg.battle.measure_s = 30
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
	var v := _right.world
	match _w.tick:
		0:
			if not _ford(_w) or not _ford(v):
				return {"error": "wrong ford state"}
			_milestones.ford = ["rain", "commander", 2, 4]
		1, 686, 1371:
			return _wave(v, _w.tick)
		319, 320:
			var a := _w.get_unit(115)
			var b := v.get_unit(115)
			if a == null or b == null or a.hp != (363 if _w.tick == 319 else 364) or a.hp != b.hp:
				return {"error": "published infirmary healing", "tick": _w.tick}
			_milestones["hp_%d" % _w.tick] = a.hp
		1971:
			var a := _w.get_squad(29)
			var b := v.get_squad(29)
			if (
				a == null
				or b == null
				or _bits(a.facing.y) != "00000080"
				or _bits(b.facing.y) != _bits(a.facing.y)
			):
				return {"error": "ford signed-zero", "tick": _w.tick}
			_milestones.facing_y_le_f32 = _bits(a.facing.y)
	return {}


static func _bits(value: float) -> String:
	var raw := PackedByteArray()
	raw.resize(4)
	raw.encode_float(0, value)
	return raw.hex_encode()


static func _ford(w: SimWorld) -> bool:
	if w.front == null or w.water == null or w.commander == null:
		return false
	var ids := PackedInt32Array()
	for g in w.siege.fortress.gates:
		ids.append(g.index)
	return (
		w.front.weather == "rain"
		and w.front.objective == "commander"
		and w.front.camp_id == -1
		and w.front.visibility() == 1.0
		and w.water.areas.size() == 2
		and ids == PackedInt32Array([9, 16, 53, 60])
		and w.commander.escalation == 20
		and w.rng_seed == SEED
		and w.siege.incidents.barn_bandits
	)


func _wave(v: SimWorld, t: int) -> Dictionary:
	var a := _w.commander
	var b := v.commander
	var expected := {1: [7, 2650, 1215], 686: [7, 5425, 2550], 1371: [8, 8625, 4340]}
	var row := [a.main_section, a.spent, a.west_spent]
	var marshal := v.get_squad(13)
	if (
		row != expected[t]
		or row != [b.main_section, b.spent, b.west_spent]
		or v.front.boss_squad != 13
		or marshal == null
		or marshal.def.id != &"imperial_marshal"
	):
		return {"error": "marshal deployment", "tick": t}
	_milestones[t] = row
	return {}


func _settle(id: String) -> Dictionary:
	var v := _right.world
	if (
		_w.tick != 2232
		or _w.get_winner() != 1
		or _w.front.objective_met(_w)
		or v.front.objective_met(v)
		or _w.get_squad(13) == null
		or v.get_squad(13) == null
	):
		return {"error": "marshal objective", "tick": _w.tick}
	var probe := _receipt_mismatch()
	if not probe.ok:
		return {"error": "marshal receipt variants", "probe": probe}
	var row := super._settle(id)
	row.marshal_receipt = probe
	return row


func _receipt_mismatch() -> Dictionary:
	var owner := _right.live.owner
	var day := _right.live.transaction
	# Take a copy of the real terminal receipt. Compact away other units in
	# a private world, then try wrong ID and a false death. Main settles
	# with the original receipt after this probe.
	var receipt: Dictionary = owner._native.call(&"receipt", _generation, _w.tick)
	var army: PackedInt64Array = receipt.get("troops", PackedInt64Array())
	if receipt.get("boss_squad") != 13 or not receipt.get("boss_fell") is bool or receipt.boss_fell:
		return {"ok": false}
	for at in range(0, army.size(), 4):
		if army[at] != 13:
			army[at + 2] = 0
	receipt.troops = army
	var isolated := BattleSetup.from_replay(_db, CampaignBattle.scenario(_b.battle, _db))
	if (
		not day._army(isolated, receipt)
		or isolated.squads.size() != 1
		or isolated.squads[0].id != 13
	):
		return {"ok": false}
	receipt.boss_squad = 14
	var bad_id := not Day.DefenseDay._camp(isolated, receipt, owner._types)
	receipt.boss_squad = 13
	receipt.boss_fell = true
	var bad_death := not Day.DefenseDay._camp(isolated, receipt, owner._types)
	receipt.boss_fell = false
	var good := Day.DefenseDay._camp(isolated, receipt, owner._types)
	return {
		"ok": bad_id and bad_death and good and isolated.front.boss_squad == 13,
		"wrong_id_refused": bad_id,
		"false_death_refused": bad_death,
		"living_13_accepted": good
	}
