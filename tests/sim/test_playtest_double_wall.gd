extends TestCase
## The photographed defense must be legal on the compact modular castle map.


func test_second_wall_has_a_closed_corner_and_a_trapped_passage() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var siege := SiegeBattle.new(db.siege, db.siege.march_field())
	var notice := PlaytestDoubleWall.stage(siege)
	assert_eq(notice, "", notice)
	var works := siege.works
	assert_true(works.walls.size() > 2)
	assert_eq(works.traps.size(), 2)
	assert_eq(works.towers.size(), 2)
	if works.walls.size() < 2 or works.traps.size() != 2:
		return
	assert_eq(works.traps[0].profile.id, &"moat")
	assert_eq(works.traps[1].profile.id, &"stakes")
	var turn := works.walls[-1]
	var outer := works.wall_rect(works.walls[-2])
	var cross := works.wall_rect(turn)
	assert_true(turn.across)
	assert_eq(cross.end.x, outer.position.x, "the return closes against the outer run")
	assert_eq(cross.end.y, outer.end.y, "ends share one outside corner")
	var radius := db.get_unit(&"gendarme").radius
	var before := Vector2(outer.end.x + 90.0, outer.get_center().y)
	var stopped := works.step(before, outer.get_center(), radius)
	assert_true(stopped.x >= outer.end.x + radius)
	var gap := Vector2(outer.get_center().x, cross.end.y + 45.0)
	assert_eq(works.step(gap + Vector2.RIGHT * 65.0, gap, radius), gap)


func test_attackers_charge_the_risk_on_the_real_outer_wall_detour() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var siege := SiegeBattle.new(db.siege, db.siege.march_field())
	var works := siege.works
	var x := siege.fortress.x + 320.0
	assert_true(works.build_wall(Vector2(x, 576.0), false) != null)
	assert_true(works.build_wall(Vector2(x, 704.0), false) != null)
	var from := Vector2(x + 220.0, 640.0)
	var to := Vector2(x - 220.0, 640.0)
	var radius := 9.0
	assert_true(works.detour(from, to, radius).y < 640.0, "tie uses the upper exit")
	var danger := DangerMap.new()
	danger._add(Vector2(x - 35.0, 494.0), 15)
	assert_true(
		works.detour(from, to, radius, danger).y > 640.0,
		"upper risk lies after the first turn; a diagonal through the wall misses it"
	)


func test_campaign_fixture_pays_once_for_each_work() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := CampaignState.start(db, 47, 1, 0)
	var before := state.gold
	PlaytestDoubleWall.buy(db, state)
	assert_true(state.gold < before, "normal campaign building charges apply")
	assert_true(state.audit().is_empty())
	var works: Dictionary = state.fort.get("works", {})
	assert_eq((works.get("walls", []) as Array).size(), 12)
	assert_eq((works.get("traps", []) as Array).size(), 2)
	assert_eq((works.get("towers", []) as Array).size(), 2)
	assert_eq(state.building_count("market"), 1, "the fixture opens a legal source of metal")
	assert_eq(state.metal, db.rules.town.metal_shipment - 2 * db.rules.town.tower_metal)
	var stock := state.ledger.entries.filter(
		func(entry: Dictionary) -> bool: return entry["reason"] == "stock"
	)
	assert_eq(stock.size(), 1, "only one market shipment was bought")
	assert_eq(stock[0]["amount"], -db.rules.town.metal_price)
	state.metal = 0  # remaining metal spent elsewhere; occupied sites must not trigger another lot
	var once := state.gold
	PlaytestDoubleWall.buy(db, state)
	assert_eq(state.gold, once, "occupied footprints are never charged again")
	assert_eq(state.metal, 0)
