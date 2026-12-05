extends SceneTree
## Same sequence of coordinates and radii for before/after geometry measurements.
## godot --headless -s res://tools/profile_siege_passages.gd -- --repeats=5


func _initialize() -> void:
	var repeats := 5
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--repeats="):
			repeats = clampi(arg.trim_prefix("--repeats=").to_int(), 1, 20)
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var wall := SiegeFortress.new(db.siege, db.siege.march_field())
	var centers := PackedVector2Array()
	var goals := PackedVector2Array()
	var bodies := PackedFloat32Array()
	var rng := RandomNumberGenerator.new()
	rng.seed = 71
	for i in 16000:
		var start := wall.bounds.position.y
		var end := wall.bounds.end.y
		centers.append(Vector2(wall.x + rng.randf_range(32, 330), rng.randf_range(start, end)))
		goals.append(Vector2(wall.x - rng.randf_range(32, 330), rng.randf_range(start, end)))
		bodies.append(rng.randf_range(8.0, 27.0))
	for openings: int in [0, 2, 6, 26]:
		_reset(wall, openings)
		for repeat in repeats:
			for kind: String in ["nearest", "goal"]:
				var result := _sample(wall, centers, goals, bodies, kind)
				result["openings"] = openings
				result["repeat"] = repeat + 1
				result["method"] = kind
				print("PASSAGES ", JSON.stringify(result))
	quit()


static func _reset(wall: SiegeFortress, count: int) -> void:
	for section in wall.segments:
		section.hp = section.max_hp
		section.leaves_open = false
	var built := 0
	if count >= 2:
		for section in wall.segments:
			if section.gate:
				section.leaves_open = true
				built += 1
	for section in wall.segments:
		if built >= count:
			break
		if not section.gate:
			section.hp = 0
			built += 1


static func _sample(
	wall: SiegeFortress,
	centers: PackedVector2Array,
	goals: PackedVector2Array,
	bodies: PackedFloat32Array,
	kind: String
) -> Dictionary:
	var digest := 17
	var start := Time.get_ticks_usec()
	for i in centers.size():
		if kind == "nearest":
			var segment := wall.nearest_passage(centers[i], goals[i], bodies[i])
			digest = (digest * 31 + (segment.index if segment != null else -1)) & 0x7fffffff
		else:
			var goal := wall.ground_goal(centers[i], goals[i], bodies[i])
			digest = (digest * 31 + hash(goal)) & 0x7fffffff
	return {
		"us_per_call": float(Time.get_ticks_usec() - start) / centers.size(), "checksum": digest
	}
