class_name CampaignFortPlan
extends RefCounted
## Rebuilds the paid fortifications from the last battle.

const NO_GOLD: String = "Not enough gold."


## Buys missing works from the saved plan in wall order until gold runs out. A tower that needs
## something else (metal, a guild) is skipped and named at the end; the rest is still built.
static func rebuild(state: CampaignState, db: GameDB) -> String:
	var towers: Dictionary = state.fort_plan.get("towers", {})
	var traps: Dictionary = state.fort_plan.get("traps", {})
	var works: Dictionary = state.fort_plan.get("works", {})
	if towers.is_empty() and traps.is_empty() and CampaignPerimeter.no_works(works):
		return "There is nothing to fortify as before."
	if not state.can_manage():
		return "Fortification work is available in the morning and at night."
	var before := state.gold
	var keys := towers.keys()
	keys.sort_custom(func(a: String, b: String) -> bool: return a.to_int() < b.to_int())
	var refusal := ""
	for key: String in keys:
		var issue := _rebuild_tower(state, db, towers[key] as Dictionary)
		if not issue.is_empty():
			refusal = issue
		if issue == NO_GOLD:
			break
	keys = traps.keys()
	keys.sort_custom(func(a: String, b: String) -> bool: return a.to_int() < b.to_int())
	var existing_traps: Dictionary = state.fort.get("traps", {})
	for key: String in keys:
		if refusal == NO_GOLD:
			break
		if existing_traps.has(key):
			continue
		var kind := CampaignFort.trap_kind(traps[key])
		var action := SiegeCommand.Action.BUILD_TRAP
		if state.gold < WorkPermit.fortification_cost(state, db.siege, action, kind):
			refusal = NO_GOLD
			break
		CampaignFort.change(state, db, action, key.to_int(), kind)
	if refusal != NO_GOLD:
		var issue := _rebuild_works(state, db, works)
		if not issue.is_empty():
			refusal = issue
	var spent := before - state.gold
	if spent == 0:
		return refusal if not refusal.is_empty() else "The keep already stands as before."
	if not refusal.is_empty():
		return "Partially fortified for %d gold. %s" % [spent, refusal]
	return "Fortified as before for %d gold." % spent


## Rebuilds planned field works, skipping occupied sites; returns the last shortage met.
static func _rebuild_works(state: CampaignState, db: GameDB, works: Dictionary) -> String:
	var orders: Array[Array] = []
	var foreign := _foreign_court(state, db)
	for row: Variant in works.get("walls", []) as Array:
		if foreign.has(CampaignBuildings.point_of(row as Dictionary)):
			continue
		var across := DataConvert.to_bool((row as Dictionary).get("across"))
		var kind := SiegeCommand.WALL_ACROSS if across else SiegeCommand.WALL_ALONG
		var at := CampaignBuildings.point_of(row as Dictionary)
		orders.append([SiegeCommand.Action.BUILD_WALL, kind, at])
		if DataConvert.to_int((row as Dictionary).get("level")) == 2:
			orders.append([SiegeCommand.Action.UPGRADE_WALL, &"", at])
	for row: Variant in works.get("towers", []) as Array:
		var kind := StringName(str((row as Dictionary).get("kind")))
		if db.siege.can_build_tower(kind) and DataConvert.to_int((row as Dictionary).get("hp")) > 0:
			orders.append(
				[
					SiegeCommand.Action.BUILD_TOWER,
					kind,
					CampaignBuildings.point_of(row as Dictionary)
				]
			)
	for row: Variant in works.get("traps", []) as Array:
		var kind := StringName(str((row as Dictionary).get("kind")))
		orders.append(
			[SiegeCommand.Action.BUILD_TRAP, kind, CampaignBuildings.point_of(row as Dictionary)]
		)
	var present := _existing_field_towers(state)
	var shortage := ""
	for order in orders:
		var action: SiegeCommand.Action = order[0]
		var kind: StringName = order[1]
		var at: Vector2 = order[2]
		if action == SiegeCommand.Action.BUILD_TOWER:
			if present.has(at):
				var current: Dictionary = state.fort.get("works", {})
				for raw: Variant in current.get("towers", []):
					var placed: Dictionary = raw
					if (
						CampaignBuildings.point_of(placed) == at
						and DataConvert.to_int(placed.get("hp")) == 0
						and StringName(str(placed.get("kind"))) == kind
					):
						var issue := CampaignFort.change(
							state, db, SiegeCommand.Action.REPAIR_TOWER, -1, &"", -1, at
						)
						if not issue.is_empty():
							shortage = issue
				continue
			var refusal := CampaignSmithy.tower_refusal(state, kind)
			if not refusal.is_empty():
				shortage = refusal
				continue
		var price := (
			state.economy.wall_upgrade_cost
			if action == SiegeCommand.Action.UPGRADE_WALL
			else WorkPermit.fortification_cost(state, db.siege, action, kind)
		)
		if state.gold < price:
			return NO_GOLD
		var issue := CampaignFort.change(state, db, action, -1, kind, -1, at)
		if action == SiegeCommand.Action.BUILD_TOWER and issue.is_empty():
			present[at] = true
	CampaignTowerAim.rebuild_field(state, db, works)
	return shortage


