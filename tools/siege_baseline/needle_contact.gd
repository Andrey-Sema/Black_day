extends "res://tools/siege_baseline/pale_contact.gd"
## The smaller veteran ring has three gates/seven towers. Check the original
## second wave and a separate gate journal using the same authored profile.
const NEEDLE := "needle_fort"
const NEEDLE_SEED := 7246

var _gates_active := false
var _gate_states := {}
var _gate_effects := 0
var _first_gate_only := false
var _first_order := {}
var _wave := {}
var _known_engines := {}


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if (
		not NativeBridge.enabled
		or not NativeBridge.available()
		or (
			args
			not in [
				PackedStringArray(["--control"]),
				PackedStringArray(["--gates"]),
				PackedStringArray(["--first-gate"])
			]
		)
	):
		printerr("Matching native owner and --control, --gates or --first-gate required")
		quit(2)
		return
	_gates_active = args[0] != "--control"
	_first_gate_only = args[0] == "--first-gate"
	var row := _run_needle()
	print("NEEDLE_LIVE ", JSON.stringify(row))
	quit(int(row.has("error")))


func _run_needle() -> Dictionary:
	_db = GameDB.load_default(20)
	var story := Trials.start_profile(_db, NEEDLE)
	if story == null or story.prepare(_db, NEEDLE) == null:
		return {"error": "story"}
	var save := StoryCodec.encode(story)
	if not CampaignBattle.begin(story.battle, false):
		return {"error": "start"}
	var reference := BattleSetup.from_replay(_db, CampaignBattle.scenario(story.battle, _db))
	var path := "res://tools/bench/scenarios/raven_keep_contact.json"
	var cfg: Dictionary = DataConvert.parse_json(FileAccess.get_file_as_string(path))
	cfg.name = NEEDLE
	cfg.battle.skip_to_tick = 1400
	cfg.battle.warmup_s = 0
	cfg.battle.measure_s = 10 if _gates_active else 30
	cfg.erase("journal")
	if _gates_active:
		var commands := _all_gates(reference)
		_first_order = commands[0]
		if _first_gate_only:
			commands.resize(1)
		cfg.journal = {"seed": NEEDLE_SEED, "orders": commands}
	_ca = BenchConfig.parse(JSON.stringify(cfg), path.get_base_dir())
	_cb = BenchConfig.parse(JSON.stringify(cfg), path.get_base_dir())
	if not _ca.is_valid() or not _cb.is_valid():
		return {"error": "configuration", "details": _ca.errors}
	if not _gates_active:
		_ca.journal.seed = NEEDLE_SEED
		_cb.journal.seed = NEEDLE_SEED
	var row := _compare(NEEDLE, save)
	row.save_sha256 = save.sha256_text()
	row.turret_ticks = _checks
	row.gate_ids = _gate_states.keys()
	row.gate_effects = _gate_effects
	row.first_order = _first_order
	row.second_wave = _wave
	return row


func _all_gates(w: SimWorld) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var action := SiegeCommand.Action
	for g in w.siege.fortress.gates:
		for op: SiegeCommand.Action in [
			action.CLOSE_GATE if g.leaves_open else action.OPEN_GATE,
			action.LOWER_GRATE,
			action.RAISE_GRATE,
			action.OPEN_GATE if g.leaves_open else action.CLOSE_GATE
		]:
			out.append(SiegeCommand.create(out.size() + 1, op, g.index).to_dict())
	return out


func _verify() -> Dictionary:
	# Override Pale's mission-specific checks, not the shared snapshot/replay
	# checks. Inspect the presentation of the projected owner directly.
	var expected := _rec.capture(_w, _generation)
	var actual := _right.live.owner.snapshot()
	if expected != actual:
		return {
			"error": "snapshot",
			"tick": _w.tick,
			"diff": Trials.diff(expected, actual),
			"gd": _rosters(_w),
			"cpp": _rosters(_right.world)
		}
	if _w.cpp_ticks != 0 or _right.world.cpp_ticks != _w.tick or _right.world.cpp_failed:
		return {"error": "owner", "tick": _w.tick}
	_digest.update(actual.to_byte_array())
	if _w.tick == _start:
		var status := _restore()
		if not status.is_empty():
			return status
	return _check_needle_projection(_right.world)


