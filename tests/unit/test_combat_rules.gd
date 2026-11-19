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


func test_hit_chance_falls_with_distance() -> void:
	var archer := db.get_unit(&"archer")
	var near := CombatRules.hit_chance(archer, 0.0)
	var far := CombatRules.hit_chance(archer, archer.attack_range)
	assert_true(near > far, "near > far")
	assert_eq(CombatRules.hit_chance(db.get_unit(&"militia"), 10.0), 1.0, "melee always hits")
