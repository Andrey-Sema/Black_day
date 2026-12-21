class_name CampaignFort
extends RefCounted

const MAX_WORKS: int = 200
const WEST_MARCH: String = "west_march_v1"
## The act whose castle the fort is (SiegeFortress.reshape); absent: the default curtain.
const CASTLE: String = "castle"
const MAX_CASTLE: int = 99


static func field_for(db: GameDB, fort: Dictionary) -> Rect2:
	var walls: Variant = fort.get("walls")
	if walls is Array and CampaignWideWalls.is_march(db.siege, (walls as Array).size()):
		return march_field_for(db.siege, fort)
	return BattleSetup.FIELD


static func march_field_for(catalog: SiegeCatalog, fort: Dictionary) -> Rect2:
	return catalog.march_field(
		DataConvert.to_bool(fort.get("west_field")), DataConvert.to_bool(fort.get(WEST_MARCH))
	)


## Gives the fort the gates and bastions of its act's castle. Before anything else of the
## saved fort is applied: the rear curtain's gates decide the hit points of its sections.
static func wear_castle(siege: SiegeBattle, fort: Dictionary) -> void:
	siege.fortress.reshape(siege.catalog, DataConvert.to_int(fort.get(CASTLE)))


## A siege on the saved [param fort]'s field and castle, its state not yet restored.
static func saved_battle(db: GameDB, fort: Dictionary) -> SiegeBattle:
	var siege := SiegeBattle.new(
		db.siege, field_for(db, fort), CampaignWideWalls.wide_march(db.siege, fort)
	)
	wear_castle(siege, fort)
	return siege


## Rebuilds a fresh fort on its own field and castle: the perimeter saved for the default
## curtain would give the castle's gates a wall's hit points.
static func refit(state: CampaignState, db: GameDB) -> void:
	state.fort.erase("perimeter")
	var had_buildings := state.fort.has("buildings")
	var siege := SiegeBattle.new(db.siege, field_for(db, state.fort))
	restore(siege, state.fort)
	state.fort = snapshot(siege)
	if not had_buildings:
		state.fort.erase("buildings")


static func valid_field_flags(fort: Dictionary) -> bool:
	var castle: Variant = fort.get(CASTLE, 0)
	if not (castle is int or castle is float):
		return false
	if DataConvert.to_int(castle, -1) < 0 or DataConvert.to_int(castle, -1) > MAX_CASTLE:
		return false
	var west: Variant = fort.get("west_field", false)
	var march: Variant = fort.get(WEST_MARCH, false)
	if not west is bool or not march is bool:
		return false
	return not march or west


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
			buildings.append(building.to_row(true))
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
	if siege.fortress.west_field:
		data["west_field"] = true
	if siege.fortress.west_march:
		data[WEST_MARCH] = true
	if siege.fortress.ring != null and siege.fortress.ring.shape_id > 0:
		data[CASTLE] = siege.fortress.ring.shape_id
	CampaignPerimeter.snapshot(siege, data)
	if siege.ring_turrets != null:
		data[RingTurrets.SAVE_KEY] = siege.ring_turrets.snapshot()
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
	var data := {"walls": walls, "towers": towers, "traps": traps}
	data[FieldWorks.UNIFIED_WALLS] = works.unified_walls
	return data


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
	# An old layout overrides a fresh battle before the first piece is rebuilt.
	var layout: Variant = data.get(FieldWorks.UNIFIED_WALLS, false)
	if not layout is bool:
		return false
	siege.works.unified_walls = layout as bool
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
		return _dead_rampart(siege, at, across as bool)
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


