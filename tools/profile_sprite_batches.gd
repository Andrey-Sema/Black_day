extends SceneTree
## CPU cost of a tick followed by five interpolated frames, including camera culling.
## godot --headless --path . -s res://tools/profile_sprite_batches.gd

const VIEW := Rect2(-1000, -500, 2000, 1000)
const AWAY := Rect2(5000, 5000, 2000, 1000)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var enabled := NativeBridge.enabled
	for use_native: bool in [true, false]:
		NativeBridge.enabled = enabled and use_native
		var art := SoldierArt.new()
		root.add_child(art)
		var world := SimWorld.new(db, 9, VIEW)
		var def := db.get_unit(&"swordsman")
		for i in SoldierArt.CORPSES:
			world.corpses.append(SimCorpse.new(Vector2(i, 50), def, i % 2, 0))
		_sample(art, world, "bodies", VIEW)
		for kind: StringName in [&"swordsman", &"pikeman", &"arquebusier", &"gendarme"]:
			world.spawn_squad(kind, 0, Vector2.ZERO, Vector2.RIGHT)
		_sample(art, world, "mixed", VIEW)
		_sample(art, world, "empty", AWAY)
		world.corpses.clear()
		_sample(art, world, "living", VIEW)
		art.free()
	NativeBridge.enabled = enabled
	quit()


func _sample(art: SoldierArt, world: SimWorld, label: String, view: Rect2) -> void:
	var times := PackedInt64Array()
	var total := 0
	for i in range(-120, 1800):
		if i % 6 == 0:
			world.tick += 1
		var start := Time.get_ticks_usec()
		art.render(world, posmod(i, 6) / 6.0, view, 1.0 / 120.0)
		var elapsed := Time.get_ticks_usec() - start
		if i >= 0:
			times.append(elapsed)
			total += elapsed
	times.sort()
	print(
		(
			"native=%s %s units=%d mean=%.2f us p95=%d"
			% [art.is_native(), label, art.drawn.size(), float(total) / times.size(), times[1710]]
		)
	)
