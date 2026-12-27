extends TestCase
## Authored, signed test-only defense; no story/planning balance comparisons.
## Ships the actual seven castle geometries through the campaign/native entry.
## Geometry is product data; fixture pace, purse, gate strength and armor are not.

enum RuinMode { QUARRY, STAFFED, OLD_ACTIVE, UNSTAFFED }

const Oracle = preload("res://tools/qa/side_gate_oracle.gd")
const Verify = preload("res://tools/act1_defense_replay.gd")
const A := SiegeCommand.Action
const SCENE := "qa_side_gate"
const SEED := 44017
const GATE_HP := 420
const OPEN_HALF := 26.0
const MEND := 17
const HOLD := 100
const LIMIT := 480
const ROOT_GENERATION := 160000
const WORK_MARKER := "staffed_gate_work_v1"


func test_raven_north_and_south_gate_interlocks() -> void:
	_castle(1)


func test_salt_north_and_south_gate_interlocks() -> void:
	_castle(2)


func test_white_north_and_south_gate_interlocks() -> void:
	_castle(3)


func test_linden_north_and_south_gate_interlocks() -> void:
	_castle(4)


func test_cinder_north_and_south_gate_interlocks() -> void:
	_castle(5)


func test_pale_north_and_south_gate_interlocks() -> void:
	_castle(6)


func test_bell_north_and_south_gate_interlocks() -> void:
	_castle(7)


func _castle(shape: int) -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := _fixture(shape)
	assert_empty(db.story.errors)
	if not db.story.errors.is_empty():
		return
	_case(db, shape, Vector2.UP)
	_case(db, shape, Vector2.DOWN)


static func _fixture(shape: int, ruined: bool = false) -> GameDB:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var combat := db.rules.combat
	combat.player_speed_percent = 100
	combat.enemy_speed_percent = 40
	combat.enemy_health_percent = 100
	combat.enemy_armor_percent = 100
	combat.enemy_damage_percent = 100
	combat.tuned_enemy_speed_percent = 50
	combat.tuned_enemy_health_percent = 100
	combat.tuned_player_foot_speed_percent = 100
	combat.tuned_player_damage_add = 0
	combat.player_cavalry_health_percent = 100
	combat.player_cavalry_armor_percent = 100
	combat.player_cavalry_damage_percent = 100
	db.rules.director.side_front_day = 0  # This is the player-gate contract, not enemy AI.
	db.rules.director.story_defense_grant[0] = 0
	db.rules.economy.start_gold = 1200
	db.rules.economy.start_powder = 0
	db.rules.economy.gold_limit = 8000
	db.rules.economy.squad_cap = 14
	db.siege.rules["gate_hp"] = GATE_HP
	db.siege.rules["wall_hp"] = 520
	db.siege.rules["gate_half_opening"] = OPEN_HALF
	db.siege.rules["corner_archers"] = 0
	db.siege.rules["repair"] = MEND
	db.rules.economy.building_cost["house"] = 95
	db.rules.economy.building_cost["market"] = 105
	db.rules.economy.building_cost["smithy"] = 135
	db.rules.economy.building_cost["quarry"] = 150
	db.rules.settlement.house_first_reserve = 3
	db.rules.town.smithy_crew_cap = 2
	var sapper := db.get_unit(&"sapper")
	sapper.radius = 11.0
	sapper.march_speed = 29.0
	sapper.speed = 29.0
	sapper.max_hp = 94
	sapper.damage = 10
	sapper.squad_size = 3
	sapper.ranks = 1
	sapper.cost_gold = 95
	var general := db.get_unit(&"captain")
	general.max_hp = 350
	general.armor = 8
	general.damage = 20
	general.speed = 82.0
	general.march_speed = 82.0
	general.cost_gold = 120
	general.squad_size = 1
	general.ranks = 1
	var option := {"id": "qa_coin", "name": "Fixture option", "effect": "gold"}
	var entry := {
		"id": SCENE,
		"name": "QA side-gate interlock",
		"act": 1,
		"at": [0, 1],
		"next": [],
		"seed": SEED,
		"difficulty": 0,
		"oaths": 0,
		"budget": 880,
		"seconds": 90,
		"clock": 125,
		"wave_gap": 180,
		"days": 1,
		"palette": 1,
		"reward": "powder",
		"party": ["captain", "sapper"] if ruined else ["captain"],
		"battle_role": "defense",
		"battle_geometry": {"field": "west_march", "shape": shape},
		"scene": [{"speaker": "captain", "line": "Test the gate."}],
	}
	var definition := {
		"start": SCENE,
		"finale": SCENE,
		"act_opponents": ["local_lord"],
		"entries": [entry],
		"relics": [option],
		"specialties": [option],
		"research": [],
	}
	db.story = StoryCatalog.parse(JSON.stringify(definition), db)
	return db


