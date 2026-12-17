class_name CampaignWideWalls
extends RefCounted
## One-way conversion of pre-micro-module campaigns. Coordinates stay in the same field.


static func is_march(catalog: SiegeCatalog, count: int) -> bool:
	var wide := roundi(catalog.number("march_sections"))
	return count == wide or count == wide * 2


static func wide_march(catalog: SiegeCatalog, fort: Dictionary) -> bool:
	var walls: Variant = fort.get("walls")
	return walls is Array and (walls as Array).size() == roundi(catalog.number("march_sections"))


static func count_sections(fort: Dictionary) -> int:
	var front: Array = fort.get("walls", [])
	var ring: Array = fort.get("perimeter", [])
	return front.size() + ring.size()


static func for_geometry(siege: SiegeBattle, data: Dictionary) -> Dictionary:
	if (
		siege.fortress.ring != null
		and wide_march(siege.catalog, data)
		and siege.fortress.segments.size() != (data["walls"] as Array).size()
	):
		return upgrade(siege, data)
	return data


static func upgrade(siege: SiegeBattle, old: Dictionary) -> Dictionary:
	var wall := siege.fortress
	var health: Array = old["walls"]
	var count := health.size()
	var had_ring := old.has("perimeter")
	var levels: Dictionary = old.get("wall_levels", {})
	var old_towers: Dictionary = old["towers"]
	var before_towers := _integrated_hp(siege, old_towers, count)
	var data := old.duplicate(true)
	var walls: Array[int] = []
	var upgrades: Dictionary = {}
	var bonus := roundi(siege.catalog.number("wall_upgrade_hp"))
	for module in wall.segments:
		var i := module.index / 2
		if module.gate and not had_ring:
			i = count / 2  # the original single gate controls both successors
		var reinforced := levels.has(str(i))
		var from := _hp(siege, _gate(i, count, had_ring)) + (bonus if reinforced else 0)
		from += DataConvert.to_int(before_towers.get(i, 0))
		var to := module.max_hp
		if reinforced and not module.gate:
			to += bonus
			upgrades[str(module.index)] = 2
		walls.append(_scaled(health[i], from, to))
	if had_ring:
		data["perimeter"] = _perimeter(siege, old["perimeter"] as Array)
	else:
		CampaignPerimeter.snapshot(siege, data)
	var emplacements := plan(siege, old, walls)
	data["traps"] = emplacements["traps"]
	data["towers"] = emplacements["towers"]
	for row: Dictionary in (data["towers"] as Dictionary).values():
		if DataConvert.to_bool(row.get("in_wall")):
			var module := wall.section_at(DataConvert.to_float(row["site"]))
			var hp := siege.catalog.towers[StringName(str(row["kind"]))].hp
			var full := module.max_hp + (bonus if upgrades.has(str(module.index)) else 0)
			walls[module.index] = _scaled(walls[module.index], full, full + hp)
	data["walls"] = walls
	data["wall_levels"] = upgrades
	return data


static func _hp(siege: SiegeBattle, gate: bool) -> int:
	return roundi(siege.catalog.number("gate_hp" if gate else "wall_hp"))


static func _gate(index: int, count: int, ring: bool) -> bool:
	var center := count / 2
	return index in [center - 2, center + 2] if ring else index == center


static func _scaled(value: Variant, from: int, to: int) -> int:
	return roundi(DataConvert.to_float(value) * float(to) / maxf(1.0, float(from)))


static func _perimeter(siege: SiegeBattle, health: Array) -> Array[int]:
	var ring := siege.fortress.ring
	var wide := siege.fortress.segments.size() / 2
	var old_side := (health.size() - wide) / 2
	var result: Array[int] = []
	for i in ring.pieces.size():
		var module := ring.pieces[i]
		var index := ring.old_index(i, old_side)
		var old_gate := index >= old_side and index < old_side + wide
		old_gate = old_gate and _gate(index - old_side, wide, true)
		result.append(_scaled(health[index], _hp(siege, old_gate), module.max_hp))
	return result


static func _old_site(wall: SiegeFortress, key: String, row: Dictionary) -> int:
	if row.has("site"):
		return DataConvert.to_int(row["site"], -1)
	return roundi(wall.bounds.position.y + (float(key.to_int()) + 0.5) * _stride(wall))


static func _stride(wall: SiegeFortress) -> float:
	return 2.0 * wall.bounds.size.y / float(wall.segments.size())


static func _integrated_hp(siege: SiegeBattle, towers: Dictionary, count: int) -> Dictionary:
	var result := {}
	var wall := siege.fortress
	for key: String in towers:
		var row: Dictionary = towers[key]
		if DataConvert.to_bool(row.get("in_wall")):
			var site := _old_site(wall, key, row)
			var i := clampi(floori((site - wall.bounds.position.y) / _stride(wall)), 0, count - 1)
			result[i] = siege.catalog.towers[StringName(str(row["kind"]))].hp
	return result


