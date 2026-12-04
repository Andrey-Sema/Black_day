extends TestCase
## Arrow ward (0.15.0): shields and heavy armour take a tenth less from arrows, once, and only
## from arrows. A shield's front cover is the same shield: the stronger factor applies.

const FIELD := Rect2(0, 0, 1800, 800)

var _db: GameDB
var _world: SimWorld
var _ward: float


func before_each() -> void:
	_db = GameDB.load_default(SimWorld.TICK_RATE)
	_world = SimWorld.new(_db, 5, FIELD)
	_ward = _db.rules.combat.arrow_ward_factor


func test_the_ward_is_ten_percent_and_lives_in_the_rules() -> void:
	assert_near(_ward, 0.9)
	var rules := _db.rules.combat
	assert_true(rules.shield_projectile_factor < _ward, "the front cover stays stronger")


func test_factor_applies_once_to_shields_armour_and_both() -> void:
	var swordsman := _db.get_unit(&"swordsman")  # no shield, not armored
	var rondashier := _db.get_unit(&"rondashier")  # shield
	var greatsword := _db.get_unit(&"greatsword")  # armored
	var bone_guard := _db.get_unit(&"bone_guard")  # shield
	assert_false(swordsman.has_tag(&"armored") or swordsman.has_tag(&"shield"))
	assert_near(CombatRules.missile_factor(swordsman, true, 1.0, _ward), 1.0)
	assert_near(CombatRules.missile_factor(rondashier, true, 1.0, _ward), _ward)
	assert_near(CombatRules.missile_factor(greatsword, true, 1.0, _ward), _ward)
	assert_near(CombatRules.missile_factor(bone_guard, true, 1.0, _ward), _ward)
	var both := UnitDef.new()
	both.tags = [&"armored", &"shield"]
	assert_near(CombatRules.missile_factor(both, true, 1.0, _ward), _ward)  # not 0.81


func test_only_arrows_meet_the_ward() -> void:
	var greatsword := _db.get_unit(&"greatsword")
	assert_near(CombatRules.missile_factor(greatsword, false, 1.0, _ward), 1.0)


func test_front_cover_and_ward_never_multiply() -> void:
	var rondashier := _db.get_unit(&"rondashier")
	var cover := _db.rules.combat.shield_projectile_factor
	assert_near(CombatRules.missile_factor(rondashier, true, cover, _ward), cover)
	assert_near(CombatRules.missile_factor(rondashier, false, cover, _ward), cover)


func test_shield_covers_only_shots_from_the_front() -> void:
	var facing := Vector2.RIGHT
	assert_true(CombatRules.from_front(facing, Vector2(500, 300), Vector2(900, 320)))
	assert_false(CombatRules.from_front(facing, Vector2(500, 300), Vector2(100, 320)))


func test_an_arrow_on_heavy_infantry_deals_nine_tenths() -> void:
	var victim := _hit(&"archer", &"greatsword", Vector2(1200, 300))
	var full := CombatRules.compute_damage(_db.get_unit(&"archer"), victim.def)
	_assert_scaled(victim.def.max_hp - victim.hp, full * _ward)


func test_bolts_and_bullets_ignore_the_ward() -> void:
	for shooter: StringName in [&"crossbowman", &"arquebusier"]:
		before_each()
		var victim := _hit(shooter, &"greatsword", Vector2(1200, 300))
		var full := CombatRules.compute_damage(_db.get_unit(shooter), victim.def)
		assert_eq(victim.def.max_hp - victim.hp, full, "%s unchanged" % shooter)


func test_in_battle_a_shield_takes_cover_from_the_front_and_the_ward_from_behind() -> void:
	_world.morale = BattleMorale.new()
	var archer := _db.get_unit(&"archer")
	var cover := _db.rules.combat.shield_projectile_factor
	# The pavise squad faces left (team 1): an archer on its left shoots its front.
	var front := _hit(&"archer", &"pavise", Vector2(1200, 300), Vector2(400, 300))
	var full := CombatRules.compute_damage(archer, front.def)  # the enemy's armor (SideStats)
	_assert_scaled(front.def.max_hp - front.hp, full * cover)
	before_each()
	_world.morale = BattleMorale.new()
	var back := _hit(&"archer", &"pavise", Vector2(1200, 300), Vector2(1700, 300))
	_assert_scaled(back.def.max_hp - back.hp, full * _ward)


func test_bow_tower_arrows_meet_the_ward_on_armour_only() -> void:
	var siege := SiegeBattle.new(_db.siege, BattleSetup.FIELD)
	var world := SimWorld.new(_db, 9, BattleSetup.FIELD)
	world.siege = siege
	var heavy := world.spawn_squad(&"greatsword", 1, Vector2(1600, 400), Vector2.LEFT, 1)
	var light := world.spawn_squad(&"swordsman", 1, Vector2(1600, 700), Vector2.LEFT, 1)
	for squad: SimSquad in [heavy, light]:
		var unit := squad.members[0]
		var shot := SiegeShot.new(
			SiegeShot.Target.AREA, 0, Vector2(1000, unit.pos.y), unit.pos, 0, 1, 20
		)
		shot.arrow = true
		shot.lob = true
		siege.shots.append(shot)
	world.tick = 1
	SiegeWarfare.update(world, siege)
	_assert_scaled(heavy.members[0].def.max_hp - heavy.members[0].hp, 20 * _ward)
	assert_eq(light.members[0].def.max_hp - light.members[0].hp, 20)


func test_scaled_damage_keeps_the_exact_average() -> void:
	assert_eq(CombatRules.scale_damage(5, 0.9, 0.0), 5, "a low roll keeps the fraction")
	assert_eq(CombatRules.scale_damage(5, 0.9, 0.99), 4)
	assert_eq(CombatRules.scale_damage(1, 0.5, 0.99), 1, "never below one")
	assert_eq(CombatRules.scale_damage(10, 0.9, 0.5), 9, "no fraction, no roll")
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var total := 0
	for i in 2000:
		total += CombatRules.scale_damage(5, 0.9, rng.randf())
	assert_near(total / 2000.0, 4.5, 0.05)


## The damage dealt is the exact share rounded down or up.
func _assert_scaled(dealt: int, exact: float) -> void:
	assert_true(
		dealt == maxi(1, floori(exact)) or dealt == maxi(1, ceili(exact)),
		"dealt %d for an exact %.2f" % [dealt, exact]
	)


## Fires one [param shooter] projectile at a lone [param victim] soldier of team 1 standing at
## [param point]; the shooter stands at [param from]. Returns the victim.
func _hit(
	shooter: StringName, victim: StringName, point: Vector2, from: Vector2 = Vector2(500, 300)
) -> SimUnit:
	var bow := _world.spawn_squad(shooter, 0, from, Vector2.RIGHT, 1)
	var target := _world.spawn_squad(victim, 1, point, Vector2.LEFT, 1)
	var unit := target.members[0]
	var arrow := _world.projectiles.acquire()
	arrow.setup(1, bow.members[0], unit.pos, 0, 1)
	_world.tick = 1
	var query: Array[SimUnit] = []
	Combat.resolve_impacts(_world, query)
	return unit
