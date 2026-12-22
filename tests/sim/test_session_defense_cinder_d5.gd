extends TestCase
## Earned ABI 47 dawn: the normal day-five preparation upgrades the infirmary in place.
const Lean = preload("res://tests/sim/lean_enemy.gd")
const Play = preload("res://tools/act1_play.gd")
const Bot = preload("res://tools/act1_defense_bot.gd")
const Town = preload("res://src/sim/siege/siege_session_town.gd")
const DAWN := "res://tests/sim/fixtures/cinder_yard_d5_morning.json"


func test_cinder_d5_upgraded_infirmary_is_one_physical_site() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := Lean.load_db()
	var state := CampaignCodec.decode(FileAccess.get_file_as_string(DAWN), db)
	if state == null:
		fail("The earned Cinder Yard dawn must load")
		return
	assert_eq(state.day, 5)
	assert_eq(state.building_count("infirmary"), 1)
	var earned := CampaignCodec.decode(FileAccess.get_file_as_string(DAWN), db)
	Bot.CampaignDay.prepare(db, state)
	if state.building_count("infirmary") == 1:
		# A full keep leaves the morning's last gold to the player: the same paid upgrade.
		state.earn("bounty", state.building_price("infirmary"))
		assert_eq(state.build(db, "infirmary"), "")
	assert_eq(state.building_count("infirmary"), 2)
	if not CampaignBattle.begin(state, false):
		fail("Cinder Yard must begin day five")
		return
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var yard := world.siege.works.buildings
	var infirmary := -1
	var barracks := -1
	var infirmaries := 0
	var barracks_sites := 0
	for index in yard.size():
		if yard[index].kind == "infirmary":
			infirmary = index
			infirmaries += 1
		if yard[index].kind == "barracks":
			barracks = index
			barracks_sites += 1
	assert_eq(infirmaries, 1)
	assert_eq(barracks_sites, state.building_count("barracks"))
	assert_true(barracks_sites > 1)
	if infirmary == -1 or barracks == -1:
		return
	for missing: int in [infirmary, barracks]:
		var site := yard[missing]
		yard.remove_at(missing)
		assert_false(Town.campaign(state, world), "Missing site must not be admitted")
		yard.insert(missing, site)
	assert_true(Town.campaign(state, world), "Rank two keeps exactly one infirmary site")
	var infirmary_site := yard[infirmary]
	yard.insert(infirmary, infirmary_site)
	assert_false(Town.campaign(state, world), "One ranked building cannot occupy two sites")
	yard.remove_at(infirmary)
	var scene := Play.Scene.new()
	var result := Play.new(db)._day(earned, scene)
	assert_eq(scene.battles, 1, "The day must reach a native outcome: %s" % result)
	assert_true(result.is_empty() or result == ": " + Play.LOST)
