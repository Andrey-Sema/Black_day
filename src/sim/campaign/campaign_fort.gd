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
	var standing: Array[SiegeTower] = []
	for tower: SiegeTower in siege.towers.values():
		if tower.hp > 0:
			standing.append(tower)
	standing.sort_custom(func(a: SiegeTower, b: SiegeTower) -> bool: return a.site < b.site)
	for tower in standing:
		towers[str(tower.site)] = {
			"kind": String(tower.profile.id),
			"level": tower.level,
			"branch": int(tower.branch),
			"hp": tower.hp,
			"site": tower.site,
		}
	for section in siege.fortress.segments:
		walls.append(section.hp)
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
		section.hp = DataConvert.to_int(walls[section.index])
	# Build in wall order: JSON sorts keys as text ("1088" before "576").
	var sites: Dictionary[int, String] = {}
	for key: String in towers:
		var site := site_of(siege.fortress, key, towers[key] as Dictionary)
		if site >= 0:
			sites[site] = key
	var order := sites.keys()
	order.sort()
	for site: int in order:
		_restore_tower(siege, site, towers[sites[site]] as Dictionary)
	for section in siege.fortress.segments:
		var key := str(section.index)
		if traps.has(key):
			siege.build_trap(section.index, StringName(str(traps[key])))


static func _restore_tower(siege: SiegeBattle, site: int, row: Dictionary) -> void:
	var section := siege.fortress.section_at(site).index
	siege.build_tower(section, StringName(str(row["kind"])), site)
	var tower: SiegeTower = siege.towers.get(site)
	if tower == null:
		return
	tower.level = DataConvert.to_int(row["level"], 1)
	tower.branch = DataConvert.to_int(row["branch"]) as SiegeTower.Branch
	tower.hp = clampi(DataConvert.to_int(row["hp"]), 1, tower.max_hp(siege.catalog))


## Site of tower [param row] saved under [param key]: its "site", or (saves from before
## towers stood anywhere on the wall) the middle of wall section [param key]; -1 when it
## names no place on [param wall].
static func site_of(wall: SiegeFortress, key: String, row: Dictionary) -> int:
	if row.has("site"):
		var raw: Variant = row["site"]
		if not (raw is int or raw is float) or str(DataConvert.to_int(raw)) != key:
			return -1
		var site := DataConvert.to_int(raw)
		var field := wall.bounds
		var inside := site >= field.position.y and site <= field.end.y
		return site if inside else -1
	if not key.is_valid_int() or key != str(key.to_int()):
		return -1
	var index := key.to_int()
	if index < 0 or index >= wall.segments.size():
		return -1
	return SiegeBattle.default_site(wall.segments[index])


## Pays for fortification [param action] on wall [param section]; a tower is built at
## [param site] (field y along the wall, -1: the middle of the section). Returns a notice.
static func change(
	state: CampaignState,
	db: GameDB,
	action: SiegeCommand.Action,
	section: int,
	profile: StringName,
	site: int = -1
) -> String:
	if not state.can_manage():
		return "Fortification work is available in the morning and at night."
	var siege := SiegeBattle.new(db.siege, field_for(db, state.fort))
	restore(siege, state.fort)
	if section < 0 or section >= siege.fortress.segments.size():
		return "Choose a wall section."
	var wall := siege.fortress.segments[section]
	if site >= 0 and siege.fortress.section_at(site).index != section:
		return "Choose a wall section."
	var spot := site if site >= 0 else SiegeBattle.default_site(wall)
	var tower := siege.tower_near(site) if site >= 0 else siege.tower_on(section)
	var trap: SiegeTrap = siege.traps.get(section)
	var economy := db.rules.economy
	var cost := cost_of(economy, action, _profile(siege.catalog, action, profile))
	if cost <= 0:
		if action == SiegeCommand.Action.BUILD_TOWER:
			return "Choose a tower."
		if action == SiegeCommand.Action.BUILD_TRAP:
			return "A trap needs a free slot."
		return "This order needs an active battle."
	if state.gold < cost:
		return "This work costs %d gold." % cost
	if state.has_trial(CampaignState.Trial.BARE_WALLS) and action != SiegeCommand.Action.REPAIR:
		if action != SiegeCommand.Action.BUILD_TRAP:
			return "Challenge: no new towers or upgrades."
	match action:
		SiegeCommand.Action.REPAIR:
			if not siege.needs_repair(wall):
				return "This section is already repaired."
			var amount := economy.repair_amount
			if state.keep_rules != null:
				amount = amount * (100 + KeepWorks.repair_bonus(state.keep_rules, state.keep)) / 100
			wall.repair(amount)
			siege.repair_tower(wall, amount, 0)
		SiegeCommand.Action.BUILD_TOWER:
			if not siege.catalog.towers.has(profile):
				return "Choose a tower."
			var blocker := siege.tower_blocker(spot)
			if blocker == SiegeBattle.TOO_CLOSE:
				return "Towers need room: this spot is too close to another tower."
			if not blocker.is_empty():
				return "A tower needs a standing section of the wall."
			siege.build_tower(section, profile, spot)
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


