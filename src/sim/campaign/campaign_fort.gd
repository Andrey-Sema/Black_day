class_name CampaignFort
extends RefCounted

const MAX_WORKS: int = 200


static func field_for(db: GameDB, fort: Dictionary) -> Rect2:
	var walls: Variant = fort.get("walls")
	if walls is Array and CampaignWideWalls.is_march(db.siege, (walls as Array).size()):
		return db.siege.march_field()
	return BattleSetup.FIELD


static func snapshot(siege: SiegeBattle) -> Dictionary:
	var walls: Array[int] = []
	var wall_levels := {}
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
			"hp": tower.plain_hp(),
			"site": tower.site,
		}
		CampaignTowerAim.save(tower, towers[str(tower.site)] as Dictionary)
		CampaignWallTower.mark_saved_tower(siege, tower, towers[str(tower.site)] as Dictionary)
	for section in siege.fortress.segments:
		walls.append(section.hp)
		if section.level == 2:
			wall_levels[str(section.index)] = 2
		var trap: SiegeTrap = siege.traps.get(section.index)
		if trap != null and not trap.spent:
			traps[str(section.index)] = (
				String(trap.profile.id)
				if trap.hp == trap.profile.hp
				else {"kind": String(trap.profile.id), "hp": trap.hp}
			)
	var buildings: Array[Dictionary] = []
	for building in siege.works.buildings:
		if building.hp > 0:
			buildings.append(building.to_row())
	var data := {
		"buildings": buildings,
		"powder_site": {"x": siege.powder_position.x, "y": siege.powder_position.y},
		"walls": walls,
		"wall_levels": wall_levels,
		"towers": towers,
		"traps": traps,
		"warehouse": siege.powder_hp,
		"works": works_of(siege.works),
	}
	CampaignPerimeter.snapshot(siege, data)
	return data


static func works_of(works: FieldWorks) -> Dictionary:
	var walls: Array = []
	var towers: Array = []
	var traps: Array = []
	for wall in works.walls:
		(
			walls
			. append(
				{
					"x": wall.center.x,
					"y": wall.center.y,
					"across": wall.across,
					"hp": wall.hp,
					"level": wall.level,
				}
			)
		)
	for tower in works.towers:
		var row := {"kind": String(tower.profile.id), "x": tower.ground.x, "y": tower.ground.y}
		row.merge({"level": tower.level, "branch": int(tower.branch), "hp": tower.plain_hp()})
		towers.append(CampaignTowerAim.save(tower, row))
	for trap in works.traps:
		if not trap.spent:
			traps.append(
				{
					"kind": String(trap.profile.id),
					"x": trap.position.x,
					"y": trap.position.y,
					"hp": trap.hp
				}
			)
	return {"walls": walls, "towers": towers, "traps": traps}


## Restore signed field works, including old pieces now overlapping the new foundations.
static func restore_works(siege: SiegeBattle, raw: Variant) -> bool:
	siege.works.restoring_saved = true
	var valid := _restore_works(siege, raw)
	siege.works.restoring_saved = false
	return valid


static func _restore_works(siege: SiegeBattle, raw: Variant) -> bool:
	if raw == null:
		return true
	if not raw is Dictionary:
		return false
	var data: Dictionary = raw
	var lists: Array = [data.get("walls", []), data.get("towers", []), data.get("traps", [])]
	for list: Variant in lists:
		if not list is Array or (list as Array).size() > MAX_WORKS:
			return false
	for row: Variant in data.get("walls", []) as Array:
		if not row is Dictionary or not _restore_wall(siege, row as Dictionary):
			return false
	for row: Variant in data.get("towers", []) as Array:
		if not row is Dictionary or not _restore_field_tower(siege, row as Dictionary):
			return false
	for row: Variant in data.get("traps", []) as Array:
		if not row is Dictionary:
			return false
		var at := _place(row as Dictionary)
		var kind := StringName(str((row as Dictionary).get("kind")))
		if not at.is_finite() or not valid_trap(siege.catalog, row):
			return false
		var trap := siege.works.build_trap(at, kind)
		if trap == null:
			return false
		trap.hp = DataConvert.to_int((row as Dictionary).get("hp"), trap.profile.hp)
	return true


