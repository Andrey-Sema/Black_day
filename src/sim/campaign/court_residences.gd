class_name CourtResidences
extends RefCounted
## Authored level-one residences in a castle's town. Their positions belong to
## the simulation, not to the painter. The house economy's purchased levels
## remain separate from these existing homes.

const KIND := "resident_house"
const SAVED := "residences_initialized"
const NORTH_ROW: Array[float] = [-470.0, -310.0, -150.0, 150.0, 310.0, 470.0]
const SOUTH_ROW: Array[float] = [-460.0, -300.0, 300.0, 460.0]
const NORTH_LOOKS: Array[int] = [1, 2, 0, 3, 0, 1]
const SOUTH_LOOKS: Array[int] = [2, 3, 1, 0]
const NORTH_VERGE := 76.0
const SOUTH_VERGE := 150.0
const NORTH_DOOR := -34.0
const SOUTH_DOOR := 222.0
const NORTH_ROOM := 215.0
const SOUTH_ROOM := 120.0


static func sites(siege: SiegeBattle, physical: bool = true) -> Dictionary[Vector2, int]:
	var result: Dictionary[Vector2, int] = {}
	var ring := siege.fortress.ring
	if ring == null:
		return result
	var court := siege.court
	var north := ring.courtyard.position.y + NORTH_VERGE + NORTH_DOOR
	var south := ring.courtyard.end.y - SOUTH_VERGE + SOUTH_DOOR
	for i in NORTH_ROW.size():
		var at := Vector2(court.x + NORTH_ROW[i], north)
		var wall := ring.wall_line(ring.side_section_at(at.x, true))
		if at.y - wall >= NORTH_ROOM:
			result[at] = NORTH_LOOKS[i]
	for i in SOUTH_ROW.size():
		var at := Vector2(court.x + SOUTH_ROW[i], south)
		var wall := ring.wall_line(ring.side_section_at(at.x, false))
		if wall - at.y >= SOUTH_ROOM:
			# Some old decorative southern facades stood outside the buildable court.
			# Move only those foundations inward; old replay scenery stays at its old point.
			if physical:
				for step in range(1, 13):
					if siege.fortress.holds(SiegeBuilding.footprint(at)):
						break
					at.y = south - 16.0 * step
			result[at] = SOUTH_LOOKS[i]
	return result


static func look(siege: SiegeBattle, point: Vector2) -> int:
	return DataConvert.to_int(sites(siege).get(point, 0))


## Materialize existing free homes once, without moving any purchased building.
## The marker survives destruction of the last home and prevents a free rebuild.
## Old recorded battles are not modified; call only between battles.
static func initialize(state: CampaignState, db: GameDB) -> void:
	if (
		db.siege.courtyard_layout_version == SiegeCatalog.LEGACY_COURT_LAYOUT
		or state.story_assault
		or not state.can_manage()
		or DataConvert.to_bool(state.fort.get(SAVED))
	):
		return
	var fort := CampaignBuildings.ready_fort(state, db)
	var siege := CampaignFort.saved_battle(db, fort)
	CampaignFort.restore(siege, fort)
	if siege.fortress.ring == null:
		return
	for point: Vector2 in sites(siege):
		if siege.works.buildings.size() >= CampaignBuildings.MAX_SITES:
			break
		if not siege.fortress.holds(SiegeBuilding.footprint(point)):
			continue
		if not CampaignBuildings.blocker(siege, point, KIND).is_empty():
			continue
		siege.works.buildings.append(
			SiegeBuilding.new(KIND, point, CampaignBuildings.capacity(siege.catalog, KIND))
		)
		siege.works.revision += 1
	siege.residences_initialized = true
	CampaignFort.store(state, siege)
	if state.settlement_rules != null and state.building_count("house") == 0:
		var room := maxi(0, Settlement.reserve_cap(state) - TownLife.population(state))
		state.reserve += mini(state.settlement_rules.house_first_reserve, room)


## Count actual surviving residences, rather than visual props.
static func count(state: CampaignState) -> int:
	var result := 0
	var rows: Variant = state.fort.get("buildings", [])
	if rows is Array:
		for raw: Variant in rows:
			if raw is Dictionary:
				var row: Dictionary = raw
				if row.get("kind") == KIND and DataConvert.to_int(row.get("hp")) > 0:
					result += 1
	return result
