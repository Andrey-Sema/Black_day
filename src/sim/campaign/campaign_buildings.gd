class_name CampaignBuildings
extends RefCounted
## Placement and campaign persistence for ordinary buildings and the powder store.

const DEFAULT_PLOTS: Dictionary[String, Vector2] = {
	"guild": Vector2(-195.0, -326.0),
	"barracks": Vector2(-52.0, -326.0),
	"market": Vector2(90.0, -326.0),
	"infirmary": Vector2(-120.0, 371.0),
	"smithy": Vector2(45.0, 371.0),
	"tenement": Vector2(-222.0, -136.0),
	# The townsfolk (0.16.0): a row behind the back row and one before the front row
	# (CitadelBuildings.SETTLEMENT_PLOTS, projected).
	"house": Vector2(-195.0, -523.0),
	"quarry": Vector2(-52.0, -523.0),
	"tiltyard": Vector2(90.0, -523.0),
	"school": Vector2(-120.0, 568.0),
	"war_school": Vector2(45.0, 568.0),
	# The town (0.17.0): a third row behind (CitadelBuildings.TOWN_ROW, projected).
	"chapel": Vector2(-338.0, -720.0),
	"cathedral": Vector2(-195.0, -720.0),
	"armory": Vector2(-52.0, -720.0),
	"mercenary_camp": Vector2(90.0, -720.0),
}


static func ready_fort(state: CampaignState, db: GameDB) -> Dictionary:
	if state.fort.has("buildings"):
		return state.fort
	var siege := SiegeBattle.new(db.siege, CampaignFort.field_for(db, state.fort))
	CampaignFort.restore(siege, state.fort)
	for kind: String in DEFAULT_PLOTS:
		var one := kind in CampaignState.LEVELED  # one building for all its levels
		for index in mini(state.building_count(kind), 1 if one else 99):
			var point := default_site(siege, kind, index)
			var building := SiegeBuilding.new(kind, point, capacity(siege.catalog, kind))
			siege.works.buildings.append(building)
	var fort := CampaignFort.snapshot(siege)
	if state.fort.has("keep_hp"):
		fort["keep_hp"] = state.fort["keep_hp"]
	return fort


static func capacity(catalog: SiegeCatalog, kind: String) -> int:
	if kind == "warehouse":
		return roundi(catalog.number("powder_hp"))
	return roundi(catalog.number("building_hp"))


static func default_site(siege: SiegeBattle, kind: String, index: int) -> Vector2:
	if kind == "warehouse":
		return clear_site(siege, siege.powder_position)
	var wall := siege.fortress
	var plot_y := wall.segments[wall.gate_index].center()
	var authored := roundi(siege.catalog.number("march_sections"))
	if (
		wall.ring != null
		and wall.segments.size() == authored * SiegeFortress.FRONT_MODULES_PER_LANE
	):
		# The short gate moved within its old long section; existing courtyard plots stay put.
		var wide_gate := wall.gate_index / SiegeFortress.FRONT_MODULES_PER_LANE
		plot_y = wall.bounds.position.y + (float(wide_gate) + 0.5) * wall.bounds.size.y / authored
	var court := Vector2(siege.keep.line_x, plot_y)
	var offset: Vector2 = DEFAULT_PLOTS.get(kind, Vector2.ZERO)
	if kind == "tenement" and index > 0:
		var side := 1.0 if index % 2 == 1 else -1.0
		offset.y += side * (369.0 * int(index % 2 == 1) + 123.0 * (index / 2))
	elif kind == "house" and index > 0:
		# More houses go on along the settlement row, west first, then the town row
		# (clear_site moves one off a neighbour).
		offset += Vector2(-140.0 * float((index + 1) / 2) * (1.0 if index % 2 else -1.0), 0.0)
	elif kind == "barracks" and index > 0:
		offset.x += 124.0 * ((index + 1) / 2)
		offset.y += 136.0 if index % 2 else -136.0
	var bounds := siege.fortress.work_bounds().grow(-52.0)
	return clear_site(siege, (court + offset).clamp(bounds.position, bounds.end))


## The nearest spot to [param site] in the courtyard where a building may stand: in a small
## courtyard the clamp folds two rows onto one line, and a house must not be drawn over its
## neighbour. Rings of 16 spots, 16 field px apart; [param site] itself when none is free.
static func clear_site(siege: SiegeBattle, site: Vector2) -> Vector2:
	if blocker(siege, site).is_empty():
		return site
	var court := siege.fortress.courtyard_bounds()
	for ring in range(1, 41):
		for k in 16:
			var turn := TAU * k / 16.0
			var spot := site + Vector2(cos(turn), sin(turn)) * 16.0 * ring
			var inside := court.encloses(SiegeBuilding.footprint(spot))
			if inside and blocker(siege, spot).is_empty():
				return spot
	return site


