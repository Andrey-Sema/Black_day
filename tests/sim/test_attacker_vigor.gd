extends TestCase
## The 0.19.0 balance pass (a playtest: one fortress layout wiped out the hard waves, the
## attackers fled at the first losses): the defenders' shots can miss, more often at a moving
## target; riders shrug off part of a missile; the attackers of a fortress are tougher and
## steadier.

const FIELD := BattleSetup.FIELD
const TRIALS: int = 4000

var _db: GameDB
var _world: SimWorld


func before_each() -> void:
	_db = GameDB.load_default(SimWorld.TICK_RATE)
	_world = SimWorld.new(_db, 41, FIELD)
	_world.siege = SiegeBattle.new(_db.siege, FIELD)


func test_shots_miss_more_often_at_a_moving_target() -> void:
	var target := _world.spawn_squad(&"militia", 1, Vector2(2400, 600), Vector2.LEFT).members[0]
	var rules := _db.rules.combat
	var still := _miss_share(target)
	target.velocity = Vector2(-40.0, 0.0)
	var moving := _miss_share(target)
	assert_near(still, rules.miss_percent / 100.0, 0.02, "misses at a standing target")
	var expected := rules.miss_percent * rules.moving_miss_percent / 10000.0
	assert_near(moving, expected, 0.025, "misses at a moving target")
	assert_true(moving > still * 1.15, "a moving target is harder to hit")


func test_a_miss_lands_clear_of_its_target() -> void:
	var target := _world.spawn_squad(&"militia", 1, Vector2(2400, 600), Vector2.LEFT).members[0]
	for trial in 200:
		var offset := Combat.miss_offset(_world, 100, target)
		assert_near(offset.length(), _db.rules.combat.miss_scatter, 0.01)
		assert_true(offset.length() > target.def.radius + Combat.IMPACT_RADIUS)


func test_the_director_brings_tougher_soldiers() -> void:
	var director := AssaultDirector.new(_db.rules.director, 1, 0, false)
	var squad := director.free_squad(_world, &"swordsman", 0, Vector2(2400, 600))
	var def := _db.get_unit(&"swordsman")
	var side := squad.def.max_hp  # the enemy's own type (SideStats, 0.20.0)
	assert_eq(side, roundi(def.max_hp * _db.rules.combat.enemy_health_percent / 100.0))
	var expected := side * _db.rules.director.attacker_health_percent / 100
	assert_true(expected > side)
	for unit in squad.members:
		assert_eq(unit.max_hp, expected)
		assert_eq(unit.hp, expected)


func test_attackers_of_a_fortress_hold_on_longer_than_defenders() -> void:
	var defenders := _world.spawn_squad(&"swordsman", 0, Vector2(1000, 600), Vector2.RIGHT)
	var attackers := _world.spawn_squad(&"swordsman", 1, Vector2(2600, 600), Vector2.LEFT)
	var morale := BattleMorale.new()
	morale.assess(_world, defenders)
	morale.assess(_world, attackers)
	var rules := _db.rules.morale
	var steady := rules.base + attackers.def.morale
	assert_eq(
		attackers.resolve - defenders.resolve,
		steady * rules.attacker_resolve_percent / 100 - steady
	)


func _miss_share(target: SimUnit) -> float:
	var misses := 0
	for trial in TRIALS:
		if Combat.miss_offset(_world, _db.rules.combat.miss_percent, target) != Vector2.ZERO:
			misses += 1
	return float(misses) / TRIALS