## Keep exact free-standing positions where possible; integrated towers snap to intact masonry.
static func plan(siege: SiegeBattle, raw: Dictionary, health: Array = []) -> Dictionary:
	var towers := {}
	var traps := {}
	var wall := siege.fortress
	var old_towers: Dictionary = raw["towers"]
	var keys: Array = old_towers.keys()
	keys.sort_custom(
		func(a: String, b: String) -> bool:
			return (
				_old_site(wall, a, old_towers[a] as Dictionary)
				< _old_site(wall, b, old_towers[b] as Dictionary)
			)
	)
	var pending: Array[String] = []
	for key: String in keys:
		var row: Dictionary = old_towers[key]
		var site := _old_site(wall, key, row)
		if DataConvert.to_bool(row.get("in_wall")) or not _site_valid(wall, site, towers, health):
			pending.append(key)
		else:
			_store_tower(towers, row.duplicate(true), site)
	for key in pending:
		var row: Dictionary = (old_towers[key] as Dictionary).duplicate(true)
		var old_site := _old_site(wall, key, row)
		var integrated := DataConvert.to_bool(row.get("in_wall"))
		var site := _nearest_tower_site(wall, old_site, towers, health, integrated)
		if site < 0 and integrated:
			# Keep the paid ordinary tower if a legal integrated socket no longer exists.
			row.erase("in_wall")
			site = (
				old_site
				if _site_valid(wall, old_site, towers, health)
				else _nearest_tower_site(wall, old_site, towers, health, false)
			)
		if site >= 0:
			_store_tower(towers, row, site)

	var old_traps: Dictionary = raw["traps"]
	for key: String in old_traps:
		var target := key.to_int() * 2
		if wall.segments[target].gate:
			target += 1
		traps[str(target)] = old_traps[key]
	return {"towers": towers, "traps": traps, "works": raw.get("works", {})}


static func _store_tower(towers: Dictionary, row: Dictionary, site: int) -> void:
	row["site"] = site
	towers[str(site)] = row


static func _site_valid(wall: SiegeFortress, site: int, placed: Dictionary, hp: Array) -> bool:
	var module := wall.section_at(site)
	if (
		(not hp.is_empty() and DataConvert.to_int(hp[module.index]) == 0)
		or site < wall.bounds.position.y + SiegeBattle.TOWER_MARGIN
		or site > wall.bounds.end.y - SiegeBattle.TOWER_MARGIN
	):
		return false
	for key: String in placed:
		if absi(key.to_int() - site) < SiegeBattle.TOWER_SPACING:
			return false
	return true


static func _nearest_tower_site(
	wall: SiegeFortress, original: int, placed: Dictionary, hp: Array, integrated: bool
) -> int:
	var closest := -1
	var gap := INF
	for module in wall.segments:
		if integrated and module.gate:
			continue
		var site := SiegeBattle.default_site(module)
		var distance := absi(site - original)
		if distance < gap and _site_valid(wall, site, placed, hp):
			closest = site
			gap = distance
	return closest


## Keep terrain posts; remap elevated assignments by their physical run, then reserve legal pairs.
static func roster(state: CampaignState, siege: SiegeBattle, old_side: int) -> void:
	var wall := siege.fortress
	var count := wall.segments.size() / 2
	var taken: Dictionary[int, bool] = {}
	for row in state.roster:
		if not row.has(CampaignDeployment.WALL):
			continue
		var i := DataConvert.to_int(row[CampaignDeployment.WALL], -1)
		var old := wall.segment(_module(i, count, old_side, wall.ring.side_pieces))
		row.erase(CampaignDeployment.MODULES)
		row.erase(CampaignDeployment.SEATS)
		row.erase(CampaignDeployment.WALL)
		if old == null:
			continue
		var fit := DataConvert.to_int(row.get("fit"))
		var choice := WallPlaces.plan_modules(wall, old.index, fit, taken, true)
		if choice.is_empty() or not wall.same_run(old, wall.segment(choice[0])):
			continue  # keep the squad safely in the courtyard rather than assigning an invalid post
		row[CampaignDeployment.WALL] = choice[0]
		row[CampaignDeployment.MODULES] = Array(choice)
		for id in choice:
			taken[id] = true


static func _module(index: int, wide: int, old_side: int, narrow_side: int) -> int:
	if index < 0 or index < wide:
		return index * 2
	if old_side <= 0 or index >= wide * 2 + old_side * 2:
		return -1
	var local := index - wide
	var base := wide * 2
	if local < old_side:
		return base + local * narrow_side / old_side
	local -= old_side
	if local < wide:
		return base + narrow_side + local * 2
	return base + narrow_side + wide * 2 + (local - wide) * narrow_side / old_side