static func _place(row: Dictionary) -> Vector2:
	var x: Variant = row.get("x")
	var y: Variant = row.get("y")
	if not (x is int or x is float) or not (y is int or y is float):
		return Vector2.INF
	return Vector2(DataConvert.to_float(x), DataConvert.to_float(y))


static func _restore_wall(siege: SiegeBattle, row: Dictionary) -> bool:
	var at := _place(row)
	var across: Variant = row.get("across")
	if not at.is_finite() or not across is bool:
		return false
	var wall := siege.works.build_wall(at, across as bool)
	if wall == null:
		return false
	var level := DataConvert.to_int(row.get("level"), 1)
	if level not in [1, 2]:
		return false
	if level == 2:
		wall.reinforce(roundi(siege.catalog.number("wall_upgrade_hp")))
	var hp := DataConvert.to_int(row.get("hp"), -1)
	if hp < 1 or hp > wall.max_hp:
		return false
	wall.hp = hp
	return true


static func _restore_field_tower(siege: SiegeBattle, row: Dictionary) -> bool:
	var at := _place(row)
	var kind := StringName(str(row.get("kind")))
	if not at.is_finite():
		return false
	var tower := siege.works.build_tower(at, kind)
	if tower == null:
		return false
	var level := DataConvert.to_int(row.get("level"), -1)
	var branch := DataConvert.to_int(row.get("branch"), -1)
	if level < 1 or level > 3 or branch < 0 or branch > SiegeTower.Branch.RANGE:
		return false
	if (level == 1) != (branch == 0):
		return false
	tower.level = level
	tower.branch = branch as SiegeTower.Branch
	var hp := DataConvert.to_int(row.get("hp"), -1)
	if hp < 1 or hp > tower.max_hp(siege.catalog):
		return false
	tower.hp = hp
	CampaignTowerAim.restore(siege, tower, row)
	return true


static func restore(siege: SiegeBattle, data: Dictionary) -> void:
	data = CampaignWideWalls.for_geometry(siege, data)
	siege.towers.clear()
	siege.traps.clear()
	siege.works = FieldWorks.new(siege.catalog, siege.fortress)
	restore_works(siege, data.get("works"))
	CampaignBuildings.restore(siege, data)
	siege.powder_hp = DataConvert.to_int(data["warehouse"])
	var towers: Dictionary = data["towers"]
	var traps: Dictionary = data["traps"]
	CampaignPerimeter.restore(siege, data)
	var sites: Dictionary[int, String] = {}  # build in wall order, not JSON text order
	for key: String in towers:
		var site := site_of(siege.fortress, key, towers[key] as Dictionary)
		if site >= 0:
			sites[site] = key
	var order := sites.keys()
	order.sort()
	for site: int in order:
		_restore_tower(siege, site, towers[sites[site]] as Dictionary, data["walls"] as Array)
	for section in siege.fortress.segments:
		var key := str(section.index)
		if traps.has(key):
			siege.build_trap(section.index, trap_kind(traps[key]))
			var trap: SiegeTrap = siege.traps.get(section.index)
			if trap != null and traps[key] is Dictionary:
				trap.hp = DataConvert.to_int((traps[key] as Dictionary).get("hp"), trap.profile.hp)


static func _restore_tower(siege: SiegeBattle, site: int, row: Dictionary, walls: Array) -> void:
	var section := siege.fortress.section_at(site).index
	siege.build_tower(section, StringName(str(row["kind"])), site)
	var tower: SiegeTower = siege.towers.get(site)
	if tower == null:
		return
	CampaignWallTower.restore_marker(siege, tower, row, DataConvert.to_int(walls[section]))
	tower.level = DataConvert.to_int(row["level"], 1)
	tower.branch = DataConvert.to_int(row["branch"]) as SiegeTower.Branch
	tower.hp = clampi(DataConvert.to_int(row["hp"]), 1, tower.max_hp(siege.catalog))
	CampaignTowerAim.restore(siege, tower, row)