# gdlint: disable=max-returns
func _case(db: GameDB, shape: int, direction: Vector2) -> void:
	var state := StoryProfile.new().prepare(db, SCENE)
	assert_true(state != null and state.verified)
	if state == null:
		return
	var fort := CampaignFort.saved_battle(db, state.fort).fortress
	var gate := _side_gate(fort, direction)
	if gate == null:
		fail("missing %s gate on shape %d" % [direction, shape])
		return
	var center := fort.center(gate)
	var home := (center - direction * 156.0).round()
	var out := (center + direction * 168.0).round()
	var roster_id := DataConvert.to_int(state.roster[0]["id"])
	assert_eq(CampaignDeployment.post_line(state, db, [roster_id], home, home), "")
	state = CampaignCodec.decode(CampaignCodec.encode(state), db, false, true)
	assert_true(state != null and state.verified, CampaignCodec.trouble)
	if state == null:
		return
	assert_empty(state.audit())
	assert_true(CampaignBattle.begin(state, false))
	var replay := CampaignBattle.scenario(state, db)
	var w := BattleSetup.from_replay(db, replay)
	var r := SimRunner.new(w, false)
	var generation := ROOT_GENERATION + shape * 10 + int(direction == Vector2.UP) * 2
	if not r.begin_defense(state, generation):
		fail("fixture failed admission: " + SiegeRefusal.text())
		return
	fort = w.siege.fortress
	gate = _side_gate(fort, direction)
	assert_eq(fort.ring.shape_id, shape)
	assert_eq(fort.side_gates.size(), 2)
	assert_eq(gate.hp, GATE_HP)
	assert_eq(fort.gate_half_opening, OPEN_HALF)
	var ids := PackedInt32Array([w.supplies.deployment[roster_id]])
	if not _paired(r, replay, ids, gate, PackedVector2Array([home, out])):
		return
	assert_eq(w.cpp_ticks, w.tick)
	assert_false(w.cpp_failed)
	assert_eq(r.live.dropped, 0)
	assert_empty(w.validate())
	assert_eq(Verify.verify(state, replay, w, generation + 1), "")


static func _side_gate(fort: SiegeFortress, direction: Vector2) -> SiegeSegment:
	for gate: SiegeSegment in fort.side_gates:
		if fort.outward(gate) == direction:
			return gate
	return null


# gdlint: disable=max-returns
func _paired(
	r: SimRunner,
	replay: Replay,
	ids: PackedInt32Array,
	gate: SiegeSegment,
	points: PackedVector2Array
) -> bool:
	var w := r.world
	var fort := w.siege.fortress
	assert_false(gate.passable())
	var outward := Oracle.new(fort, gate, true)
	outward.observe(w, ids)
	# The two player commands go to the same tick, in that order.
	if not _give(r, replay, SiegeCommand.create(1, A.OPEN_GATE, gate.index, ids)):
		return false
	if not _give(r, replay, MoveCommand.create(1, ids, points[1])):
		return false
	if not _wait(r, ids, outward, LIMIT, true):
		return false
	assert_true(gate.passable())
	# Close the leaves and request return in the same tick. A contained/partial
	# command may be admitted; regardless, it must never cross the closed gate.
	var inward := Oracle.new(fort, gate, false)
	inward.observe(w, ids)
	var tick := w.tick + 1
	if not _give(r, replay, SiegeCommand.create(tick, A.CLOSE_GATE, gate.index, ids)):
		return false
	var request := MoveCommand.create(tick, ids, points[0])
	if r.queue_command(request):
		replay.record(request)
	if not _wait(r, ids, inward, HOLD, false):
		return false
	assert_false(gate.leaves_open)
	assert_true(gate.grate_raised)
	assert_true(inward.crossed.is_empty())
	# Leaves alone do not confer access while the grate stays down.
	tick = w.tick + 1
	if not _give(r, replay, SiegeCommand.create(tick, A.LOWER_GRATE, gate.index, ids)):
		return false
	if not _give(r, replay, SiegeCommand.create(tick, A.OPEN_GATE, gate.index, ids)):
		return false
	if not _wait(r, ids, inward, HOLD, false):
		return false
	assert_true(gate.leaves_open)
	assert_false(gate.grate_raised)
	assert_true(inward.crossed.is_empty())
	tick = w.tick + 1
	if not _give(r, replay, SiegeCommand.create(tick, A.RAISE_GRATE, gate.index, ids)):
		return false
	if not _give(r, replay, MoveCommand.create(tick, ids, points[0])):
		return false
	return _wait(r, ids, inward, LIMIT, true)


