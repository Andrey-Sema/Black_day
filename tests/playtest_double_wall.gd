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
	var thickness := siege.catalog.number("field_wall_thickness")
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
	orders.append(Work.new(ACTION.BUILD_TOWER, &"arrow", tip + Vector2(-70.0, -75.0)))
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
		CampaignFort.change(state, db, work.action, -1, work.kind, -1, work.point)
