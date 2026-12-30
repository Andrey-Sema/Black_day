class_name CampaignDemolition
extends RefCounted
## Demolishing the keep's own works between battles (0.18.0, a player's request): a tower on
## the wall or the field, or a courtyard building, gives back part of its price, less for a
## damaged one (economy.demolish_refund_percent and demolish_damage_percent). The keep, the
## powder store and the buildings that grant something once when raised (the house, the
## market's levels, the armory) stay: tearing them down and raising them again would pay twice.

## Courtyard buildings that cannot be demolished.
const KEPT: Array[String] = [
	"castle", "warehouse", "house", CourtResidences.KIND, "market", "armory"
]


## Share (%) of the price a work at [param hp] of [param max_hp] gives back.
static func refund_percent(economy: RulesCatalog.Economy, hp: int, max_hp: int) -> int:
	var lost := 100 - clampi(hp, 0, max_hp) * 100 / maxi(1, max_hp)
	var penalty := lost * economy.demolish_damage_percent / 100
	return clampi(economy.demolish_refund_percent - penalty, 0, 100)


## Gold the tower [param tower] cost: its price and its upgrades, after doctrines.
static func tower_price(
	state: CampaignState, economy: RulesCatalog.Economy, tower: SiegeTower
) -> int:
	var step := (
		economy.range_upgrade_cost
		if tower.branch == SiegeTower.Branch.RANGE
		else economy.upgrade_cost
	)
	var price := tower.profile.cost + (tower.level - 1) * step
	if not tower.on_field() and state.siege_catalog != null:
		var saved: Dictionary = state.fort.get("towers", {})
		var row: Variant = saved.get(str(tower.site))
		if row is Dictionary and DataConvert.to_bool((row as Dictionary).get("in_wall")):
			price += roundi(state.siege_catalog.number("wall_tower_extra_cost"))
	return Doctrine.discount(state, "fort_percent", price)


## Gold the building [param kind] cost at its list price, after doctrines.
static func building_price(
	state: CampaignState, economy: RulesCatalog.Economy, kind: String
) -> int:
	var price: int = economy.building_cost.get(kind, 0)
	return Doctrine.discount(state, "building_percent", price)


## Gold demolishing the tower on wall [param section] near [param site] (-1: the middle)
## would give back; a negative value is the ruin removal price, -1 when absent.
static func quote_tower(state: CampaignState, db: GameDB, section: int, site: int) -> int:
	var siege := _fort(state, db)
	var tower := _wall_tower(siege, section, site)
	if tower == null:
		return -1
	return _tower_refund(state, siege, tower)


## Demolishes the tower on wall [param section] near [param site] and pays the refund.
## Returns a notice ("" when done).
static func wall_tower(state: CampaignState, db: GameDB, section: int, site: int) -> String:
	if not state.can_manage():
		return "Demolish in the morning or at night."
	var siege := _fort(state, db)
	var found := _wall_tower(siege, section, site)
	if found == null:
		return "There is no tower here."
	var refund := _tower_refund(state, siege, found)
	if refund < 0 and state.gold < -refund:
		return "This work costs %d gold." % -refund
	var segment := siege.fortress.segment(found.section)
	if segment != null and found.site == CampaignWallTower.saved_center(siege, segment):
		WallTowerWorks.clear(siege, segment)
	siege.towers.erase(found.site)
	RingTurrets.refresh_overlap(siege)
	return _done(state, siege, refund)


## The same price basis and condition penalty as a field wall; reinforcement is not refunded.
static func rampart_refund(state: CampaignState, section: SiegeSegment) -> int:
	return _wall_refund(state, section.hp, section.max_hp)


## Gates are managed separately. Towers on this platform must be sold separately.
static func rampart_blocker(
	siege: SiegeBattle, section: SiegeSegment, castle_rank: int = -1
) -> String:
	if section == null or section.gate or section.hp <= 0 or section.captured:
		return "Choose a standing wall section, not a gate."
	var rank := siege.keep.level if castle_rank < 0 else castle_rank
	if CampaignDeployment.protected_postern(siege.fortress, rank, section.index):
		return "The north postern is reserved for reinforcements."
	if not siege.towers_on(section.index).is_empty():
		return "Remove the tower before selling this wall."
	return ""


## Sales are ordered from the live preparation view, but priced from the saved fort.
static func rampart(state: CampaignState, db: GameDB, world: SimWorld, index: int) -> String:
	if not state.can_manage():
		return "Demolish in the morning or at night."
	var siege := _fort(state, db)
	var section := siege.fortress.segment(index)
	var reason := rampart_blocker(siege, section, state.building_count("castle"))
	if not reason.is_empty():
		return reason
	if (
		_posted(state, db, siege.fortress, index)
		or (world.siege != null and world.siege.works.defenders_on(world, index) > 0)
	):
		return "Move the defenders off this wall before selling it."
	var refund := rampart_refund(state, section)
	section.hp = 0
	section.dismantled = true
	return _done(state, siege, refund)


