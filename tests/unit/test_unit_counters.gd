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


func test_the_guide_lists_every_available_soldier_once_cheapest_first() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var seen: Dictionary[StringName, bool] = {}
	for kind: StringName in UiTiles.TROOP_CLASSES + [FieldGuide.ENEMIES]:
		var last := 0
		for def in FieldGuide.troops(db, kind):
			assert_false(seen.has(def.id), "%s listed twice" % def.id)
			seen[def.id] = true
			assert_true(def.cost_gold >= last, "cheapest first in %s" % kind)
			last = def.cost_gold
	assert_true(db.has_unit(&"frost_mage"), "the old unit ID still resolves")
	assert_false(seen.has(&"frost_mage"), "the fresh guide omits the retired mage")
	for id: StringName in db.units:
		var def := db.get_unit(id)
		var visible := not def.hidden and not def.has_tag(&"civilian")
		var listed := visible and (def.is_player_offer() or not def.is_hireable())
		assert_eq(seen.has(id), listed, "%s in the guide" % id)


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


## The card skips a unit it already shows; anything shown in between brings it back.
func test_the_card_returns_to_a_unit_after_another_entry() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var card := StatCard.new()
	var archer := db.get_unit(&"archer")
	card.show_unit(archer, 60, db)
	var title := card._title.text
	card.show_blocker("Not enough gold.")
	card.show_unit(archer, 60, db)
	assert_false(card._blocker.visible, "a new look clears the old blocker")
	card.show_unit(archer, 75, db)
	assert_true(card._price.text.contains("75"), "a new price shows")
	card.show_entry("Arrow tower", "130 g", &"build", "Tower", [["Damage", "17"]], "Short.")
	card.show_unit(archer, 75, db)
	assert_eq(card._title.text, title)
	card.free()


## Hovering a tile with a longer description (the catapult tower) grew the card, the tiles
## moved under the cursor and the page shook: the card keeps one height whatever it shows.
func test_the_card_keeps_its_height_whatever_it_shows() -> void:
	var before := TranslationServer.get_locale()
	for locale: String in ["en", "ru"]:
		TranslationServer.set_locale(locale)
		await _card_keeps_its_size()
	TranslationServer.set_locale(before)


## The card's size with a short entry, a long one and a unit (Russian names are longer).
func _card_keeps_its_size() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var card := StatCard.new()
	tree.root.add_child(card)
	card.show_entry("Arrow tower", "130 g", &"build", "Tower", [["Damage", "17"]], "Short.")
	await tree.process_frame
	var small := card.get_combined_minimum_size()
	var rows: Array = []
	for i in 12:
		rows.append(["Row %d" % i, str(i)])
	var long := "A long description that wraps over many lines of the card. ".repeat(8)
	card.show_entry("Catapult tower", "500 g", &"build", "Tower", rows, long)
	await tree.process_frame
	assert_eq(card.get_combined_minimum_size(), small, "the card did not grow")
	card.show_unit(db.get_unit(&"gendarme"), 240, db)
	await tree.process_frame
	assert_eq(card.get_combined_minimum_size(), small)
	card.free()
