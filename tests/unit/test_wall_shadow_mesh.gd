extends TestCase
## The rampart's ground shadows as one cached mesh (StonewatchStructures.rampart_shadow_mesh).

var _wall: SiegeFortress


func before_each() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	_wall = SiegeBattle.new(db.siege, db.siege.march_field()).fortress


func test_mesh_holds_every_quad_as_two_triangles() -> void:
	var quads := StonewatchStructures.rampart_shadow_quads(_wall, Color.WHITE)
	assert_true(quads.points.size() > 0, "a standing ring casts shadows")
	assert_eq(quads.points.size() % 4, 0)
	assert_eq(quads.colors.size(), quads.points.size())
	var mesh := StonewatchStructures.rampart_shadow_mesh(_wall, Color.WHITE)
	var arrays := mesh.surface_get_arrays(0)
	assert_eq(arrays[Mesh.ARRAY_VERTEX], quads.points)
	# A mesh keeps vertex colours in 8 bits a channel: within one step of 255.
	var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	assert_eq(colors.size(), quads.colors.size())
	var step := 1.0 / 255.0 + 0.0001
	for i in colors.size():
		var stored := colors[i]
		var drawn := quads.colors[i]
		var worst := maxf(
			maxf(absf(stored.r - drawn.r), absf(stored.g - drawn.g)),
			maxf(absf(stored.b - drawn.b), absf(stored.a - drawn.a))
		)
		assert_true(worst <= step, "vertex %d colour off by %f" % [i, worst])
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	assert_eq(indices.size(), quads.points.size() / 4 * 6)


func test_same_walls_and_light_reuse_the_mesh() -> void:
	var first := StonewatchStructures.rampart_shadow_mesh(_wall, Color.WHITE)
	var builds := StonewatchStructures.shadow_builds
	assert_eq(StonewatchStructures.rampart_shadow_mesh(_wall, Color.WHITE), first)
	assert_eq(StonewatchStructures.shadow_builds, builds)


func test_a_fallen_section_or_new_light_rebuilds_it() -> void:
	var first := StonewatchStructures.rampart_shadow_mesh(_wall, Color.WHITE)
	var before := StonewatchStructures.rampart_shadow_quads(_wall, Color.WHITE).points.size()
	_wall.segments[0].hp = 0
	var fallen := StonewatchStructures.rampart_shadow_mesh(_wall, Color.WHITE)
	assert_true(fallen != first, "a fallen section drops its shadow")
	var after := StonewatchStructures.rampart_shadow_quads(_wall, Color.WHITE).points.size()
	assert_true(after < before)
	var dusk := StonewatchStructures.rampart_shadow_mesh(_wall, Color(0.8, 0.7, 0.6, 0.5))
	assert_true(dusk != fallen, "another light gives other colours")
