extends SceneTree
## Exercise the real UiIcons.officer API for all 16 marketed captain looks, pushing their
## resting state after they have been offered. Reports retained resource payload, not VRAM,
## and synchronous CPU-side request duration, not game FPS or a measurement on Android.
## godot --headless --path . -s res://tools/bench_officer_portrait_sources.gd
## For a Compatibility renderer, leave out --headless and use --rendering-method gl_compatibility.

const MODES: Array[bool] = [false, true, true, false]


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var expected: PackedStringArray
	var source_count := ArmySpriteCatalog.OFFICER_KINDS.size()
	for paired in MODES:
		UiIcons._cache.clear()
		ArmySpriteCatalog._portraits.clear()
		ArmySpriteCatalog._pairs.clear()
		UiIcons._copy_officer_pair = paired
		await process_frame
		if not _retained().is_empty():
			printerr("Source atlases leaked from another block")
			quit(1)
			return
		var standing := _request(false)
		var first := _retained()
		var first_icons := _icon_bytes()
		var resting := _request(true)
		var pinned := _retained()
		var payload := _payload(pinned)
		var icon_bytes := _icon_bytes()
		var proofs: PackedStringArray = standing["proofs"]
		var rest_proofs: PackedStringArray = resting["proofs"]
		proofs.append_array(rest_proofs)
		if expected.is_empty():
			expected = proofs
		var count := 0 if paired else source_count
		if proofs != expected or first.size() != count or pinned.size() != count:
			printerr("Portrait hashes or retained sources differed in paired mode: ", paired)
			quit(1)
			return
		print(
			(
				"pair=%s: retained after offering/resting %d/%d; source %d B; icons %d/%d B"
				% [
					paired,
					first.size(),
					pinned.size(),
					payload,
					first_icons,
					icon_bytes,
				]
			)
		)
		print("  standing %s; resting %s" % [_times(standing), _times(resting)])
	print("proof: %d exact pixel hashes in each arm, 0 errors" % expected.size())
	quit()


static func _request(resting: bool) -> Dictionary:
	var hashes := PackedStringArray()
	var clocks := PackedInt64Array()
	for name in ArmySpriteCatalog.OFFICER_KINDS:
		var episcopal := name == &"bishop"
		var kind := &"garrison" if episcopal else name
		var start := Time.get_ticks_usec()
		var icon := UiIcons.officer(kind, episcopal, resting)
		clocks.append(Time.get_ticks_usec() - start)
		var image := icon.get_image()
		var hash := HashingContext.new()
		hash.start(HashingContext.HASH_SHA256)
		hash.update(var_to_bytes([image.get_size(), image.get_format(), image.get_data()]))
		hashes.append(hash.finish().hex_encode())
	return {"proofs": hashes, "clocks": clocks}


static func _retained() -> PackedStringArray:
	var paths := PackedStringArray()
	for name in ArmySpriteCatalog.OFFICER_KINDS:
		var path := "%splayer_%s_atlas.png" % [ArmySpriteCatalog.OFFICER_ROOT, name]
		if ResourceLoader.has_cached(path):
			paths.append(path)
	return paths


static func _payload(paths: PackedStringArray) -> int:
	var bytes := 0
	for path in paths:
		var texture := load(path) as Texture2D
		bytes += texture.get_image().get_data_size()
	return bytes


static func _icon_bytes() -> int:
	var bytes := 0
	for icon: Texture2D in UiIcons._cache.values():
		bytes += icon.get_image().get_data_size()
	return bytes


static func _times(result: Dictionary) -> String:
	var clocks: PackedInt64Array = result["clocks"]
	clocks.sort()
	var count := clocks.size()
	var median := float(clocks[(count - 1) / 2] + clocks[count / 2]) / 2000.0
	var p95 := float(clocks[roundi(float(count - 1) * 0.95)]) / 1000.0
	return "%.3f/%.3f ms p50/p95 (%d distinct looks)" % [median, p95, count]
