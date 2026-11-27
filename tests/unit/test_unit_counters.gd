extends TestCase
## Counters read from the unit table (UnitCounters) and the field guide's troop lists.


func test_pikes_and_cavalry_counter_each_other_as_the_table_says() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var gendarme := db.get_unit(&"gendarme")
	var threats := UnitCounters.threats(db, gendarme)
	assert_true(threats.has(&"guard_pike"), "set pikes stop the charge: %s" % [threats])
	assert_true(threats.size() <= UnitCounters.LIMIT)
	var prey := UnitCounters.prey(db, db.get_unit(&"pikeman"))
	assert_false(prey.is_empty(), "pikes have prey")
	for id in prey:
		assert_true(db.get_unit(id).has_tag(&"cavalry"), "pikes hunt horsemen: %s" % id)
	for id in UnitCounters.threats(db, db.get_unit(&"refugees")):
		assert_false(db.get_unit(id).has_tag(&"civilian"))


func test_the_guide_lists_every_soldier_once_cheapest_first() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var seen: Dictionary[StringName, bool] = {}
	for kind: StringName in UiTiles.TROOP_CLASSES + [FieldGuide.ENEMIES]:
		var last := 0
		for def in FieldGuide.troops(db, kind):
			assert_false(seen.has(def.id), "%s listed twice" % def.id)
			seen[def.id] = true
			assert_true(def.cost_gold >= last, "cheapest first in %s" % kind)
			last = def.cost_gold
	for id: StringName in db.units:
		assert_eq(seen.has(id), not db.get_unit(id).has_tag(&"civilian"), "%s in the guide" % id)


func test_the_card_names_who_beats_a_unit() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var card := StatCard.new()
	var gendarme := db.get_unit(&"gendarme")
	var first := UiText.unit(UnitCounters.threats(db, gendarme)[0])
	card.show_unit(gendarme, 240, db)
	assert_true(card._note.text.contains(first), card._note.text)
	card.show_unit(gendarme, 240)
	assert_false(card._note.text.contains(first), "only with the table at hand")
	card.free()
