extends TestCase
## A rejected authored script leaves the tick-zero owner reusable, even after earlier valid rows.

const Written = preload("res://src/sim/siege/siege_session_script.gd")
const GENERATION: int = 71317
const SCRIPT_HEADER: int = 23


class PacketCapture:
	extends RefCounted
	var definitions := PackedFloat64Array()
	var settings := PackedFloat64Array()

	func battle_script(
		_generation: int, defs: PackedFloat64Array, data: PackedFloat64Array
	) -> bool:
		definitions = defs
		settings = data
		return true


func test_refused_script_does_not_pollute_the_next_admission() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var profile := StoryProfile.new()
	var state := profile.prepare(db, db.story.start)
	if state == null or not CampaignBattle.begin(state, false):
		fail("the campaign did not start")
		return
	var source := CampaignBattle.scenario(state, db)
	var world := BattleSetup.from_replay(db, source)
	var captain := SiegeSession._begin_defense(world, GENERATION, true)
	if captain == null or world.talk == null:
		fail("need a real tick-zero defense with a talk catalog")
		return

	world.siege.scripted = ScriptedBattle.read(
		{"marches": [[3, "east", "general", 1], [8, "north", "archer", 1]], "crowd": 1000}, world
	)
	var capture := PacketCapture.new()
	var stub := SiegeSession.new()
	stub._native = capture
	stub._generation = GENERATION
	var templates := SimWorld.new(db, world.rng_seed, world.bounds)
	templates.army_balance = world.army_balance
	if (
		world.siege.scripted == null
		or not Written.configure(stub, world, templates, [PackedFloat64Array()])
	):
		fail("could not capture the real written-battle packet")
		return
	if not _append(captain, capture.definitions, capture.settings):
		fail("the control owner's valid packet was refused")
		return

	var owners: Array[SiegeSession] = [captain]
	for index: int in 3:
		var fresh := BattleSetup.from_replay(db, source)
		var owner := SiegeSession._begin_defense(fresh, GENERATION, true)
		if owner == null:
			fail("could not open the owner for case %d" % index)
			return
		var defs := capture.definitions.duplicate()
		var data := capture.settings.duplicate()
		match index:
			0:
				data[data.size() - 1] = 0  # squads in the second, otherwise valid march
			1:
				data[SCRIPT_HEADER + 5] = 99  # rank in the second voice
			2:
				defs[defs.size() / 2] = 2  # team in the second definition
		var before := owner.snapshot()
		assert_false(_append(owner, defs, data), "bad packet %d" % index)
		assert_eq(owner.snapshot(), before, "failed packet does not publish state")
		if not _append(owner, capture.definitions, capture.settings):
			fail("non-transactional failure poisoned the corrected packet (case %d)" % index)
			continue
		assert_true(owner.snapshot() == captain.snapshot(), "same initial proof")
		owners.append(owner)
	_play_and_compare(owners, captain)


func _play_and_compare(owners: Array[SiegeSession], captain: SiegeSession) -> void:
	for owner: SiegeSession in owners:
		assert_eq(owner._native.call(&"display_open", GENERATION), true)
	for tick: int in range(1, 101):
		for owner: SiegeSession in owners:
			if not owner.step():
				fail("owner stopped at tick %d" % tick)
				return
	var control := _display(captain)
	var record: PackedInt64Array = control.get("script", PackedInt64Array())
	var control_actors: PackedFloat64Array = control.get("actors", PackedFloat64Array())
	assert_true(record.size() == 10 and record[4] > 0, "the general actually arrived")
	for owner: SiegeSession in owners:
		assert_true(owner.snapshot() == captain.snapshot(), "same native proof")
		var actors: PackedFloat64Array = _display(owner).get("actors", PackedFloat64Array())
		assert_true(actors == control_actors, "same general type")
	assert_eq(owners.size(), 4)


func _append(owner: SiegeSession, defs: PackedFloat64Array, data: PackedFloat64Array) -> bool:
	var accepted: bool = owner._native.call(&"battle_script", GENERATION, defs, data)
	return accepted


func _display(owner: SiegeSession) -> Dictionary:
	var state: Dictionary = owner._native.call(&"display_state", GENERATION)
	return state
