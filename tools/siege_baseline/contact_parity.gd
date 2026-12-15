extends SceneTree
## Functional acceptance, never a timer. One publication per tick so that a
## failure identifies the first divergent event or simulation snapshot.
const Checked = preload("res://src/core/siege_checked_state.gd")
const Proof = preload("res://src/core/siege_proof.gd")
const Trials = preload("res://tools/siege_baseline/defense_trials.gd")
const Generator = preload("res://tools/bench/make_contact.gd")
const GEN := 23012
const FIELDS := [
	"type",
	"source_id",
	"source_team",
	"target_id",
	"from",
	"to",
	"amount",
	"ranged",
	"critical",
	"source_z",
	"target_z",
	"projectile_kind",
	"line",
	"plain",
	"priority",
	"wink"
]

var _db: GameDB
var _a: StoryProfile
var _b: StoryProfile
var _left: SimRunner
var _right: SimRunner
var _ca: BenchConfig
var _cb: BenchConfig
var _ra: Replay
var _rb: Replay
var _w: SimWorld
var _start: int
var _finish: int
var _events: int
var _contact: int
var _at_gate: int
var _digest: HashingContext
var _rec: Checked
var _generation := GEN


func _initialize() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		printerr("C++ required; no benchmark claim")
		quit(2)
		return
	var id := "raven_keep" if OS.get_cmdline_user_args().has("--defense") else "ridge_pass"
	var result := {}
	var args := OS.get_cmdline_user_args()
	if args.size() == 1 and args[0].begins_with("--map="):
		result = _generated_contact(args[0].trim_prefix("--map="), true)
	elif args.size() == 1 and args[0].begins_with("--gate-map="):
		result = _generated_contact(args[0].trim_prefix("--gate-map="), false)
	elif args.is_empty() or args == PackedStringArray(["--defense"]):
		result = _play(id)
	else:
		result = {"error": "Use --defense, --map=<assault_id> or --gate-map=<defense_id>"}
	print("CONTACT_PARITY ", JSON.stringify(result))
	quit(int(result.has("error")))


func _owner(state: CampaignState, db: GameDB, generation: int) -> SimRunner:
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var b := SimRunner.new(w, false)
	if state.story_assault:
		if not b.begin_assault(state, generation):
			return null
	elif not b.has_method("begin_defense") or not b.call("begin_defense", state, generation):
		return null
	return b


func _play(id: String) -> Dictionary:
	var path := "res://tools/bench/scenarios/%s_contact.json" % id
	var txt := FileAccess.get_file_as_string(path)
	_ca = BenchConfig.parse(txt, path.get_base_dir())
	_cb = BenchConfig.parse(txt, path.get_base_dir())
	if not _ca.is_valid() or not _cb.is_valid() or _ca.journal.commands.is_empty():
		return {"error": "fixture"}
	var save := FileAccess.get_file_as_string(_ca.save_path)
	_db = GameDB.load_default(20)
	return _compare(id, save)


## Generate the canonical expedition or two-gate journal without
## overriding the authored seed, unlocks, budget or army composition.
func _generated_contact(id: String, assault: bool) -> Dictionary:
	_db = GameDB.load_default(20)
	if not id in _db.story.order or _db.story.is_assault(id) != assault:
		return {"error": "Expected a catalog ID matching the chosen mode"}
	var profile := Trials.start_profile(_db, id)
	if profile == null or profile.prepare(_db, id) == null:
		return {"error": "route"}
	var save := StoryCodec.encode(profile)
	if not CampaignBattle.begin(profile.battle, false):
		return {"error": "start"}
	var refworld := BattleSetup.from_replay(_db, CampaignBattle.scenario(profile.battle, _db))
	var orders := Generator.attack_orders(refworld) if assault else Generator.gate_orders(refworld)
	if orders.is_empty() or (not assault and orders.size() != 8):
		return {"error": "orders"}
	var fixture := "ridge_pass" if assault else "raven_keep"
	var baseline := "res://tools/bench/scenarios/%s_contact.json" % fixture
	var scenario: Dictionary = DataConvert.parse_json(FileAccess.get_file_as_string(baseline))
	scenario.name = id
	scenario.journal = {"seed": refworld.rng_seed, "orders": orders}
	var text := JSON.stringify(scenario)
	_ca = BenchConfig.parse(text, baseline.get_base_dir())
	_cb = BenchConfig.parse(text, baseline.get_base_dir())
	if not _ca.is_valid() or not _cb.is_valid():
		return {"error": "journal"}
	var row := _compare(id, save)
	row.id = id
	row.seed = refworld.rng_seed
	row.actors = refworld.units.size()
	if assault:
		row.policy = refworld.assault_player.director.policy
	row.machines = refworld.siege.machines.size()
	row.save_sha256 = save.sha256_text()
	row.journal = _ca.journal.digest
	return row


