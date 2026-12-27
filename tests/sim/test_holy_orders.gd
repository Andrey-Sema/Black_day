extends TestCase
## The holy orders (0.26.0, HolyOrders): Sword of Faith, Bolts of Badh-Rodakh and the
## Patriarch. Hidden while rules.json orders.open is 0; few on the field; steadfast; a
## blessing on the soldiers around them; the Patriarch heals and casts every second.

const ORDERS: Array[StringName] = [&"faith_sword", &"badh_rodakh", &"patriarch"]

var db: GameDB


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)


func test_orders_are_tier_five_and_priced_as_sworn() -> void:
	var state := _keep()
	var world := SimWorld.new(db, 1, BattleSetup.FIELD)
	for kind in ORDERS:
		var def := db.get_unit(kind)
		assert_eq(def.tier, 5, str(kind))
		assert_true(def.is_hireable(), "open for the test: %s" % kind)
		assert_true(HolyOrders.steadfast(_spawn(world, kind, 0, 300)), str(kind))
	assert_eq(state.hire_price(db.get_unit(&"faith_sword")), 330)
	assert_eq(state.hire_price(db.get_unit(&"badh_rodakh")), 330)
	assert_eq(state.hire_price(db.get_unit(&"patriarch")), 600, "no mages' guild fee")
	assert_eq(db.get_unit(&"faith_sword").squad_size, 6)
	assert_eq(db.get_unit(&"badh_rodakh").squad_size, 6)
	assert_eq(db.get_unit(&"patriarch").squad_size, 1)


func test_forty_percent_above_their_peers() -> void:
	var sword := db.get_unit(&"faith_sword")
	var peer := db.get_unit(&"swordmaster")
	assert_near(float(sword.max_hp), peer.max_hp * 1.4, 1.0)
	assert_near(float(sword.damage), peer.damage * 1.4, 1.0)
	var bolt := db.get_unit(&"badh_rodakh")
	var crossbow := db.get_unit(&"crossbowman")
	assert_near(float(bolt.max_hp), crossbow.max_hp * 1.4, 1.0)
	assert_near(float(bolt.damage), crossbow.damage * 1.4, 1.0)


func test_patriarch_price_and_side_bonuses_apply_once() -> void:
	var state := _keep()
	var base := db.get_unit(&"patriarch")
	assert_eq(base.cost_gold, 600)
	assert_eq(base.max_hp, 1560)
	assert_eq(base.damage, 70)
	assert_eq(base.melee_damage, 14)
	state.gold = 599
	assert_eq(state.hire(db, base.id), "This squad costs 600 gold.")
	assert_eq(state.gold, 599)
	assert_true(state.roster.is_empty())
	state.gold = 600
	assert_eq(state.hire(db, base.id), "")
	assert_eq(state.gold, 0)
	state.doctrine["ledger"] = 5
	assert_eq(state.hire_price(base), 528, "the usual 12% discount still applies")
	var replay := CampaignBattle.scenario(state, db)
	var world := BattleSetup.from_replay(db, replay)
	var fighter := world.get_unit(_member(world, 0))
	assert_true(fighter != null)
	if fighter != null:
		assert_eq(fighter.def.max_hp, 1794)
		assert_eq(fighter.def.damage, 76)
		assert_eq(fighter.def.melee_damage, 16)


func test_patriarch_volleys_only_scale_their_own_hits_and_splash() -> void:
	_check_fire(db, &"patriarch", 70, 12, 6)
	_check_fire(db, &"fire_mage", 52, 15, 7)


func _check_fire(catalog: GameDB, kind: StringName, hit: int, area: int, warded: int) -> void:
	var world := SimWorld.new(catalog, 51, BattleSetup.FIELD)
	var caster := _spawn(world, kind, 0, 300).members[0]
	var target := world.spawn_squad(&"militia", 1, Vector2(500, 320), Vector2.LEFT, 1).members[0]
	var other := world.spawn_squad(&"militia", 1, Vector2(530, 320), Vector2.LEFT, 1).members[0]
	assert_true(Combat.fire(world, caster, target))
	assert_eq(world.projectiles.active.size(), 2 if kind == &"patriarch" else 1)
	var shot := world.projectiles.active[0]
	shot.target = target.pos  # pin the impact, not the roll for spread
	var query: Array[SimUnit] = []
	Combat._impact(world, shot, query)
	assert_eq(target.max_hp - target.hp, hit, "direct victim is not splashed")
	assert_eq(other.max_hp - other.hp, area)
	_spawn(world, &"witch_hunter", 1, 560)
	var before := other.hp
	Arcana.impact(world, shot, target)
	assert_eq(before - other.hp, warded)


