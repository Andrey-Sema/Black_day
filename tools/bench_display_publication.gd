extends SceneTree
## Measures native display_state only, without Godot projection, rendering or FPS.
## Usage: godot --headless --path . -s res://tools/bench_display_publication.gd
##   -- [--samples=200] [--count=100,1000,2500] [--moving]
## Compare the same build settings, fixture counts and hash lines with the baseline library.
const GEN: int = 71318


func _initialize() -> void:
	var count := PackedInt32Array([100, 1000, 2500])
	var samples := 200
	var moving := "--moving" in OS.get_cmdline_user_args()
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--count="):
			count.clear()
			for part: String in arg.trim_prefix("--count=").split(","):
				count.append(part.to_int())
		elif arg.begins_with("--samples="):
			samples = arg.trim_prefix("--samples=").to_int()
	if count.is_empty() or samples < 1 or samples > 1000:
		quit(2)
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	for n: int in count:
		if n < 2 or n > 2500 or not _measure(db, n, samples, moving):
			quit(2)
			return
	quit()


## Fixture: distinct squads on both sides of the familiar test-siege field.
static func fixture(db: GameDB, count: int) -> Array:
	var spawns: Array = []
	var remaining := count
	var squad_size := db.get_unit(&"militia").squad_size
	while remaining > 0:
		var squad := spawns.size()
		var ordinal := squad / 2
		var team := squad % 2
		var pos := Vector2(
			(200.0 if team == 0 else 2200.0) + 45.0 * (ordinal % 12), 40.0 + 35.0 * (ordinal / 12)
		)
		var n := mini(remaining, squad_size)
		spawns.append([&"militia", team, pos, n])
		remaining -= n
	return spawns


func _state(owner: SiegeSession) -> Dictionary:
	var packet: Dictionary = owner._native.call(&"display_state", GEN)
	return packet


func _sha(packet: Dictionary) -> String:
	var hash := HashingContext.new()
	hash.start(HashingContext.HASH_SHA256)
	hash.update(var_to_bytes(packet))
	return hash.finish().hex_encode()


func _measure(db: GameDB, count: int, samples: int, moving: bool) -> bool:
	var owner := SiegeSession.start(db, 71, GEN, fixture(db, count), 400, true)
	if owner == null:
		print("refused publication fixture %d" % count)
		return false
	var opened: bool = owner._native.call(&"display_open", GEN)
	if not opened:
		return false
	var initial := _state(owner)
	var actors: PackedFloat64Array = initial.get("actors", PackedFloat64Array())
	if actors.size() != count * 23:
		return false
	print("proof count=%d tick=0 sha256=%s" % [count, _sha(initial)])
	if not owner.step():
		return false
	print("proof count=%d tick=1 sha256=%s" % [count, _sha(_state(owner))])
	var clocks := _timed_samples(owner, samples, moving)
	if clocks.is_empty():
		return false
	clocks.sort()
	print(
		(
			"count=%d mode=%s median/p95=%.2f/%.2f us per publication"
			% [
				count,
				"successive_ticks" if moving else "same_tick",
				clocks[clocks.size() / 2],
				clocks[mini(clocks.size() - 1, int(clocks.size() * 0.95))]
			]
		)
	)
	return true


func _timed_samples(owner: SiegeSession, samples: int, moving: bool) -> PackedFloat64Array:
	for i: int in 20:
		var packet := _state(owner)
		if packet.is_empty():
			return PackedFloat64Array()
	var clocks := PackedFloat64Array()
	var batch := 1 if moving else 10
	for i: int in samples:
		if moving and not owner.step():
			return PackedFloat64Array()
		var started := Time.get_ticks_usec()
		var packet: Dictionary = {}
		for j: int in batch:
			packet = _state(owner)
		clocks.append(float(Time.get_ticks_usec() - started) / batch)
		if packet.is_empty():
			return PackedFloat64Array()
		if moving:
			var events: Dictionary = owner._native.call(&"display_events", GEN)
			var ack: bool = owner._native.call(&"display_ack", GEN, events.get("through"))
			if not ack:
				return PackedFloat64Array()
	return clocks
