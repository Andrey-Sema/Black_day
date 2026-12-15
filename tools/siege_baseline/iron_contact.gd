extends "res://tools/siege_baseline/contact_parity.gd"
## Iron Pass starts with the sortie gate open. Exercise every gate, restore
## through the ordinary replay path, then submit further orders on the new owner.
const OP = SiegeCommand.Action
const GATES := [9, 16, 49, 57, 65]
const MISSION := "iron_pass"

var _active := false
var _east := 0
var _west := 0
var _transitions := 0
var _captain_tick := -1
var _last := {}
var _checkpoints: Array[int] = []


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if (
		not NativeBridge.enabled
		or not NativeBridge.available()
		or args.size() != 1
		or args[0] not in ["--control", "--gates"]
	):
		printerr("Matching owner required; pass --control or --gates")
		quit(2)
		return
	_active = args[0] == "--gates"
	var result := _run_iron()
	print("IRON_LIVE ", JSON.stringify(result))
	quit(int(result.has("error")))


func _orders() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for index: int in GATES:
		var open := index == GATES[0]
		var ops := [
			OP.CLOSE_GATE if open else OP.OPEN_GATE,
			OP.LOWER_GRATE,
			OP.RAISE_GRATE,
			OP.OPEN_GATE if open else OP.CLOSE_GATE
		]
		for op: SiegeCommand.Action in ops:
			out.append(SiegeCommand.create(out.size() + 1, op, index).to_dict())
	for op: SiegeCommand.Action in [OP.OPEN_GATE, OP.LOWER_GRATE, OP.RAISE_GRATE, OP.CLOSE_GATE]:
		out.append(SiegeCommand.create(1381 + out.size(), op, 16).to_dict())
	return out


func _run_iron() -> Dictionary:
	_db = GameDB.load_default(20)
	var story := Trials.start_profile(_db, MISSION)
	if story == null or story.prepare(_db, MISSION) == null:
		return {"error": "story"}
	var save := StoryCodec.encode(story)
	var path := "res://tools/bench/scenarios/raven_keep_contact.json"
	var data: Dictionary = DataConvert.parse_json(FileAccess.get_file_as_string(path))
	data.name = MISSION
	# Matched observation window (1404,2204]. The two restores bracket
	# four commands on a new owner in the active case.
	data.battle.skip_to_tick = 1404
	data.battle.warmup_s = 0
	data.battle.measure_s = 40
	if _active:
		data.journal = {"seed": 10428, "orders": _orders()}
	else:
		data.erase("journal")
	var text := JSON.stringify(data)
	_ca = BenchConfig.parse(text, path.get_base_dir())
	_cb = BenchConfig.parse(text, path.get_base_dir())
	if not _ca.is_valid() or not _cb.is_valid():
		return {"error": "journal", "errors": _ca.errors}
	if not _active:
		_ca.journal.seed = 10428
		_cb.journal.seed = 10428
	var row := _compare(MISSION, save)
	row.save_sha256 = save.sha256_text()
	row.east_unit_ticks = _east
	row.west_unit_ticks = _west
	row.changes = _transitions
	row.captain_fell_at = _captain_tick
	return row


func _restore() -> Dictionary:
	var failure := super._restore()
	if failure.is_empty():
		_checkpoints.append(_w.tick)
	return failure


func _verify() -> Dictionary:
	var error := super._verify()
	if error.is_empty() and _w.tick == 1400:
		error = _restore()
	if not error.is_empty():
		return error
	var v := _right.world
	if _w.tick == 0:
		var f := _w.front
		var fort := _w.siege.fortress
		if (
			f == null
			or f.weather != "winter"
			or f.terrain != "pass"
			or f.objective != "sortie"
			or f.camp_id != 1
			or f.objective_met(_w)
			or _w.rng_seed != 10428
			or fort.gate_index != 9
			or not fort.segment(9).passable()
		):
			return {"error": "authored mission"}
	if _w.player_captain_fell != v.player_captain_fell or _w.get_winner() != v.get_winner():
		return {"error": "general or outcome", "tick": _w.tick}
	if _w.player_captain_fell and _captain_tick < 0:
		_captain_tick = _w.tick
	if _w.tick > 400 and _w.tick <= 1600:
		var fort := _w.siege.fortress
		for u in _w.units:
			if u.team == 1:
				_east += int(absf(u.pos.x - fort.x) < 120)
				_west += int(absf(u.pos.x - fort.ring.rear_x) < 120)
	return _view(v)


func _view(v: SimWorld) -> Dictionary:
	var a := _w.siege
	var b := v.siege
	if (
		a.fortress.gates.size() != 5
		or b.fortress.gates.size() != 5
		or a.ring_turrets.towers.size() != 9
		or b.ring_turrets.towers.size() != 9
	):
		return {"error": "assets", "tick": _w.tick}
	for index: int in GATES:
		var gate := a.fortress.segment(index)
		var projected := b.fortress.segment(index)
		var state := [gate.leaves_open, gate.grate_raised]
		if (
			gate not in a.fortress.gates
			or projected not in b.fortress.gates
			or state != [projected.leaves_open, projected.grate_raised]
			or gate.passable() != projected.passable()
			or gate.hp != projected.hp
		):
			return {"error": "gate", "tick": _w.tick, "section": index}
		if _w.tick > 0 and _last[index] != state:
			if _active and (_w.tick <= 20 or (_w.tick > 1400 and _w.tick <= 1404)):
				var at := _w.tick - 1 if _w.tick <= 20 else _w.tick - 1381
				if (_ca.journal.commands[at] as SiegeCommand).target == index:
					_transitions += 1
		_last[index] = state
	for i in 9:
		var t := a.ring_turrets.towers[i]
		var p := b.ring_turrets.towers[i]
		if (
			t.site != p.site
			or t.hp != p.hp
			or t.ready_at != p.ready_at
			or t.heat_until != p.heat_until
			or t.struck_until != p.struck_until
			or t.aim != p.aim
		):
			return {"error": "turret", "tick": _w.tick, "index": i}
	var camp := a.get_machine(1)
	var other := b.get_machine(1)
	if (
		camp == null
		or other == null
		or camp.profile.id != &"field_camp"
		or camp.profile.id != other.profile.id
		or camp.hp != other.hp
		or camp.pos != other.pos
		or camp.active() != other.active()
		or _w.front.objective_met(_w) != v.front.objective_met(v)
	):
		return {"error": "camp", "tick": _w.tick}
	return {}


func _settle(id: String) -> Dictionary:
	if _checkpoints != [1400, 1404] or _east == 0 or _west == 0 or (_active and _transitions < 24):
		return {"error": "incomplete exposure", "tick": _w.tick}
	if not _active and (_w.tick != 2457 or _captain_tick != 2457 or _w.get_winner() != 1):
		return {"error": "unexpected control outcome", "tick": _w.tick}
	var row := super._settle(id)
	row.erase("gate_checks")
	row.restores = _checkpoints
	row.all_gate_ticks = _w.tick
	row.camp_hp = _w.siege.get_machine(1).hp
	return row
