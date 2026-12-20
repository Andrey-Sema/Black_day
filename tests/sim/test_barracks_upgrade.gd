extends TestCase
## Barracks of level 2 (BarracksUpgrade): each standing barracks is raised once for more
## squads; the upgrade is paid in the book, saved, and lost with its burnt barracks.

const PHASE := CampaignState.Phase

var db: GameDB


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)


func test_a_raised_barracks_houses_more_squads() -> void:
	var state := CampaignState.start(db, 87, 0, 0)
	var economy := state.economy
	state.earn("assault", 3000)
	assert_eq(BarracksUpgrade.raise(state), "Build a barracks first: each barracks is raised once.")
	assert_eq(state.build(db, "barracks"), "")
	var cap := state.squad_cap()
	var price := BarracksUpgrade.price(state)
	var gold := state.gold
	assert_eq(BarracksUpgrade.raise(state), "")
	assert_eq(state.gold, gold - price, "paid like a building")
	assert_eq(state.squad_cap(), cap + economy.barracks_upgrade_squads)
	assert_eq(economy.barracks_upgrade_squads, 2, "author: +2 squads per raised barracks")
	assert_false(BarracksUpgrade.can_raise(state), "one upgrade per barracks")
	assert_eq(state.build(db, "barracks"), "")
	assert_eq(
		BarracksUpgrade.price(state),
		price + economy.barracks_upgrade_step,
		"the next upgrade costs more"
	)
	assert_eq(BarracksUpgrade.raise(state), "")
	assert_eq(state.barracks_upgrades, 2)
	assert_empty(state.audit(), "the book still balances")


func test_raise_is_a_morning_or_night_order_and_needs_gold() -> void:
	var state := CampaignState.start(db, 87, 0, 0)
	state.gold = 5000
	assert_eq(state.build(db, "barracks"), "")
	state.gold = BarracksUpgrade.price(state) - 1
	assert_eq(BarracksUpgrade.raise(state), "This upgrade costs %d gold." % (state.gold + 1))
	state.gold = 5000
	state.phase = PHASE.ASSAULT
	assert_false(BarracksUpgrade.can_raise(state))
	assert_eq(state.barracks_upgrades, 0)


func test_upgrades_are_saved_and_checked_against_the_barracks() -> void:
	var state := CampaignState.start(db, 87, 0, 0)
	state.earn("assault", 3000)
	assert_eq(state.build(db, "barracks"), "")
	assert_eq(BarracksUpgrade.raise(state), "")
	var saved := CampaignCodec.encode(state)
	var loaded := CampaignCodec.decode(saved, db)
	assert_true(loaded != null)
	if loaded == null:
		return
	assert_eq(loaded.barracks_upgrades, 1)
	assert_eq(loaded.squad_cap(), state.squad_cap())
	var plain := CampaignState.start(db, 87, 0, 0)
	var data := {}
	BarracksUpgrade.write(plain, data)
	assert_false(data.has(BarracksUpgrade.KEY), "a keep without upgrades saves as before")
	data[BarracksUpgrade.KEY] = 1
	assert_false(BarracksUpgrade.read(plain, data), "no upgrade without its barracks")


func test_a_burnt_barracks_takes_its_upgrade() -> void:
	var state := CampaignState.start(db, 87, 0, 0)
	state.gold = 5000
	assert_eq(state.build(db, "barracks"), "")
	assert_eq(BarracksUpgrade.raise(state), "")
	var fort := CampaignBuildings.ready_fort(state, db)
	var siege := SiegeBattle.new(db.siege, CampaignFort.field_for(db, fort))
	CampaignFort.restore(siege, fort)
	for building in siege.works.buildings:
		if building.kind == "barracks":
			building.hp = 0
	CampaignBuildings.carry_damage(state, siege)
	assert_eq(state.building_count("barracks"), 0)
	assert_eq(state.barracks_upgrades, 0)
	assert_eq(state.squad_cap(), state.economy.squad_cap)
