class_name CampaignFort
extends RefCounted


static func field_for(db: GameDB, fort: Dictionary) -> Rect2:
	var walls: Variant = fort.get("walls")
	if walls is Array and (walls as Array).size() == roundi(db.siege.number("march_sections")):
		return db.siege.march_field()
	return BattleSetup.FIELD


static func snapshot(siege: SiegeBattle) -> Dictionary:
	var walls: Array[int] = []
	var towers := {}
	var traps := {}
	for section in siege.fortress.segments:
		walls.append(section.hp)
		var tower: SiegeTower = siege.towers.get(section.index)
		if tower != null and tower.hp > 0:
			towers[str(section.index)] = {
				"kind": String(tower.profile.id),
				"level": tower.level,
				"branch": int(tower.branch),
				"hp": tower.hp
			}
		var trap: SiegeTrap = siege.traps.get(section.index)
		if trap != null and not trap.spent:
			traps[str(section.index)] = String(trap.profile.id)
	return {"walls": walls, "towers": towers, "traps": traps, "warehouse": siege.powder_hp}


static func restore(siege: SiegeBattle, data: Dictionary) -> void:
	siege.towers.clear()
	siege.traps.clear()
	siege.powder_hp = DataConvert.to_int(data["warehouse"])
	var walls: Array = data["walls"]
	var towers: Dictionary = data["towers"]
	var traps: Dictionary = data["traps"]
	for section in siege.fortress.segments:
		var key := str(section.index)
		section.hp = DataConvert.to_int(walls[section.index])
		if towers.has(key):
			var row: Dictionary = towers[key]
			_restore_tower(siege, section.index, row)
		if traps.has(key):
			siege.build_trap(section.index, StringName(str(traps[key])))


static func _restore_tower(siege: SiegeBattle, section: int, row: Dictionary) -> void:
	siege.build_tower(section, StringName(str(row["kind"])))
	var tower: SiegeTower = siege.towers.get(section)
	if tower == null:
		return
	tower.level = DataConvert.to_int(row["level"], 1)
	tower.branch = DataConvert.to_int(row["branch"]) as SiegeTower.Branch
	tower.hp = clampi(DataConvert.to_int(row["hp"]), 1, tower.max_hp(siege.catalog))


static func change(
	state: CampaignState, db: GameDB, action: SiegeCommand.Action, section: int, profile: StringName
) -> String:
	if not state.can_manage():
		return "Fortification work is available in the morning and at night."
	var siege := SiegeBattle.new(db.siege, field_for(db, state.fort))
	restore(siege, state.fort)
	if section < 0 or section >= siege.fortress.segments.size():
		return "Choose a wall section."
	var wall := siege.fortress.segments[section]
	var tower: SiegeTower = siege.towers.get(section)
	var trap: SiegeTrap = siege.traps.get(section)
	var economy := db.rules.economy
	var cost := cost_of(economy, action)
	if cost <= 0:
		return "This order needs an active battle."
	if state.gold < cost:
		return "This work costs %d gold." % cost
	if state.has_trial(CampaignState.Trial.BARE_WALLS) and action != SiegeCommand.Action.REPAIR:
		if action != SiegeCommand.Action.BUILD_TRAP:
			return "Challenge: no new towers or upgrades."
	match action:
		SiegeCommand.Action.REPAIR:
			if (
				wall.hp == wall.max_hp
				and (tower == null or tower.hp == tower.max_hp(siege.catalog))
			):
				return "This section is already repaired."
			var amount := economy.repair_amount
			if state.keep_rules != null:
				amount = amount * (100 + KeepWorks.repair_bonus(state.keep_rules, state.keep)) / 100
			wall.repair(amount)
			siege.repair_tower(wall, amount, 0)
		SiegeCommand.Action.BUILD_TOWER:
			if wall.hp == 0 or tower != null or not siege.catalog.towers.has(profile):
				return "A tower needs a free slot on a standing section."
			siege.build_tower(section, profile)
		SiegeCommand.Action.BUILD_TRAP:
			if trap != null or not siege.catalog.traps.has(profile):
				return "A trap needs a free slot."
			if profile == &"mine" and state.powder < economy.powder_per_mine:
				return "Keep at least %d powder to detonate a mine." % economy.powder_per_mine
			siege.build_trap(section, profile)
		_:
			var branch := (
				SiegeTower.Branch.POWER
				if action == SiegeCommand.Action.UPGRADE_POWER
				else SiegeTower.Branch.RANGE
			)
			if (
				tower == null
				or tower.level >= 3
				or tower.branch not in [SiegeTower.Branch.NONE, branch]
			):
				return "This upgrade is unavailable."
			tower.upgrade(branch, siege.catalog)
	state.pay("fort", cost)
	state.fort = snapshot(siege)
	return ""


## Repairs every damaged wall section and tower as far as gold allows. Returns a notice.
static func repair_all(state: CampaignState, db: GameDB) -> String:
	var before := state.gold
	var sections := (state.fort.get("walls", []) as Array).size()
	var progress := true
	while progress:
		progress = false
		for section in sections:
			if change(state, db, SiegeCommand.Action.REPAIR, section, &"").is_empty():
				progress = true
	var spent := before - state.gold
	return "Repairs done for %d gold." % spent if spent > 0 else "Nothing needs repair."


## Gold price of fortification work between battles (0: not available outside a battle).
static func cost_of(economy: RulesCatalog.Economy, action: SiegeCommand.Action) -> int:
	match action:
		SiegeCommand.Action.REPAIR:
			return economy.repair_cost
		SiegeCommand.Action.BUILD_TOWER:
			return economy.tower_cost
		SiegeCommand.Action.BUILD_TRAP:
			return economy.trap_cost
		SiegeCommand.Action.UPGRADE_POWER, SiegeCommand.Action.UPGRADE_RANGE:
			return economy.upgrade_cost
	return 0