func test_recorded_patriarch_is_private_to_the_old_battle() -> void:
	var replay := BattleSetup.sandbox_replay(793, false)
	replay.setup["left"] = {"patriarch": 1}
	replay.setup["right"] = {"militia": 3}
	var old := Replay.from_json(replay.to_json())
	old.setup.erase(BattleSetup.PATRIARCH_BALANCE)
	var original := BattleSetup.from_replay(db, old)
	var current := BattleSetup.from_replay(db, replay)
	var veteran := original.get_unit(_member(original, 0))
	assert_eq(veteran.max_hp, 1725)
	assert_eq(veteran.def.damage, 68)
	assert_eq(veteran.def.melee_damage, 15)
	assert_eq(original.db.get_unit(&"patriarch").cost_gold, 500)
	assert_eq(current.db.get_unit(&"patriarch").cost_gold, 600)
	assert_eq(current.get_unit(_member(current, 0)).max_hp, 1794)
	_check_fire(original.db, &"patriarch", 63, 15, 7)
	_check_fire(db, &"patriarch", 70, 12, 6)


func test_truce_panel_and_command_use_the_same_recorded_price() -> void:
	var panel := EndlessPanel.new()
	panel.bind(db)
	for legacy: bool in [false, true, false]:
		var replay := BattleSetup.endless_replay(17, 1, 0)
		if legacy:
			replay.setup.erase(BattleSetup.PATRIARCH_BALANCE)
		var world := BattleSetup.from_replay(db, replay)
		var camp := world.commander.camp
		camp.stage = EndlessCamp.Stage.TRUCE
		camp.gold = 500
		panel.refresh(world, 0)
		var button := panel._hire_buttons[&"patriarch"]
		var hire := EndlessCommand.create(1, EndlessCommand.Action.HIRE, &"patriarch")
		assert_true(button.text.contains("500" if legacy else "600"))
		assert_eq(button.disabled, not legacy)
		assert_eq(hire.validate(world).is_empty(), legacy)
	panel.free()


func test_closed_orders_are_hidden_everywhere() -> void:
	db.rules.orders.open = 0
	db.hide_orders()
	var listed: Array[StringName] = []
	for kind: StringName in UiTiles.TROOP_CLASSES + [FieldGuide.ENEMIES]:
		for def in FieldGuide.troops(db, kind):
			listed.append(def.id)
	for kind in ORDERS:
		var def := db.get_unit(kind)
		assert_true(def.hidden, str(kind))
		assert_false(def.is_hireable(), str(kind))
		assert_false(kind in listed, "not even among the enemies: %s" % kind)
		assert_false(kind in UnitCounters.threats(db, db.get_unit(&"militia")), str(kind))
	assert_eq(_keep().hire(db, &"faith_sword"), "This squad is unavailable.")


func test_two_of_each_and_five_in_all() -> void:
	var rules := db.rules.orders
	var fielded: Dictionary[StringName, int] = {&"faith_sword": 1}
	assert_eq(HolyOrders.cap_refusal(rules, &"faith_sword", fielded), "")
	fielded[&"faith_sword"] = 2
	assert_false(HolyOrders.cap_refusal(rules, &"faith_sword", fielded).is_empty())
	assert_eq(HolyOrders.cap_refusal(rules, &"patriarch", fielded), "")
	fielded[&"patriarch"] = 1
	assert_false(HolyOrders.cap_refusal(rules, &"patriarch", fielded).is_empty(), "one only")
	fielded[&"badh_rodakh"] = 2
	assert_eq(HolyOrders.cap_refusal(rules, &"swordsman", fielded), "", "others are free")
	rules.field_total = 4
	fielded[&"badh_rodakh"] = 1
	assert_false(HolyOrders.cap_refusal(rules, &"badh_rodakh", fielded).is_empty(), "the total")


func test_the_keep_hires_at_most_two_swords() -> void:
	var state := _keep()
	assert_eq(state.hire(db, &"faith_sword"), "")
	assert_eq(state.hire(db, &"faith_sword"), "")
	assert_eq(state.hire(db, &"faith_sword"), "This order already has all its squads on the field.")
	assert_eq(state.hire(db, &"patriarch"), "")
	assert_false(state.hire(db, &"patriarch").is_empty(), "one Patriarch")
	assert_eq(state.hire(db, &"badh_rodakh"), "")


func test_the_field_counts_living_squads() -> void:
	var world := SimWorld.new(db, 3, BattleSetup.FIELD)
	_spawn(world, &"badh_rodakh", 0, 300)
	var second := _spawn(world, &"badh_rodakh", 0, 340)
	_spawn(world, &"badh_rodakh", 1, 900)
	assert_false(HolyOrders.field_refusal(world, 0, &"badh_rodakh").is_empty())
	assert_eq(HolyOrders.field_refusal(world, 1, &"badh_rodakh"), "", "per side")
	second.members.clear()
	assert_eq(HolyOrders.field_refusal(world, 0, &"badh_rodakh"), "", "the fallen free a place")


