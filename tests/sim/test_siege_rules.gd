extends TestCase
## The rules asked for after 0.14.1: mages without mana (surges, small splash), sturdier
## towers mended by a share, attackers hacking at walls, a castle with health and a hold timer
## and its upgrades, and more gold on both sides.

var db: GameDB


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)


func _siege_world(seed_value: int = 31) -> SimWorld:
	var world := SimWorld.new(db, seed_value, BattleSetup.FIELD)
	world.siege = SiegeBattle.new(db.siege, BattleSetup.FIELD)
	return world


func test_mages_cast_without_mana_and_surge_now_and_then() -> void:
	var world := _siege_world()
	world.supplies = BattleSupplies.new({}, db.rules.economy)  # no mana at all
	var mages := world.spawn_squad(&"frost_mage", 0, Vector2(700, 300), Vector2.RIGHT)
	var target := world.spawn_squad(&"militia", 1, Vector2(1000, 300), Vector2.LEFT).members[0]
	assert_true(BattleSupplies.pay_shot(world, mages.members[0]), "a mage needs no mana")
	var magic := db.rules.magic
	Arcana.surge(world, mages)
	var first := mages.surge_at - world.tick
	assert_true(first >= magic.surge_min_ticks and first <= magic.surge_max_ticks, str(first))
	assert_eq(Arcana.shots(world, mages.members[0]), 1)
	world.tick = mages.surge_at
	Arcana.surge(world, mages)
	assert_eq(Arcana.shots(world, mages.members[0]), magic.surge_shots, "a surge")
	var before := world.projectiles.active.size()
	Combat.fire(world, mages.members[0], target)
	assert_eq(world.projectiles.active.size() - before, magic.surge_shots, "x3 bolts")
	world.tick += magic.surge_window_ticks
	assert_eq(Arcana.shots(world, mages.members[0]), 1, "and it passes")


func test_frost_and_curse_bolts_splash_a_little() -> void:
	var world := _siege_world()
	var frost := world.spawn_squad(&"frost_mage", 0, Vector2(700, 300), Vector2.RIGHT)
	var crowd := world.spawn_squad(&"militia", 1, Vector2(1000, 300), Vector2.LEFT)
	var victim := crowd.members[0]
	var shot := SimProjectile.new()
	shot.setup(1, frost.members[0], victim.pos, 0, 1)
	Arcana.impact(world, shot, victim)
	var hurt := 0
	for unit in crowd.members:
		if unit != victim and unit.hp < unit.def.max_hp:
			hurt += 1
	assert_true(hurt > 0, "neighbours of the victim are hurt")


func test_towers_are_twice_as_sturdy_and_a_paid_repair_mends_a_share() -> void:
	assert_eq(db.siege.towers[&"arrow"].hp, 374)  # 340 + 10 % (0.18.0)
	var state := CampaignState.start(db, 9, 0, 0)
	CampaignSupplyFixture.stock(db, state)
	var section := 2
	assert_eq(
		CampaignFort.change(state, db, SiegeCommand.Action.BUILD_TOWER, section, &"arrow"), ""
	)
	var siege := SiegeBattle.new(db.siege, CampaignFort.field_for(db, state.fort))
	CampaignFort.restore(siege, state.fort)
	var tower: SiegeTower = siege.towers.values()[0]
	var full := tower.max_hp(siege.catalog)
	tower.hp = full / 2
	siege.repair_tower(
		siege.fortress.segments[tower.section], 0, 0, db.rules.economy.tower_repair_percent
	)
	assert_eq(tower.hp, full / 2 + full * 30 / 100)


func test_attackers_with_nobody_to_fight_hack_at_the_wall_at_the_reduced_penalty() -> void:
	var world := _siege_world()
	var wall := world.siege.fortress
	var section := wall.segments[1]
	var squad := world.spawn_squad(&"swordsman", 1, wall.face(section, 1, 12), Vector2.LEFT)
	var unit := squad.members[0]
	unit.pos = wall.face(section, 1, unit.def.radius + 2.0)
	var hp := section.hp
	assert_true(WallAssault.strike(world, unit, squad, unit.pos))
	var blow := maxi(1, roundi(unit.def.damage * 0.32))
	assert_eq(hp - section.hp, blow)
	assert_true(WallAssault.strike(world, unit, squad, unit.pos), "readying the next blow")
	assert_eq(hp - section.hp, blow, "one blow per swing")
	var far := world.spawn_squad(&"swordsman", 1, wall.face(section, 1, 400), Vector2.LEFT)
	assert_false(WallAssault.strike(world, far.members[0], far, far.members[0].pos), "out of reach")
	var mine := world.spawn_squad(&"swordsman", 0, wall.face(section, 1, 12), Vector2.RIGHT)
	assert_false(
		WallAssault.strike(world, mine.members[0], mine, mine.members[0].pos),
		"only attackers do it"
	)


## Playtest 24.12.2026: the first men at an open gate hacked at the stone beside it for ever and
## plugged it for the whole wave.
func test_nobody_hacks_at_the_wall_when_his_place_is_behind_an_open_one() -> void:
	var world := _siege_world()
	var wall := world.siege.fortress
	var gate := wall.segments[wall.gate_index]
	var beside := wall.segments[wall.gate_index - 1]
	var squad := world.spawn_squad(&"swordsman", 1, wall.face(beside, 1, 12), Vector2.LEFT)
	var unit := squad.members[0]
	unit.pos = wall.face(beside, 1, unit.def.radius + 2.0)
	var inside := Vector2(wall.x - 150.0, gate.center())
	assert_true(WallAssault.strike(world, unit, squad, inside), "a shut castle is hacked at")
	unit.state = SimUnit.State.IDLE
	gate.damage(gate.hp)
	assert_false(WallAssault.strike(world, unit, squad, inside), "he goes in with the others")
	assert_true(WallAssault.strike(world, unit, squad, unit.pos), "his place is out here")


