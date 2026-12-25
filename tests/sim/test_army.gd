extends TestCase

var db: GameDB


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)


func test_five_human_branches_have_five_tiers() -> void:
	for branch: StringName in [&"swords", &"polearms", &"shooters", &"cavalry", &"special"]:
		for tier in range(1, 6):
			var found := false
			for def: UnitDef in db.units.values():
				found = (
					found
					or (def.branch == branch and def.tier == tier and not def.has_tag(&"hero"))
				)
			assert_true(found, "%s tier %d" % [branch, tier])


func test_four_spells_and_hunters() -> void:
	var world := SimWorld.new(db, 27, BattleSetup.FIELD)
	var target := _squad(world, &"swordsman", 1, 1200).members[0]
	var second := _squad(world, &"militia", 1, 1217).members[0]
	var fire := _squad(world, &"fire_mage", 0, 1010).members[0]
	var ice := _squad(world, &"frost_mage", 0, 1010).members[0]
	var curse := _squad(world, &"curse_mage", 0, 1010).members[0]
	var healer := _squad(world, &"life_mage", 0, 1060)
	world.supplies = BattleSupplies.new({}, db.rules.economy)  # mages need no mana
	Arcana.impact(world, _shot(fire, target), target)
	assert_true(second.hp < second.def.max_hp)
	Arcana.impact(world, _shot(ice, target), target)
	assert_true(target.slow_factor < 1.0)
	Arcana.impact(world, _shot(curse, target), target)
	assert_true(target.cursed_until > world.tick)
	fire.hp -= 32
	fire.cursed_until = 20
	Arcana.heal(world, healer)
	assert_eq(fire.cursed_until, 0)
	assert_true(fire.hp > fire.def.max_hp - 32)
	_squad(world, &"witch_hunter", 1, 1210)
	assert_eq(Arcana.damage(world, _shot(fire, target), target, 40), 18)


func test_grenades_and_ward_runes() -> void:
	var world := SimWorld.new(db, 42, BattleSetup.FIELD)
	SiegeSetup.install(world, false)
	world.siege.build_trap(2, &"ward_rune")
	var rune: SiegeTrap = world.siege.traps[2]
	var defender := world.spawn_squad(&"militia", 0, rune.position, Vector2.RIGHT).members[0]
	var caster := _squad(world, &"curse_mage", 1, 1150).members[0]
	Arcana.impact(world, _shot(caster, defender), defender)
	assert_eq(defender.cursed_until, 0)
	var grenadier := _squad(world, &"grenadier", 1, 1150).members[0]
	Arcana.impact(world, _shot(grenadier, defender), null)
	assert_true(defender.hp < defender.def.max_hp)
	assert_eq(world.events.back().type, SimEvent.Type.IMPACT)
	# 0.20.0, a playtest: the rune's circle grew by 30% (160 -> 208 px).
	assert_eq(rune.profile.reach, 208.0)
	defender.pos = rune.position + Vector2(0.0, 200.0)
	assert_true(Arcana.warded(world, defender), "warded 200 px off")
	defender.pos = rune.position + Vector2(0.0, 215.0)
	assert_false(Arcana.warded(world, defender), "not 215 px off")


func test_three_hero_powers_and_progress_round_trip() -> void:
	var state := CampaignState.start(db, 41, 1, 0)
	state.heraldry = 3
	var row: Dictionary
	for entry in state.roster:
		if entry["kind"] == "captain":
			row = entry
	assert_eq(HeroProgress.equip(state, DataConvert.to_int(row["id"]), 3, db), "")
	HeroProgress.experience(row, 65)
	var loaded := CampaignCodec.decode(CampaignCodec.encode(state), db)
	assert_eq(loaded.heraldry, 3)
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(loaded))
	var captain: SimSquad
	for squad in world.squads:
		if squad.def.id == &"captain":
			captain = squad
	assert_eq(captain.hero_level, 3)
	assert_eq(captain.hero_gear, 3)
	captain.shock = 40
	var command := HeroCommand.create(1, captain.id)
	var restored := SimCommand.from_dict(command.to_dict()) as HeroCommand
	restored.apply(world)
	assert_eq(captain.shock, 0)
	assert_true(captain.rally_until > world.tick)
	var marshal := _squad(world, &"marshal", 0, 866)
	HeroCommand.create(1, marshal.id).apply(world)
	assert_true(marshal.guard_until > world.tick)
	var warden := _squad(world, &"warden", 0, 878)
	var target := _squad(world, &"wight", 1, 890).members[0]
	HeroCommand.create(1, warden.id).apply(world)
	assert_true(target.hp < target.def.max_hp)


static func _squad(world: SimWorld, kind: StringName, team: int, x: float) -> SimSquad:
	return world.spawn_squad(
		kind, team, Vector2(x, 320), Vector2.RIGHT if team == 0 else Vector2.LEFT
	)


static func _shot(from: SimUnit, to: SimUnit) -> SimProjectile:
	var shot := SimProjectile.new()
	shot.setup(1, from, to.pos, 0, 1)
	return shot
