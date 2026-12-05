extends SceneTree
## Fixed compact-castle collision probes with no battle, rendering or random game state.
## Compare runs against the same wall geometry and verify the resulting checksum.


func _initialize() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var wall := SiegeFortress.new(db.siege, db.siege.march_field())
	var ring := wall.ring
	for piece in ring.pieces:
		if piece.gate:
			piece.leaves_open = true
		elif piece.index % 11 == 0:
			piece.hp = 0
	var rng := RandomNumberGenerator.new()
	rng.seed = 8742
	var starts := PackedVector2Array()
	var ends := PackedVector2Array()
	for i in 30000:
		var from := Vector2(rng.randf_range(-25.0, wall.x + 200.0), rng.randf_range(-40.0, 1700.0))
		starts.append(from)
		var reach := 650.0 if i % 9 == 0 else 26.0
		ends.append(from + Vector2(rng.randf_range(-reach, reach), rng.randf_range(-reach, reach)))
	for repeat in 4:
		var checksum := 0
		var before := Time.get_ticks_usec()
		for i in starts.size():
			var hit := ring.ground_step(starts[i], ends[i], float(i % 18))
			checksum = (checksum * 31 + hash(hit)) & 0xFFFFFFFF
		print("ring=%d usec checksum=%d" % [Time.get_ticks_usec() - before, checksum])
	quit()
