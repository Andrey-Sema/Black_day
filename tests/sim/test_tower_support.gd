extends TestCase
## Support towers (TowerSupport) and the price of each tower and trap (0.14.0): the
## watchtower spots for towers nearby, the infirmary heals every wounded defender in reach,
## the sapper tower repairs and countermines, and each kind costs its own gold.

const FIELD := BattleSetup.FIELD
const ACTION := SiegeCommand.Action

var _db: GameDB
var _world: SimWorld
var _siege: SiegeBattle


func before_each() -> void:
	_db = GameDB.load_default(SimWorld.TICK_RATE)
	_world = SimWorld.new(_db, 77, FIELD)
	_siege = SiegeBattle.new(_db.siege, FIELD)
	_world.siege = _siege


func test_a_watchtower_spots_for_the_towers_near_it() -> void:
	var catalog := _siege.catalog
	_siege.build_tower(1, &"cannon")
	_siege.build_tower(_siege.fortress.segments.size() - 1, &"cannon")
	var near := _siege.tower_on(1)
	var far := _siege.tower_on(_siege.fortress.segments.size() - 1)
	assert_eq(TowerSupport.spotting(_siege, near), Vector2.ZERO, "no watchtower yet")
	_siege.build_tower(0, &"watch")
	var watch := _siege.tower_on(0)
	assert_true(absf(far.site - watch.site) > catalog.number("watch_aura"), "far apart")
	var expected := Vector2(catalog.number("watch_damage"), catalog.number("watch_reach"))
	assert_eq(TowerSupport.spotting(_siege, near), expected)
	assert_eq(TowerSupport.spotting(_siege, far), Vector2.ZERO, "out of the watch aura")
	watch.hp = 0
	assert_eq(
		TowerSupport.spotting(_siege, near), Vector2.ZERO, "a fallen watchtower spots nothing"
	)


func test_the_infirmary_heals_every_wounded_defender_in_reach() -> void:
	var section := _siege.fortress.segments[1]
	_siege.build_tower(section.index, &"healing")
	var tower := _siege.tower_on(section.index)
	var archers := _world.spawn_squad(
		&"archer", 0, _siege.fortress.face(section, 0, 40), Vector2.RIGHT
	)
	_world.spawn_squad(&"militia", 1, Vector2(2800, 600), Vector2.LEFT)
	for unit in archers.members:
		unit.hp = unit.def.max_hp / 4
		unit.withdrawing = true
	var reach := tower.reach(_siege.catalog)
	var strength := archers.def.max_hp / 2
	assert_true(TowerSupport.work(_world, _siege, tower, reach, strength))
	for unit in archers.members:
		assert_eq(unit.hp, unit.def.max_hp / 4 + strength, "every soldier in reach is healed")
		assert_false(unit.withdrawing, "healed to half: back to the fight")


func test_the_sapper_tower_repairs_around_it_and_collapses_mines() -> void:
	var wall := _siege.fortress
	_siege.build_tower(1, &"trapper")
	var tower := _siege.tower_on(1)
	for section in wall.segments:
		_siege.damage_wall(_world, section, 100)
	var miner := _siege.add_machine(&"miner", 1, wall.face(wall.segments[1], 1, 40.0))
	miner.state = SiegeMachine.State.WORK
	var reach := tower.reach(_siege.catalog)
	var strength := tower.damage_value(_siege.catalog)
	assert_true(TowerSupport.work(_world, _siege, tower, reach, strength))
	var repaired := 0
	for section in wall.segments:
		if section.hp > section.max_hp - 100:
			repaired += 1
	assert_true(repaired >= 2, "repairs every damaged section in reach, not just one")
	var countermine := roundi(strength * _siege.catalog.number("countermine_factor"))
	assert_eq(miner.hp, miner.profile.hp - countermine)
	for i in 20:
		TowerSupport.work(_world, _siege, tower, reach, strength)
	assert_eq(miner.state, SiegeMachine.State.DESTROYED)


func test_each_tower_and_trap_has_its_own_price() -> void:
	var state := CampaignState.start(_db, 11, 1, 0)
	CampaignSupplyFixture.stock(_db, state)
	assert_true(state.gold >= 400, "start gold pays for the works below")
	var gold := state.gold
	assert_eq(CampaignFort.change(state, _db, ACTION.BUILD_TOWER, 1, &"watch"), "")
	assert_eq(gold - state.gold, _db.siege.towers[&"watch"].cost)
	gold = state.gold
	assert_eq(CampaignFort.change(state, _db, ACTION.UPGRADE_RANGE, 1, &""), "")
	assert_eq(gold - state.gold, _db.rules.economy.range_upgrade_cost)
	gold = state.gold
	assert_eq(CampaignFort.change(state, _db, ACTION.BUILD_TRAP, 0, &"caltrops"), "")
	assert_eq(gold - state.gold, _db.siege.traps[&"caltrops"].cost)
	assert_eq(CampaignFort.change(state, _db, ACTION.BUILD_TOWER, 3, &"nothing"), "Choose a tower.")
	var cheapest := 10000
	var dearest := 0
	for profile: SiegeProfile in _db.siege.towers.values():
		cheapest = mini(cheapest, profile.cost)
		dearest = maxi(dearest, profile.cost)
	assert_true(dearest > cheapest, "support towers cost less than the big guns")
	assert_empty(state.audit())
