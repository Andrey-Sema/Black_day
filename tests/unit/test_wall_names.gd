extends TestCase
## The player never meets a module's number: messages and panels name the part of the wall.


func _wall(west: bool) -> SiegeFortress:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	return SiegeFortress.new(db.siege, db.siege.march_field(west, west))


func test_every_module_has_a_translated_name_without_digits() -> void:
	var ru := TranslationServer.get_translation_object("ru")
	assert_true(ru != null)
	for west: bool in [false, true]:
		var wall := _wall(west)
		for index in CampaignPerimeter.count_sections(wall):
			var said := WallNames.of(wall, index)
			assert_false(said == "the walls", "module %d has a place" % index)
			var shown := str(ru.get_message(said))
			assert_false(shown.is_empty(), "no translation: " + said)
			for digit in 10:
				assert_false(str(digit) in shown, shown)


func test_names_tell_the_sides_apart() -> void:
	var wall := _wall(true)
	var gates: Array[String] = []
	for gate in wall.gates:
		gates.append(WallNames.of(wall, gate.index))
	assert_eq(gates, ["north-east gate", "south-east gate", "north-west gate", "south-west gate"])
	assert_eq(WallNames.of(wall, 0), "east wall, north corner")
	assert_eq(WallNames.of(wall, wall.segments.size() - 1), "east wall, south corner")
	var ring := wall.ring
	assert_eq(WallNames.of(wall, ring.pieces[0].index), "north wall, west part")
	assert_eq(WallNames.of(wall, ring.pieces[-1].index), "south wall, east part")


func test_a_breach_is_told_by_its_place() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var world := SimWorld.new(db, 5, db.siege.march_field())
	var siege := SiegeBattle.new(db.siege, world.bounds)
	world.siege = siege
	var section := siege.fortress.segments[1]
	siege.damage_wall(world, section, section.hp)
	assert_true("Breach: east wall, north corner" in siege.warning_log)
