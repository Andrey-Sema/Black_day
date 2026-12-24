extends TestCase
## Tower roles (0.15.0): towers meet armour ("pierce"), have bonuses and maluses by target tag
## ("bonus"), choose the targets they wound best, lead rolling engines, and the arquebus
## bastion shakes the squads it hits ("shock").

var _db: GameDB


func before_each() -> void:
	_db = GameDB.load_default(SimWorld.TICK_RATE)


func test_every_tower_has_a_pierce_share_and_sane_bonuses() -> void:
	for id: StringName in _db.siege.towers:
		var profile := _db.siege.towers[id]
		assert_true(profile.pierce >= 0.0 and profile.pierce <= 1.0, String(id))
		for tag: StringName in profile.bonus_vs:
			assert_true(profile.bonus_vs[tag] > 0.0, "%s.%s" % [id, tag])


func test_siege_damage_meets_armour_bonuses_and_maluses() -> void:
	var militia := _db.get_unit(&"militia")  # armour 0
	var greatsword := _db.get_unit(&"greatsword")  # armour 5, armored
	var none: Dictionary[StringName, float] = {}
	assert_eq(CombatRules.siege_damage(20, 1.0, none, greatsword), 20, "pierces everything")
	assert_eq(CombatRules.siege_damage(20, 0.0, none, greatsword), 15, "armour 5 counts")
	assert_eq(CombatRules.siege_damage(20, 0.0, none, militia), 20)
	var anti_armour: Dictionary[StringName, float] = {&"armored": 1.5}
	assert_eq(CombatRules.siege_damage(20, 1.0, anti_armour, greatsword), 30)
	assert_eq(CombatRules.siege_damage(20, 1.0, anti_armour, militia), 20)
	var fragments: Dictionary[StringName, float] = {&"armored": 0.6}
	assert_eq(CombatRules.siege_damage(20, 1.0, fragments, greatsword), 12, "a malus")
	var mixed: Dictionary[StringName, float] = {&"armored": 0.6, &"infantry": 1.2}
	assert_eq(CombatRules.siege_damage(20, 1.0, mixed, greatsword), 24, "a bonus beats a malus")


func test_specialists_beat_the_bow_tower_at_their_job() -> void:
	var towers := _db.siege.towers
	var heavy := _db.get_unit(&"greatsword")
	var risen := _db.get_unit(&"bone_guard")
	var rider := _db.get_unit(&"scout_rider")
	var bow := towers[&"arrow"]
	assert_true(_per_second(towers[&"crossbow"], heavy) > 2.0 * _per_second(bow, heavy))
	assert_true(_per_second(towers[&"arcane"], risen) > 1.5 * _per_second(bow, risen))
	assert_true(towers[&"frost"].bonus_vs.has(&"fast") and towers[&"frost"].bonus_vs[&"fast"] > 1.0)
	assert_true(_per_second(towers[&"arquebus"], rider) > _per_second(bow, rider))


func test_towers_choose_the_men_they_wound_best() -> void:
	var world := _siege_world(4)
	var siege := world.siege
	var wall := siege.fortress
	var section := wall.segments[wall.gate_index + 1]
	var point := Vector2(wall.x, section.center())
	var plate := world.spawn_squad(
		&"greatsword", 1, Vector2(wall.x + 200, section.center() - 40), Vector2.LEFT, 1
	)
	var crowd := world.spawn_squad(
		&"militia", 1, Vector2(wall.x + 200, section.center() + 40), Vector2.LEFT, 1
	)
	var query: Array[SimUnit] = []
	var crossbow := TowerTargeting.pick(
		world, siege, point, 450.0, &"pierce", 0.0, query, &"crossbow"
	)
	assert_eq(crossbow.unit, plate.members[0], "the crossbow takes the armoured man")
	var bow := TowerTargeting.pick(world, siege, point, 365.0, &"rapid", 0.0, query, &"arrow")
	assert_eq(bow.unit, crowd.members[0], "the bow tower takes the unarmoured one")


func test_cannon_balls_lead_a_rolling_engine_and_hit_it() -> void:
	var world := _siege_world(5)
	var siege := world.siege
	var wall := siege.fortress
	var section := wall.segments[wall.gate_index + 1]
	siege.build_tower(section.index, &"cannon")
	var ram := siege.add_machine(&"ram", section.index, Vector2(wall.x + 480, section.center()))
	var hp := ram.hp
	var landed := false
	for i in SimWorld.TICK_RATE * 6:
		world.step()
		if ram.hp < hp:
			landed = true
			break
	assert_true(landed, "the first balls hit the moving ram")
	var bonus: float = _db.siege.towers[&"cannon"].bonus_vs[&"engine"]
	var factor := 1.0 + (bonus - 1.0) * _db.siege.number("ram_bonus_percent") / 100.0  # 0.36.0
	var crowd := roundi(_db.siege.number("tower_crowd_percent"))  # 0.17.0
	var ball := _db.siege.towers[&"cannon"].damage * (100 + crowd) / 100
	var expected := roundi(ball * factor)
	assert_eq(hp - ram.hp, expected, "with the cannon's engine bonus")


func test_an_engine_is_led_along_its_path_until_it_stops() -> void:
	var world := _siege_world(6)
	var siege := world.siege
	var wall := siege.fortress
	var section := wall.segments[wall.gate_index]
	var ram := siege.add_machine(&"ram", section.index, Vector2(wall.x + 400, section.center()))
	var ahead := SiegeWarfare.engine_lead(world, siege, ram, SimWorld.TICK_RATE)
	var pace := SideStats.engine_pace(world)  # the enemy's engines roll slower (0.20.0)
	assert_near(ram.pos.x - ahead.x, ram.profile.speed * pace, 0.01, "one second of rolling")
	ram.state = SiegeMachine.State.WORK
	assert_eq(SiegeWarfare.engine_lead(world, siege, ram, SimWorld.TICK_RATE), ram.pos)


func test_arquebus_hits_shake_the_squad() -> void:
	var world := _siege_world(7)
	world.morale = BattleMorale.new()
	var siege := world.siege
	var wall := siege.fortress
	var section := wall.segments[wall.gate_index + 1]
	siege.build_tower(section.index, &"arquebus")
	var target := world.spawn_squad(
		&"swordsman", 1, Vector2(wall.x + 180, section.center()), Vector2.LEFT
	)
	target.stance = SimSquad.Stance.HOLD_GROUND
	var hp := _health(target)
	for i in SimWorld.TICK_RATE * 2:
		world.step()
		if _health(target) < hp:
			break
	assert_true(_health(target) < hp, "the bastion fired")
	assert_true(target.shock >= _db.siege.towers[&"arquebus"].shock - 7, "and shook them")


func _per_second(profile: SiegeProfile, def: UnitDef) -> float:
	var dealt := CombatRules.siege_damage(profile.damage, profile.pierce, profile.bonus_vs, def)
	return dealt * float(SimWorld.TICK_RATE) / profile.period


func _siege_world(seed_value: int) -> SimWorld:
	var world := SimWorld.new(_db, seed_value, BattleSetup.FIELD)
	world.siege = SiegeBattle.new(_db.siege, BattleSetup.FIELD)
	world.spawn_squad(&"militia", 0, Vector2(250.0, 200.0), Vector2.RIGHT)
	return world


func _health(squad: SimSquad) -> int:
	var total := 0
	for unit in squad.members:
		total += unit.hp
	return total
