extends TestCase
## Hints at first sight (0.18.0, FirstSight): a new threat on the field shows its hint once and
## pauses the battle until it is closed; seen hints stay quiet; the option switches them off.


func test_a_new_threat_shows_its_hint_once_and_pauses_until_closed() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var world := BattleSetup.open_field(db, 4, {&"marshal": 1}, {&"fire_mage": 1})
	var hint := FirstSight.new()
	hint.options = GameOptions.new()
	hint.headless = false
	var pauses: Array[bool] = []
	hint.pause_requested.connect(func(paused: bool) -> void: pauses.append(paused))
	tree.root.add_child(hint)
	hint.watch(world, true)
	assert_true(hint.visible, "a hint is on screen")
	assert_eq(pauses, [true] as Array[bool], "the battle pauses")
	var first := hint.current
	assert_true(first in ["mage", "champion"], first)
	assert_eq(hint.queue.size(), 1, "the other waits its turn")
	hint.dismiss()
	assert_true(hint.visible, "the next hint follows")
	hint.dismiss()
	assert_false(hint.visible)
	assert_eq(pauses, [true, true, false] as Array[bool], "the battle resumes after the last")
	assert_true("mage" in hint.options.seen_hints and "champion" in hint.options.seen_hints)
	world.step()
	hint.watch(world, true)
	assert_false(hint.visible, "a seen hint never comes back")
	hint.free()


func test_hints_stay_quiet_when_switched_off_or_outside_a_battle() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var world := BattleSetup.open_field(db, 5, {&"captain": 1}, {&"fire_mage": 1})
	var hint := FirstSight.new()
	hint.options = GameOptions.new()
	hint.headless = false
	hint.watch(world, false)
	assert_false(hint.visible, "not while the battle is not running")
	hint.options.battle_hints = false
	hint.watch(world, true)
	assert_false(hint.visible, "not when switched off")
	var copy := GameOptions.new()
	hint.options.seen_hints.append("mage")
	copy.apply(hint.options.snapshot())
	assert_false(copy.battle_hints)
	assert_eq(copy.seen_hints, PackedStringArray(["mage"]), "seen hints are remembered")
	for entry: Array in FirstSight.HINTS:
		assert_false(str(entry[1]).is_empty() or str(entry[2]).is_empty())
	hint.free()
