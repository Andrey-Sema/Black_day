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
