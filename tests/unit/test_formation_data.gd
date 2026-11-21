extends TestCase
## The formation registry requires complete, finite and unique definitions.


func test_load_real_formation_multipliers() -> void:
	var result := DataLoader.load_formations_file(GameDB.FORMATIONS_PATH)
	assert_empty(result.errors)
	assert_near(result.defs[FormationDef.Kind.TIGHT].spacing, 1.0)
	assert_near(result.defs[FormationDef.Kind.LOOSE].spacing, 1.8)
	assert_near(result.defs[FormationDef.Kind.LOOSE].speed, 1.0)
	assert_near(result.defs[FormationDef.Kind.TURTLE].projectile_damage, 0.55)


func test_formation_validator_reports_each_bad_row() -> void:
	var source := (
		"id,spacing,speed,projectile_damage\n"
		+ "tight,1,1,1\ntight,1,1,1\nloose,151,0,1\n"
		+ "unknown,1,1,1\nturtle,1,0.65,0.55\n"
	)
	var result := DataLoader.parse_formations_csv(source, "inline")
	assert_eq(result.errors.size(), 5)
	assert_true(result.defs.has(FormationDef.Kind.TIGHT))
	assert_false(result.defs.has(FormationDef.Kind.LOOSE))