## Tower site from a save row, or the section center for legacy saves.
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


## Paid fortification at a wall site (-1 for mid-section) or field point. Returns a notice.
static func change(
	state: CampaignState,
	db: GameDB,
	action: SiegeCommand.Action,
	section: int,
	profile: StringName,
	site: int = -1,
	at: Vector2 = Vector2.INF
) -> String:
	if not state.can_manage():
		return "Fortification work is available in the morning and at night."
	var saved := CampaignBuildings.ready_fort(state, db)
	var siege := SiegeBattle.new(db.siege, field_for(db, saved))
	restore(siege, saved)
	if action == SiegeCommand.Action.REPAIR_TOWER:
		var notice := CampaignTowerRepair.pay_for(state, siege, section, site, at)
		if notice.is_empty():
			store(state, siege)
		return notice
	if action == SiegeCommand.Action.BUILD_WALL_TOWER:
		return CampaignWallTower.buy(state, siege, section, profile)
	if action == SiegeCommand.Action.BUILD_TOWER and CampaignEvents.hard(state):
		var limit := state.event_rules.hard_tower_limit
		if siege.towers.size() + siege.works.towers.size() >= limit:
			return "Hard: at most %d towers on the wall and the field." % limit
	if at.is_finite() or action == SiegeCommand.Action.BUILD_WALL:
		return _field_work(state, db, siege, action, profile, at)
	var wall := siege.fortress.segment(section)
	if wall == null:
		return "Choose a wall section."
	if section >= siege.fortress.segments.size():
		return CampaignPerimeter.repair(state, siege, wall, action)
	if site >= 0 and siege.fortress.section_at(site).index != section:
		return "Choose a wall section."
	var spot := site if site >= 0 else WallTowerWorks.platform_site(siege.fortress, section)
	var tower := siege.tower_near(site) if site >= 0 else siege.tower_on(section)
	var trap: SiegeTrap = siege.traps.get(section)
	var economy := db.rules.economy
	var cost := cost_of(economy, action, _profile(siege.catalog, action, profile))
	if action == SiegeCommand.Action.REPAIR:
		cost = Doctrine.discount(state, "repair_percent", repair_price(economy, wall))
	elif action != SiegeCommand.Action.UPGRADE_WALL:
		cost = Doctrine.discount(state, "fort_percent", cost)
	if cost <= 0:
		if action == SiegeCommand.Action.BUILD_TOWER:
			return "Choose a tower."
		if action == SiegeCommand.Action.BUILD_TRAP:
			return "A trap needs a free slot."
		return "This order needs an active battle."
	if state.gold < cost:
		return "This work costs %d gold." % cost
	if state.has_trial(CampaignState.Trial.BARE_WALLS):
		if (
			action
			in [
				SiegeCommand.Action.BUILD_TOWER,
				SiegeCommand.Action.UPGRADE_POWER,
				SiegeCommand.Action.UPGRADE_RANGE
			]
		):
			return "Challenge: no new towers or upgrades."
	match action:
		SiegeCommand.Action.UPGRADE_WALL:
			if wall.gate or wall.hp <= 0 or wall.level >= 2:
				return "This wall cannot be reinforced."
			wall.reinforce(roundi(siege.catalog.number("wall_upgrade_hp")))
		SiegeCommand.Action.REPAIR:
			if not siege.needs_repair(wall):
				return "This section is already repaired."
			CampaignTowerRepair.mend_section(state, siege, wall)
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
	store(state, siege)
	return ""


