class_name CampaignPerimeter
extends RefCounted
## Save/restore for the fixed ring independent of the existing frontage and player works.


static func snapshot(siege: SiegeBattle, data: Dictionary) -> void:
	if siege.fortress.ring != null:
		var perimeter: Array[int] = []
		var levels: Dictionary = data.get("wall_levels", {})
		for piece in siege.fortress.ring.pieces:
			perimeter.append(piece.hp)
			if piece.level == 2 and siege.fortress.west_field:
				levels[str(piece.index)] = 2
		data["perimeter"] = perimeter
		data["wall_levels"] = levels


## A pre-ring march save stored a single gate in the middle of the same 13 front sections.
static func legacy_gate_index(siege: SiegeBattle, fort: Dictionary) -> int:
	if (
		siege.fortress.ring == null
		or fort.has("perimeter")
		or siege.fortress.segments.size() != roundi(siege.catalog.number("march_sections"))
	):
		return -1
	return siege.fortress.segments.size() / 2


static func restore(siege: SiegeBattle, data: Dictionary) -> void:
	_restore_frontage(
		siege,
		data["walls"] as Array,
		data.get("wall_levels", {}) as Dictionary,
		legacy_gate_index(siege, data)
	)
	var perimeter: Variant = data.get("perimeter")
	if siege.fortress.ring != null and perimeter is Array:
		var health: Array = perimeter
		var ring := siege.fortress.ring
		var legacy := (
			CampaignWideWalls.wide_march(siege.catalog, data)
			and health.size() == ring.legacy_size()
		)
		if legacy or health.size() == ring.pieces.size():
			var levels: Dictionary = data.get("wall_levels", {})
			for i in ring.pieces.size():
				var piece := ring.pieces[i]
				var index := ring.old_index(i) if legacy else i
				if not legacy and not piece.gate and levels.has(str(piece.index)):
					piece.reinforce(roundi(siege.catalog.number("wall_upgrade_hp")))
				piece.hp = clampi(DataConvert.to_int(health[index]), 0, piece.max_hp)


## Preserve the percentage of remaining masonry when a legacy front section changes role.
static func _restore_frontage(
	siege: SiegeBattle, walls: Array, levels: Dictionary, legacy_gate: int
) -> void:
	var bonus := roundi(siege.catalog.number("wall_upgrade_hp"))
	for section in siege.fortress.segments:
		var reinforced := levels.has(str(section.index))
		if reinforced and not section.gate:
			section.reinforce(bonus)
		var hp := DataConvert.to_int(walls[section.index])
		if legacy_gate >= 0 and section.gate != (section.index == legacy_gate):
			var old_type := "gate_hp" if section.index == legacy_gate else "wall_hp"
			var old_max := roundi(siege.catalog.number(old_type)) + (bonus if reinforced else 0)
			hp = roundi(float(hp) * section.max_hp / maxf(1.0, old_max))
		section.hp = clampi(hp, 0, section.max_hp)


## New west curtain modules share the existing level map. Legacy ring shapes never did.
static func can_save_level(siege: SiegeBattle, data: Dictionary, index: int) -> bool:
	return (
		siege.fortress.west_field
		and data.has("perimeter")
		and not CampaignWideWalls.wide_march(siege.catalog, data)
		and siege.fortress.west_section(index)
	)


static func level_bonus(siege: SiegeBattle, data: Dictionary, index: int) -> int:
	var levels: Dictionary = data.get("wall_levels", {})
	return roundi(siege.catalog.number("wall_upgrade_hp")) if levels.has(str(index)) else 0


static func change(
	state: CampaignState, siege: SiegeBattle, piece: SiegeSegment, action: SiegeCommand.Action
) -> String:
	if action == SiegeCommand.Action.UPGRADE_WALL:
		return _reinforce(state, siege, piece)
	if action != SiegeCommand.Action.REPAIR:
		return "Choose a wall section."
	if not siege.needs_repair(piece):
		return "This section is already repaired."
	var cost := Doctrine.discount(
		state, "repair_percent", CampaignFort.repair_price(state.economy, piece)
	)
	if state.gold < cost:
		return "This work costs %d gold." % cost
	state.pay("fort", cost)
	CampaignTowerRepair.mend_section(state, siege, piece)
	CampaignFort.store(state, siege)
	return ""


static func _reinforce(state: CampaignState, siege: SiegeBattle, piece: SiegeSegment) -> String:
	var wall := siege.fortress
	if (
		not wall.west_field
		or not wall.west_section(piece.index)
		or piece.gate
		or piece.captured
		or piece.hp <= 0
		or piece.level >= 2
	):
		return "This wall cannot be reinforced."
	var cost := state.economy.wall_upgrade_cost
	if state.gold < cost:
		return "This work costs %d gold." % cost
	piece.reinforce(roundi(siege.catalog.number("wall_upgrade_hp")))
	state.pay("fort", cost)
	CampaignFort.store(state, siege)
	return ""
