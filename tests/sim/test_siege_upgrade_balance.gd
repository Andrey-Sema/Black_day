extends TestCase
## Each tower rank receives the new bonuses without discarding old campaign emplacements.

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


func _apply(
	operation: SiegeCommand.Action,
	target: int = -1,
	ids: PackedInt32Array = [],
	profile: StringName = &""
) -> void:
	var command := SiegeCommand.create(_world.tick + 1, operation, target, ids, profile)
	assert_eq(command.validate(_world), "")
	command.apply(_world)


func test_tower_upgrade_gains_are_halved_at_each_level() -> void:
	var catalog := _siege.catalog
	_apply(ACTION.BUILD_TOWER, 1, [], &"cannon")
	_apply(ACTION.BUILD_TOWER, 3, [], &"cannon")
	var power := _siege.tower_on(1)
	var reach := _siege.tower_on(3)
	var base := catalog.towers[&"cannon"]
	power.hp -= 10
	for purchased in range(3):
		var max_hp := roundi(base.hp * (1.0 + 0.12 * purchased))
		assert_eq(power.max_hp(catalog), max_hp)
		assert_eq(reach.max_hp(catalog), max_hp)
		assert_eq(power.hp, max_hp - 10, "an upgrade preserves missing HP")
		assert_eq(reach.hp, max_hp)
		assert_eq(power.damage_value(catalog), roundi(base.damage * (1.0 + 0.225 * purchased)))
		assert_eq(reach.damage_value(catalog), roundi(base.damage * (1.0 + 0.075 * purchased)))
		assert_eq(power.reach(catalog), base.reach)
		assert_true(is_equal_approx(reach.reach(catalog), base.reach * (1.0 + 0.15 * purchased)))
		if purchased < 2:
			_apply(ACTION.UPGRADE_POWER, 1)
			_apply(ACTION.UPGRADE_RANGE, 3)


func test_upgraded_towers_from_old_campaign_saves_cap_their_health_without_losing_rank() -> void:
	var state := CampaignState.start(_db, 19, AssaultDirector.Difficulty.RECRUIT, 0)
	var setup := BattleSetup.from_replay(_db, CampaignBattle.scenario(state, _db))
	var siege := setup.siege
	siege.build_tower(1, &"cannon")
	var wall := siege.tower_on(1)
	var field := siege.works.build_tower(Vector2(siege.fortress.x + 180.0, 600.0), &"arrow")
	if wall == null or field == null:
		fail("missing tower fixtures")
		return
	for tower in [wall, field] as Array[SiegeTower]:
		tower.upgrade(SiegeTower.Branch.RANGE, _db.siege)
		tower.upgrade(SiegeTower.Branch.RANGE, _db.siege)
		tower.hp = roundi(tower.profile.hp * 1.48)
	CampaignFort.store(state, siege)
	state.fort_plan = CampaignFort.plan_of(state.fort)
	var saved := CampaignCodec.decode(CampaignCodec.encode(state), _db)
	if saved == null or saved.fort_plan.is_empty():
		fail("the fort and its saved rebuild plan should survive the balance pass")
		return
	var reopened := BattleSetup.from_replay(_db, CampaignBattle.scenario(saved, _db))
	assert_eq(reopened.siege.works.towers.size(), 1)
	var old_wall := reopened.siege.tower_on(1)
	var old_field := reopened.siege.works.tower_at(field.ground, 0.0)
	if old_wall == null or old_field == null:
		fail("both towers must be restored")
		return
	for tower in [old_wall, old_field] as Array[SiegeTower]:
		assert_eq(tower.level, 3)
		assert_eq(tower.branch, SiegeTower.Branch.RANGE)
		assert_eq(tower.hp, tower.max_hp(_db.siege))
		assert_eq(tower.read_saved_hp(tower.profile.hp * 2, _db.siege), -1, "reject forged HP")