func test_blessing_reaches_its_range_and_stacks() -> void:
	var world := SimWorld.new(db, 5, BattleSetup.FIELD)
	var line := _spawn(world, &"swordsman", 0, 300)
	var sword := _spawn(world, &"faith_sword", 0, 370)
	assert_eq(HolyOrders.aura_percent(world, line), 20, "70 px from the Sword of Faith")
	sword.anchor.x = 380.0
	assert_eq(HolyOrders.aura_percent(world, line), 0, "80 px is out of reach")
	sword.anchor.x = 360.0
	_spawn(world, &"patriarch", 0, 690)
	assert_eq(HolyOrders.aura_percent(world, line), 25, "the Patriarch adds 5 within 400 px")
	_spawn(world, &"faith_sword", 1, 330)
	assert_eq(HolyOrders.aura_percent(world, line), 25, "the enemy's orders bless their own")


func test_steadfast_never_break_and_fear_no_undead() -> void:
	var world := SimWorld.new(db, 7, BattleSetup.FIELD)
	world.morale = BattleMorale.new()
	var sword := _spawn(world, &"faith_sword", 0, 300)
	var line := _spawn(world, &"swordsman", 0, 300)
	db.rules.morale.rout_resolve = 100000  # any resolve breaks a common squad now
	for squad: SimSquad in [sword, line]:
		world.morale.assess(world, squad)
	assert_false(sword.routed, "the order holds")
	assert_true(line.routed, "the same blow breaks a common squad")
	assert_false(HolyOrders.fears_undead(sword))
	assert_true(HolyOrders.fears_undead(line))


func test_patriarch_heals_two_then_casts_and_volleys_twice() -> void:
	var world := SimWorld.new(db, 11, BattleSetup.FIELD)
	var patriarch := _spawn(world, &"patriarch", 0, 300)
	var priest := patriarch.members[0]
	assert_eq(Arcana.shots(world, priest), 2)
	var line := _spawn(world, &"swordsman", 0, 330)
	line.members[0].hp -= 49
	line.members[1].hp -= 20
	priest.cooldown_ticks = 0
	HolyOrders.patriarch_heal(world, patriarch)
	assert_eq(line.members[0].max_hp - line.members[0].hp, 10, "two soldiers tended")
	assert_eq(line.members[1].hp, line.members[1].max_hp)
	assert_eq(priest.cooldown_ticks, patriarch.def.attack_interval_ticks + 1, "cast waits")
	assert_eq(patriarch.support_ready, world.tick + db.rules.orders.patriarch_heal_interval_ticks)
	world.tick = patriarch.support_ready
	priest.cooldown_ticks = 0
	line.members[0].hp = line.members[0].max_hp
	HolyOrders.patriarch_heal(world, patriarch)
	assert_eq(priest.cooldown_ticks, 0, "nobody to heal: both actions cast")


func test_patriarch_casts_twice_a_second_with_nobody_to_heal() -> void:
	var world := SimWorld.new(db, 13, BattleSetup.FIELD)
	_spawn(world, &"patriarch", 0, 300)
	var foe := _spawn(world, &"troll", 1, 560)
	foe.stance = SimSquad.Stance.HOLD_GROUND
	foe.morale_immune = true
	for unit in foe.members:
		unit.max_hp = 100000
		unit.hp = unit.max_hp
	var fired := 0
	for i in SimWorld.TICK_RATE * 3:
		world.step()
		for event in world.events:
			if event.type == SimEvent.Type.FIRE and event.source_id == _member(world, 0):
				fired += 1
	assert_true(fired >= 10, "about four fireballs a second, got %d" % fired)


func test_patriarch_heals_and_casts_each_second_beside_the_wounded() -> void:
	var world := SimWorld.new(db, 17, BattleSetup.FIELD)
	_spawn(world, &"patriarch", 0, 300)
	var line := _spawn(world, &"swordsman", 0, 320)
	line.morale_immune = true
	var foe := _spawn(world, &"troll", 1, 560)
	foe.stance = SimSquad.Stance.HOLD_GROUND
	foe.morale_immune = true
	for unit in foe.members:
		unit.max_hp = 100000
		unit.hp = unit.max_hp
	var fired := 0
	var heals := 0
	for i in SimWorld.TICK_RATE * 3:
		line.members[0].max_hp = 100000  # always wounded, never withdrawing
		line.members[0].withdrawing = false
		var before := line.members[0].hp
		world.step()
		heals += int(line.members[0].hp > before)
		for event in world.events:
			if event.type == SimEvent.Type.FIRE and event.source_id == _member(world, 0):
				fired += 1
	assert_true(heals >= 2 and heals <= 4, "about one healing a second, got %d" % heals)
	assert_true(fired >= 4 and fired <= 8, "one volley of two a second, got %d" % fired)


func _keep() -> CampaignState:
	var state := CampaignState.start(db, 9, AssaultDirector.Difficulty.VETERAN, 0)
	state.buildings["castle"] = 2
	state.gold = 5000
	state.roster.clear()
	return state


func _member(world: SimWorld, team: int) -> int:
	for squad in world.squads:
		if squad.team == team and squad.def.id == &"patriarch":
			return squad.members[0].id
	return -1


static func _spawn(world: SimWorld, kind: StringName, team: int, x: float) -> SimSquad:
	return world.spawn_squad(
		kind, team, Vector2(x, 320), Vector2.RIGHT if team == 0 else Vector2.LEFT
	)
