extends TestCase
## A scripted defense can pay to restore its own emplacements, not delete old saves.
const DefenseBot = preload("res://tools/act1_defense_bot.gd")
const A := SiegeCommand.Action


func test_morning_restores_the_same_tower_without_spending_the_reserve() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := CampaignState.start(db, 19, AssaultDirector.Difficulty.VETERAN, 0)
	CampaignSupplyFixture.stock(db, state)
	assert_eq(CampaignFort.change(state, db, A.BUILD_TOWER, 1, &"arrow"), "")
	assert_eq(CampaignFort.change(state, db, A.BUILD_TOWER, 5, &"arrow"), "")
	var siege := DefenseBot.CampaignDay._morning(db, state)
	var ready := siege.tower_on(1)
	var blocked := siege.tower_on(5)
	if ready == null or blocked == null:
		fail("test requires two legitimately bought towers")
		return
	var count := siege.towers.size()
	var site := ready.site
	var blocked_site := blocked.site
	assert_eq(CampaignFort.change(state, db, A.UPGRADE_RANGE, 1, &"", site), "")
	siege = DefenseBot.CampaignDay._morning(db, state)
	ready = siege.towers[site]
	blocked = siege.towers[blocked_site]
	ready.hp = 0
	blocked.hp = 0
	siege.fortress.segment(blocked.section).hp = 0
	state.fort = CampaignFort.snapshot(siege)
	var full := ready.max_hp(siege.catalog)
	var mend := maxi(1, full * state.economy.tower_repair_percent / 100)
	var jobs := ceili(float(full) / mend)
	var paid := CampaignTowerRepair.price(state, ready)
	paid += (jobs - 1) * CampaignTowerRepair.price(state)
	var gold := state.gold
	var metal := state.metal
	db.rules.act1_bot.reserve_gold = gold - paid + 1
	var before := CampaignCodec.encode(state)
	DefenseBot.CampaignDay._restore_towers(db, state)
	assert_eq(CampaignCodec.encode(state), before, "do not start a repair that cuts the reserve")
	db.rules.act1_bot.reserve_gold -= 1
	DefenseBot.CampaignDay._restore_towers(db, state)
	siege = DefenseBot.CampaignDay._morning(db, state)
	assert_eq(siege.towers.size(), count)
	var restored := siege.towers.get(site) as SiegeTower
	if restored == null:
		fail("the same paid tower should remain")
		return
	assert_eq(restored.hp, full)
	assert_eq(restored.profile.id, ready.profile.id)
	assert_eq(restored.level, 2)
	assert_eq(restored.branch, SiegeTower.Branch.RANGE)
	assert_eq(siege.towers[blocked_site].hp, 0, "cannot restore on a broken section")
	assert_eq(state.gold, gold - paid, "all work was paid, including one surcharge")
	assert_eq(state.metal, metal, "repair does not buy a different tower")
	assert_empty(state.audit())
	before = CampaignCodec.encode(state)
	DefenseBot.CampaignDay._restore_towers(db, state)
	assert_eq(CampaignCodec.encode(state), before, "full and blocked towers are untouched")