## A rampart row built behind a ring's wall before 0.26.0: it gave the wall no places (a dead
## block of masonry, playtest) and is no longer built. A save holding one opens without it.
static func _dead_rampart(siege: SiegeBattle, at: Vector2, across: bool) -> bool:
	var wall := siege.fortress
	if wall.ring == null or across or not wall.bounds.has_point(at):
		return false
	var section := wall.section_at(at.y)
	for row in range(1, FieldWorks.RAMPART_ROWS + 1):
		var behind := wall.center(section) - Vector2(row * wall.half_width * 2.0, 0.0)
		if at.is_equal_approx(behind):
			return true
	return false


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
	var hp := tower.read_saved_hp(row.get("hp"), siege.catalog)
	if hp < 1:
		return false
	tower.hp = hp
	CampaignTowerAim.restore(siege, tower, row)
	return true


static func restore(siege: SiegeBattle, data: Dictionary, ring_turrets: bool = true) -> void:
	wear_castle(siege, data)
	data = CampaignWideWalls.for_geometry(siege, data)
	siege.ring_turrets = null
	siege.towers.clear()
	siege.traps.clear()
	var unified := siege.works.unified_walls
	siege.works = FieldWorks.new(siege.catalog, siege.fortress)
	siege.works.unified_walls = unified
	restore_works(siege, data.get("works"))
	CampaignBuildings.restore(siege, data)
	siege.powder_hp = DataConvert.to_int(data["warehouse"])
	var towers: Dictionary = data["towers"]
	var traps: Dictionary = data["traps"]
	CampaignPerimeter.restore(siege, data)
	if not CampaignPerimeter.restore_dismantled(siege, data):
		return
	var sites: Dictionary[int, String] = {}  # build in wall order, not JSON text order
	for key: String in towers:
		var site := site_of(siege.fortress, key, towers[key] as Dictionary)
		if site >= 0:
			sites[site] = key
	var order := sites.keys()
	order.sort()
	for site: int in order:
		CampaignWallTower.restore(siege, site, towers[sites[site]] as Dictionary, data)
	for section in siege.fortress.segments:
		var key := str(section.index)
		if traps.has(key):
			siege.build_trap(section.index, trap_kind(traps[key]))
			var trap: SiegeTrap = siege.traps.get(section.index)
			if trap != null and traps[key] is Dictionary:
				trap.hp = DataConvert.to_int((traps[key] as Dictionary).get("hp"), trap.profile.hp)
	if ring_turrets:
		RingTurrets.install(
			siege, DataConvert.to_int(data.get(CASTLE)), data.get(RingTurrets.SAVE_KEY)
		)


## Tower site from a save row, or the section center for legacy saves.
static func site_of(wall: SiegeFortress, key: String, row: Dictionary) -> int:
	if row.has("site"):
		var raw: Variant = row["site"]
		if not (raw is int or raw is float) or str(DataConvert.to_int(raw)) != key:
			return -1
		var site := DataConvert.to_int(raw)
		return site if WallTowerWorks.section_for(wall, site) != null else -1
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
	if action == SiegeCommand.Action.REPAIR_RING_TURRET:
		var turret := siege.ring_turrets.by_site(section) if siege.ring_turrets != null else null
		var notice := CampaignTowerRepair.mend_paid_ring(state, siege, turret)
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
		if not CampaignWallTower.accepts_platform_work(siege.fortress, section, action):
			return CampaignPerimeter.change(state, siege, wall, action)
	if site >= 0 and WallTowerWorks.section_for(siege.fortress, site) != wall:
		return "Choose a wall section."
	if action == SiegeCommand.Action.REPAIR:
		var notice := CampaignTowerRepair.mend_paid_section(state, siege, wall)
		if notice.is_empty():
			store(state, siege)
		return notice
	var spot := site if site >= 0 else WallTowerWorks.platform_site(siege.fortress, section)
	var tower := siege.tower_near(site) if site >= 0 else siege.tower_on(section)
	var trap: SiegeTrap = siege.traps.get(section)
	var economy := db.rules.economy
	var cost := cost_of(economy, action, _profile(siege.catalog, action, profile))
	if action != SiegeCommand.Action.UPGRADE_WALL:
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
		SiegeCommand.Action.BUILD_TOWER:
			if not siege.catalog.towers.has(profile):
				return "Choose a tower."
			var blocker := siege.tower_blocker(spot)
			if blocker == SiegeBattle.TOO_CLOSE:
				return "Towers need room: this spot is too close to another tower."
			if not blocker.is_empty():
				return "A tower needs a standing section of the wall."
			var refusal := CampaignSmithy.tower_refusal(state, profile)
			if not refusal.is_empty():
				return refusal
			siege.build_tower(section, profile, spot)
			CampaignSmithy.pay_tower(state)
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
		cost = CampaignTowerRepair.field_wall_price(state)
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
		if action == SiegeCommand.Action.BUILD_TOWER:
			var refusal := CampaignSmithy.tower_refusal(state, profile)
			if not refusal.is_empty():
				return refusal
		var reason := SiegeCommand.build_on_field(siege, action, profile, at)
		if not reason.is_empty():
			return reason
		if action == SiegeCommand.Action.BUILD_TOWER:
			CampaignSmithy.pay_tower(state)
	state.pay("fort", cost)
	store(state, siege)
	return ""


