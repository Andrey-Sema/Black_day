extends TestCase

const Play = preload("res://tools/act1_play.gd")
const DEFENSES: Array[String] = [
	"raven_keep",
	"salt_road",
	"white_mill",
	"linden_gate",
	"cinder_yard",
	"pale_bridge",
	"bellfoundry",
]

var db: GameDB


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)


func test_modern_garrison_including_archers_musters_around_well() -> void:
	var state := CampaignState.start(db, 87, 1, 0)
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var well := CampaignDeployment.well_point(world)
	var footprint := CampaignDeployment.well_footprint(world)
	var found_archers := false
	for row in state.roster:
		var squad := world.get_squad(world.supplies.deployment[DataConvert.to_int(row["id"])])
		assert_eq(squad.wall_section, -1, "no implicit wall posts")
		assert_true(squad.anchor.distance_to(well) < 265.0, "staged at the well")
		found_archers = found_archers or squad.def.is_ranged()
		for member in squad.members:
			assert_false(footprint.grow(member.def.radius).has_point(member.pos))
	assert_true(found_archers)
	assert_empty(world.validate())


func test_explicit_posts_override_the_muster_and_raid_hire_uses_well() -> void:
	var state := CampaignState.start(db, 87, 1, AssaultDirector.Oath.NIGHT_RAIDS)
	var initial := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var wall := initial.siege.fortress
	var first := state.roster[0]
	var chosen := wall.courtyard_bounds().get_center() - Vector2(0.0, 240.0)
	first[CampaignDeployment.SPOT] = [chosen.x, chosen.y]
	state.phase = CampaignState.Phase.NIGHT
	assert_true(CampaignBattle.begin(state, true))
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var roster_id := DataConvert.to_int(first["id"])
	var posted := world.get_squad(world.supplies.deployment[roster_id])
	assert_eq(posted.anchor, chosen)
	var kind := &"militia"
	var price := state.hire_price(db.get_unit(kind))
	var hire := RaidHireCommand.create(0, kind, price)
	hire.apply(world)
	assert_eq(world.supplies.raid_squads.size(), 1)
	var squad := world.get_squad(world.supplies.raid_squads[0])
	assert_true(squad.anchor.distance_to(CampaignDeployment.well_point(world)) < 300.0)
	assert_empty(world.validate())


func test_postern_reuses_solid_north_module_and_cannot_open_normally() -> void:
	var state := CampaignState.start(db, 2, 1, 0)
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var wall := world.siege.fortress
	var postern := CampaignDeployment.north_postern(wall)
	assert_eq(postern.y, wall.ring.north_y)
	assert_near(postern.x, wall.courtyard_bounds().get_center().x, wall.ring.module_span * 0.5)
	var section := wall.ring.pieces[wall.ring.side_pieces / 2]
	assert_false(section.gate)
	var outer := postern - Vector2(0.0, wall.half_width + 20.0)
	var inner := postern + Vector2(0.0, wall.half_width + 20.0)
	assert_true(wall.ring.blocks_line(outer, inner))
	assert_true(wall.ring.ground_step(outer, inner, 10.0).y < postern.y)
	assert_true(wall.ring.ground_step(inner, outer, 10.0).y > postern.y)
	assert_eq(CastlePosternArt.ATLAS.get_size(), Vector2(768.0, 448.0))


func test_rank_two_postern_cannot_be_sold_or_replaced() -> void:
	var state := CampaignState.start(db, 38, 1, 0)
	state.buildings["castle"] = 2
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var ring := world.siege.fortress.ring
	var index := ring.pieces[ring.side_pieces / 2].index
	var gold := state.gold
	var reason := "The north postern is reserved for reinforcements."
	assert_eq(CampaignDemolition.rampart(state, db, world, index), reason)
	assert_eq(
		CampaignFort.change(state, db, SiegeCommand.Action.BUILD_WALL_TOWER, index, &"arrow"),
		reason
	)
	assert_eq(state.gold, gold)


func test_older_wall_sale_uses_next_module_but_battle_damage_does_not_move_it() -> void:
	var state := CampaignState.start(db, 8, 1, 0)
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var wall := world.siege.fortress
	var ring := wall.ring
	var preferred := ring.side_pieces / 2
	var piece := ring.pieces[preferred]
	piece.hp = 0
	assert_eq(CampaignDeployment.north_postern(wall), ring.center(piece))
	piece.dismantled = true
	assert_eq(CampaignDeployment.north_postern(wall), ring.center(ring.pieces[preferred - 1]))


func test_story_well_objective_uses_its_actual_basin_for_muster() -> void:
	var state := CampaignState.start(db, 71, 0, 0)
	var replay := CampaignBattle.scenario(state, db)
	var configuration: Dictionary = replay.setup["campaign"]
	configuration.merge(
		{"faction": "undead", "weather": "night", "terrain": "plain", "objective": "well"}, true
	)
	var world := BattleSetup.from_replay(db, replay)
	assert_true(world.front != null and world.front.objective == "well")
	var well := world.front.well_point(world)
	var basin := CampaignDeployment.well_footprint(world)
	for roster_id: int in world.supplies.deployment:
		var squad := world.get_squad(world.supplies.deployment[roster_id])
		assert_true(squad.anchor.distance_to(well) < 265.0)
		for unit in squad.members:
			assert_false(basin.grow(unit.def.radius).has_point(unit.pos))
	assert_empty(world.validate())


## Half of the reserve stood on the castle's front (playtest 0.34.0): nobody musters where the
## keep's picture is painted, in any castle of the act.
func test_the_garrison_musters_clear_of_the_keep_in_every_castle() -> void:
	var player := Play.new(db)
	for id: String in DEFENSES:
		var state := player._story_from_predecessor(id).prepare(db, id)
		var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
		var foot := CitadelBuildings.court_point(world.siege) + CitadelBuildings.KEEP_FOOT
		var picture := StonewatchStructures.keep_footprint(foot)
		var standing := 0
		for squad in world.squads:
			if squad.team != 0 or squad.wall_section >= 0:
				continue
			for member in squad.members:
				standing += int(picture.has_point(BattleSpace.project(member.pos)))
		assert_eq(standing, 0, "%s: soldiers on the castle" % id)
		assert_empty(world.validate())
