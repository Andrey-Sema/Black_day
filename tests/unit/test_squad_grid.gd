extends TestCase
## SquadGrid lists the squads around a point for the squad target search. Its anchor setter
## must keep it current whoever moves a squad, and no squad within the radius may be missing,
## also off the field (filed in the nearest edge cell).

const FIELD := Rect2(0, 0, 3200, 640)


func test_query_finds_every_squad_within_the_radius() -> void:
	var db := load_db()
	var world := SimWorld.new(db, 3, FIELD)
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	for i in 60:
		var squad := world.spawn_squad(&"militia", i % 2, Vector2(1600, 320), Vector2.RIGHT)
		# Written straight to the anchor, as orders and siege placement do: the setter files it.
		squad.anchor = Vector2(rng.randf_range(-400, 3600), rng.randf_range(-300, 940))
	for q in 200:
		var center := Vector2(rng.randf_range(-300, 3500), rng.randf_range(-200, 840))
		var radius := rng.randf_range(10, 900)
		var found: Array[SimSquad] = []
		world.squad_grid.query(center, radius, found)
		for squad in world.squads:
			if squad.anchor.distance_to(center) <= radius and not found.has(squad):
				fail("query %d missed squad %d at %s" % [q, squad.id, squad.anchor])
				return
	assert_empty(world.validate())


func test_squads_leave_the_grid_with_the_world() -> void:
	var db := load_db()
	var world := SimWorld.new(db, 3, FIELD)
	var squad := world.spawn_squad(&"militia", 0, Vector2(400, 300), Vector2.RIGHT)
	world.spawn_squad(&"militia", 1, Vector2(600, 300), Vector2.LEFT)
	assert_eq(world.squad_grid.size(), 2)
	for unit in squad.members:
		Combat.apply_damage(world, unit, unit.hp, unit.pos)
	world.call("_remove_dead")
	assert_eq(world.squad_grid.size(), world.squads.size(), "the wiped-out squad left")
	assert_true(squad.anchor_grid == null, "and forgot the grid")
	squad.anchor = Vector2(500, 300)  # a stale squad moving does not touch the grid
	var found: Array[SimSquad] = []
	world.squad_grid.query(Vector2(500, 300), 50.0, found)
	assert_false(found.has(squad))
	assert_empty(world.validate())


## The grid is freed with its world (squads hold it weakly, or the two would keep each other
## alive). A squad kept after that must still take a new anchor without an error.
func test_a_squad_outliving_its_world_still_moves() -> void:
	var db := load_db()
	var world := SimWorld.new(db, 3, FIELD)
	var squad := world.spawn_squad(&"militia", 0, Vector2(400, 300), Vector2.RIGHT)
	world = null
	squad.anchor = Vector2(900, 300)
	assert_eq(squad.anchor, Vector2(900, 300))
