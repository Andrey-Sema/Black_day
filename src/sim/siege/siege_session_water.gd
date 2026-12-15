extends RefCounted
## Static water and campaign terrain are admitted separately. Never consume a
## weather, AI, event or objective rule that the owner cannot replay.

const MAX_BANKS: int = 8


static func install(world: SimWorld, works: Dictionary) -> bool:
	if not works.has("front") and not works.has("water"):
		return true
	for key: String in ["towers", "machines", "traps", "garrison"]:
		var rows: Variant = works.get(key, [])
		if not rows is Array or not (rows as Array).is_empty():
			return false
	if works.has("front"):
		if works.has("water") or not works.front is Dictionary:
			return false
		var setup: Dictionary = works.front
		for key: Variant in setup:
			if key not in ["terrain", "layout", "weather", "faction", "objective"]:
				return false
		if (
			setup.get("faction") != "barons"
			or setup.get("objective") != "hold"
			or setup.get("weather") != "clear"
		):
			return false
		if (
			setup.get("terrain") not in FactionCatalog.MAPS
			or setup.get("layout", "plain") not in FactionCatalog.LAYOUTS
		):
			return false
		world.front = Battlefront.new(world.db, setup, false)
		world.front.install(world)
		return true
	if not works.water is Array:
		return false
	var boxes: Array = works.water
	if boxes.is_empty() or boxes.size() > MAX_BANKS:
		return false
	var water := FrontWater.new(world.bounds)
	for raw: Variant in boxes:
		if not raw is Rect2:
			return false
		var box: Rect2 = raw
		if not box.is_finite() or not box.has_area() or not world.bounds.encloses(box):
			return false
		water.add_area(box)
	water.install(world)
	return true


static func append(world: SimWorld, rules: PackedFloat64Array) -> void:
	var front := world.front
	if front == null and world.water == null:
		return
	var f := world.db.rules.front
	var weather := world.db.rules.weather
	rules.append_array(
		PackedFloat64Array(
			[
				FactionCatalog.MAPS.find(front.terrain) if front != null else 0,
				FactionCatalog.LAYOUTS.find(front.layout) if front != null else 0,
				world.siege.fortress.gate_index,
				weather.pass_speed,
				weather.ford_speed,
				weather.port_speed,
				f.hill_slope,
				f.hill_speed,
				f.river_near,
				f.river_far,
				f.river_speed,
				f.causeway_half,
				f.palisade_x,
				f.palisade_depth,
				f.palisade_speed
			]
		)
	)
	if world.water != null:
		for area in world.water.areas:
			rules.append_array(
				PackedFloat64Array([area.position.x, area.position.y, area.size.x, area.size.y])
			)
