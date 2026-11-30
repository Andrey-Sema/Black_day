extends TestCase

const ROW_OK: String = "x_u,swords,1,melee,60,0,42,11,7,blade,0,26,1,300,none,0,0,0,0,4,2,1,4,a,\n"


func test_real_data_is_valid() -> void:
	var db := load_db()
	assert_true(db.units.size() >= 5, "has units")
	for id: StringName in db.units:
		var def := db.units[id]
		assert_true(def.attack_interval_ticks >= 1, "%s interval" % id)
		assert_true(def.squad_size >= 1 and def.squad_size <= 10, "%s squad size" % id)


func test_squad_sizes_follow_roles() -> void:
	var db := load_db()
	# 0.17.0: tier 1-2 +4, tier 3 +3, tier 4-5 +2; leaders and lone monsters stay alone.
	assert_eq(db.get_unit(&"militia").squad_size, 8, "line infantry in eights")
	assert_eq(db.get_unit(&"pikeman").squad_size, 7, "tier 3 pikes in sevens")
	assert_eq(db.get_unit(&"halberdier").squad_size, 5, "tier 4 in fives")
	assert_eq(db.get_unit(&"gendarme").squad_size, 4, "heavy horse in fours")
	assert_eq(db.get_unit(&"scout_rider").squad_size, 8, "scouts in eights")
	for id: StringName in [&"captain", &"necromancer", &"risen", &"troll", &"dragon"]:
		assert_eq(db.get_unit(id).squad_size, 1, "%s stays alone" % id)


func test_rejects_bad_rows() -> void:
	var text := UNIT_HEADER
	text += "Bad Id,swords,1,melee,60,0,42,11,7,blade,0,26,1.0,300,none,0,0,0,0,4,2,100,40,a,\n"
	text += "ok_unit,swords,9,melee,60,0,42,11,7,blade,0,26,1.0,300,none,0,0,0,0,4,2,100,40,a,\n"
	text += "ok_two,swords,1,flying,abc,0,42,11,7,laser,0,26,1.0,300,none,0,0,0,0,4,2,100,40,a,x:y\n"
	text += "ok_three,shooters,1,ranged,50,0,42,11,7,pierce,0,300,1.0,300,none,0,0,0,0,4,1,100,40,a,\n"
	text += "ok_four,swords,1,melee,60,0,42,11,7,blade,0,26,1.0,300,none,0,0,0,0,2,3,100,40,a,\n"
	var result := DataLoader.parse_units_csv(text, "inline", 20)
	assert_eq(result.defs.size(), 0, "no row accepted")
	var joined := "\n".join(result.errors)
	var needles: Array[String] = [
		"snake_case",
		"out of range",
		"role",
		"not an integer",
		"laser",
		"bad bonus",
		"need a projectile",
		"more ranks",
	]
	for needle in needles:
		assert_true(joined.contains(needle), "error mentions '%s'" % needle)


func test_rejects_duplicates_and_missing_columns() -> void:
	var result := DataLoader.parse_units_csv(UNIT_HEADER + ROW_OK + ROW_OK, "inline", 20)
	assert_eq(result.defs.size(), 1, "first kept")
	assert_true("\n".join(result.errors).contains("duplicate"), "duplicate reported")
	var no_cols := DataLoader.parse_units_csv("id,branch\nx,swords\n", "inline", 20)
	assert_true("\n".join(no_cols.errors).contains("missing column"), "missing column reported")


## Movement reads the cached flyer/burrower flags instead of has_tag(); they must follow tags.
func test_movement_flags_follow_the_tags() -> void:
	var db := load_db()
	var flyers := 0
	for def: UnitDef in db.units.values():
		assert_eq(def.flyer, def.has_tag(&"flyer"), "%s flyer" % def.id)
		assert_eq(def.burrower, def.has_tag(&"burrower"), "%s burrower" % def.id)
		flyers += int(def.flyer)
	assert_true(flyers > 0, "the data has flyers")
	var def := UnitDef.new()
	def.tags = [&"burrower"]
	assert_true(def.burrower and not def.flyer)
	def.tags = [&"flyer", &"cavalry"]
	assert_true(def.flyer and not def.burrower, "a new tag list updates both flags")
