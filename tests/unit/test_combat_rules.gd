extends TestCase

var db: GameDB


func before_each() -> void:
	db = load_db()


func test_pike_bonus_vs_cavalry() -> void:
	var pike := db.get_unit(&"pikeman")
	var vs_cav := CombatRules.compute_damage(pike, db.get_unit(&"scout_rider"))
	var vs_inf := CombatRules.compute_damage(pike, db.get_unit(&"militia"))
	assert_true(vs_cav > vs_inf * 2, "pikes counter cavalry (%d vs %d)" % [vs_cav, vs_inf])


func test_damage_never_below_one() -> void:
	var militia := db.get_unit(&"militia")
	assert_eq(CombatRules.compute_damage(militia, db.get_unit(&"gendarme")), 1, "min damage")


func test_armor_pierce_helps_vs_armor() -> void:
	var gendarme := db.get_unit(&"gendarme")
	var shot := CombatRules.compute_damage(db.get_unit(&"arquebusier"), gendarme)
	var arrow := CombatRules.compute_damage(db.get_unit(&"archer"), gendarme)
	assert_true(shot > arrow * 4, "arquebus beats armor (%d vs %d)" % [shot, arrow])


func test_charge_multiplier() -> void:
	var gendarme := db.get_unit(&"gendarme")
	assert_eq(CombatRules.charge_multiplier(gendarme, 0.1), 1.0, "weak charge does nothing")
	assert_near(CombatRules.charge_multiplier(gendarme, 1.0), 1.0 + gendarme.charge_bonus)
	assert_eq(CombatRules.charge_multiplier(db.get_unit(&"militia"), 1.0), 1.0, "no charge bonus")


func test_backup_weapon_is_weak() -> void:
	var arq := db.get_unit(&"arquebusier")
	var militia := db.get_unit(&"militia")
	assert_true(
		CombatRules.compute_backup_damage(arq, militia) < CombatRules.compute_damage(arq, militia),
		"dagger weaker than gun"
	)


func test_riders_shrug_off_foot_swords_but_not_pikes() -> void:
	var hussar := db.get_unit(&"winged_hussar")
	assert_true(CombatRules.mounted_guard(db.get_unit(&"swordsman"), hussar), "sword vs rider")
	assert_false(CombatRules.mounted_guard(db.get_unit(&"pikeman"), hussar), "pikes reach riders")
	assert_false(CombatRules.mounted_guard(db.get_unit(&"gendarme"), hussar), "rider vs rider")
	assert_false(CombatRules.mounted_guard(db.get_unit(&"swordsman"), db.get_unit(&"militia")))
	assert_false(CombatRules.mounted_guard(db.get_unit(&"troll"), hussar), "monsters hit fully")


func test_cavalry_squads_match_infantry_squads() -> void:
	# A single rider used to face four foot soldiers: horse now rides in pairs and threes.
	for id: StringName in [&"winged_hussar", &"gendarme"]:
		assert_eq(db.get_unit(id).squad_size, 2, "%s rides in pairs" % id)
	for id: StringName in [&"scout_rider", &"dragoon", &"reiter"]:
		assert_eq(db.get_unit(id).squad_size, 3, "%s rides in threes" % id)
	var hussars := db.get_unit(&"winged_hussar")
	var swords := db.get_unit(&"swordsman")
	assert_true(
		hussars.max_hp * hussars.squad_size >= swords.max_hp * swords.squad_size,
		"a hussar squad has as much life as a squad of four swordsmen"
	)
