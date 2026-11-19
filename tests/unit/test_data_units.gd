extends TestCase

const HEADER: String = (
	"id,branch,tier,role,max_hp,armor,speed,radius,damage,damage_type,armor_pierce,"
	+ "attack_range,attack_interval,sight_range,cost_gold,morale,tags,bonus_vs\n"
)


func test_real_data_is_valid() -> void:
	var db := load_db()
	assert_true(db.units.size() >= 5, "has units")
	for id: StringName in db.units:
		var def := db.units[id]
		assert_true(def.attack_interval_ticks >= 1, "%s interval" % id)


func test_rejects_bad_rows() -> void:
	var text := HEADER
	text += "Bad Id,swords,1,melee,60,0,42,11,7,blade,0,26,1.0,300,25,40,infantry,\n"
	text += "ok_unit,swords,9,melee,60,0,42,11,7,blade,0,26,1.0,300,25,40,infantry,\n"
	text += "ok_two,swords,1,flying,abc,0,42,11,7,laser,0,26,1.0,300,25,40,infantry,x:y\n"
	var result := DataLoader.parse_units_csv(text, "inline", 20)
	assert_eq(result.defs.size(), 0, "no row accepted")
	var joined := "\n".join(result.errors)
	for needle: String in [
		"snake_case", "out of range", "role", "not an integer", "laser", "bad bonus"
	]:
		assert_true(joined.contains(needle), "error mentions '%s'" % needle)


func test_rejects_duplicates_and_missing_columns() -> void:
	var row := "dup,swords,1,melee,60,0,42,11,7,blade,0,26,1.0,300,25,40,infantry,\n"
	var result := DataLoader.parse_units_csv(HEADER + row + row, "inline", 20)
	assert_eq(result.defs.size(), 1, "first kept")
	assert_true("\n".join(result.errors).contains("duplicate"), "duplicate reported")
	var no_cols := DataLoader.parse_units_csv("id,branch\nx,swords\n", "inline", 20)
	assert_true("\n".join(no_cols.errors).contains("missing column"), "missing column reported")
