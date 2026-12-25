extends TestCase
## data/rules.json: real data loads, every field is declared with a range, and broken input
## produces a precise error instead of silent defaults.


func test_real_rules_are_valid_and_converted() -> void:
	var rules := load_rules()
	assert_eq(rules.morale.base, 57)
	assert_eq(rules.morale.check_ticks, SimWorld.TICK_RATE)
	assert_eq(rules.magic.heal_interval_ticks, 3 * SimWorld.TICK_RATE)
	assert_eq(rules.heroes.guard_per_level_ticks, 10)
	assert_eq(rules.heroes.gear_cost.size(), HeroProgress.GEAR_NAMES.size())
	assert_eq(rules.director.budget.size(), AssaultDirector.Difficulty.size())
	assert_eq(rules.director.waves.size(), AssaultDirector.Difficulty.size())
	for building in CampaignState.BUILDINGS:
		assert_true(rules.economy.building_cost.has(building), "price of " + building)
	assert_near(rules.weather.rain_misfire_chance, 0.3)


func test_every_field_has_a_range_and_every_range_a_field() -> void:
	var rules := RulesCatalog.new()
	var declared: Dictionary[String, bool] = {}
	for section_name in rules.section_names():
		var section: RefCounted = rules.get(section_name)
		for key in RulesCatalog.field_keys(section):
			var path := "%s.%s" % [section_name, key]
			declared[path] = true
			var ranged := RulesCatalog.LIMITS.has(path) or RulesCatalog.TOWN_LIMITS.has(path)
			assert_true(ranged, "no range for " + path)
	for path: String in RulesCatalog.LIMITS.merged(RulesCatalog.TOWN_LIMITS):
		assert_true(declared.has(path), "range without a field: " + path)
	for path: String in RulesCatalog.LIST_LENGTHS:
		assert_true(declared.has(path), "length without a field: " + path)
	for section_name in rules.section_names():
		var section: RefCounted = rules.get(section_name)
		for prop: Dictionary in section.get_property_list():
			if prop["type"] == TYPE_ARRAY:
				var path := "%s.%s" % [section_name, str(prop["name"])]
				assert_true(RulesCatalog.LIST_LENGTHS.has(path), "no length for " + path)


func test_each_kind_of_mistake_is_reported_with_its_path() -> void:
	var data := _real()
	(data["morale"] as Dictionary).erase("base")
	(data["magic"] as Dictionary)["heal_amount"] = "lots"
	(data["weather"] as Dictionary)["rain_misfire_chance"] = 2.5
	(data["heroes"] as Dictionary)["vest_armor"] = 3.5
	(data["combat"] as Dictionary)["typo_key"] = 1
	(data["director"] as Dictionary)["budget"] = []
	(data["director"] as Dictionary)["challenge_extra_ladders"] = [0, 4]
	data["extra_section"] = {}
	var rules := RulesCatalog.parse(JSON.stringify(data), SimWorld.TICK_RATE)
	var text := "\n".join(rules.errors)
	for expected: String in [
		"rules.morale.base: missing",
		"rules.magic.heal_amount: expected a number",
		"rules.weather.rain_misfire_chance: 2.5 is outside",
		"rules.heroes.vest_armor: expected a whole number",
		"rules.combat: unknown key 'typo_key'",
		"rules.director.budget: expected a non-empty list",
		"rules.director.challenge_extra_ladders: expected 3 values, got 2",
		"rules: unknown section 'extra_section'",
	]:
		assert_true(text.contains(expected), "missing error '%s' in:\n%s" % [expected, text])


func test_workshop_tuning_uses_the_same_range_validation() -> void:
	var data := _real()
	(data["town"] as Dictionary)["smithy_crew_cap"] = 0
	(data["settlement"] as Dictionary)["school_powder_save_percent"] = 101
	var rules := RulesCatalog.parse(JSON.stringify(data), SimWorld.TICK_RATE)
	for rule: String in [
		"rules.town.smithy_crew_cap", "rules.settlement.school_powder_save_percent"
	]:
		var rejected := false
		for error in rules.errors:
			rejected = rejected or (error.begins_with(rule + ":") and error.contains("is outside"))
		assert_true(rejected, "expected a range error for " + rule)


func test_missing_section_and_bad_json_fail_loudly() -> void:
	var data := _real()
	data.erase("bosses")
	var rules := RulesCatalog.parse(JSON.stringify(data), SimWorld.TICK_RATE)
	assert_true("rules.bosses: missing section" in rules.errors)
	assert_false(RulesCatalog.parse("[1, 2]", SimWorld.TICK_RATE).errors.is_empty())


func test_game_database_loads_the_rules() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	assert_true(db.is_valid())
	assert_eq(db.rules.economy.start_gold, 8000, "the easy level's first battle")
	assert_eq(db.rules.director.engine_cost.get("ram"), 440)


func _real() -> Dictionary:
	var raw: Variant = JSON.parse_string(FileAccess.get_file_as_string(RulesCatalog.PATH))
	return raw as Dictionary