func _give(r: SimRunner, replay: Replay, command: SimCommand) -> bool:
	if not r.queue_command(command):
		fail("%s refused: %s" % [command.get_kind(), r.refusal])
		return false
	replay.record(command)
	return true


func _wait(
	r: SimRunner, ids: PackedInt32Array, oracle: Oracle, limit: int, must_cross: bool
) -> bool:
	for i in limit:
		r.start(1)
		r.collect()
		oracle.observe(r.world, ids)
		if (
			r.world.cpp_failed
			or r.last_tick_count != 1
			or oracle.live_count != 1
			or not oracle.rejected.is_empty()
			or (not must_cross and not oracle.crossed.is_empty())
		):
			fail(
				"unsafe gate motion or native refusal at t%d: %s" % [r.world.tick, oracle.rejected]
			)
			return false
		if must_cross and oracle.arrived == 1:
			return true
	if must_cross:
		fail("body never crossed the open aperture: %s" % [oracle.missing])
	return not must_cross


func test_north_ruin_rebuild_waits_for_body_then_replays() -> void:
	_ruin(3, Vector2.UP)


func test_south_ruin_rebuild_waits_for_body_then_replays() -> void:
	_ruin(7, Vector2.DOWN)


# gdlint: disable=max-returns
func _ruin(shape: int, side: Vector2, mode: RuinMode = RuinMode.QUARRY) -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := _fixture(shape, true)
	var state := StoryProfile.new().prepare(db, SCENE)
	if state == null or not state.verified:
		fail("ruined gate fixture did not prepare")
		return
	for kind: String in ["house", "market", "smithy"]:
		assert_eq(state.build(db, kind), "")
	var staffed := mode != RuinMode.UNSTAFFED
	var quarry := mode == RuinMode.QUARRY
	if staffed:
		assert_eq(CampaignSmithy.crew(state, 1), "")
	if quarry:
		assert_eq(state.build(db, "quarry"), "")
		assert_eq(Settlement.crew(state, 1), "")
	assert_eq(Settlement.quarry_workers(state), int(quarry))
	assert_eq(CampaignSmithy.staffed(state), staffed)
	var fort := CampaignFort.saved_battle(db, state.fort).fortress
	var gate := _side_gate(fort, side)
	var center := fort.center(gate)
	var local := gate.index - fort.segments.size()
	# Explicit authored HP0 setup, not a claim that an enemy broke this gate.
	(state.fort["perimeter"] as Array)[local] = 0
	var post := (center - side * 156).round()
	var foot := WallGarrison.foot(fort, gate, 15.0).round()
	var hero := DataConvert.to_int(state.roster[0]["id"])
	var sapper := DataConvert.to_int(state.roster[1]["id"])
	assert_eq(CampaignDeployment.post_line(state, db, [hero], post, post), "")
	assert_eq(CampaignDeployment.post_line(state, db, [sapper], foot, foot), "")
	state = CampaignCodec.decode(CampaignCodec.encode(state), db, false, true)
	if state == null or not state.verified:
		fail("the fixture could not be signed and reloaded")
		return
	assert_empty(state.audit())
	assert_true(CampaignBattle.begin(state, false))
	assert_eq(state.battle_staffed_gate_work, staffed)
	if mode == RuinMode.OLD_ACTIVE:
		# Construct the unmarked historical active source, not a claim about new play.
		state.battle_staffed_gate_work = false
		var encoded := CampaignCodec.encode(state)
		assert_false(encoded.contains(WORK_MARKER))
		state = CampaignCodec.decode(encoded, db, true, true)
		if state == null or not state.verified or state.battle_staffed_gate_work:
			fail("historical unmarked active fixture did not restore its original contract")
			return
	var replay := CampaignBattle.scenario(state, db)
	var w := BattleSetup.from_replay(db, replay)
	var r := SimRunner.new(w, false)
	var generation := ROOT_GENERATION + 200 + shape * 10 + int(mode) * 2
	if not r.begin_defense(state, generation):
		fail("ruin admission: " + SiegeRefusal.text())
		return
	fort = w.siege.fortress
	gate = _side_gate(fort, side)
	assert_eq(gate.hp, 0)
	assert_true(gate.passable())
	var ids := PackedInt32Array([w.supplies.deployment[hero]])
	var workers := PackedInt32Array([w.supplies.deployment[sapper]])
	if not _give(r, replay, MoveCommand.create(1, ids, center)):
		return
	for i in LIMIT:
		_advance(r, 1)
		if fort.occupied(gate, w.units):
			break
	if not fort.occupied(gate, w.units):
		fail("no body entered the open ruin")
		return
	var repair := SiegeCommand.create(w.tick + 1, A.REPAIR, gate.index, workers)
	var reason := "" if staffed else CampaignSmithy.GATE_LOCK
	assert_eq(repair.validate(w), reason)
	if mode in [RuinMode.OLD_ACTIVE, RuinMode.UNSTAFFED]:
		_deny_repair(r, replay, state, repair, gate)
		return
	if not _give(r, replay, repair):
		return
	_advance(r, 42)
	assert_true(fort.occupied(gate, w.units))
	assert_eq(gate.hp, 0)
	assert_true(gate.passable())
	var resumed := _save_and_restore(r, replay, state, generation + 1)
	if resumed == null:
		return
	r = resumed
	w = resumed.world
	fort = w.siege.fortress
	gate = _side_gate(fort, side)
	assert_true(fort.occupied(gate, w.units))
	assert_eq(gate.hp, 0)
	if not _give(r, replay, MoveCommand.create(w.tick + 1, ids, post)):
		return
	for i in LIMIT:
		_advance(r, 1)
		if gate.hp > 0:
			break
	assert_false(fort.occupied(gate, w.units))
	assert_eq(gate.hp, MEND)
	assert_false(gate.passable())
	assert_false(gate.leaves_open)
	assert_true(gate.grate_raised)
	assert_eq(w.cpp_ticks, w.tick)
	assert_false(w.cpp_failed)
	assert_eq(r.live.dropped, 0)
	assert_eq(Verify.verify(state, replay, w, generation + 2), "")


