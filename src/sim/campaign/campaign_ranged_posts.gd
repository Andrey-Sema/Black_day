class_name CampaignRangedPosts
extends RefCounted
## Authoring reservations use the same seats as the live siege. Existing unselected posts
## are fitted before moving squads; a refused group movement changes no roster rows.


static func post(
	state: CampaignState,
	db: GameDB,
	wall: SiegeFortress,
	rows: Array[Dictionary],
	start: int,
	compact: bool
) -> String:
	var mask: Dictionary[int, int] = {}
	for row in state.roster:
		if row in rows:
			continue
		_reserve_post(db, wall, row, mask)
	var proposals: Array[Dictionary] = []
	for row in rows:
		var def := _definition(db, row)
		if def == null or def.id == &"captain" or not def.has_tag(&"infantry"):
			return "Only foot soldiers can man the wall."
		var fit := DataConvert.to_int(row.get("fit"))
		var seats := PackedInt32Array()
		var modules := PackedInt32Array()
		if RangedWallSlots.eligible(def):
			seats = RangedWallSlots.plan(wall, start, fit, mask, not compact)
			modules = RangedWallSlots.modules_of(seats)
			RangedWallSlots.reserve(mask, seats)
		else:
			modules = WallPlaces.plan_modules(wall, start, fit, _blocked(mask))
			for id in modules:
				mask[id] = RangedWallSlots.FULL
		if modules.is_empty():
			return "No free wall positions for this squad."
		proposals.append({"modules": modules, "seats": seats})
	for i in rows.size():
		var row := rows[i]
		var modules: PackedInt32Array = proposals[i]["modules"]
		var seats: PackedInt32Array = proposals[i]["seats"]
		row.erase(CampaignDeployment.SPOT)
		row.erase(CampaignDeployment.SEATS)
		row[CampaignDeployment.WALL] = modules[0]
		row[CampaignDeployment.MODULES] = Array(modules)
		if not seats.is_empty():
			row[CampaignDeployment.SEATS] = Array(seats)
	return ""


static func assignments(
	state: CampaignState, db: GameDB, wall: SiegeFortress
) -> Dictionary[int, PackedInt32Array]:
	var mask: Dictionary[int, int] = {}
	var posted: Dictionary[int, PackedInt32Array] = {}
	for row in state.roster:
		var modules := _reserve_post(db, wall, row, mask)
		if not modules.is_empty():
			posted[DataConvert.to_int(row["id"])] = modules
	return posted


static func _reserve_post(
	db: GameDB, wall: SiegeFortress, row: Dictionary, mask: Dictionary[int, int]
) -> PackedInt32Array:
	var anchor := CampaignDeployment.wall_of(row, wall)
	var fit := DataConvert.to_int(row.get("fit"))
	var def := _definition(db, row)
	if anchor < 0 or fit <= 0 or def == null or not def.has_tag(&"infantry"):
		return []
	var seats := CampaignDeployment.seats_of(row).slice(0, fit)
	var modules := CampaignDeployment.modules_of(row)
	if not seats.is_empty() and RangedWallSlots.eligible(def):
		if seats.size() != fit or not RangedWallSlots.valid(wall, seats, mask):
			seats = RangedWallSlots.plan(wall, anchor, fit, mask)
		RangedWallSlots.reserve(mask, seats)
		return RangedWallSlots.modules_of(seats)
	var blocked := _blocked(mask)
	if not WallPlaces.valid_modules(wall, modules, fit, blocked):
		modules = WallPlaces.plan_modules(wall, anchor, fit, blocked, false)
	for id in modules:
		mask[id] = RangedWallSlots.FULL
	return modules


static func _definition(db: GameDB, row: Dictionary) -> UnitDef:
	var id := StringName(str(row.get("kind")))
	return db.get_unit(id) if db.has_unit(id) else null


static func _blocked(mask: Dictionary[int, int]) -> Dictionary[int, bool]:
	var result: Dictionary[int, bool] = {}
	for id in mask:
		result[id] = true
	return result
