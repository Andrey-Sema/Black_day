extends RefCounted
## Battles for tests of the owner's mechanics (orders, sieges, settlement): the enemy brings the
## purse of 0.30.0, so that the authored garrisons without a morning's purchases still live to
## the mechanic and the gold balance of data/rules.json may change without moving them.
## Its columns keep to the east and the west: the frozen GDScript reference that several of these
## tests compare with has no northern or southern front (tests/sim/test_side_fronts.gd has).

## The author's scale of 0.31.0 (rules.json "_gold_scale"): 1.7 times.
const SCALE: float = 1.7
## The paces, health and blows of 0.40.0: 0.41.0 slowed every march by 40 % and hardened every
## soldier, and the days and orders recorded in these tests are timed by the old ones.
const OLD_NUMBERS: String = "res://tests/sim/fixtures/balance_0_40.json"
## The enemy's purse by level before the longer sieges of 0.42.0.
const OLD_PURSE: Array[int] = [80, 96, 125]


static func load_db() -> GameDB:
	return thin(GameDB.load_default(SimWorld.TICK_RATE))


## The purses of both sides as they were before the levels of 0.38.0, for recorded days.
static func old_levels(db: GameDB) -> GameDB:
	db.rules.director.challenge_budget_percent = [80, 100, 125]
	db.rules.economy.start_gold = 7290
	db.rules.economy.challenge_gold_percent = [100, 100, 100]
	return db


## Every number of balance_0_40.json put back into [param db].
static func old_numbers(db: GameDB) -> GameDB:
	db.siege.courtyard_layout_version = SiegeCatalog.LEGACY_COURT_LAYOUT
	db.ranged_balance_version = GameDB.LEGACY_RANGED_BALANCE
	db.rules.director.siege_seconds = 0  # the days recorded in these tests end by the older term
	db.rules.director.challenge_budget_percent = OLD_PURSE.duplicate()
	var saved: Dictionary = DataConvert.parse_json(FileAccess.get_file_as_string(OLD_NUMBERS))
	var units: Dictionary = saved["units"]
	for id: String in units:
		_restore(db.units[StringName(id)], units[id] as Dictionary)
	var rules: Dictionary = saved["rules"]
	for section: String in rules:
		_restore(db.rules.get(section) as Object, rules[section] as Dictionary)
	var siege: Dictionary = saved["siege"]
	var walls: Dictionary = siege["rules"]
	for key: String in walls:
		db.siege.rules[key] = DataConvert.to_float(walls[key])
	for id: String in siege["towers"] as Dictionary:
		_restore(db.siege.towers[StringName(id)], (siege["towers"] as Dictionary)[id] as Dictionary)
	for id: String in siege["machines"] as Dictionary:
		_restore(
			db.siege.machines[StringName(id)], (siege["machines"] as Dictionary)[id] as Dictionary
		)
	return db


## Exact authored 0.41.7 values for mechanics recorded immediately before 0.41.8.
## Unlike thin(), this preserves the release economy, HP, and march speeds.
static func release_0417(db: GameDB) -> GameDB:
	db.siege.courtyard_layout_version = SiegeCatalog.LEGACY_COURT_LAYOUT
	db.ranged_balance_version = GameDB.LEGACY_RANGED_BALANCE
	db.rules.director.siege_seconds = 0  # the days recorded in these tests end by the older term
	db.rules.director.challenge_budget_percent = OLD_PURSE.duplicate()
	for row: Array in [
		[&"archer", 18, 28],
		[&"crossbowman", 48, 64],
		[&"longbowman", 21, 28],
		[&"arbalester", 55, 64],
		[&"badh_rodakh", 67, 64],
	]:
		var def := db.get_unit(StringName(str(row[0])))
		def.damage = DataConvert.to_int(row[1])
		def.attack_interval_ticks = DataConvert.to_int(row[2])
	return db


static func _restore(target: Object, numbers: Dictionary) -> void:
	for field: String in numbers:
		target.set(field, numbers[field])  # a typed field turns JSON's float back into an int


static func thin(db: GameDB) -> GameDB:
	old_numbers(db)
	old_levels(db)
	var director := db.rules.director
	for purses: Array[int] in [director.story_first_day_gold, director.story_last_day_gold]:
		for i in purses.size():
			purses[i] = roundi(purses[i] / SCALE)
	director.raid_budget = roundi(director.raid_budget / SCALE)
	director.side_front_day = 0
	# The ram of 0.35.0: the orders these tests give are timed by when it reaches the wall.
	var ram := db.siege.machines[&"ram"]
	ram.hp = 405
	ram.speed = 37.0
	db.siege.rules["ram_bonus_percent"] = 100.0
	return db