static func _advance(r: SimRunner, ticks: int) -> void:
	r.start(ticks)
	r.collect()


func _save_and_restore(
	r: SimRunner, replay: Replay, state: CampaignState, generation: int
) -> SimRunner:
	var w := r.world
	var path := "user://qa-gate-pending-%d.json" % generation
	assert_eq(BattleSave.write(w, replay, 0, CampaignCodec.encode(state), "", path), OK)
	var saved := BattleSave.read(path)
	BattleSave.remove(path)
	if saved == null or not saved.latest or saved.tick != w.tick:
		fail("pending gate work did not reload the latest signed checkpoint")
		return null
	var active := CampaignCodec.decode(saved.campaign, w.db, true, true)
	if active == null or not active.verified or not active.audit().is_empty():
		fail("pending gate campaign source was not verified")
		return null
	var fresh := BattleSetup.from_replay(w.db, saved.replay)
	var resumed := SimRunner.new(fresh, false)
	if (
		not resumed.begin_defense(active, generation)
		or not resumed.live.restore(
			fresh, saved.tick, BattleWitness.taken_orders(saved.replay), saved.checksum
		)
	):
		fail("signed checkpoint refused: " + SiegeRefusal.text())
		return null
	assert_eq(active.battle_staffed_gate_work, state.battle_staffed_gate_work)
	assert_eq(fresh.cpp_ticks, saved.tick)
	assert_false(fresh.cpp_failed)
	return resumed


func test_staffed_north_gate_repair_does_not_require_a_quarry() -> void:
	_ruin(3, Vector2.UP, RuinMode.STAFFED)


func test_staffed_south_gate_repair_does_not_require_a_quarry() -> void:
	_ruin(7, Vector2.DOWN, RuinMode.STAFFED)


func test_legacy_unmarked_active_ruin_keeps_original_repair_contract() -> void:
	_ruin(3, Vector2.UP, RuinMode.OLD_ACTIVE)


func test_unstaffed_forge_cannot_raise_side_gate() -> void:
	_ruin(7, Vector2.DOWN, RuinMode.UNSTAFFED)


func _deny_repair(
	r: SimRunner, replay: Replay, state: CampaignState, repair: SiegeCommand, gate: SiegeSegment
) -> void:
	var generation := r.world.cpp_generation
	var deadline := r.world.tick + 44
	assert_false(r.queue_command(repair))
	_advance(r, 44)
	assert_eq(gate.hp, 0)
	assert_true(gate.passable())
	assert_eq(r.world.tick, deadline)
	assert_eq(r.world.cpp_ticks, deadline)
	assert_false(r.world.cpp_failed)
	assert_eq(r.live.dropped, 0)
	assert_eq(Verify.verify(state, replay, r.world, generation + 1), "")
