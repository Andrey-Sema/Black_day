extends TestCase
## Townsfolk's houses (0.26.0): every house is a building of its own, placed by the player in the
## courtyard or outside the walls; the housing level is the number of houses standing.

var _db: GameDB


func before_each() -> void:
	_db = GameDB.load_default(SimWorld.TICK_RATE)


func _story() -> CampaignState:
	var state := StoryProfile.new().prepare(_db, _db.story.start)
	state.earn("assault", 3000)
	return state


func _siege(state: CampaignState) -> SiegeBattle:
	var fort := CampaignBuildings.ready_fort(state, _db)
	var siege := CampaignFort.saved_battle(_db, fort)
	CampaignFort.restore(siege, fort)
	return siege


func _houses(siege: SiegeBattle) -> Array[SiegeBuilding]:
	var found: Array[SiegeBuilding] = []
	for building in siege.works.buildings:
		if building.kind == "house" and building.hp > 0:
			found.append(building)
	return found


func test_houses_are_separate_buildings_and_may_stand_outside_the_walls() -> void:
	var state := _story()
	assert_false("house" in CampaignState.LEVELED)
	var ring := _siege(state).fortress.ring
	var outside := Vector2(ring.rear_x - 230.0, (ring.north_y + ring.south_y) * 0.5 + 220.0)
	assert_eq(state.build(_db, "house"), "")
	assert_eq(state.build(_db, "house", outside), "", "a house outside the rear wall")
	var siege := _siege(state)
	var houses := _houses(siege)
	assert_eq(houses.size(), 2, "two houses stand, not one of level two")
	assert_eq(Settlement.house_level(state), 2)
	assert_true(houses.any(func(house: SiegeBuilding) -> bool: return ring.outside(house.point)))
	assert_eq(Settlement.reserve_cap(state), _db.rules.settlement.house_caps[1])
	# A third goes on its own plot by default, clear of the others.
	assert_eq(state.build(_db, "house"), "")
	houses = _houses(_siege(state))
	assert_eq(houses.size(), 3)
	for i in houses.size():
		for j in range(i + 1, houses.size()):
			assert_true(houses[i].point.distance_to(houses[j].point) > 40.0, "own plots")


func test_a_burnt_house_takes_one_level_not_the_town() -> void:
	var state := _story()
	for i in 3:
		assert_eq(state.build(_db, "house"), "")
	var siege := _siege(state)
	_houses(siege)[0].hp = 0
	CampaignBuildings.carry_damage(state, siege)
	assert_eq(state.building_count("house"), 2)


func test_the_town_draws_each_house_its_own_way() -> void:
	var state := _story()
	for i in 3:
		assert_eq(state.build(_db, "house"), "")
	var pictures: Dictionary[Texture2D, bool] = {}
	for plot in CitadelBuildings.fit_plots(_siege(state), state.buildings):
		if plot.building.kind == "house":
			pictures[plot.texture] = true
	assert_eq(pictures.size(), 3, "a street of houses, not three copies")