## The towers and traps of [param fort] as a plan for rebuild().
static func plan_of(fort: Dictionary) -> Dictionary:
	return {
		"towers": (fort.get("towers", {}) as Dictionary).duplicate(true),
		"traps": (fort.get("traps", {}) as Dictionary).duplicate(true),
	}


## Buys again the towers, upgrades and traps of the campaign's fort_plan that the keep lacks,
## in wall order, until gold runs out. A spot taken by another tower is left as it is.
## Returns a notice.
static func rebuild(state: CampaignState, db: GameDB) -> String:
	var towers: Dictionary = state.fort_plan.get("towers", {})
	var traps: Dictionary = state.fort_plan.get("traps", {})
	if towers.is_empty() and traps.is_empty():
		return "There is nothing to fortify as before."
	if not state.can_manage():
		return "Fortification work is available in the morning and at night."
	var before := state.gold
	var keys := towers.keys()
	keys.sort_custom(func(a: String, b: String) -> bool: return a.to_int() < b.to_int())
	var broke := false
	for key: String in keys:
		if not _rebuild_tower(state, db, towers[key] as Dictionary):
			broke = true
			break
	keys = traps.keys()
	keys.sort_custom(func(a: String, b: String) -> bool: return a.to_int() < b.to_int())
	for key: String in keys:
		var kind := StringName(str(traps[key]))
		var trap: SiegeProfile = db.siege.traps.get(kind)
		if broke or (trap != null and state.gold < trap.cost):
			broke = true
			break
		change(state, db, SiegeCommand.Action.BUILD_TRAP, key.to_int(), kind)
	var spent := before - state.gold
	if spent == 0:
		return "Not enough gold." if broke else "The keep already stands as before."
	return "Fortified as before for %d gold." % spent


## Builds and upgrades the planned tower [param row]. False when gold ran out.
static func _rebuild_tower(state: CampaignState, db: GameDB, row: Dictionary) -> bool:
	var economy := db.rules.economy
	var site := DataConvert.to_int(row.get("site"))  # plans come from snapshots: sites are set
	var section := SiegeFortress.new(db.siege, field_for(db, state.fort)).section_at(site).index
	var kind := StringName(str(row.get("kind")))
	var built: Dictionary = (state.fort["towers"] as Dictionary).get(str(site), {})
	if built.is_empty():
		var profile: SiegeProfile = db.siege.towers.get(kind)
		if profile == null:
			return true
		if state.gold < profile.cost:
			return false
		var action := SiegeCommand.Action.BUILD_TOWER
		if not change(state, db, action, section, kind, site).is_empty():
			return true  # the spot is taken or the wall is down: skip this tower
		built = (state.fort["towers"] as Dictionary).get(str(site), {})
	if built.is_empty() or StringName(str(built.get("kind"))) != kind:
		return true
	var upgrade := SiegeCommand.Action.UPGRADE_RANGE
	if DataConvert.to_int(row.get("branch")) == SiegeTower.Branch.POWER:
		upgrade = SiegeCommand.Action.UPGRADE_POWER
	var level := DataConvert.to_int(built.get("level"), 1)
	while level < DataConvert.to_int(row.get("level"), 1):
		if state.gold < cost_of(economy, upgrade):
			return false
		if not change(state, db, upgrade, section, &"", site).is_empty():
			return true
		level += 1
	return true


## Gold price of fortification work between battles (0: not available outside a battle). A
## tower or trap costs what its [param profile] says (0 without one).
static func cost_of(
	economy: RulesCatalog.Economy, action: SiegeCommand.Action, profile: SiegeProfile = null
) -> int:
	match action:
		SiegeCommand.Action.REPAIR:
			return economy.repair_cost
		SiegeCommand.Action.BUILD_TOWER, SiegeCommand.Action.BUILD_TRAP:
			return profile.cost if profile != null else 0
		SiegeCommand.Action.UPGRADE_POWER:
			return economy.upgrade_cost
		SiegeCommand.Action.UPGRADE_RANGE:
			return economy.range_upgrade_cost
	return 0


## The tower or trap profile [param kind] that [param action] builds, or null.
static func _profile(
	catalog: SiegeCatalog, action: SiegeCommand.Action, kind: StringName
) -> SiegeProfile:
	if action == SiegeCommand.Action.BUILD_TOWER:
		return catalog.towers.get(kind)
	return catalog.traps.get(kind) if action == SiegeCommand.Action.BUILD_TRAP else null
