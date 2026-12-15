extends "res://tools/siege_baseline/contact_parity.gd"
## Compare the same unmodified campaign path used by the admission matrix,
## but include the live presentation, restored owner, quota and turret state.
const MISSION := "pale_bridge"
const SEED := 3825

var _checks := 0
var _peak_quota := 0
var _damage_tick := -1
var _damaged_tower := 0


func _initialize() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		printerr("Matching native owner required")
		quit(2)
		return
	var row := _run_pale()
	print("PALE_LIVE ", JSON.stringify(row))
	quit(int(row.has("error")))


func _run_pale() -> Dictionary:
	_db = GameDB.load_default(20)
	var story := Trials.start_profile(_db, MISSION)
	if story == null or story.prepare(_db, MISSION) == null:
		return {"error": "story"}
	var save := StoryCodec.encode(story)
	var path := "res://tools/bench/scenarios/raven_keep_contact.json"
	var data: Dictionary = DataConvert.parse_json(FileAccess.get_file_as_string(path))
	data.name = MISSION
	data.battle.skip_to_tick = 1400
	data.battle.warmup_s = 0
	data.battle.measure_s = 40
	data.erase("journal")
	var text := JSON.stringify(data)
	_ca = BenchConfig.parse(text, path.get_base_dir())
	_cb = BenchConfig.parse(text, path.get_base_dir())
	if not _ca.is_valid() or not _cb.is_valid():
		return {"error": "configuration", "details": _ca.errors}
	_ca.journal.seed = SEED
	_cb.journal.seed = SEED
	var row := _compare(MISSION, save)
	row.save_sha256 = save.sha256_text()
	row.turret_ticks = _checks
	row.damage_tick = _damage_tick
	row.tower_site = _damaged_tower
	row.peak_catapult_quota = _peak_quota
	return row


func _verify() -> Dictionary:
	var status := super._verify()
	if not status.is_empty():
		return status
	var v := _right.world
	if _w.tick == 0 and (_w.rng_seed != SEED or _w.commander.escalation != 5 or _w.front != null):
		return {"error": "wrong campaign input"}
	var aq := _w.siege.catapult_quota
	var bq := v.siege.catapult_quota
	if aq.cap != 1 or bq.cap != 1 or aq.fielded != bq.fielded or aq.fielded > aq.cap:
		return {"error": "quota", "tick": _w.tick, "a": aq.fielded, "b": bq.fielded}
	_peak_quota = maxi(_peak_quota, aq.fielded)
	return _turrets(v)


func _turrets(v: SimWorld) -> Dictionary:
	var a := _w.siege.ring_turrets.towers
	var b := v.siege.ring_turrets.towers
	if a.is_empty() or a.size() != b.size():
		return {"error": "tower count", "tick": _w.tick}
	for i in a.size():
		var turret := a[i]
		var projected := b[i]
		if (
			turret.site != projected.site
			or turret.hp != projected.hp
			or turret.heat_until != projected.heat_until
			or turret.struck_until != projected.struck_until
			or turret.ready_at != projected.ready_at
			or turret.aim != projected.aim
		):
			return {"error": "projected tower", "tick": _w.tick, "site": turret.site}
		if _damage_tick < 0 and turret.profile.hp == 300 and turret.hp == 192:
			_damage_tick = _w.tick
			_damaged_tower = turret.site
	_checks = _w.tick
	return {}


func _settle(id: String) -> Dictionary:
	if _w.tick != 2447 or _peak_quota != 1 or _damage_tick < 2340 or _damage_tick > 2355:
		return {"error": "missing expected exposure", "tick": _w.tick}
	return super._settle(id)
