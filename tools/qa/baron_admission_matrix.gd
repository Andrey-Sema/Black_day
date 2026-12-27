extends SceneTree
## Deterministic compatibility probes, not a playable later act or canon change.
## Only the campaign seed varies on a signed, bot-prepared copy of the same draft node.
## godot --headless --path . -s res://tools/qa/baron_admission_matrix.gd
const Draft = preload("res://tools/qa/future_contract_probe.gd")
const Play = preload("res://tools/act1_play.gd")
const Verify = preload("res://tools/act1_defense_replay.gd")
const NODE := "orchard_challenge"
# Rows: campaign seed, expected earliest unsupported wheel, first-wave officer, first tactic.
# A nonzero wheel means the world must not advance; no first-wave result is claimed.
const CASES: Array[Array] = [
	[1752026324, 0, ["shield_captain"], AssaultRuses.Kind.RESERVE],
	[1752026341, 0, [], AssaultRuses.Kind.NONE],
	[1752026373, 0, ["drill_captain"], AssaultRuses.Kind.RESERVE],
	[1752026343, 0, ["war_captain"], AssaultRuses.Kind.RESERVE],
	[1752026330, 1, [], AssaultRuses.Kind.WHEEL],
	[1752026327, 2, [], AssaultRuses.Kind.SPLIT],
	[1752026337, 3, [], AssaultRuses.Kind.RESERVE],
]
var generation := 104000


func _initialize() -> void:
	if (
		not NativeBridge.enabled
		or not NativeBridge.available()
		or SimRoute._session_version() != SiegeSession.VERSION
	):
		printerr("Matching native owner unavailable")
		quit(1)
		return
	var draft := Draft._read(Draft.DRAFT)
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var projected := Draft.project(draft, db.story)
	if projected.is_empty() or db.story.order.has(NODE):
		printerr("Expected an absent draft node and a one-act compatibility envelope")
		quit(1)
		return
	var failures := 0
	for entry: Array in CASES:
		var row := _probe(db, projected, entry)
		print("BARON_ADMISSION ", JSON.stringify(row))
		if row["status"] != "passed":
			failures += 1
	print("Baron compatibility matrix: %d/%d matched" % [CASES.size() - failures, CASES.size()])
	quit(1 if failures else 0)


static func _signed_morning(db: GameDB, projected: Dictionary, seed_value: int) -> CampaignState:
	for row: Dictionary in projected["entries"] as Array:
		if row["id"] == NODE:
			row["seed"] = seed_value
	var live := StoryCatalog.parse(JSON.stringify(projected), db)
	if not live.errors.is_empty():
		return null
	db.story = live
	var state := Play.new(db)._story_from_predecessor(NODE).prepare(db, NODE)
	if state == null:
		return null
	StoryBot.prepare(db, state)
	return CampaignCodec.decode(CampaignCodec.encode(state), db, false, true)


func _probe(db: GameDB, projected: Dictionary, entry: Array) -> Dictionary:
	var row := {
		"scope": "signed_noncanonical_act1_compatibility",
		"campaign_seed": entry[0],
		"expected_wheel_wave": entry[1],
		"admission": "not_run",
		"status": "setup_failed",
	}
	var state := _signed_morning(db, projected, DataConvert.to_int(entry[0]))
	if (
		state == null
		or not state.verified
		or not state.audit().is_empty()
		or not CampaignBattle.begin(state, false)
	):
		return row
	var replay := CampaignBattle.scenario(state, db)
	var world := BattleSetup.from_replay(db, replay)
	if world == null or not SiegeSession.Defense.Baron.fits(world):
		return row
	row["battle_seed"] = replay.rng_seed
	row["route_progress"] = state.days_before
	row["escalation"] = world.commander.escalation
	if state.days_before != 5 or world.commander.escalation != 5:
		return row
	var runner := SimRunner.new(world, false)
	var before := _launch_state(world)
	generation += 1
	SiegeRefusal.clear()
	var admitted := runner.begin_defense(state, generation)
	row["admission"] = "admitted" if admitted else "refused"
	row["status"] = "unexpected_admission"
	if entry[1] > 0:
		return _preflight(row, world, before, admitted, DataConvert.to_int(entry[1]))
	if not admitted:
		row["detail"] = SiegeRefusal.text()
		return row
	return _verify_first_wave(row, state, replay, runner, entry)


static func _launch_state(world: SimWorld) -> Array:
	return [
		world.tick, world.cpp_ticks, world.commander.spent, world.commander.waves, world.rng.state
	]


static func _preflight(
	row: Dictionary, world: SimWorld, before: Array, admitted: bool, expected_wave: int
) -> Dictionary:
	row["detail"] = SiegeRefusal.text()
	row["tick"] = world.tick
	row["native_ticks"] = world.cpp_ticks
	row["untouched_world"] = before == _launch_state(world)
	if (
		not admitted
		and row["untouched_world"]
		and str(row["detail"]).begins_with(
			"day: Baron front wave %d requires unsupported wheel tactic" % expected_wave
		)
	):
		row["status"] = "passed"
	return row


static func _first_wave(world: SimWorld) -> Dictionary:
	var d := world.commander
	var roster := []
	var officers := []
	var officer_kinds: Array[String] = []
	for kind: StringName in d.captain_kinds:
		officer_kinds.append(str(kind))
	for squad: SimSquad in world.allied_squads(1):
		roster.append([squad.id, squad.def.id, squad.members.size()])
		if squad.escort_id > 0:
			officers.append([squad.id, squad.escort_id])
	return {
		"budget": d.budget,
		"spent": d.spent,
		"west_spent": d.west_spent,
		"target_section": d.main_section,
		"boss_squad": world.front.boss_squad,
		"roster": roster,
		"officers": officers,
		"ruse": int(d.ruses.kind),
		"reserve_gold": d.ruses.reserve_gold,
		"reserve_at": d.ruses.reserve_at,
		"officer_kinds": officer_kinds,
	}


func _verify_first_wave(
	row: Dictionary, state: CampaignState, replay: Replay, runner: SimRunner, entry: Array
) -> Dictionary:
	var world := runner.world
	var reference := BattleSetup.from_replay(world.db, replay)
	reference.native = null
	reference.grid.target_mirror = null
	reference.soldier_batch = null
	reference.step()
	runner.start(1)
	runner.collect()
	row["native_ticks"] = world.cpp_ticks
	row["tick"] = world.tick
	row["realized"] = _first_wave(world)
	var expected := _first_wave(reference)
	row["matches_script"] = row["realized"] == expected
	row["status"] = "first_wave_mismatch"
	if (
		not row["matches_script"]
		or expected["officer_kinds"] != entry[2]
		or expected["ruse"] != entry[3]
		or world.tick != 1
		or world.cpp_ticks != world.tick
		or world.cpp_failed
		or runner.live.dropped != 0
		or not world.validate().is_empty()
	):
		row["reference"] = expected
		return row
	generation += 1
	var problem := Verify.verify(state, replay, world, generation)
	row["replay"] = "verified" if problem.is_empty() else problem
	row["status"] = "passed" if problem.is_empty() else "replay_failed"
	return row
