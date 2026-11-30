extends TestCase
## The frost tower: area damage, a deep slow, and more damage to soldiers slowed already.

var db: GameDB


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)


func test_frost_slows_and_shatters_the_slowed() -> void:
	var siege := SiegeBattle.new(db.siege, BattleSetup.FIELD)
	var world := SimWorld.new(db, 9, BattleSetup.FIELD)
	world.siege = siege
	var squad := world.spawn_squad(&"swordsman", 1, Vector2(1600, 400), Vector2.LEFT, 1)
	var unit := squad.members[0]
	var profile: SiegeProfile = db.siege.towers[&"frost"]
	assert_true(profile.splash >= 70.0, "an area: %.0f" % profile.splash)
	var first := _frost(world, siege, unit, profile.damage)
	assert_eq(unit.slow_factor, db.siege.number("frost_slow"))
	var seconds := float(unit.slow_until - world.tick) / SimWorld.TICK_RATE
	assert_near(seconds, db.siege.number("frost_seconds"), 0.06)
	var second := _frost(world, siege, unit, profile.damage)
	assert_eq(second, roundi(first * db.siege.number("frost_shatter")), "brittle with frost")


func _frost(world: SimWorld, siege: SiegeBattle, unit: SimUnit, damage: int) -> int:
	var before := unit.hp
	var shot := SiegeShot.new(SiegeShot.Target.AREA, 0, Vector2(1000, 400), unit.pos, 0, 1, damage)
	shot.effect = &"frost"
	shot.lob = true
	shot.radius = 70.0
	SiegeWarfare._hit_units(world, siege, shot)
	return before - unit.hp
