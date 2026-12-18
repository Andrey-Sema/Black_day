extends SceneTree
## Paired crowd grid benchmark with 1,200 soldiers. Alternate order, discard 100 warmup pairs.
## godot --headless -s res://tools/profile_talk_grid.gd


func _initialize() -> void:
	var feet: Dictionary[int, Vector2] = {}
	for i in 1200:
		feet[i] = Vector2(12 + (i % 48) * 20, 18 + floori(i / 48.0) * 21)
	var bounds := Rect2(10, 10, 940, 520)
	var canvas := Transform2D.IDENTITY
	var before := PackedInt64Array()
	var after := PackedInt64Array()
	for i in 700:
		canvas.origin.x = 6.0 * sin(i * 0.15)
		var results: Array[Dictionary] = []
		for j in 2:
			var fast := (i + j) % 2 == 1
			var begin := Time.get_ticks_usec()
			var crowd: Dictionary[Vector2i, bool]
			var height := TalkView.HEAD * canvas.y.length()
			if fast:
				crowd = TalkLayout.crowd_cells(feet, canvas, bounds, height)
			else:
				crowd = {}
				for foot: Vector2 in feet.values():
					var pos := canvas * foot
					if bounds.has_point(pos):
						crowd[TalkLayout.cell_of(pos - Vector2(0, height * 0.35))] = true
						crowd[TalkLayout.cell_of(pos - Vector2(0, height * 0.7))] = true
			var elapsed := Time.get_ticks_usec() - begin
			results.append(crowd)
			if i >= 100:
				if fast:
					after.append(elapsed)
				else:
					before.append(elapsed)
		if results[0] != results[1]:
			quit(1)
			return
	before.sort()
	after.sort()
	print(
		"DENSE pairs=600 equal=700 p50_us=",
		before[299],
		"/",
		after[299],
		" p95_us=",
		before[569],
		"/",
		after[569]
	)
	quit()