func _check_needle_projection(v: SimWorld) -> Dictionary:
	if _w.tick % 100 == 0 and not v.validate().is_empty():
		return {"error": "projection", "tick": _w.tick, "detail": v.validate()}
	if _w.siege.ring_turrets.towers.size() != 7 or _w.siege.fortress.gates.size() != 3:
		return {"error": "ring"}
	if (
		not _gates_active
		and _w.tick == 1
		and (_w.get_squad(26).def.id != &"life_mage" or _w.get_squad(27).def.id != &"bone_guard")
	):
		return {"error": "tent reinforcements"}
	if _w.tick == 685:
		for m in _w.siege.machines:
			_known_engines[m.id] = true
	if _w.tick == 686:
		_observe_ladder()
		if not _gates_active and not DataConvert.to_bool(_wave.ok):
			return {"error": "second wave", "detail": _wave}
	var gates := _gates(v)
	if not gates.is_empty():
		return gates
	return _turrets(v)


static func _rosters(w: SimWorld) -> Dictionary:
	var units := {}
	for s in w.allied_squads(1):
		var id := s.def.id
		units[id] = DataConvert.to_int(units.get(id)) + s.members.size()
	return {
		"army": units,
		"main": w.commander.main_section,
		"spent": w.commander.spent,
		"west_spent": w.commander.west_spent
	}


func _gates(v: SimWorld) -> Dictionary:
	for gate in _w.siege.fortress.gates:
		var p := v.siege.fortress.segment(gate.index)
		var state := [gate.leaves_open, gate.grate_raised]
		if (
			p not in v.siege.fortress.gates
			or state != [p.leaves_open, p.grate_raised]
			or gate.passable() != p.passable()
			or gate.hp != p.hp
		):
			return {"error": "gate", "tick": _w.tick, "index": gate.index}
		if _gates_active and _w.tick > 0 and _w.tick <= _ca.journal.commands.size():
			var order := _ca.journal.commands[_w.tick - 1] as SiegeCommand
			if order.target == gate.index and _gate_states[gate.index] != state:
				_gate_effects += 1
		_gate_states[gate.index] = state
	return {}


func _observe_ladder() -> void:
	var ladders: Array[Dictionary] = []
	var escort := _w.get_squad(27)
	if _gates_active:
		escort = null
		for s in _w.allied_squads(1):
			if s.def.id == &"bone_guard":
				escort = s
				break
	var selected := escort.climb_machine if escort != null else -1
	for m in _w.siege.machines:
		if m.profile.id == &"ladder" and not _known_engines.has(m.id):
			ladders.append({"id": m.id, "moved_at": m.moved_at, "lane": m.target_section})
	var skips := (
		not ladders.is_empty() and ladders.all(func(l: Dictionary) -> bool: return l.id != selected)
	)
	_wave = {
		"new_ladders": ladders,
		"selected": selected,
		"formation": _w.commander.plan.kind,
		"ok": skips and _w.commander.plan.kind == AttackPlan.Kind.T
	}


func _settle(id: String) -> Dictionary:
	if not _gates_active and _w.tick != 2170:
		return {"error": "unexpected control duration", "tick": _w.tick}
	if _gates_active and _gate_effects != _ca.journal.commands.size():
		return {"error": "not all gate actions changed state", "count": _gate_effects}
	# Do not re-apply Pale's map-specific checks. Preserve the common receipt test.
	if _w.tick < _finish or _contact == 0 or _ra.to_json() != _rb.to_json():
		return {"error": "incomplete fixture"}
	if _ca.journal.cursor != _ca.journal.commands.size():
		return {"error": "incomplete journal"}
	if (
		not CampaignBattle.settle(_a.battle, _w)
		or not _right.live.settle(_b.battle, _right.world)
		or StoryCodec.encode(_a) != StoryCodec.encode(_b)
		or _right.live.settle(_b.battle, _right.world)
		or StoryCodec.encode(_a) != StoryCodec.encode(_b)
	):
		return {"error": "settlement"}
	return {
		"id": id,
		"tick": _w.tick,
		"events": _events,
		"winner": _w.get_winner(),
		"in_window": _contact,
		"journal": _ca.journal.digest,
		"orders": _ra.commands.size(),
		"restored": _start,
		"settlement_sha256": StoryCodec.encode(_a).sha256_text(),
		"snapshot_sha256": _digest.finish().hex_encode()
	}
