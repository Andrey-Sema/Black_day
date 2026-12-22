class_name CampaignRangedPosts
extends RefCounted
## Authoring reservations use the same seats as the live siege. Existing unselected posts
## are fitted before moving squads; a refused group movement changes no roster rows.

const OVERFLOW: String = "_ranged_post_overflow"  ## only on the temporary replay roster copy


static func post(
	state: CampaignState,
	db: GameDB,
	wall: SiegeFortress,
	rows: Array[Dictionary],
	start: int,
	compact: bool
) -> String:
	var mask: Dictionary[int, int] = {}
	var held: Array[Dictionary] = []
	for row in state.roster:
		if row not in rows:
			held.append(row)
	for row: Dictionary in _arrange(db, wall, held):
		if not row.has(OVERFLOW):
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
			modules = RangedWallSlots.modules_from(seats, start)
			if seats.is_empty() or _shareable(wall, seats, mask):
				RangedWallSlots.reserve(mask, seats)
			else:
				seats.clear()  # a field wall or a step in the wall: a whole post
				for id in modules:
					mask[id] = RangedWallSlots.FULL
		else:
			modules = WallPlaces.plan_modules(wall, start, fit, RangedWallSlots.blocked(mask))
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
		if seats.is_empty():
			_drop_seats(row)
		else:
			row[CampaignDeployment.SEATS] = Array(seats)
	return ""


static func assignments(
	state: CampaignState, db: GameDB, wall: SiegeFortress
) -> Dictionary[int, PackedInt32Array]:
	var mask: Dictionary[int, int] = {}
	var posted: Dictionary[int, PackedInt32Array] = {}
	for row: Dictionary in _arrange(db, wall, state.roster):
		if row.has(OVERFLOW):
			continue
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
			seats = RangedWallSlots.plan(wall, anchor, fit, mask, false)
		RangedWallSlots.reserve(mask, seats)
		return RangedWallSlots.modules_from(seats, anchor)
	var blocked := RangedWallSlots.blocked(mask)
	if not WallPlaces.valid_modules(wall, modules, fit, blocked):
		modules = WallPlaces.plan_modules(wall, anchor, fit, blocked, false)
	for id in modules:
		mask[id] = RangedWallSlots.FULL
	return modules


static func _definition(db: GameDB, row: Dictionary) -> UnitDef:
	var id := StringName(str(row.get("kind")))
	return db.get_unit(id) if db.has_unit(id) else null


## Detach only the rows being replanned. The recorded pre-day roster is never mutated.
static func reconcile(world: SimWorld, roster: Array) -> Array:
	if not world.siege.shared_ranged_wall_slots or world.siege.fortress.ring == null:
		return roster
	return _arrange(world.db, world.siege.fortress, roster)


static func _arrange(db: GameDB, wall: SiegeFortress, roster: Array) -> Array:
	var result := roster.duplicate()
	var occupied: Dictionary[int, int] = {}
	var nobody: Dictionary[int, int] = {}
	var survivors: Dictionary[int, PackedInt32Array] = {}
	var ranged: Array[int] = []
	for i in roster.size():
		var row: Dictionary = roster[i]
		var fit := DataConvert.to_int(row.get("fit"))
		if fit <= 0 or CampaignDeployment.wall_of(row, wall) < 0:
			continue
		if RangedWallSlots.eligible(_definition(db, row)):
			ranged.append(i)
		else:
			var modules := _reserve_post(db, wall, row, occupied)
			if not modules.is_empty():
				var retained := row.duplicate()
				_store_modules(retained, modules)
				_drop_seats(retained)
				result[i] = retained
	# Everyone's remaining positions take priority over anybody returning from treatment.
	for i in ranged:
		var row: Dictionary = roster[i]
		var fit := DataConvert.to_int(row.get("fit"))
		var held := PackedInt32Array()
		for seat in CampaignDeployment.seats_of(row).slice(0, fit):
			var trial := held.duplicate()
			trial.append(seat)
			if RangedWallSlots.valid(wall, trial, occupied):
				held = trial
		if not row.has(CampaignDeployment.SEATS):
			var modules := CampaignDeployment.modules_of(row)
			if WallPlaces.valid_modules(wall, modules, fit, RangedWallSlots.blocked(occupied)):
				held = RangedWallSlots.frontage(modules, fit)
		if not held.is_empty():
			survivors[i] = held
			RangedWallSlots.reserve(occupied, held)
	for i in ranged:
		var row: Dictionary = (roster[i] as Dictionary).duplicate()
		result[i] = row
		var fit := DataConvert.to_int(row.get("fit"))
		var seats: PackedInt32Array = survivors.get(i, PackedInt32Array())
		var home := CampaignDeployment.wall_of(row, wall)
		if not seats.is_empty():
			home = RangedWallSlots.modules_from(seats, home)[0]
		if seats.size() < fit:
			var lacking := fit - seats.size()
			seats += (
				RangedWallSlots.plan(wall, home, lacking, occupied, false)
				if seats.is_empty()
				else RangedWallSlots.fill(wall, home, lacking, occupied)
			)
		if seats.size() < fit:
			# Elevation is squad-wide. Do not split a squad or silently lose its extra members.
			RangedWallSlots.release(occupied, seats)
			row[OVERFLOW] = true
			continue
		if _shareable(wall, seats, nobody):  # shape only: its own places are held
			RangedWallSlots.reserve(occupied, seats)
			_store(row, seats, home)
			continue
		# The wall steps back between its modules: a whole squad may stand there, not share.
		var modules := RangedWallSlots.modules_from(seats, home)
		_store_modules(row, modules)
		_drop_seats(row)
		for id in modules:
			occupied[id] = RangedWallSlots.FULL
	return result


