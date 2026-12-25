extends TestCase
## The attackers' field camp (0.16.0): free buildings, tents bought with the assault's gold,
## the drill a tent lends, the palisade, tents' hit points and the spoils of a destroyed tent,
## and what the campaign keeps between days.

var _db: GameDB


func before_each() -> void:
	_db = GameDB.load_default(SimWorld.TICK_RATE)


func test_the_camp_opens_with_the_first_wave_and_pays_from_its_gold() -> void:
	var world := _world(3, 2)
	var budget := world.commander.budget
	world.step()
	var camp := world.camp
	var rules := _db.rules.camp
	assert_true(camp != null and camp.opened)
	assert_eq(camp.buildings.size(), rules.free_buildings, "two free buildings on day 1")
	assert_true(camp.tents.size() >= 1 and camp.tents.size() <= rules.tent_cap[2])
	var before := world.commander.budget + camp.spent  # the budget the camp bought from
	assert_true(before >= budget, "a market adds gold, nothing takes any")
	var share := before * rules.camp_budget_percent[2] / 100
	assert_true(camp.spent <= share, "within its share: %d of %d" % [camp.spent, share])
	assert_eq(camp.tent_ids.size(), camp.tents.size())
	for id in camp.tent_ids:
		var tent := world.siege.get_machine(id)
		assert_eq(tent.profile.mode, &"camp")
		assert_true(tent.max_hp >= rules.tent_hp)
		assert_eq(tent.troop_percent, rules.tent_troop_percent)
		assert_true(tent.pos.x > world.siege.fortress.x + 800.0, "on the enemy side")


func test_a_tent_lends_its_branch_drill_and_sends_a_free_squad() -> void:
	var world := _world(5, 2)
	world.step()
	var camp := world.camp
	var branch := StringName(str(camp.tents[0]["branch"]))
	var level := DataConvert.to_int(camp.tents[0]["level"])
	var kind: StringName = EnemyCamp.TENT_SQUADS[branch][level - 1]
	var came := false
	for squad in world.squads:
		if squad.team == 1 and squad.def.id == kind:
			came = true
			assert_true(squad.drill != null, "its own tent drills it")
			assert_true(squad.drill.damage_percent >= _db.rules.camp.tent_damage_percent)
	assert_true(came, "the tent's free squad (%s) marched" % kind)


func test_a_tent_upgrade_adds_health_and_tier() -> void:
	var rules := _db.rules.camp
	var camp := EnemyCamp.read(
		{"buildings": [], "tents": [{"branch": "swords", "level": 3, "spent": 410}], "stakes": 0}
	)
	var world := _world(9, 1)
	world.camp = camp
	world.step()
	var tent := world.siege.get_machine(camp.tent_ids[0])
	assert_eq(tent.max_hp, rules.tent_hp * (100 + 2 * rules.tent_level_hp_percent) / 100)
	var greatswords := 0
	for squad in world.squads:
		greatswords += int(squad.team == 1 and squad.def.id == &"greatsword")
	assert_true(greatswords >= 1, "a level-3 swords tent sends tier-4 greatswords")


func test_soldiers_do_sixty_percent_and_a_fallen_tent_pays_its_price() -> void:
	var world := _world(11, 1)
	world.step()
	var camp := world.camp
	var tent := world.siege.get_machine(camp.tent_ids[0])
	var before := tent.hp
	var unit := world.spawn_squad(&"swordsman", 0, tent.pos + Vector2(-30, 0), Vector2.RIGHT)
	var blow := SiegeOrders.troop_damage(world.siege, unit.def, unit.def.damage, false)
	tent.damage(maxi(1, blow * tent.troop_percent / 100))
	assert_eq(before - tent.hp, maxi(1, blow * 60 / 100))
	tent.destroy()
	world.step()
	var paid := DataConvert.to_int(camp.tents[0]["spent"])
	assert_eq(camp.spoils(world), paid)
	assert_eq((camp.write(world)["tents"] as Array).size(), camp.tents.size() - 1, "gone tomorrow")


func test_the_palisade_hurts_defenders_by_it() -> void:
	var world := _world(13, 2)
	world.step()
	var camp := world.camp
	assert_true(not camp.stake_points.is_empty(), "the hard camp sets stakes")
	var squad := world.spawn_squad(&"militia", 0, camp.stake_points[0], Vector2.RIGHT)
	var hp := 0
	for unit in squad.members:
		hp += unit.hp
	for i in _db.rules.camp.stake_ticks + 1:
		world.step()
	var after := 0
	for unit in squad.members:
		after += unit.hp
	assert_true(after < hp, "the stakes bit")


func test_the_camp_keeps_its_day_and_gets_no_second_free_buildings() -> void:
	var world := _world(15, 1)
	world.step()
	var kept := world.camp.write(world)
	assert_true(EnemyCamp.valid(kept))
	var again := EnemyCamp.read(kept)
	assert_eq(again.buildings, world.camp.buildings)
	var next := _world(16, 1)
	next.camp = again
	next.commander.camp_day = 1
	next.step()
	assert_eq(next.camp.buildings.size(), world.camp.buildings.size(), "same day: nothing new")


func test_bad_camp_data_is_refused() -> void:
	assert_false(EnemyCamp.valid({"buildings": ["castle"], "tents": []}))
	assert_false(
		EnemyCamp.valid({"buildings": [], "tents": [{"branch": "x", "level": 1, "spent": 1}]})
	)
	assert_false(
		EnemyCamp.valid({"buildings": [], "tents": [{"branch": "swords", "level": 9, "spent": 1}]})
	)
	assert_true(EnemyCamp.valid({"buildings": ["smithy"], "tents": [], "stakes": 2, "day": 1}))


