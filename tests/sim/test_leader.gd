extends TestCase
## The leader (heroes): a hero is worth his price from the first level. Players found the
## Captain useless: one soldier for the price of a squad, with no aura before level 3.

var db: GameDB


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)


## The field guide promises it ("three times as tough as a swordsman, hits harder than a
## greatsword"): the numbers must keep that promise.
func test_a_hero_outfights_a_line_soldier_by_far() -> void:
	var swordsman := db.get_unit(&"swordsman")
	var greatsword := db.get_unit(&"greatsword")
	for id: StringName in [&"captain", &"marshal", &"warden"]:
		var hero := db.get_unit(id)
		assert_true(hero.max_hp >= swordsman.max_hp * 3, "%s: %d HP" % [id, hero.max_hp])
		assert_true(hero.damage > greatsword.damage, "%s: %d damage" % [id, hero.damage])


func test_a_first_level_hero_commands_the_squads_around_him() -> void:
	var world := SimWorld.new(db, 5, BattleSetup.FIELD)
	world.morale = BattleMorale.new()
	var heroes := db.rules.heroes
	var hero := world.spawn_squad(&"captain", 0, Vector2(600, 300), Vector2.RIGHT)
	var near := world.spawn_squad(&"swordsman", 0, Vector2(600, 400), Vector2.RIGHT)
	var far := world.spawn_squad(&"swordsman", 0, Vector2(600, 900), Vector2.RIGHT)
	assert_eq(hero.hero_level, 1)
	var plain := Leadership.resolve_bonus(world, far)
	assert_eq(Leadership.resolve_bonus(world, near) - plain, heroes.command_resolve)
	for tick in db.rules.morale.check_ticks:
		world.step()
	assert_true(near.led and hero.led, "the squad beside him and his own are led")
	assert_false(far.led, "out of his reach")
	var blow := 40
	var led_blow := Leadership.command_damage(world, near.members[0], blow)
	assert_eq(led_blow, blow * (100 + heroes.command_damage_percent) / 100)
	assert_eq(Leadership.command_damage(world, far.members[0], blow), blow)
	assert_empty(world.validate())
