extends TestCase
## The tool defender's morning (tools/act1_garrison.gd): powder for the whole assault, a mix of
## gunners, archers and infantry, and shooters on all four walls. Pale Bridge and Bellfoundry
## were lost on the second day without it (docs/ACT1_CPP.md).

const Garrison = preload("res://tools/act1_garrison.gd")
const Positions = preload("res://tools/act1_bot_positions.gd")
const DefenseBot = preload("res://tools/act1_defense_bot.gd")
const Play = preload("res://tools/act1_play.gd")

var db: GameDB


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)


func test_the_magazine_is_filled_with_owned_gold_only() -> void:
	var state := _morning()
	state.powder = 0
	var gold := state.gold
	assert_eq(Garrison.fill(state, gold), 0, "nothing below the reserve")
	assert_eq(Garrison.fill(state, 0), state.powder_cap())
	assert_true(state.gold < gold)
	assert_empty(state.audit())
	assert_eq(Garrison.fill(state, 0), 0, "a full magazine costs nothing")


func test_a_lost_store_is_rebuilt_at_its_price() -> void:
	var state := _morning()
	assert_false(Garrison.rebuild(db, state, 0), "the store stands")
	state.buildings.erase("warehouse")
	state.fort["warehouse"] = 0
	var small := state.powder_cap()
	var gold := state.gold
	var price := state.building_price("warehouse")
	assert_false(Garrison.rebuild(db, state, gold), "not below the reserve")
	assert_true(Garrison.rebuild(db, state, 0))
	assert_eq(state.gold, gold - price)
	assert_true(state.powder_cap() > small)
	assert_empty(state.audit())


func test_archers_follow_the_gunners_the_powder_can_feed() -> void:
	var state := _morning()
	assert_eq(Garrison.shooters(db, state)[0], &"arquebusier")
	var gunner := db.get_unit(&"arquebusier")
	var fed := state.powder_cap() / db.rules.act1_bot.gunner_powder
	for ignored in fed / gunner.squad_size + 1:
		state.reinforce(gunner)
	assert_eq(Garrison.shooters(db, state)[0], &"archer")


func test_the_muster_keeps_infantry_and_the_reserve() -> void:
	var state := _morning()
	var rules := db.rules.act1_bot
	Garrison.muster(db, state)
	assert_true(state.gold >= rules.reserve_gold)
	assert_true(state.roster.size() <= state.squad_cap())
	var infantry := DefenseBot.CampaignDay._reserves(db, state)
	assert_true((infantry + 1) * 100 >= state.roster.size() * rules.melee_share_percent)
	assert_empty(state.audit())


## Nobody watched the northern wall: a column climbed it at sections with no defender.
func test_shooters_stand_on_every_side() -> void:
	var state := _morning()
	Garrison.muster(db, state)
	assert_true(Positions.fill_wall_posts(db, state) > 0)
	var wall := DefenseBot.CampaignDay._morning(db, state).fortress
	var sides := {}
	for row: Dictionary in state.roster:
		var def := db.get_unit(StringName(str(row["kind"])))
		var post := CampaignDeployment.wall_of(row, wall, def)
		if post >= 0:
			sides[Positions._approach(wall, wall.segment(post))] = true
	assert_eq(sides.size(), 4)
	assert_eq(Positions.fill_wall_posts(db, state), 0, "the second call moves nobody")


func _morning() -> CampaignState:
	return Play.new(db)._story_from_predecessor("pale_bridge").prepare(db, "pale_bridge")
