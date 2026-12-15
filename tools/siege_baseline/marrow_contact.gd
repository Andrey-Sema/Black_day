extends "res://tools/siege_baseline/contact_parity.gd"
## Authored Marrow through settlement: check the war captain's escort and
## each scheduled reserve. No artificial morale/position mutation.
const MISSION := "marrow_gate"
const SEED := 6002
const RELEASES := {361: 2160, 1046: 4400, 1731: 6640}

var _milestones := {}
var _cry_cooldown_seen := false


func _initialize() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		printerr("Matching native owner required")
		quit(2)
		return
	var row := _run_marrow()
	print("MARROW_LIVE ", JSON.stringify(row))
	quit(int(row.has("error")))


func _run_marrow() -> Dictionary:
	_db = GameDB.load_default(20)
	var p := Trials.start_profile(_db, MISSION)
	if p == null or p.prepare(_db, MISSION) == null:
		return {"error": "story"}
	var save := StoryCodec.encode(p)
	var path := "res://tools/bench/scenarios/raven_keep_contact.json"
	var cfg: Dictionary = DataConvert.parse_json(FileAccess.get_file_as_string(path))
	cfg.name = MISSION
	cfg.battle.skip_to_tick = 360
	cfg.battle.warmup_s = 0
	cfg.battle.measure_s = 70
	cfg.erase("journal")
	_ca = BenchConfig.parse(JSON.stringify(cfg), path.get_base_dir())
	_cb = BenchConfig.parse(JSON.stringify(cfg), path.get_base_dir())
	if not _ca.is_valid() or not _cb.is_valid():
		return {"error": "configuration"}
	_ca.journal.seed = SEED
	_cb.journal.seed = SEED
	var row := _compare(MISSION, save)
	row.save_sha256 = save.sha256_text()
	row.waves = _milestones
	row.natural_cry_cooldown_seen = _cry_cooldown_seen
	return row


func _verify() -> Dictionary:
	var issue := super._verify()
	if not issue.is_empty():
		return issue
	var v := _right.world
	var s := _w.get_squad(15)
	if s != null and s.def.id == &"war_captain" and s.ability_ready > 0:
		_cry_cooldown_seen = true
	if _w.tick == 1:
		var captain := v.get_squad(15)
		if (
			captain == null
			or captain.def.id != &"war_captain"
			or captain.escort_id != 14
			or _w.commander.escalation != 9
			or _w.commander.oaths != 0
		):
			return {"error": "escort", "tick": _w.tick}
		_milestones.escort = [captain.id, captain.escort_id]
	return _reserve(v)


func _reserve(v: SimWorld) -> Dictionary:
	var da := _w.commander
	var db := v.commander
	var a := [da.spent, da.west_spent, da.ruses.reserve_gold, da.ruses.reserve_at]
	var b := [db.spent, db.west_spent, db.ruses.reserve_gold, db.ruses.reserve_at]
	if a != b:
		return {"error": "projected reserve", "tick": _w.tick, "a": a, "b": b}
	var t := _w.tick
	if t in RELEASES:
		if a[0] != RELEASES[t] or a[2] != 0:
			return {"error": "release", "tick": t, "observed": a}
		_milestones[t] = a
	elif t + 1 in RELEASES:
		if da.ruses.reserve_gold <= 0 or da.ruses.reserve_at != t + 1:
			return {"error": "missing reserve", "tick": t, "observed": a}
		_milestones[t] = a
	return {}


func _settle(id: String) -> Dictionary:
	if _w.tick != 2108 or _milestones.size() != 7:
		return {"error": "incomplete exposure", "tick": _w.tick}
	return super._settle(id)