## Pays for work on the open field (FieldWorks) at [param at]. Returns a notice.
static func _field_work(
	state: CampaignState,
	db: GameDB,
	siege: SiegeBattle,
	action: SiegeCommand.Action,
	profile: StringName,
	at: Vector2
) -> String:
	var economy := db.rules.economy
	var cost := cost_of(economy, action, _profile(siege.catalog, action, profile))
	if not at.is_finite() or cost <= 0:
		return "Choose a spot on the field."
	if action == SiegeCommand.Action.REPAIR_FIELD_WALL:
		cost = Doctrine.discount(state, "repair_percent", cost)
	elif action != SiegeCommand.Action.UPGRADE_WALL:
		cost = Doctrine.discount(state, "fort_percent", cost)
	if state.gold < cost:
		return "This work costs %d gold." % cost
	var tower_work := (
		action
		in [
			SiegeCommand.Action.BUILD_TOWER,
			SiegeCommand.Action.UPGRADE_POWER,
			SiegeCommand.Action.UPGRADE_RANGE,
		]
	)
	if state.has_trial(CampaignState.Trial.BARE_WALLS) and tower_work:
		return "Challenge: no new towers or upgrades."
	if profile == &"mine" and state.powder < economy.powder_per_mine:
		return "Keep at least %d powder to detonate a mine." % economy.powder_per_mine
	if action in [SiegeCommand.Action.UPGRADE_WALL, SiegeCommand.Action.REPAIR_FIELD_WALL]:
		var wall := siege.works.wall_at(at)
		if wall == null:
			return "Choose a field wall."
		if action == SiegeCommand.Action.UPGRADE_WALL:
			if wall.level == 2:
				return "This wall cannot be reinforced."
			wall.reinforce(roundi(siege.catalog.number("wall_upgrade_hp")))
		else:
			if wall.hp >= wall.max_hp:
				return "This section is already repaired."
			wall.hp = mini(wall.max_hp, wall.hp + repair_amount(state))
	else:
		var reason := SiegeCommand.build_on_field(siege, action, profile, at)
		if not reason.is_empty():
			return reason
	state.pay("fort", cost)
	store(state, siege)
	return ""


static func store(state: CampaignState, siege: SiegeBattle) -> void:
	var keep_hp: Variant = state.fort.get("keep_hp")
	state.fort = snapshot(siege)
	if keep_hp != null:
		state.fort["keep_hp"] = keep_hp


## Repairs every damaged wall section and tower as far as gold allows. Returns a notice.
static func repair_all(state: CampaignState, db: GameDB) -> String:
	var before := state.gold
	var sections := CampaignWideWalls.count_sections(state.fort)
	var progress := true
	while progress:
		progress = false
		for section in sections:
			if change(state, db, SiegeCommand.Action.REPAIR, section, &"").is_empty():
				progress = true
		var works: Dictionary = state.fort.get("works", {})
		for row: Dictionary in works.get("walls", []):
			var at := _place(row)
			if change(state, db, SiegeCommand.Action.REPAIR_FIELD_WALL, -1, &"", -1, at).is_empty():
				progress = true
	var spent := before - state.gold
	return "Repairs done for %d gold." % spent if spent > 0 else "Nothing needs repair."


## The towers and traps of [param fort] as a plan for rebuild().
static func plan_of(fort: Dictionary) -> Dictionary:
	return {
		"towers": (fort.get("towers", {}) as Dictionary).duplicate(true),
		"traps": (fort.get("traps", {}) as Dictionary).duplicate(true),
		"works": (fort.get("works", {}) as Dictionary).duplicate(true),
	}


## Buys missing works from the saved plan in wall order until gold runs out.
static func rebuild(state: CampaignState, db: GameDB) -> String:
	var towers: Dictionary = state.fort_plan.get("towers", {})
	var traps: Dictionary = state.fort_plan.get("traps", {})
	var works: Dictionary = state.fort_plan.get("works", {})
	if towers.is_empty() and traps.is_empty() and _no_works(works):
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
		var kind := trap_kind(traps[key])
		var trap: SiegeProfile = db.siege.traps.get(kind)
		if broke or (trap != null and state.gold < trap.cost):
			broke = true
			break
		change(state, db, SiegeCommand.Action.BUILD_TRAP, key.to_int(), kind)
	if not broke:
		broke = not _rebuild_works(state, db, works)
	var spent := before - state.gold
	if spent == 0:
		return "Not enough gold." if broke else "The keep already stands as before."
	return "Fortified as before for %d gold." % spent


static func _no_works(works: Dictionary) -> bool:
	for key: String in ["walls", "towers", "traps"]:
		var list: Variant = works.get(key, [])
		if list is Array and not (list as Array).is_empty():
			return false
	return true


