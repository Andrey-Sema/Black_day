extends "res://tools/siege_baseline/contact_parity.gd"
## The native owner must restore an outstanding reserve without paying it twice.
## Rebuild immediately before both releases, then compare the published frames.
const MISSION := "ash_citadel"
const SEED := 4758
const RESERVES := {
	360: [1520, 651, 361], 361: [2170, 0, 0], 1045: [3620, 652, 1046], 1046: [4270, 0, 0]
}

var _checkpoints: Array[int] = []
var _reserves := {}
var _approach: Array[Vector2] = []


func _initialize() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		printerr("Matching native owner required")
		quit(2)
		return
	var row := _run_ash()
	print("ASH_LIVE ", JSON.stringify(row))
	quit(int(row.has("error")))


func _run_ash() -> Dictionary:
	_db = GameDB.load_default(20)
	var story := Trials.start_profile(_db, MISSION)
	if story == null or story.prepare(_db, MISSION) == null:
		return {"error": "story"}
	var save := StoryCodec.encode(story)
	var path := "res://tools/bench/scenarios/raven_keep_contact.json"
	var cfg: Dictionary = DataConvert.parse_json(FileAccess.get_file_as_string(path))
	cfg.name = MISSION
	cfg.battle.skip_to_tick = 1045
	cfg.battle.warmup_s = 0
	cfg.battle.measure_s = 40
	cfg.erase("journal")
	_ca = BenchConfig.parse(JSON.stringify(cfg), path.get_base_dir())
	_cb = BenchConfig.parse(JSON.stringify(cfg), path.get_base_dir())
	if not _ca.is_valid() or not _cb.is_valid():
		return {"error": "configuration", "details": _ca.errors}
	_ca.journal.seed = SEED
	_cb.journal.seed = SEED
	var row := _compare(MISSION, save)
	row.save_sha256 = save.sha256_text()
	row.restores = _checkpoints
	row.reserves = _reserves
	row.approach = _approach.map(func(pos: Vector2) -> Array: return [pos.x, pos.y])
	return row


func _restore() -> Dictionary:
	var issue := super._restore()
	if issue.is_empty():
		_checkpoints.append(_w.tick)
	return issue


func _verify() -> Dictionary:
	var issue := super._verify()
	if issue.is_empty() and _w.tick == 360:
		issue = _restore()
	if not issue.is_empty():
		return issue
	var v := _right.world
	if (
		_w.tick == 0
		and (
			_w.rng_seed != SEED
			or _w.commander.escalation != 7
			or _w.siege.incidents.barn_gold != 892
			or _w.siege.incidents.barn_bandits
		)
	):
		return {"error": "wrong mission"}
	var a := _budget(_w)
	var b := _budget(v)
	if a != b:
		return {"error": "reserve projection", "tick": _w.tick, "a": a, "b": b}
	if _w.tick in RESERVES:
		var checkpoint: Array = RESERVES[_w.tick]
		# Expiry may be retained for display; do not infer a second reserve
		# once the gold is zero. Within both paths all fields still match.
		if a[0] != checkpoint[0] or a[1] != checkpoint[1] or (a[1] > 0 and a[2] != checkpoint[2]):
			return {"error": "unexpected reserve", "tick": _w.tick, "a": a}
		_reserves[_w.tick] = a
	if _w.tick == 1829:
		var s := _w.get_squad(14)
		var pos := s.intent_point
		var direct := _w.siege.fortress.ground_goal(s.anchor, pos, s.def.radius)
		_approach = [
			_w.siege.works.detour(s.anchor, direct, s.def.radius), _w.siege.anchor_goal(s, pos)
		]
	return {}


static func _budget(w: SimWorld) -> Array:
	var d := w.commander
	return [d.spent, d.ruses.reserve_gold, d.ruses.reserve_at]


func _settle(id: String) -> Dictionary:
	if (
		_w.tick != 2274
		or _checkpoints != [360, 1045]
		or _reserves.size() != 4
		or _approach != [Vector2(1190, 617), Vector2(1190, 693)]
	):
		return {"error": "incomplete exposure", "tick": _w.tick}
	return super._settle(id)
