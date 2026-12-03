class_name CampaignDemolition
extends RefCounted
## Demolishing the keep's own works between battles (0.18.0, a player's request): a tower on
## the wall or the field, or a courtyard building, gives back part of its price, less for a
## damaged one (economy.demolish_refund_percent and demolish_damage_percent). The keep, the
## powder store and the buildings that grant something once when raised (the house, the
## market's levels, the armory) stay: tearing them down and raising them again would pay twice.

## Courtyard buildings that cannot be demolished.
const KEPT: Array[String] = ["castle", "warehouse", "house", "market", "armory"]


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
	return Doctrine.discount(state, "fort_percent", tower.profile.cost + (tower.level - 1) * step)


## Gold the building [param kind] cost at its list price, after doctrines.
static func building_price(
	state: CampaignState, economy: RulesCatalog.Economy, kind: String
) -> int:
	var price: int = economy.building_cost.get(kind, 0)
	return Doctrine.discount(state, "building_percent", price)


## Gold demolishing the tower on wall [param section] near [param site] (-1: the middle)
## would give back; -1 when there is none.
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
	siege.towers.erase(found.site)
	return _done(state, siege, refund)


## Gold demolishing the field tower or courtyard building at [param point] would give back;
## -1 when there is nothing to demolish there.
static func quote_work(state: CampaignState, db: GameDB, point: Vector2) -> int:
	var siege := _fort(state, db)
	var found := siege.works.tower_at(point, 0.0)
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
	var found := siege.works.tower_at(point, 0.0)
	var refund := 0
	if found != null:
		refund = _tower_refund(state, siege, found)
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
	if remaining > 0 and building.kind in CampaignState.COUNTED:
		state.buildings[building.kind] = remaining
	else:
		state.buildings.erase(building.kind)
		state.idle_buildings.erase(building.kind)
	return _done(state, siege, refund)


static func _fort(state: CampaignState, db: GameDB) -> SiegeBattle:
	var saved := CampaignBuildings.ready_fort(state, db)
	var siege := SiegeBattle.new(db.siege, CampaignFort.field_for(db, saved))
	CampaignFort.restore(siege, saved)
	return siege


static func _wall_tower(siege: SiegeBattle, section: int, site: int) -> SiegeTower:
	if section < 0 or section >= siege.fortress.segments.size():
		return null
	return siege.tower_on(section, site)


static func _building_at(siege: SiegeBattle, point: Vector2) -> SiegeBuilding:
	for building in siege.works.buildings:
		if SiegeBuilding.footprint(building.point).has_point(point):
			return building
	return null


static func _tower_refund(state: CampaignState, siege: SiegeBattle, tower: SiegeTower) -> int:
	var economy := state.economy
	var percent := refund_percent(economy, tower.hp, tower.max_hp(siege.catalog))
	return tower_price(state, economy, tower) * percent / 100


static func _building_refund(state: CampaignState, building: SiegeBuilding) -> int:
	if building.kind in KEPT:
		return 0
	var economy := state.economy
	var percent := refund_percent(economy, building.hp, building.max_hp)
	return building_price(state, economy, building.kind) * percent / 100


static func _done(state: CampaignState, siege: SiegeBattle, refund: int) -> String:
	CampaignFort._store(state, siege)
	if refund > 0:
		state.earn("demolish", refund)
	return ""
