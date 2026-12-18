class_name PlaytestDoubleWall
extends RefCounted
## Shared reproduction of the player's outer wall, inward return, moat and covered gap.
## Only diagnostic tools and tests use it; it never changes campaign starting equipment.

const ACTION := SiegeCommand.Action
const OUTER_OFFSET: float = 320.0
const JOIN_GAP: float = 8.0


class Work:
	var action: SiegeCommand.Action
	var kind: StringName
	var point: Vector2

	func _init(p_action: SiegeCommand.Action, p_kind: StringName, p_point: Vector2) -> void:
		action = p_action
		kind = p_kind
		point = p_point


static func plan(siege: SiegeBattle) -> Array[Work]:
	var wall := siege.fortress
	var length := siege.catalog.number("field_wall_length")
	var thickness := siege.works.wall_thickness()
	var x := wall.x + OUTER_OFFSET
	var y := wall.bounds.position.y + length * 0.5
	var orders: Array[Work] = []
	while y + length * 0.5 <= wall.bounds.end.y - length * 1.5:
		orders.append(Work.new(ACTION.BUILD_WALL, SiegeCommand.WALL_ALONG, Vector2(x, y)))
		y += length + JOIN_GAP
	var last: Work = orders[-1] if not orders.is_empty() else null
	if last == null:
		return orders
	var tip := last.point + Vector2(-(thickness + length) * 0.5, length * 0.5 - thickness * 0.5)
	orders.append(Work.new(ACTION.BUILD_WALL, SiegeCommand.WALL_ACROSS, tip))
	orders.append(Work.new(ACTION.BUILD_TRAP, &"moat", tip + Vector2(-113.0, 38.0)))
	orders.append(Work.new(ACTION.BUILD_TRAP, &"stakes", tip + Vector2(-7.0, 106.0)))
	orders.append(
		Work.new(ACTION.BUILD_TOWER, &"arrow", tip + Vector2(-70.0, -55.0 - thickness * 0.5))
	)
	orders.append(Work.new(ACTION.BUILD_TOWER, &"arrow", tip + Vector2(-60.0, -234.0)))
	return orders


## Controlled loadout for A/B: fixed legal placement, no changes to rules or strength.
static func stage(siege: SiegeBattle) -> String:
	for work in plan(siege):
		var notice := SiegeCommand.build_on_field(siege, work.action, work.kind, work.point)
		if not notice.is_empty():
			return "%s at %s: %s" % [work.kind, work.point, notice]
	return ""


## In the campaign survey the player bot must pay and obey work limits.
static func buy(db: GameDB, state: CampaignState) -> void:
	var saved := CampaignBuildings.ready_fort(state, db)
	var siege := SiegeBattle.new(db.siege, CampaignFort.field_for(db, saved))
	CampaignFort.restore(siege, saved)
	for work in plan(siege):
		if work.action == ACTION.BUILD_TOWER and not _supply_tower(db, state, work):
			continue
		CampaignFort.change(state, db, work.action, -1, work.kind, -1, work.point)


static func _supply_tower(db: GameDB, state: CampaignState, work: Work) -> bool:
	var town := state.town_rules
	if town == null or state.metal >= town.tower_metal:
		return true
	var saved := CampaignBuildings.ready_fort(state, db)
	var siege := SiegeBattle.new(db.siege, CampaignFort.field_for(db, saved))
	CampaignFort.restore(siege, saved)
	if not siege.works.blocker(FieldWorks.TOWER, work.point).is_empty():
		return false  # do not resupply for a footprint the bot already built
	var cost := WorkPermit.fortification_cost(state, db.siege, work.action, work.kind)
	var lots := (town.tower_metal - state.metal + town.metal_shipment - 1) / town.metal_shipment
	var market := state.building_price("market") if not state.buildings.has("market") else 0
	if state.gold < cost + market + lots * town.metal_price:
		return false
	if market > 0 and not state.build(db, "market").is_empty():
		return false
	for index in lots:
		if not state.stock("metal").is_empty():
			return false
	return true