static func blocker(siege: SiegeBattle, at: Vector2) -> String:
	var works := siege.works
	var reason := works.blocker(FieldWorks.BUILDING, at)
	if not reason.is_empty():
		return reason
	var area := SiegeBuilding.footprint(at)
	var room_x := siege.catalog.number("building_room_x")
	var room_y := siege.catalog.number("building_room_y")
	for other in works.buildings:
		# Wider than work_gap: the house is drawn at full size, never squeezed by a neighbour.
		var plot := SiegeBuilding.footprint(other.point)
		if other.hp > 0 and plot.grow_individual(room_x, room_y, room_x, room_y).intersects(area):
			return "Too close to another work."
	if area.intersects(SiegeBuilding.footprint(siege.keep.point).grow(26.0)):
		return "Too close to another work."
	if siege.powder_hp > 0 and area.intersects(SiegeBuilding.footprint(siege.powder_position)):
		return "Too close to another work."
	return ""


## A field placement cannot be interpreted as the upgrade of an existing plot.
static func purchase_refusal(state: CampaignState, kind: String, at: Vector2) -> String:
	if (
		state.can_manage()
		and not state.story_assault
		and kind == "tenement"
		and not state.can_build(kind)
	):
		return "Household capacity: build or upgrade a house first."
	if not state.can_manage() or not state.can_build(kind):
		return "This building is unavailable."
	if not at.is_finite() and at != Vector2.INF:
		return "Choose a spot on the field."
	if at.is_finite() and kind in CampaignState.LEVELED:
		if kind == "castle" or state.building_count(kind) > 0:
			return "This building is unavailable."
	return ""


static func place(
	state: CampaignState, db: GameDB, kind: String, at: Vector2, refund_basis: int = -1
) -> String:
	var fort := ready_fort(state, db)
	var siege := SiegeBattle.new(db.siege, CampaignFort.field_for(db, fort))
	CampaignFort.restore(siege, fort)
	# The campaign has no store when rebuilding. A legacy fort may still contain its
	# old HP, but that footprint is not a second building.
	if kind == "warehouse":
		siege.powder_hp = 0
	var point := at if at.is_finite() else default_site(siege, kind, state.building_count(kind))
	var reason := blocker(siege, point)
	if not reason.is_empty():
		return reason
	if kind == "warehouse":
		siege.powder_position = point
		siege.powder_hp = capacity(siege.catalog, kind)
	else:
		var building := SiegeBuilding.new(kind, point, capacity(siege.catalog, kind))
		building.refund_basis = refund_basis
		siege.works.buildings.append(building)
	CampaignFort.store(state, siege)
	return ""


static func carry_damage(state: CampaignState, siege: SiegeBattle) -> void:
	for building in siege.works.buildings:
		if building.hp > 0:
			continue
		var remaining := state.building_count(building.kind) - 1
		if building.kind in CampaignState.LEVELED:
			remaining = 0  # one building stands for all its levels: burnt, it is gone
		if remaining > 0:
			state.buildings[building.kind] = remaining
		else:
			if building.kind == "smithy":
				CampaignSmithy.release(state)
			state.buildings.erase(building.kind)
			state.idle_buildings.erase(building.kind)
	BarracksUpgrade.settle(state)


static func restore(siege: SiegeBattle, data: Dictionary) -> bool:
	siege.works.buildings.clear()
	var rows: Variant = data.get("buildings", [])
	if not rows is Array or (rows as Array).size() > CampaignState.BUILDINGS.size() + 12:
		return false
	for raw: Variant in rows:
		if not raw is Dictionary:
			return false
		var row: Dictionary = raw
		var kind := str(row.get("kind"))
		var point := point_of(row)
		var maximum := capacity(siege.catalog, kind)
		var hp := DataConvert.to_float(row.get("hp"), -1)
		if (
			not DEFAULT_PLOTS.has(kind)
			or not valid_site(siege, point)
			or not is_finite(hp)
			or hp != floorf(hp)
			or hp < 1
			or hp > maximum
		):
			return false
		var building := SiegeBuilding.new(kind, point, maximum)
		building.hp = int(hp)
		if row.has("refund_basis"):
			var basis := DataConvert.to_float(row.get("refund_basis"), -1)
			if not is_finite(basis) or basis != floorf(basis) or basis < 0 or basis > 1000000:
				return false
			building.refund_basis = int(basis)
		siege.works.buildings.append(building)
	if data.has("powder_site"):
		var raw_site: Variant = data["powder_site"]
		if not raw_site is Dictionary:
			return false
		var site := point_of(raw_site as Dictionary)
		if not valid_site(siege, site):
			return false
		siege.powder_position = site
	return true


static func point_of(row: Dictionary) -> Vector2:
	return Vector2(DataConvert.to_float(row.get("x"), INF), DataConvert.to_float(row.get("y"), INF))


static func valid_site(siege: SiegeBattle, at: Vector2) -> bool:
	return at.is_finite() and siege.fortress.work_bounds().encloses(SiegeBuilding.footprint(at))