## The roster also catches a post queued during the same frame, before world rebuild.
static func _posted(state: CampaignState, db: GameDB, wall: SiegeFortress, index: int) -> bool:
	if wall.ring != null:
		for modules: PackedInt32Array in (
			CampaignDeployment.assigned_modules(state, db, wall).values()
		):
			if index in modules:
				return true
	else:
		for row in state.roster:
			if (
				CampaignDeployment.wall_of(row, wall) == index
				and DataConvert.to_int(row.get("fit")) > 0
			):
				return true
	return false


## Quote for a player-built wall only; reinforcement and repair do not increase its refund.
static func field_wall_refund(state: CampaignState, wall: FieldWall) -> int:
	return _wall_refund(state, wall.hp, wall.max_hp)


static func _wall_refund(state: CampaignState, hp: int, max_hp: int) -> int:
	var economy := state.economy
	var price := Doctrine.discount(state, "fort_percent", economy.field_wall_cost)
	return price * refund_percent(economy, hp, max_hp) / 100


## Select exactly a built segment, never the original rampart or a nearby tower.
static func field_wall(state: CampaignState, db: GameDB, point: Vector2) -> String:
	if not state.can_manage():
		return "Demolish in the morning or at night."
	var siege := _fort(state, db)
	var wall := siege.works.wall_at(point)
	if wall == null:
		return "Choose a field wall."
	var refund := field_wall_refund(state, wall)
	siege.works.walls.erase(wall)
	siege.works.revision += 1
	CampaignDeployment.drop_field_posts(state)
	return _done(state, siege, refund)


## Gold demolishing the field tower or courtyard building at [param point] would give back;
## -1 when there is nothing to demolish there.
static func quote_work(state: CampaignState, db: GameDB, point: Vector2) -> int:
	var siege := _fort(state, db)
	var found := siege.works.tower_at(point, 0.0, true)
	if found != null:
		return _tower_refund(state, siege, found)
	var building := _building_at(siege, point)
	if building == null:
		return -1
	return _building_refund(state, building)


## Demolishes the field tower or courtyard building at [param point] and pays the refund.
## Returns a notice ("" when done).
static func work(state: CampaignState, db: GameDB, point: Vector2) -> String:
	if not state.can_manage():
		return "Demolish in the morning or at night."
	var siege := _fort(state, db)
	var found := siege.works.tower_at(point, 0.0, true)
	var refund := 0
	if found != null:
		refund = _tower_refund(state, siege, found)
		if refund < 0 and state.gold < -refund:
			return "This work costs %d gold." % -refund
		siege.works.towers.erase(found)
		siege.works.revision += 1
		return _done(state, siege, refund)
	var building := _building_at(siege, point)
	if building == null:
		return "Click one of your towers or courtyard buildings."
	if building.kind in KEPT:
		return "This building cannot be demolished."
	refund = _building_refund(state, building)
	siege.works.buildings.erase(building)
	var remaining := state.building_count(building.kind) - 1
	if (
		remaining > 0
		and building.kind in CampaignState.COUNTED
		and building.kind not in CampaignState.LEVELED
	):
		state.buildings[building.kind] = remaining
	else:
		if building.kind == "smithy":
			CampaignSmithy.release(state)
		state.buildings.erase(building.kind)
		state.idle_buildings.erase(building.kind)
	BarracksUpgrade.settle(state)
	return _done(state, siege, refund)


static func _fort(state: CampaignState, db: GameDB) -> SiegeBattle:
	var saved := CampaignBuildings.ready_fort(state, db)
	var siege := SiegeBattle.new(db.siege, CampaignFort.field_for(db, saved))
	CampaignFort.restore(siege, saved)
	return siege


static func _wall_tower(siege: SiegeBattle, section: int, site: int) -> SiegeTower:
	if siege.fortress.segment(section) == null:
		return null
	if site >= 0:
		var exact: SiegeTower = siege.towers.get(site)
		return exact if exact != null and exact.section == section else null
	return siege.tower_on(section, site)


static func _building_at(siege: SiegeBattle, point: Vector2) -> SiegeBuilding:
	for building in siege.works.buildings:
		if SiegeBuilding.footprint(building.point).has_point(point):
			return building
	return null


static func _tower_refund(state: CampaignState, siege: SiegeBattle, tower: SiegeTower) -> int:
	var economy := state.economy
	if tower.hp == 0:
		return -economy.tower_ruin_removal_cost
	var percent := refund_percent(economy, tower.hp, tower.max_hp(siege.catalog))
	return tower_price(state, economy, tower) * percent / 100


static func _building_refund(state: CampaignState, building: SiegeBuilding) -> int:
	if building.kind in KEPT:
		return 0
	var economy := state.economy
	var percent := refund_percent(economy, building.hp, building.max_hp)
	var price := building_price(state, economy, building.kind)
	if building.refund_basis >= 0:
		price = mini(price, building.refund_basis)
	elif building.kind == "cathedral":
		# A pre-split cathedral was bought at the chapel price, not the new cathedral price.
		price = building_price(state, economy, "chapel")
	return price * percent / 100


static func _done(state: CampaignState, siege: SiegeBattle, refund: int) -> String:
	CampaignFort.store(state, siege)
	if refund > 0:
		state.earn("demolish", refund)
	elif refund < 0:
		state.pay("fort", -refund)
	return ""