static func store(state: CampaignState, siege: SiegeBattle) -> void:
	var keep_hp: Variant = state.fort.get("keep_hp")
	state.fort = snapshot(siege)
	if keep_hp != null:
		state.fort["keep_hp"] = keep_hp


## Repairs damaged masonry and associated towers as far as gold allows.
static func repair_all(state: CampaignState, db: GameDB) -> String:
	return CampaignTowerRepair.all_walls(state, db)


## The towers and traps of [param fort] as a plan for rebuild().
static func plan_of(fort: Dictionary) -> Dictionary:
	return {
		"towers": (fort.get("towers", {}) as Dictionary).duplicate(true),
		"traps": (fort.get("traps", {}) as Dictionary).duplicate(true),
		"works": (fort.get("works", {}) as Dictionary).duplicate(true),
	}


static func rebuild(state: CampaignState, db: GameDB) -> String:
	return CampaignFortPlan.rebuild(state, db)


static func repair_amount(state: CampaignState) -> int:
	var amount := state.economy.repair_amount
	if state.keep_rules != null:
		amount = amount * (100 + KeepWorks.repair_bonus(state.keep_rules, state.keep)) / 100
	var bonus := Settlement.repair_bonus(state) + Doctrine.value(state, "masonry_repair")
	return amount * (100 + bonus) / 100


## Current gold price of wall and tower work, before any doctrine; gates are exempt.
static func repair_base(economy: RulesCatalog.Economy, siege_tuning: bool = true) -> int:
	if not siege_tuning:
		return economy.repair_cost
	return maxi(1, roundi(economy.repair_cost * (100 - economy.repair_discount_percent) / 100.0))


static func wall_repair_price(
	economy: RulesCatalog.Economy, siege_tuning: bool = true, castle_balance: bool = true
) -> int:
	var base := repair_base(economy, siege_tuning)
	if not castle_balance:
		return base
	return maxi(1, roundi(base * (100 - economy.wall_repair_discount_percent) / 100.0))


static func repair_price(
	economy: RulesCatalog.Economy,
	wall: SiegeSegment,
	siege_tuning: bool = true,
	castle_balance: bool = true
) -> int:
	if wall.gate:
		return (
			economy.repair_cost * (economy.gate_repair_multiplier if wall.hp < wall.max_hp else 1)
		)
	return wall_repair_price(economy, siege_tuning, castle_balance)


## Preparation costs, with tower and trap prices taken from their profiles.
static func cost_of(
	economy: RulesCatalog.Economy, action: SiegeCommand.Action, profile: SiegeProfile = null
) -> int:
	match action:
		SiegeCommand.Action.REPAIR, SiegeCommand.Action.REPAIR_FIELD_WALL:
			return wall_repair_price(economy)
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
		return catalog.towers.get(kind) if catalog.can_build_tower(kind) else null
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
