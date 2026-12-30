extends TestCase
## The author's floor for every castle (22.12.2026): 350 soldiers on the ground inside and 200
## on the walls at once, with every building of the town standing and room for five more.

const GROUND: int = 350
const WALLS: int = 200
const SPARE: int = 5
const SQUAD: int = 12

var _db: GameDB
var _world: SimWorld
var _siege: SiegeBattle


func before_each() -> void:
	_db = GameDB.load_default(SimWorld.TICK_RATE)


func _castle(id: int) -> void:
	_world = SimWorld.new(_db, 5, _db.siege.march_field(true, true))
	_siege = SiegeBattle.new(_db.siege, _world.bounds)
	_world.siege = _siege
	_siege.fortress.reshape(_db.siege, id)
	RingTurrets.install(_siege, id)


func _build(kind: String, at: Vector2) -> void:
	var hp := CampaignBuildings.capacity(_db.siege, kind)
	_siege.works.buildings.append(SiegeBuilding.new(kind, at, hp))


## The whole town on its own plots, then five more buildings wherever there is room.
func _town(id: int) -> void:
	for kind: String in CampaignBuildings.DEFAULT_PLOTS:
		var plots := CampaignBuildings.plots(kind)
		for index in plots.size():
			var site := CampaignBuildings.default_site(_siege, kind, index)
			assert_eq(
				CampaignBuildings.blocker(_siege, site, kind),
				"",
				"castle %d: %s %d" % [id, kind, index]
			)
			_build(kind, site)
	for extra in SPARE:
		var site := CampaignBuildings.clear_site(_siege, _siege.court + Vector2(290.0, 810.0))
		assert_eq(CampaignBuildings.blocker(_siege, site), "", "castle %d: room to build" % id)
		_build("house", site)


func _muster(id: int) -> void:
	var before := _world.units.size()
	while _world.units.size() - before < GROUND:
		var squad := _world.spawn_squad(&"swordsman", 0, _siege.court, Vector2.RIGHT, SQUAD)
		if not DefenderGround.place(_world, squad, _siege.court + Vector2(300.0, 0.0)):
			assert_true(
				false, "castle %d holds %d on the ground" % [id, _world.units.size() - before]
			)
			return


func _man(id: int) -> void:
	var wall := _siege.fortress
	var up := 0
	var modules := CampaignPerimeter.count_sections(wall)
	for section in modules:
		var squad := _world.spawn_squad(&"swordsman", 0, _siege.court, Vector2.RIGHT, SQUAD)
		if not _siege.mount(_world, squad, wall.segment(section), 0):
			continue
		up += squad.members.size()
		for unit in squad.members:
			assert_true(unit.rampart_slot.is_finite())
	assert_true(up >= WALLS, "castle %d holds %d on its walls" % [id, up])


func _holds(id: int) -> void:
	_castle(id)
	_town(id)
	_muster(id)
	_man(id)


func test_the_first_three_castles_hold_the_garrison() -> void:
	for id: int in [1, 2, 3]:
		_holds(id)


func test_the_other_castles_hold_the_garrison() -> void:
	for id: int in _db.siege.castles:
		if id > 3:
			_holds(id)


## A squad spreads over a round or pointed work: its modules stand on different lines.
func test_a_squad_mans_a_round_bastion_along_its_parapet() -> void:
	for kind: StringName in [&"swordsman", &"archer"]:
		_castle(1)
		var ring := _siege.fortress.ring
		# The middle of the first bastion.
		var bastion := _db.siege.castle(1).bastions[0]
		var piece := ring.rear_sections()[roundi((bastion.x + bastion.y) * 0.5)]
		_siege.shared_ranged_wall_slots = kind == &"archer"
		var squad := _world.spawn_squad(kind, 0, _siege.court, Vector2.RIGHT, SQUAD)
		assert_true(_siege.mount(_world, squad, piece, 0), str(kind))
		var lines: Dictionary[float, bool] = {}
		var taken: Dictionary[Vector2, bool] = {}
		for unit in squad.members:
			lines[unit.pos.x] = true
			taken[unit.pos] = true
			# A module's rectangle is as deep as its round work is on average: the curve itself
			# reaches a little past it.
			var stone := ring.rect(ring.rear_section_at(unit.pos.y)).grow(12.0)
			assert_true(stone.has_point(unit.pos), "on stone")
		assert_eq(taken.size(), squad.members.size(), "nobody shares a place")
		assert_true(lines.size() > 2, "they follow the curve")
