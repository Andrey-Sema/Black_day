extends TestCase
## Formatted texts from the simulation are translated through their templates, and the game
## starts in the system language.


func test_formatted_notices_are_translated_through_their_templates() -> void:
	var before := TranslationServer.get_locale()
	TranslationServer.set_locale("ru")
	assert_eq(UiText.t("Hired 2 squads, as yesterday."), "Нанято отрядов, как вчера: 2.")
	assert_eq(UiText.t("Repairs done for 140 gold."), "Починка выполнена за 140 золота.")
	assert_eq(
		UiText.t("Day 3 survived · Excellent · +120 gold · 4 prisoners"),
		"День 3 пережит · Excellent · +120 золота · пленных: 4",
		"a translated value inside a translated template"
	)
	assert_eq(UiText.t("Raid repelled"), "Набег отбит")
	assert_eq(UiText.t("Something nobody translated 42"), "Something nobody translated 42")
	TranslationServer.set_locale("en")
	assert_eq(UiText.t("Hired 2 squads, as yesterday."), "Hired 2 squads, as yesterday.")
	TranslationServer.set_locale(before)


# Playtest 0.26.2: the battlefield marked broken wall sections "BREACH" in the Russian game.
func test_every_wall_label_on_the_battlefield_is_translated() -> void:
	var before := TranslationServer.get_locale()
	TranslationServer.set_locale("ru")
	var code := FileAccess.get_file_as_string("res://src/view/siege_view.gd")
	var labels := RegEx.create_from_string('_label\\(canvas, [^"\\n]*"([A-Za-z][A-Za-z ]+)"')
	var found: Dictionary[String, bool] = {}
	for match: RegExMatch in labels.search_all(code):
		var text := match.get_string(1)
		found[text] = true
		assert_true(UiText.t(text) != text, "%s is translated" % text)
	# The breach caption is now shared with hit testing, not a literal in the draw call.
	# Read the actual label emitted by the battlefield rather than searching for its constant.
	var gate := SiegeSegment.new(17, Vector2(10, 20), 260, true)
	gate.hp = 0
	var center := Vector2(111, 222)
	var previous := SiegeView.hold_labels
	var first := SiegeView.held_labels.size()
	SiegeView.hold_labels = true
	SiegeView._section_status(null, gate, center)
	SiegeView.hold_labels = previous
	assert_eq(SiegeView.held_labels.size(), first + 1, "the breach caption is actually drawn")
	if SiegeView.held_labels.size() > first:
		var marker: Array = SiegeView.held_labels[first]
		var point: Vector2 = marker[0]
		var text: String = marker[1]
		var size: int = marker[3]
		found[text] = true
		assert_eq(text, SiegeView.BREACH_CAPTION)
		assert_eq(size, SiegeView.BREACH_CAPTION_SIZE)
		assert_eq(point, center + SiegeView.SECTION_MARKER_OFFSET)
		assert_eq(UiText.t(text), "ПРОЛОМ")
		var font := ThemeDB.fallback_font
		var width := font.get_string_size(UiText.t(text), HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
		var expected := Rect2(
			point - Vector2(0, font.get_ascent(size)), Vector2(width, font.get_height(size))
		)
		assert_eq(
			WallPopup._breach_caption_rect(center), expected, "hit box matches the Russian label"
		)
	SiegeView.held_labels.resize(first)
	assert_true(found.has("OPEN") and found.has("Spent"), "the other field labels remain")
	assert_true(found.size() >= 3, "the labels are still found in the view")
	TranslationServer.set_locale(before)


func test_the_system_locale_picks_the_first_language() -> void:
	assert_eq(GameOptions.system_language("ru_RU"), "ru")
	assert_eq(GameOptions.system_language("uk_UA"), "ru")
	assert_eq(GameOptions.system_language("be"), "ru")
	assert_eq(GameOptions.system_language("en_US"), "en")
	assert_eq(GameOptions.system_language("de-DE"), "en")
	var options := GameOptions.new()
	options.apply({"language": "en"})
	assert_eq(options.language, "en", "a chosen language wins over the system")
	options.apply({})
	assert_eq(options.language, GameOptions.system_language(OS.get_locale()))


# Playtest 0.26.0: the five support units' cards all said the support class's line
# ("heals, repairs walls, steadies nearby squads or burns enemy engines").
func test_each_support_unit_card_says_its_own_job() -> void:
	var before := TranslationServer.get_locale()
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	for locale: String in ["en", "ru"]:
		TranslationServer.set_locale(locale)
		var notes: Dictionary[String, bool] = {}
		for id: StringName in [&"standard", &"medic", &"drummer", &"sapper", &"saboteur"]:
			var card := StatCard.new()
			card.show_unit(db.get_unit(id), 100, db)
			var note := card._note.text.get_slice("\n", 0)
			assert_true(note != card.tr(UiHints.ROLES[&"support"]), "%s has its own line" % id)
			assert_false(note.contains("%"), "%s: every number filled in" % id)
			notes[note] = true
			card.free()
		assert_eq(notes.size(), 5, "five different jobs (%s)" % locale)
	var drum := UiHints.support_role(db.get_unit(&"drummer"), db)
	assert_true(drum.contains(str(roundi(db.rules.morale.drum_range))), drum)
	TranslationServer.set_locale(before)


func test_composed_hints_follow_the_language_and_do_not_grow_without_end() -> void:
	var before := TranslationServer.get_locale()
	TranslationServer.set_locale("en")
	var english := UiHints.compose(UiHints.TABS[&"army"], UiHints.MANAGE_ONLY)
	assert_eq(english, UiHints._composed_text(UiHints.TABS[&"army"], UiHints.MANAGE_ONLY))
	assert_true(english.contains("Unavailable"), english)
	assert_eq(UiHints.compose(UiHints.TABS[&"army"], UiHints.MANAGE_ONLY), english, "kept")
	assert_eq(
		UiHints.compose(UiHints.TABS[&"army"]),
		str(TranslationServer.translate(UiHints.TABS[&"army"]))
	)
	TranslationServer.set_locale("ru")
	var russian := UiHints.compose(UiHints.TABS[&"army"], UiHints.MANAGE_ONLY)
	assert_true(russian != english, "a new language composes anew")
	assert_eq(russian, UiHints._composed_text(UiHints.TABS[&"army"], UiHints.MANAGE_ONLY))
	for i in UiHints.COMPOSED_LIMIT + 10:
		UiHints.compose("hint %d" % i)
	assert_true(UiHints._composed.size() <= UiHints.COMPOSED_LIMIT, "bounded")
	TranslationServer.set_locale(before)


func test_prologue_offer_localizes_the_title_before_formatting() -> void:
	var before := TranslationServer.get_locale()
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var profile := StoryProfile.new()
	var offer := PrologueOffer.new()
	var titles: Dictionary[String, String] = {
		"bruno_drill": "Учение Бруно",
		"gang_hunt": "Банда у брода",
		"caravan": "Обоз на восточной дороге",
		"union_siege": "Уния у ворот",
	}
	for id: String in db.story.prologue:
		TranslationServer.set_locale("ru")
		offer.offer(db.story, profile, db.story.start, "")
		assert_true(offer.back.visible, id)
		assert_eq(offer.back.text, "До начала кампании: %s" % titles[id], id)
		TranslationServer.set_locale("en")
		offer.offer(db.story, profile, db.story.start, "")
		assert_eq(offer.back.text, "Before the campaign: %s" % db.story.nodes[id]["name"], id)
		if db.story.refusable(id):
			assert_true(profile.decline(db.story, id), id)
	offer.free()
	TranslationServer.set_locale(before)
