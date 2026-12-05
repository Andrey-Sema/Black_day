extends TestCase
## Same collision answers as the four-edge clipper, including touching/parallel edges.


func test_clip_matches_previous_edge_order() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 2191
	for i in 2400:
		var pos := Vector2(rng.randf_range(-500, 4500), rng.randf_range(-100, 2000))
		var size := Vector2(rng.randf_range(0.1, 240), rng.randf_range(0.1, 180))
		var area := Rect2(pos, size).grow(float(i % 25) * 0.75)
		var along := Vector2(rng.randf_range(-260, 260), rng.randf_range(-260, 260))
		var origin := area.get_center() + along
		var target := (
			area.get_center() + Vector2(rng.randf_range(-260, 260), rng.randf_range(-260, 260))
		)
		match i % 8:
			0:
				target.x = origin.x
			1:
				target.y = origin.y
			2:
				origin.x = area.position.x
				target.x = area.position.x
			3:
				target = area.end
			4:
				target = origin
			5:
				origin.y = area.end.y
				target.y = area.end.y
			6:
				origin = area.get_center()
		var expected := _previous(area, origin, target)
		assert_eq(FieldWorks._entry(area, origin, target), expected, "clip case %d" % i)


func test_clip_keeps_corner_contacts_and_near_parallel_sections() -> void:
	var area := Rect2(-0.25, -0.25, 0.5, 0.5)
	var corners: Array[Vector2] = [
		area.position, area.end, Vector2(-0.25, 0.25), Vector2(0.25, -0.25)
	]
	for contact in corners:
		var start := contact * 2.0
		assert_eq(FieldWorks._entry(area, start, contact), 1.0, "exact closing contact")
		for velocity: float in [-0.00002, -0.000001, 0.000001, 0.00002]:
			var along := Vector2(-contact.x, contact.y + velocity)
			assert_eq(FieldWorks._entry(area, contact, along), _previous(area, contact, along))
			var across := Vector2(contact.x + velocity, -contact.y)
			assert_eq(FieldWorks._entry(area, contact, across), _previous(area, contact, across))


static func _previous(area: Rect2, a: Vector2, b: Vector2) -> float:
	var direction := b - a
	var low := 0.0
	var high := 1.0
	var checks: Array[Vector2] = [
		Vector2(-direction.x, a.x - area.position.x),
		Vector2(direction.x, area.end.x - a.x),
		Vector2(-direction.y, a.y - area.position.y),
		Vector2(direction.y, area.end.y - a.y),
	]
	for check in checks:
		if is_zero_approx(check.x):
			if check.y < 0.0:
				return -1.0
			continue
		var t := check.y / check.x
		if check.x < 0.0:
			low = maxf(low, t)
		else:
			high = minf(high, t)
		if low > high:
			return -1.0
	return low
