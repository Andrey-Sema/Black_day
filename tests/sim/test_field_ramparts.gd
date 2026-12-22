extends TestCase
## The defenders' own field walls are wall walks like the keep's curtain (FieldRamparts): a
## squad posted on one stands on its parapet, shoots over it, is out of reach of blades from
## the ground and falls with it.

const ACTION := SiegeCommand.Action

var _db: GameDB
var _world: SimWorld
var _siege: SiegeBattle
var _wall: SiegeFortress
var _built: FieldWall


func before_each() -> void:
	_db = GameDB.load_default(SimWorld.TICK_RATE)
	var field := _db.siege.march_field()
	_world = SimWorld.new(_db, 41, field)
	_siege = SiegeBattle.new(_db.siege, field)
	_world.siege = _siege
	_wall = _siege.fortress
	_built = _siege.works.build_wall(Vector2(850.0, 600.0), false)
	# Squads think only while there is an enemy on the field.
	_world.spawn_squad(&"militia", 1, Vector2(3000, 600), Vector2.LEFT)


func _archers(at: Vector2) -> SimSquad:
	var squad := _world.spawn_squad(&"archer", 0, at, Vector2.RIGHT)
	squad.stance = SimSquad.Stance.HOLD_GROUND
	return squad


func _module(k: int) -> SiegeSegment:
	return _wall.segment(FieldRamparts.first_module(_built) + k)


func test_a_field_wall_is_two_modules_of_the_wall_walk() -> void:
	assert_true(_built != null, "the wall stands in the courtyard")
	var first := _module(0)
	var second := _module(1)
	assert_true(first != null and second != null)
	assert_true(_wall.same_run(first, second) and _wall.adjacent(first, second))
	assert_false(_wall.same_run(first, _wall.segments[2]))
	assert_eq(_wall.outward(first), Vector2.RIGHT, "it looks away from the keep")
	assert_eq(_wall.deck_height(first.index), _db.siege.number("field_wall_height"))
	var area := _siege.works.wall_rect(_built)
	for k in FieldRamparts.MODULES:
		for slot in WallPlaces.MODULE_POSITIONS:
			assert_true(area.has_point(WallPlaces.module_slot(_wall, _module(k), slot)))
	assert_eq(_wall.segment(FieldRamparts.first_module(_built) + 2), null)


func test_archers_post_on_a_field_wall_and_stand_on_its_parapet() -> void:
	var squad := _archers(Vector2(700.0, 600.0))
	assert_true(_siege.mount(_world, squad, _module(0)))
	assert_eq(squad.wall_modules.size(), 2)
	var area := _siege.works.wall_rect(_built)
	for member in squad.members:
		assert_true(area.has_point(member.pos))
		assert_eq(member.z, _db.siege.number("field_wall_height"))
		assert_eq(member.pos, member.rampart_slot)
	assert_eq(_siege.works.defenders_on(_world, _module(0).index), 4)
	assert_eq(_siege.works.defenders_on(_world, _module(1).index), 4)
	var other := _archers(Vector2(700.0, 700.0))
	assert_false(_siege.mount(_world, other, _module(1)), "the wall walk is full")
	var foe := _world.spawn_squad(&"militia", 1, Vector2(900.0, 600.0), Vector2.LEFT)
	assert_false(
		_siege.melee_possible(foe.members[0], squad.members[0]), "no blade reaches the parapet"
	)
	assert_empty(_world.validate())


func test_a_mount_order_walks_the_squad_up_onto_the_field_wall() -> void:
	var squad := _archers(Vector2(640.0, 760.0))
	var command := SiegeCommand.create(_world.tick + 1, ACTION.MOUNT, _module(1).index, [squad.id])
	assert_eq(command.validate(_world), "")
	command.apply(_world)
	for tick in SimWorld.TICK_RATE * 20:
		_world.step()
		if squad.wall_section >= 0:
			break
	assert_true(squad.occupies_wall(_module(1).index), "the squad climbed the field wall")
	for member in squad.members:
		assert_eq(member.z, _db.siege.number("field_wall_height"))
	assert_empty(_world.validate())


func test_a_torn_down_field_wall_throws_its_garrison_to_the_ground() -> void:
	var squad := _archers(Vector2(700.0, 600.0))
	assert_true(_siege.mount(_world, squad, _module(0)))
	var health := squad.members[0].hp
	_siege.works.damage_wall(_world, _built, _built.hp)
	assert_true(_siege.works.walls.is_empty())
	assert_eq(squad.wall_section, -1)
	assert_true(squad.wall_modules.is_empty())
	for member in squad.members:
		assert_eq(member.z, 0.0)
		assert_false(member.rampart_slot.is_finite())
	assert_true(squad.members[0].hp < health, "the fall hurts")
	assert_eq(_wall.segment(FieldRamparts.first_module(_built)), null)
	assert_empty(_world.validate())


func test_a_field_wall_post_cannot_be_repaired_or_captured() -> void:
	var repair := SiegeCommand.create(1, ACTION.REPAIR, _module(0).index, [])
	assert_false(repair.validate(_world).is_empty())
	var squad := _archers(Vector2(700.0, 600.0))
	assert_true(_siege.mount(_world, squad, _module(0)))
	squad.team = 1
	WallGarrison.capture(_world, _siege)
	assert_false(_module(0).captured)


func test_a_squad_posted_on_a_field_wall_before_battle_starts_on_it() -> void:
	var state := CampaignState.start(_db, 19, AssaultDirector.Difficulty.VETERAN, 0)
	var at := Vector2(720.0, 1130.0)
	var action := SiegeCommand.Action.BUILD_WALL
	assert_eq(CampaignFort.change(state, _db, action, -1, &"along", -1, at), "")
	var world := BattleSetup.from_replay(_db, CampaignBattle.scenario(state, _db))
	var built := world.siege.works.wall_at(at)
	assert_true(built != null and world.siege.fortress.field_walks != null)
	if built == null:
		return
	var archers := -1
	for row in state.roster:
		if str(row["kind"]) == "archer":
			archers = DataConvert.to_int(row["id"])
	var module := FieldRamparts.first_module(built)
	var ids := PackedInt32Array([archers])
	assert_eq(CampaignDeployment.post(state, _db, ids, built.center, module), "")
	for row in state.roster:
		assert_true(CampaignDeployment.valid(row), "the save accepts a post on a field wall")
	world = BattleSetup.from_replay(_db, CampaignBattle.scenario(state, _db))
	var squad := world.get_squad(world.supplies.deployment[archers])
	assert_true(squad.occupies_wall(module), "the archers start the battle on the field wall")
	for member in squad.members:
		assert_eq(member.z, _db.siege.number("field_wall_height"))
	assert_empty(world.validate())
	CampaignDemolition.field_wall(state, _db, at)
	world = BattleSetup.from_replay(_db, CampaignBattle.scenario(state, _db))
	assert_eq(world.siege.works.wall_at(at), null)
	squad = world.get_squad(world.supplies.deployment[archers])
	assert_eq(squad.wall_section, -1, "the post went with the wall")
	assert_empty(world.validate())
