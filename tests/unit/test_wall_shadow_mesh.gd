extends TestCase
## Exact gradient inputs, triangle order and gate transitions of the rampart batch.

var _wall: SiegeFortress
var _db: GameDB


func before_each() -> void:
	_db = GameDB.load_default(SimWorld.TICK_RATE)
	_wall = SiegeFortress.new(_db.siege, _db.siege.march_field(true))


func test_quads_keep_float_colours_and_original_triangle_order() -> void:
	for strength: float in [1.0, 0.64, 0.57, 0.47, 0.82]:
		var light := Color(0.83, 0.7, 0.62, strength)
		var batch := StonewatchStructures._rampart_batch(_wall, light)
		var ink := BattleLight.SHADOW_INK * Color(light, 1.0)
		assert_true(batch.points.size() > 0)
		assert_eq(batch.points.size() % 12, 0)
		assert_eq(batch.colors.size(), batch.points.size())
		var fade := [0.52, 0.36, 0.31, 0.0]
		var expected := PackedInt32Array()
		var colors := PackedColorArray()
		for first in range(0, batch.points.size(), 4):
			var strip := (first % 12) >> 2
			var start: float = fade[strip]
			var end: float = fade[strip + 1]
			var near := Color(ink, start * light.a)
			var far := Color(ink, end * light.a)
			colors.append_array(PackedColorArray([near, near, far, far]))
			for corner in Geometry2D.triangulate_polygon(batch.points.slice(first, first + 4)):
				expected.append(first + corner)
		assert_eq(batch.colors, colors)
		assert_eq(batch.indices, expected)
		assert_eq(batch.indices.size(), (batch.points.size() >> 2) * 6)


func test_gate_grate_damage_repair_and_new_light() -> void:
	var gate := _wall.segments[_wall.gate_index]
	var first := StonewatchStructures._rampart_batch(_wall, Color.WHITE)
	gate.hp -= 1
	var chipped := StonewatchStructures._rampart_batch(_wall, Color.WHITE)
	assert_eq(chipped.points, first.points, "unchanged silhouette")
	assert_eq(chipped.colors, first.colors)
	assert_eq(chipped.indices, first.indices)
	gate.leaves_open = true
	var opened := StonewatchStructures._rampart_batch(_wall, Color.WHITE)
	assert_eq(opened.points.size(), first.points.size() - 12)
	gate.grate_raised = false
	var shut := StonewatchStructures._rampart_batch(_wall, Color.WHITE)
	assert_eq(shut.points, first.points)
	gate.hp = 1
	var critical := StonewatchStructures._rampart_batch(_wall, Color.WHITE)
	assert_true(critical.points != shut.points, "shorter gate tower")
	gate.hp = 0
	var fallen := StonewatchStructures._rampart_batch(_wall, Color.WHITE)
	assert_true(fallen.points.size() < critical.points.size())
	gate.hp = gate.max_hp
	var repaired := StonewatchStructures._rampart_batch(_wall, Color.WHITE)
	assert_eq(repaired.points, first.points)
	var dusk := StonewatchStructures._rampart_batch(_wall, Color(0.8, 0.7, 0.6, 0.5))
	assert_eq(dusk.points, repaired.points)
	assert_true(dusk.colors != repaired.colors)


func test_rear_gate_bastion_and_replacement_world() -> void:
	_wall.reshape(_db.siege, 3)
	var ring := _wall.ring
	var first := StonewatchStructures._rampart_batch(_wall, Color.WHITE)
	var gate := _wall.gates.back() as SiegeSegment
	assert_eq(ring.run_of(gate), SiegeRing.REAR)
	gate.leaves_open = true
	var opened := StonewatchStructures._rampart_batch(_wall, Color.WHITE)
	assert_true(opened.points != first.points)
	var section := ring.pieces[0]
	section.hp = 0
	assert_eq(
		StonewatchStructures._rampart_batch(_wall, Color.WHITE).points.size(),
		opened.points.size() - 12
	)
	section.hp = section.max_hp
	assert_eq(StonewatchStructures._rampart_batch(_wall, Color.WHITE).points, opened.points)
	var other := SiegeFortress.new(_db.siege, Rect2(0, 0, 1000, 800))
	assert_true(other.ring == null)
	var plain := StonewatchStructures._rampart_batch(other, Color.WHITE)
	assert_true(plain.points != opened.points)
	other.height += 10.0
	assert_true(StonewatchStructures._rampart_batch(other, Color.WHITE).points != plain.points)
	assert_eq(StonewatchStructures._rampart_batch(_wall, Color.WHITE).points, opened.points)


func test_empty_batch_can_recover() -> void:
	for piece in _wall.segments + _wall.ring.pieces:
		piece.hp = 0
	var empty := StonewatchStructures._rampart_batch(_wall, Color.WHITE)
	assert_true(empty.indices.is_empty())
	_wall.segments[0].hp = 10
	assert_true(not StonewatchStructures._rampart_batch(_wall, Color.WHITE).indices.is_empty())


func test_chunk_redraws_on_gate_and_breach_not_surface_damage() -> void:
	var world := BattleSetup.from_replay(_db, BattleSetup.commander_replay(4, 1, 0))
	var wall := world.siege.fortress
	var gate := wall.segments[wall.gate_index]
	var layer := LandscapeLayer.new()
	tree.root.add_child(layer)
	var view := Rect2(0, 0, 1600, 900)
	layer.render(world, view, Vector2i(0, 1))
	await frames(2)
	var shadow: LandscapeLayer.Chunk
	for chunk in layer._chunks:
		if chunk.step.name == "shadows":
			shadow = chunk
			break
	assert_true(shadow != null, "one shadow chunk")
	if shadow != null:
		var first := shadow.drawn
		assert_true(first > 0)
		world.tick += 1
		gate.hp -= 1
		layer.render(world, view, Vector2i(0, 1))
		await frames(2)
		assert_eq(shadow.drawn, first, "cosmetic damage reuses shadow canvas")
		world.tick += 1
		gate.leaves_open = true
		layer.render(world, view, Vector2i(0, 1))
		await frames(2)
		assert_eq(shadow.drawn, first + 1, "open gate redraws its shadow")
		world.tick += 1
		gate.hp = 0
		layer.render(world, view, Vector2i(0, 1))
		await frames(2)
		assert_eq(shadow.drawn, first + 2, "breach redraws its shadow")
	layer.queue_free()
	await frames(1)
