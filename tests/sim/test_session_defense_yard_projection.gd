extends TestCase
## The projection retains the courtyard packet shape selected before combat.
const Lean = preload("res://tests/sim/lean_enemy.gd")
const DayTwo = preload("res://tests/sim/test_session_defense_day2.gd")
const Mirror = preload("res://src/core/siege_projection.gd")
const GEN := 62570


func test_full_courtyard_keeps_projecting_after_warehouse_is_destroyed() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := Lean.load_db()
	var fixture := DayTwo.new()
	var story := fixture._second_morning(db, "linden_gate")
	assert_empty(fixture.failures)
	if story == null or not CampaignBattle.begin(story.battle, false):
		fail("Linden Gate needs the authored second morning")
		return
	var source := CampaignBattle.scenario(story.battle, db)
	var native := SimRunner.new(BattleSetup.from_replay(db, source), false)
	if not native.begin_defense(story.battle, GEN):
		fail("Linden Gate day two was not admitted on C++")
		return
	var view := BattleSetup.from_replay(db, source)
	var mirror := Mirror.new()
	assert_true(SiegeSession.Defense.Town.first(view))
	assert_true(mirror.prepare(view))
	for tick: int in [1, 2]:
		native.start(1)
		native.collect()
		assert_eq(native.world.cpp_ticks, tick)
		var packet := native.live._feed.state()
		if not packet.get("yard_hp") is PackedInt64Array:
			fail("The full courtyard packet is required")
			return
		# Keep all native rows intact except the two simulated damage fields.
		var hp: PackedInt64Array = packet.yard_hp
		hp[0] -= tick
		packet.yard_hp = hp
		packet.warehouse = 0
		assert_true(mirror.project(view, native.live.owner._types, packet))
		assert_eq(view.tick, tick)
		assert_eq(view.siege.powder_hp, 0)
		assert_eq(view.siege.works.buildings[0].hp, hp[0])
		assert_empty(view.validate())
	var legacy := BattleSetup.from_replay(db, source)
	legacy.siege.powder_hp = 0
	var legacy_mirror := Mirror.new()
	assert_true(legacy_mirror.prepare(legacy))
	var frame := native.live._feed.state()
	frame.warehouse = 0
	assert_false(legacy_mirror.project(legacy, native.live.owner._types, frame))
	frame.erase("yard_hp")
	frame.erase("disabled_sites")
	var plain := BattleSetup.from_replay(db, source)
	plain.siege.powder_hp = 0
	var plain_mirror := Mirror.new()
	assert_true(plain_mirror.prepare(plain))
	assert_true(plain_mirror.project(plain, native.live.owner._types, frame))