## Rebuilds planned field works, skipping occupied sites; false when funds run out.
static func _rebuild_works(state: CampaignState, db: GameDB, works: Dictionary) -> bool:
	var orders: Array[Array] = []
	for row: Variant in works.get("walls", []) as Array:
		var across := DataConvert.to_bool((row as Dictionary).get("across"))
		var kind := SiegeCommand.WALL_ACROSS if across else SiegeCommand.WALL_ALONG
		var at := _place(row as Dictionary)
		orders.append([SiegeCommand.Action.BUILD_WALL, kind, at])
		if DataConvert.to_int((row as Dictionary).get("level")) == 2:
			orders.append([SiegeCommand.Action.UPGRADE_WALL, &"", at])
	for row: Variant in works.get("towers", []) as Array:
		var kind := StringName(str((row as Dictionary).get("kind")))
		orders.append([SiegeCommand.Action.BUILD_TOWER, kind, _place(row as Dictionary)])
	for row: Variant in works.get("traps", []) as Array:
		var kind := StringName(str((row as Dictionary).get("kind")))
		orders.append([SiegeCommand.Action.BUILD_TRAP, kind, _place(row as Dictionary)])
	for order in orders:
		var action: SiegeCommand.Action = order[0]
		if state.gold < cost_of(db.rules.economy, action):
			return false
		change(state, db, action, -1, order[1] as StringName, -1, order[2] as Vector2)
	CampaignTowerAim.rebuild_field(state, db, works)
	return true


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
	CampaignTowerAim.rebuild(state, db, row, site)
	return true


static func repair_amount(state: CampaignState) -> int:
	var amount := state.economy.repair_amount
	if state.keep_rules != null:
		amount = amount * (100 + KeepWorks.repair_bonus(state.keep_rules, state.keep)) / 100
	return amount * (100 + Settlement.repair_bonus(state)) / 100


static func repair_price(economy: RulesCatalog.Economy, wall: SiegeSegment) -> int:
	var multiplier := economy.gate_repair_multiplier if wall.gate and wall.hp < wall.max_hp else 1
	return economy.repair_cost * multiplier


## Preparation costs, with tower and trap prices taken from their profiles.
static func cost_of(
	economy: RulesCatalog.Economy, action: SiegeCommand.Action, profile: SiegeProfile = null
) -> int:
	match action:
		SiegeCommand.Action.REPAIR, SiegeCommand.Action.REPAIR_FIELD_WALL:
			return economy.repair_cost
		SiegeCommand.Action.UPGRADE_WALL:
			return economy.wall_upgrade_cost
		SiegeCommand.Action.BUILD_TOWER, SiegeCommand.Action.BUILD_TRAP:
			return profile.cost if profile != null else 0
		SiegeCommand.Action.UPGRADE_POWER:
			return economy.upgrade_cost
		SiegeCommand.Action.UPGRADE_RANGE:
			return economy.range_upgrade_cost
		SiegeCommand.Action.BUILD_WALL:
			return economy.field_wall_cost
	return 0


## The tower or trap profile [param kind] that [param action] builds, or null.
static func _profile(
	catalog: SiegeCatalog, action: SiegeCommand.Action, kind: StringName
) -> SiegeProfile:
	if action == SiegeCommand.Action.BUILD_TOWER:
		return catalog.towers.get(kind)
	return catalog.traps.get(kind) if action == SiegeCommand.Action.BUILD_TRAP else null


static func trap_kind(raw: Variant) -> StringName:
	return (
		StringName(str((raw as Dictionary).get("kind")))
		if raw is Dictionary
		else StringName(str(raw))
	)


static func valid_trap(catalog: SiegeCatalog, raw: Variant) -> bool:
	var profile: SiegeProfile = catalog.traps.get(trap_kind(raw))
	if profile == null:
		return false
	if raw is Dictionary:
		var hp := DataConvert.to_float((raw as Dictionary).get("hp"), profile.hp)
		return hp >= 1 and hp <= profile.hp and hp == floorf(hp)
	return raw is String
