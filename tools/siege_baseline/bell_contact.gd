extends "res://tools/siege_baseline/contact_parity.gd"
## Verify live healing, escort publication, and a wounded rear straggler.
const MISSION := "bellfoundry"
const SEED := 4136
var _milestones := {}


func _initialize() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		printerr("Matching native owner required")
		quit(2)
		return
	var row := _run_bell()
	print("BELL_LIVE ", JSON.stringify(row))
	quit(int(row.has("error")))


func _run_bell() -> Dictionary:
	_db = GameDB.load_default(20)
	var story := Trials.start_profile(_db, MISSION)
	if story == null or story.prepare(_db, MISSION) == null:
		return {"error": "story"}
	var save := StoryCodec.encode(story)
	var path := "res://tools/bench/scenarios/raven_keep_contact.json"
	var data: Dictionary = DataConvert.parse_json(FileAccess.get_file_as_string(path))
	data.name = MISSION
	data.battle.skip_to_tick = 360
	data.battle.warmup_s = 0
	data.battle.measure_s = 60
	data.erase("journal")
	_ca = BenchConfig.parse(JSON.stringify(data), path.get_base_dir())
	_cb = BenchConfig.parse(JSON.stringify(data), path.get_base_dir())
	if not _ca.is_valid() or not _cb.is_valid():
		return {"error": "configuration", "details": _ca.errors}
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
			if _w.rng_seed != SEED or _w.commander.escalation != 6:
				return {"error": "wrong mission"}
		1:
			var s := v.get_squad(15)
			if s == null or s.def.id != &"shield_captain" or s.escort_id != 14:
				return {"error": "escort", "tick": _w.tick}
			_milestones.escort = [s.id, s.escort_id]
		239, 240:
			var actual := v.get_unit(109)
			var expected := 108 if _w.tick == 239 else 109
			if actual == null or actual.hp != expected or _w.get_unit(109).hp != expected:
				return {"error": "healing", "tick": _w.tick}
			_milestones["hp_%d" % _w.tick] = actual.hp
		686:
			if _w.commander.plan.kind != AttackPlan.Kind.ECHELON:
				return {"error": "expected echelon"}
			_milestones.second_wave = "echelon"
		1799, 1800:
			var info := _west(v)
			if info.is_empty():
				return {"error": "western passage", "tick": _w.tick}
			_milestones["west_%d" % _w.tick] = info
	return {}


func _west(v: SimWorld) -> Dictionary:
	var straggler := _w.get_unit(278)
	var view := v.get_unit(278)
	var squad := _w.get_squad(41)
	if straggler == null or view == null or squad == null:
		return {}
	if straggler.withdrawing != view.withdrawing or straggler.pos != view.pos:
		return {}
	var rear := _w.siege.fortress.ring.rear_x
	if (
		_w.tick == 1799
		and (
			not straggler.withdrawing
			or straggler.pos.x >= rear
			or _w.get_unit(274).pos.x < rear
			or SquadRouting.uses_narrow_gate(_w, squad, squad.intent_point)
		)
	):
		return {}
	return {
		"withdrawing": straggler.withdrawing,
		"x": straggler.pos.x,
		"rear": rear,
		"anchor": str(squad.anchor)
	}


func _settle(id: String) -> Dictionary:
	if _w.tick != 2442 or _milestones.size() != 6:
		return {"error": "incomplete exposure", "tick": _w.tick}
	return super._settle(id)
