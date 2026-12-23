extends TestCase
## The complete catalog is checked at startup and malformed input is reported.


func test_siege_catalog_contains_all_profiles() -> void:
	var catalog := SiegeCatalog.load_default(SimWorld.TICK_RATE)
	assert_empty(catalog.errors)
	assert_eq(catalog.machines.size(), 15)
	assert_eq(catalog.towers.size(), 15)
	assert_eq(catalog.towers[&"ballista"].mode, &"skewer")
	assert_eq(catalog.towers[&"catapult"].mode, &"catapult")
	assert_eq(catalog.traps.size(), 6)


func test_missing_invalid_and_unbounded_values_are_rejected() -> void:
	var invalid := (
		JSON
		. stringify(
			{
				"rules": {"wall_x": 0},
				"machines": {"ram": {"name": "Ram", "mode": "unknown", "hp": -1}},
				"traps": {"moat": {"name": "Moat", "mode": "moat", "speed": 2}},
			}
		)
	)
	var catalog := SiegeCatalog.parse(invalid, "inline", SimWorld.TICK_RATE)
	var summary := "\n".join(catalog.errors)
	assert_true(summary.contains("rules.wall_x"))
	assert_true(summary.contains("machines.ram.hp"))
	assert_true(summary.contains("traps.moat.speed"))
	assert_true(summary.contains("invalid name or mode"))
	assert_true(summary.contains("missing towers"))


func test_field_siege_reload_and_covered_ram_durability() -> void:
	var catalog := SiegeCatalog.load_default(SimWorld.TICK_RATE)
	assert_empty(catalog.errors)
	assert_eq(catalog.machines[&"ram"].hp, 810)
	assert_eq(catalog.machines[&"ram"].period, roundi(2.25 * SimWorld.TICK_RATE))
	assert_eq(catalog.machines[&"catapult"].period, roundi(4.1 * SimWorld.TICK_RATE))
	assert_eq(catalog.machines[&"trebuchet"].period, roundi(5.8 * SimWorld.TICK_RATE))
	assert_eq(catalog.machines[&"ballista"].period, roundi(2.85 * SimWorld.TICK_RATE))
	assert_eq(catalog.machines[&"bombard"].period, roundi(5.3 * SimWorld.TICK_RATE))
	assert_eq(catalog.towers[&"ballista"].period, roundi(4.45 * SimWorld.TICK_RATE))
	assert_eq(catalog.machines[&"ogre_ram"].hp, 1840)
