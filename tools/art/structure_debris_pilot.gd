extends SceneTree
## Export exact poses for each quality level and material mix (offline montage).
## A separate mode measures bounded CPU-only snapshot work, not GPU/FPS.

const FRAME_RATE: int = 24
const FRAMES: int = 90
const HIT_FRAMES := [6, 30, 54]
const MATERIALS: Array[StructureDamageWatch.Surface] = [
	StructureDamageWatch.Surface.STONE_TIMBER,
	StructureDamageWatch.Surface.TIMBER_GLASS,
	StructureDamageWatch.Surface.STONE_GLASS
]


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var path := ""
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--poses="):
			path = arg.trim_prefix("--poses=")
		elif arg == "--bench":
			_bench()
			quit()
			return
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_error("Cannot write the requested --poses path")
		quit(1)
		return
	var groups: Array[Array] = []
	for quality in 3:
		var mixes: Array[Array] = []
		for material in MATERIALS:
			mixes.append(_timeline(StructureDebris.Look.FRACTURE, material, quality))
		groups.append(mixes)
	file.store_string(JSON.stringify(groups))
	file.close()
	var atlas := Image.new()
	var code := atlas.load_svg_from_string(
		FileAccess.get_file_as_string("res://assets/art/vfx/structure_debris.svg")
	)
	if code != OK:
		quit(code)
		return
	quit(atlas.save_png(path.get_basename() + "-atlas.png"))


func _timeline(
	look: StructureDebris.Look, material: StructureDamageWatch.Surface, quality: int
) -> Array:
	var layer := StructureDebris.new()
	root.add_child(layer)
	layer.look = look
	layer.set_level(quality)
	var all: Array[Array] = []
	for frame in FRAMES:
		var strike := HIT_FRAMES.find(frame)
		if strike >= 0:
			var impact := _hit(strike, material)
			layer._trace(impact)
			layer._add_chips(impact)
		var visible: Array[Array] = []
		_poses(layer, visible)
		all.append(visible)
		layer.advance(1.0 / FRAME_RATE, false, Rect2())
	layer.free()
	return all


func _hit(stage: int, material: StructureDamageWatch.Surface) -> StructureDamageWatch.Hit:
	var impact := StructureDamageWatch.Hit.new()
	impact.key = 1
	impact.seed = 20023 + stage * 241
	impact.foot = Vector2.ZERO
	impact.away = Vector2(0.42, 0.91).normalized()
	impact.height = 98.0 if material == StructureDamageWatch.Surface.STONE_GLASS else 40.0
	impact.surface = material
	impact.force = [0.4, 0.74, 1.0][stage]
	impact.collapsed = stage == 2
	return impact


func _poses(layer: StructureDebris, out: Array[Array]) -> void:
	for mark: StructureDebris.Mark in layer._marks.values():
		var place := StructureDebris.mark_box(mark.at, mark.strength, layer.level)
		out.append(
			_stamp(
				place,
				StructureDebris.mark_source(mark.surface, layer.level),
				StructureDebris.mark_tint(mark.strength),
				true
			)
		)
	for chip in layer._chips:
		var age := layer._clock - chip.birth
		var place := StructureDebris.chip_bounds(chip, chip.point(age), age)
		out.append(
			_stamp(
				place,
				StructureDebris.chip_source(chip, age),
				StructureDebris.chip_tint(chip, age),
				false
			)
		)


func _stamp(destination: Rect2, source: Rect2, tint: Color, ground: bool) -> Array:
	return [
		destination.position.x,
		destination.position.y,
		destination.size.x,
		destination.size.y,
		source.position.x,
		source.position.y,
		source.size.x,
		source.size.y,
		tint.a,
		tint.r,
		ground
	]


func _bench() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var world := SimWorld.new(db, 82, BattleSetup.FIELD)
	world.siege = SiegeBattle.new(db.siege, BattleSetup.FIELD)
	for i in 160:
		var point := Vector2(100.0 + float(i % 40) * 40.0, 120.0 + float(i / 40) * 95.0)
		world.siege.works.buildings.append(SiegeBuilding.new("house", point, 200))
	var layer := StructureDebris.new()
	root.add_child(layer)
	for quality: int in [0, 1, 2, 2, 1, 0]:
		var result := _bench_pass(layer, world, quality)
		print(JSON.stringify(result))
	layer.free()


func _bench_pass(layer: StructureDebris, world: SimWorld, quality: int) -> Dictionary:
	layer.reset()
	layer.set_level(quality)
	world.tick = 0
	for building in world.siege.works.buildings:
		building.hp = 200
	var samples := PackedInt64Array()
	var chip_peak := 0
	var marks_peak := 0
	var view := Rect2(0.0, 0.0, 1800.0, 800.0)
	for tick in 1300:
		world.tick += 1
		for i in 6:
			var building := world.siege.works.buildings[(tick * 7 + i * 13) % 160]
			building.hp = 200 if building.hp < 30 else building.hp - 27
		var start := Time.get_ticks_usec()
		layer.collect(world, view)
		layer.advance(0.05, false, view)
		var elapsed := Time.get_ticks_usec() - start
		if tick >= 100:
			samples.append(elapsed)
		chip_peak = maxi(chip_peak, layer._chips.size())
		marks_peak = maxi(marks_peak, layer._marks.size())
	samples.sort()
	var total := 0.0
	for sample in samples:
		total += float(sample)
	return {
		"quality": quality,
		"ticks": samples.size(),
		"structures": 160,
		"mean_us": total / samples.size(),
		"p95_us": samples[1139],
		"p99_us": samples[1187],
		"chips_peak": chip_peak,
		"marks_peak": marks_peak
	}
