class_name BarracksDrill
extends RefCounted
## One barracks drill per defense, independent of the number of barracks. Choose the opening
## roster by class, tier and stable roster ID, not by UI or replay row order.


static func select_squads(db: GameDB, roster: Array) -> PackedInt32Array:
	var eligible: Array[Vector3i] = []
	for row: Dictionary in roster:
		if DataConvert.to_int(row.get("fit")) <= 0:
			continue
		var kind := StringName(str(row.get("kind")))
		if not db.has_unit(kind):
			continue
		var def := db.get_unit(kind)
		var priority := group(def)
		if priority >= 0:
			eligible.append(Vector3i(priority, def.tier, DataConvert.to_int(row.get("id"))))
	eligible.sort_custom(
		func(a: Vector3i, b: Vector3i) -> bool:
			return a.x < b.x if a.x != b.x else (a.y < b.y if a.y != b.y else a.z < b.z)
	)
	var ids := PackedInt32Array()
	for index in mini(eligible.size(), db.rules.buildings.barracks_drill_squads):
		ids.append(eligible[index].z)
	return ids


static func group(def: UnitDef) -> int:
	if def.has_tag(&"hero") or def.has_tag(&"specialist"):
		return -1
	if def.has_tag(&"cavalry"):
		return 1
	if def.branch == &"shooters":
		return 2
	if def.has_tag(&"infantry") and not def.is_ranged():
		return 0
	return -1


static func apply(rules: BuildingRules, squad: SimSquad) -> void:
	var drill := SquadDrill.ensure(squad)
	drill.flat_damage += rules.barracks_drill_damage
	drill.armor += rules.barracks_drill_armor