## Playtest 24.12.2026: a ladder floated on alone while its bearers fought far behind it.
func test_a_ladder_waits_for_its_bearers() -> void:
	var world := _siege_world()
	var crew := world.spawn_squad(LadderCrew.UNIT, 1, Vector2(1800, 320), Vector2.LEFT)
	assert_true(LadderCrew.lifted(crew))
	for bearer in crew.members:
		bearer.pos = crew.anchor + Vector2(200, 0)
	assert_false(LadderCrew.lifted(crew))


func test_the_castle_falls_to_a_hold_of_45_seconds_or_to_blows() -> void:
	var world := _siege_world()
	var siege := world.siege
	var keep := siege.keep
	assert_eq(keep.max_hp, 1700)
	world.spawn_squad(&"militia", 1, keep.point + Vector2(keep.radius + 20.0, 0), Vector2.LEFT)
	var guard := world.spawn_squad(&"swordsman", 0, keep.point + Vector2(-40, 60), Vector2.RIGHT)
	for i in 10:
		assert_false(keep.update(world))
	assert_eq(keep.held_ticks, 0, "a defender beside the castle stops the hold")
	world.squads.erase(guard)
	for unit in guard.members:
		world.units.erase(unit)
	for i in keep.hold_ticks - 1:
		assert_false(keep.update(world))
	assert_true(keep.update(world), "held for 45 s")
	var other := _siege_world(32).siege.keep
	assert_false(other.damage(world, other.max_hp - 1))
	assert_true(other.damage(world, 1), "destroyed")


func test_castle_upgrades_add_health_archers_and_swordsmen() -> void:
	var world := _siege_world()
	var squads := world.squads.size()
	world.siege.keep.raise(world, 1)
	assert_eq(world.siege.keep.max_hp, 1700 + 350)
	assert_eq(world.squads.size() - squads, 2, "two archer posts")
	for squad in world.squads:
		assert_eq(squad.def.id, &"archer")
		assert_eq(squad.members.size(), 2)
	var next := _siege_world()
	next.siege.keep.raise(next, 2)
	assert_eq(next.siege.keep.max_hp, 1700 + 350 + 600)
	assert_eq(next.squads.back().def.id, &"swordsman", "and swordsmen at the gate")
	var state := CampaignState.start(db, 9, 0, 0)
	assert_eq(state.building_price("castle"), 300)
	assert_eq(state.build(db, "castle"), "")
	assert_eq(state.building_price("castle"), 370)
	assert_eq(state.build(db, "castle"), "")
	assert_false(state.can_build("castle"), "two upgrades")
	var battle := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	assert_eq(battle.siege.keep.level, 2, "the campaign battle stands on the upgraded castle")
	assert_empty(state.audit())


func test_both_sides_get_more_gold() -> void:
	var opening := CampaignState.start(db, 9, 0, 0)
	assert_eq(opening.gold, 7290, "two and a half times the opening purse of 0.30.0 (2915)")
	assert_empty(opening.audit())
	var director := AssaultDirector.new(db.rules.director, 1, 0, false)
	var expected := db.rules.director.budget[1] + db.rules.director.assault_bonus_gold + 3200
	assert_eq(director.budget, expected)
	var raid := AssaultDirector.new(db.rules.director, 1, 0, true)
	assert_eq(raid.budget, db.rules.director.raid_budget + 3200)


func test_campaign_salvage_is_capped_but_each_small_win_still_pays() -> void:
	var state := CampaignState.start(db, 219, 0, 0)
	var supplies := BattleSupplies.new({}, db.rules.economy)
	for i in 5:
		supplies.record_kill(db.get_unit(&"militia"))
	assert_eq(supplies.salvage(state, false, db.story), 23)
	for i in 500:
		supplies.record_kill(db.get_unit(&"halberdier"))
	assert_eq(supplies.salvage(state, false, db.story), state.economy.assault_salvage_cap)
	assert_eq(supplies.salvage(state, true, db.story), state.economy.raid_salvage_cap)


func test_units_outside_a_closed_rear_wall_do_not_hold_or_contest_the_keep() -> void:
	var world := SimWorld.new(db, 17, db.siege.march_field())
	world.siege = SiegeBattle.new(db.siege, world.bounds)
	var keep := world.siege.keep
	var ring := world.siege.fortress.ring
	var outside := Vector2(ring.rear_x - 68.0, keep.point.y)
	assert_true(keep.around(outside), "the legacy line includes the exterior")
	world.spawn_squad(&"swordsman", 1, outside, Vector2.RIGHT)
	for i in keep.hold_ticks:
		assert_false(keep.update(world), "closed masonry blocks a capture from outside")
	assert_eq(keep.held_ticks, 0)
	world.spawn_squad(&"swordsman", 0, outside + Vector2(0.0, 120.0), Vector2.RIGHT)
	world.spawn_squad(&"swordsman", 1, keep.point + Vector2(110.0, 0.0), Vector2.LEFT)
	for i in keep.hold_ticks - 1:
		assert_false(keep.update(world))
	assert_true(keep.update(world), "an attacker inside takes the keep if the defender is outside")