func _compare(id: String, save: String) -> Dictionary:
	_a = StoryCodec.decode(save, _db)
	_b = StoryCodec.decode(save, _db)
	if (
		_a == null
		or _b == null
		or not CampaignBattle.begin(_a.battle, false)
		or not CampaignBattle.begin(_b.battle, false)
	):
		return {"error": "cannot start"}
	_ra = CampaignBattle.scenario(_a.battle, _db)
	_rb = CampaignBattle.scenario(_b.battle, _db)
	_w = BattleSetup.from_replay(_db, _ra)
	_w.native = null
	_w.soldier_batch = null
	_w.grid.target_mirror = null
	_left = SimRunner.new(_w, false)
	_right = _owner(_b.battle, _db, GEN)
	_rec = Checked.new()
	if _right == null or not _right.live.enable_display(_right.world):
		return {"error": "full owner unavailable"}
	_start = _ca.skip_to_tick + _ca.warmup_ticks()
	_finish = _start + _ca.measure_ticks()
	_events = 0
	_contact = 0
	_at_gate = 0
	_digest = HashingContext.new()
	_digest.start(HashingContext.HASH_SHA256)
	while true:
		var failure := _verify()
		if not failure.is_empty():
			return failure
		if _w.get_winner() != SimWorld.NO_WINNER:
			break
		failure = _step()
		if not failure.is_empty():
			return failure
	return _settle(id)


func _verify() -> Dictionary:
	var expected := _rec.capture(_w, _generation)
	var actual := _right.live.owner.snapshot()
	if expected != actual:
		var offset := 0
		while offset < mini(expected.size(), actual.size()) and expected[offset] == actual[offset]:
			offset += 1
		return {
			"error": "snapshot",
			"tick": _w.tick,
			"offset": offset,
			"detail": Trials.diff(expected, actual)
		}
	if _w.cpp_ticks != 0 or _right.world.cpp_ticks != _w.tick or _right.world.cpp_failed:
		return {"error": "wrong owner", "tick": _w.tick}
	_digest.update(actual.to_byte_array())
	if _w.tick > 0 and _w.tick % 100 == 0 and not _right.world.validate().is_empty():
		return {"error": "projection", "tick": _w.tick, "invalid": _right.world.validate()}
	if _w.tick == _start:
		return _restore()
	return {}


func _restore() -> Dictionary:
	var claim := Proof.claim(_right.world)
	if not Proof.matches(_w, claim):
		return {"error": "boundary digest", "tick": _w.tick}
	var replay := Replay.from_json(_rb.to_json())
	_generation += 1
	var replacement := _owner(_b.battle, _db, _generation)
	if (
		replacement == null
		or replay == null
		or not replacement.live.restore(replacement.world, _w.tick, replay.commands, claim)
	):
		return {"error": "command replay", "tick": _w.tick}
	_right = replacement
	if (
		not _right.live.enable_display(_right.world)
		or not _right.live.take_display(_right.world).is_empty()
	):
		return {"error": "duplicate effects", "tick": _w.tick}
	return {}


func _step() -> Dictionary:
	if _w.tick >= _w.siege.assault_end:
		return {"error": "unfinished", "tick": _w.tick}
	if (
		not _ca.journal.submit(_left, _ra).is_empty()
		or not _cb.journal.submit(_right, _rb).is_empty()
	):
		return {"error": "command", "tick": _w.tick}
	_left.start(1)
	var old := _left.collect()
	_right.start(1)
	if not _right.collect().is_empty():
		return {"error": "events delivered twice", "tick": _w.tick}
	var live := _right.live.take_display(_right.world)
	return _events_and_gates(old, live)


func _events_and_gates(old: Array[SimEvent], live: Array[SimEvent]) -> Dictionary:
	if old.size() != live.size():
		return {"error": "event count", "tick": _w.tick, "a": old.size(), "b": live.size()}
	for i in old.size():
		for field: String in FIELDS:
			if old[i].get(field) != live[i].get(field):
				return {
					"error": "event",
					"tick": _w.tick,
					"index": i,
					"field": field,
					"a": str(old[i].get(field)),
					"b": str(live[i].get(field))
				}
	_events += live.size()
	if _w.tick > _start and _w.tick <= _finish:
		_contact += live.size()
	if not _a.battle.story_assault and _w.tick <= 19:
		for part in _w.siege.fortress.gates:
			var copy := _right.world.siege.fortress.segment(part.index)
			if (
				part.passable() != copy.passable()
				or part.leaves_open != copy.leaves_open
				or part.grate_raised != copy.grate_raised
			):
				return {"error": "gate", "tick": _w.tick, "part": part.index}
		_at_gate += 1
	return {}


func _settle(id: String) -> Dictionary:
	if (
		_w.tick < _finish
		or _contact == 0
		or _ra.to_json() != _rb.to_json()
		or _ca.journal.cursor != _ca.journal.commands.size()
	):
		return {"error": "incomplete fixture", "tick": _w.tick}
	if (
		not CampaignBattle.settle(_a.battle, _w)
		or not _right.live.settle(_b.battle, _right.world)
		or StoryCodec.encode(_a) != StoryCodec.encode(_b)
	):
		return {"error": "settlement", "tick": _w.tick}
	if (
		_right.live.settle(_b.battle, _right.world)
		or StoryCodec.encode(_a) != StoryCodec.encode(_b)
	):
		return {"error": "duplicate settlement", "tick": _w.tick}
	return {
		"id": id,
		"tick": _w.tick,
		"events": _events,
		"winner": _w.get_winner(),
		"settlement_sha256": StoryCodec.encode(_a).sha256_text(),
		"in_window": _contact,
		"journal": _ca.journal.digest,
		"orders": _ra.commands.size(),
		"restored": _start,
		"gate_checks": _at_gate,
		"snapshot_sha256": _digest.finish().hex_encode()
	}
