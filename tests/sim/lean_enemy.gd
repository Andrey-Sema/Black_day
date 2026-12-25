extends RefCounted
## Battles for tests of the owner's mechanics (orders, sieges, settlement): the enemy brings the
## purse of 0.30.0, so that the authored garrisons without a morning's purchases still live to
## the mechanic and the gold balance of data/rules.json may change without moving them.
## Its columns keep to the east and the west: the frozen GDScript reference that several of these
## tests compare with has no northern or southern front (tests/sim/test_side_fronts.gd has).

## The author's scale of 0.31.0 (rules.json "_gold_scale"): 1.7 times.
const SCALE: float = 1.7


static func load_db() -> GameDB:
	return thin(GameDB.load_default(SimWorld.TICK_RATE))


## The purses of both sides as they were before the levels of 0.38.0, for recorded days.
static func old_levels(db: GameDB) -> GameDB:
	db.rules.director.challenge_budget_percent = [80, 100, 125]
	db.rules.economy.start_gold = 7290
	db.rules.economy.challenge_gold_percent = [100, 100, 100]
	return db


static func thin(db: GameDB) -> GameDB:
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