## Carry the real seats of fit survivors, not the first N positions of their old formation.
static func keep_survivors(world: SimWorld, squad: SimSquad, row: Dictionary) -> void:
	if (
		squad == null
		or not world.siege.shared_ranged_wall_slots
		or not squad.shares_wall_slots
		or squad.routed
		or squad.wall_section < 0
	):
		return
	if FieldRamparts.is_field(squad.wall_section) or not _has_neighbors(world, squad):
		# Alone on its section the squad closes its ranks at dawn, like any other.
		_drop_seats(row)
		return
	var wall := world.siege.fortress
	var sites: Dictionary[Vector2, int] = {}
	for id in squad.wall_modules:
		var part := wall.segment(id)
		for local in WallPlaces.MODULE_POSITIONS:
			sites[WallPlaces.module_slot(wall, part, local)] = (
				id * WallPlaces.MODULE_POSITIONS + local
			)
	var held := PackedInt32Array()
	for soldier in squad.members:
		if soldier.is_alive() and soldier.hp * 100 >= 55 * soldier.max_hp:
			if sites.has(soldier.rampart_slot):
				held.append(sites[soldier.rampart_slot])
	if not held.is_empty():
		_store(row, held, squad.wall_section)


static func _has_neighbors(world: SimWorld, squad: SimSquad) -> bool:
	for other in world.squads:
		if other == squad or not other.shares_wall_slots or not other.is_alive():
			continue
		for id in other.wall_modules:
			if squad.wall_modules.has(id):
				return true
	return false


static func _store(row: Dictionary, seats: PackedInt32Array, home: int) -> void:
	_store_modules(row, RangedWallSlots.modules_from(seats, home))
	row[CampaignDeployment.SEATS] = Array(seats)


## Field walls take whole squads: they are renumbered when one falls, and their numbers are
## past the seats a save may hold (CampaignDeployment.valid).
static func _shareable(
	wall: SiegeFortress, seats: PackedInt32Array, mask: Dictionary[int, int]
) -> bool:
	return (
		not FieldRamparts.is_field(RangedWallSlots.module_of(seats[0]))
		and RangedWallSlots.valid(wall, seats, mask)
	)


## A row without exact seats names two modules or more, or only its section: the codec
## refuses a single module there, and with it the whole save.
static func _drop_seats(row: Dictionary) -> void:
	row.erase(CampaignDeployment.SEATS)
	if CampaignDeployment.modules_of(row).size() < 2:
		row.erase(CampaignDeployment.MODULES)


static func _store_modules(row: Dictionary, modules: PackedInt32Array) -> void:
	row.erase(CampaignDeployment.SPOT)
	row[CampaignDeployment.WALL] = modules[0]
	row[CampaignDeployment.MODULES] = Array(modules)