## The court walls of the castle the plan was drawn in, when the fort is another castle now:
## they belong to that castle, the player never paid for them.
static func _foreign_court(state: CampaignState, db: GameDB) -> Dictionary[Vector2, bool]:
	var points: Dictionary[Vector2, bool] = {}
	var drawn := DataConvert.to_int(state.fort_plan.get(CampaignFort.CASTLE, 0))
	if drawn == DataConvert.to_int(state.fort.get(CampaignFort.CASTLE, 0)):
		return points
	# Shaped castles stand only on the long field with its western march.
	var siege := SiegeBattle.new(db.siege, db.siege.march_field(true, true))
	CampaignFort.wear_castle(siege, {CampaignFort.CASTLE: drawn})
	siege.works.raise_inner()
	for wall in siege.works.walls:
		points[wall.center] = true
	return points


static func _existing_field_towers(state: CampaignState) -> Dictionary[Vector2, bool]:
	var present: Dictionary[Vector2, bool] = {}
	var works: Dictionary = state.fort.get("works", {})
	for entry: Dictionary in works.get("towers", []):
		present[CampaignBuildings.point_of(entry)] = true
	return present


## Builds and upgrades the planned tower, or returns the resource blocking this step.
static func _rebuild_tower(state: CampaignState, db: GameDB, row: Dictionary) -> String:
	if DataConvert.to_int(row.get("hp")) == 0:
		return ""  # a ruin from another castle is not a blueprint for a new tower
	var site := DataConvert.to_int(row.get("site"))  # plans come from snapshots: sites are set
	var wall := SiegeFortress.new(db.siege, CampaignFort.field_for(db, state.fort))
	var module := WallTowerWorks.section_for(wall, site)
	if module == null:
		return ""
	var section := module.index
	var kind := StringName(str(row.get("kind")))
	var built: Dictionary = (state.fort["towers"] as Dictionary).get(str(site), {})
	if built.is_empty():
		if not db.siege.can_build_tower(kind):
			return ""
		var integrated := DataConvert.to_bool(row.get("in_wall"))
		var action := (
			SiegeCommand.Action.BUILD_WALL_TOWER if integrated else SiegeCommand.Action.BUILD_TOWER
		)
		var smithy := CampaignSmithy.tower_refusal(state, kind)
		if not smithy.is_empty():
			return smithy
		if state.gold < WorkPermit.fortification_cost(state, db.siege, action, kind):
			return NO_GOLD
		if not CampaignFort.change(state, db, action, section, kind, site).is_empty():
			return ""  # the spot is taken or the wall is down: skip this tower
		built = (state.fort["towers"] as Dictionary).get(str(site), {})
	if built.is_empty() or StringName(str(built.get("kind"))) != kind:
		return ""
	if DataConvert.to_int(built.get("hp")) == 0:
		var refusal := CampaignFort.change(
			state, db, SiegeCommand.Action.REPAIR_TOWER, section, &"", site
		)
		if not refusal.is_empty():
			return refusal
	var upgrade := SiegeCommand.Action.UPGRADE_RANGE
	if DataConvert.to_int(row.get("branch")) == SiegeTower.Branch.POWER:
		upgrade = SiegeCommand.Action.UPGRADE_POWER
	var level := DataConvert.to_int(built.get("level"), 1)
	while level < DataConvert.to_int(row.get("level"), 1):
		if state.gold < WorkPermit.fortification_cost(state, db.siege, upgrade, &""):
			return NO_GOLD
		if not CampaignFort.change(state, db, upgrade, section, &"", site).is_empty():
			return ""
		level += 1
	CampaignTowerAim.rebuild(state, db, row, site)
	return ""