func test_raids_bring_no_camp() -> void:
	var replay := BattleSetup.commander_replay(4, 1, 0, true)
	var world := BattleSetup.from_replay(_db, replay)
	world.step()
	assert_true(world.camp == null)


func _world(seed_value: int, difficulty: int) -> SimWorld:
	return BattleSetup.from_replay(_db, BattleSetup.commander_replay(seed_value, difficulty, 0))


func test_story_challenges_bring_hardened_attackers() -> void:
	var rules := _db.rules.camp
	for level in 3:
		var world := _world(17, 1)
		world.commander.vigor_level = level
		world.step()
		for squad in world.squads:
			if squad.team == 1 and not squad.def.has_tag(&"captain"):
				assert_true(squad.drill != null)
				assert_true(squad.drill.damage_percent >= rules.vigor_damage_percent[level])
				break
	var plain := _world(17, 1)
	plain.step()
	for squad in plain.squads:
		if squad.team == 1 and squad.def.id == &"militia":
			assert_true(squad.drill == null, "no story challenge: no hardening")


func test_the_camp_shows_each_building_and_faction_stakes() -> void:
	var world := _world(23, 2)
	var camp := EnemyCamp.new()
	world.camp = camp
	camp.buildings.append_array(EnemyCamp.BUILDINGS)
	camp.stakes = 3
	CampWorks.pitch(world, camp, _db.rules.camp)
	var buildings: Array[Texture2D] = []
	for i in camp.building_ids.size():
		var machine := world.siege.get_machine(camp.building_ids[i])
		var texture := EnemyCampArt.machine_texture(camp, machine, "barons")
		assert_false(buildings.has(texture), camp.buildings[i])
		buildings.append(texture)
		assert_eq(EnemyCampArt.machine_title(camp, machine), camp.buildings[i].capitalize())
		assert_eq(EnemyCampArt.machine_title(null, machine), machine.profile.title)
		machine.destroy()
		var ruins := EnemyCampArt.machine_texture(camp, machine, "barons")
		assert_true(_painted_height(ruins) < _painted_height(texture), camp.buildings[i])
	assert_eq(buildings.size(), EnemyCamp.BUILDINGS.size())
	var stakes: Array[Texture2D] = []
	for faction: String in ["barons", "empire", "horde", "undead", "beasts"]:
		var texture := EnemyCampArt.stake_texture(faction)
		assert_false(stakes.has(texture), faction)
		stakes.append(texture)
	assert_eq(EnemyCampArt.stake_texture(""), stakes[0])
	assert_eq(camp.stake_points.size(), camp.stakes)


## Of what is painted, in widths of the canvas: a ruin may keep the canvas of the whole building.
func _painted_height(texture: Texture2D) -> float:
	return float(texture.get_image().get_used_rect().size.y) / texture.get_width()


func test_an_upgraded_tent_flies_a_pennant_per_level() -> void:
	var world := _world(23, 2)
	var camp := EnemyCamp.new()
	world.camp = camp
	camp.tents.append({"branch": "infantry", "level": 1})
	camp.tents.append({"branch": "ranged", "level": 3})
	CampWorks.pitch(world, camp, _db.rules.camp)
	var low := world.siege.get_machine(camp.tent_ids[0])
	var high := world.siege.get_machine(camp.tent_ids[1])
	assert_eq(EnemyCampArt.tent_level(camp, low), 1, "a plain tent flies none")
	assert_eq(EnemyCampArt.tent_level(camp, high), 3)
	assert_eq(EnemyCampArt.tent_level(null, high), 1)
	for faction: String in ["barons", "empire", "horde", "undead", "beasts"]:
		assert_true(EnemyCampArt.PENNANTS.has(faction), faction)


func test_the_camp_stands_asleep_through_a_night_raid_and_keeps_what_burns() -> void:
	var state := CampaignState.start(_db, 627, 1, AssaultDirector.Oath.NIGHT_RAIDS)
	state.enemy_camp = {
		"buildings": ["smithy"],
		"tents":
		[
			{"branch": "swords", "level": 1, "spent": 200},
			{"branch": "shooters", "level": 2, "spent": 300},
		],
		"stakes": 2,
		"day": 1,
	}
	state.phase = CampaignState.Phase.NIGHT
	assert_true(CampaignBattle.begin(state, true))
	var world := BattleSetup.from_replay(_db, CampaignBattle.scenario(state, _db))
	assert_true(world.commander.raid)
	var camp := world.camp
	assert_true(camp != null, "the camp does not strike its tents for the night")
	if camp == null:
		return
	assert_true(camp.asleep and camp.pitched())
	assert_eq(camp.tent_ids.size(), 2)
	assert_eq(camp.building_ids.size(), 1)
	assert_eq(camp.stake_points.size(), 2)
	for id in camp.tent_ids + camp.building_ids:
		assert_true(world.siege.get_machine(id).active())
	for tick in 40:
		world.step()
	assert_false(camp.opened, "asleep: it buys nothing and sends no free squads")
	assert_eq(camp.spent, 0)
	assert_eq(camp.buildings, ["smithy"] as Array[String], "no free buildings at night")
	world.siege.get_machine(camp.tent_ids[0]).destroy()
	world.step()
	world.siege.winner = 0
	var before := state.gold
	assert_true(CampaignBattle.settle(state, world))
	var tents: Array = state.enemy_camp["tents"]
	assert_eq(tents.size(), 1, "the tent burnt at night is gone in the morning")
	assert_eq(str((tents[0] as Dictionary)["branch"]), "shooters")
	assert_eq(state.enemy_camp["buildings"], ["smithy"])
	var spoils := 200 * _db.rules.camp.tent_spoils_percent / 100
	assert_true(state.gold >= before + spoils, "its spoils are paid")
	assert_empty(state.audit())
