class_name SiegeBuilding
extends RefCounted
## One destructible campaign outbuilding. The powder store keeps its explosion lifecycle.

const SIZE := Vector2(92.0, 70.0)

var kind: String
var point: Vector2
var hp: int
var max_hp: int
## Optional recorded purchase value for a discounted build; not a combat property.
var refund_basis: int = -1


func _init(p_kind: String, p_point: Vector2, capacity: int) -> void:
	kind = p_kind
	point = p_point
	hp = capacity
	max_hp = capacity


static func footprint(at: Vector2) -> Rect2:
	return Rect2(at - SIZE * 0.5, SIZE)


func to_row(include_refund: bool = false) -> Dictionary:
	var row := {"kind": kind, "x": point.x, "y": point.y, "hp": hp}
	if include_refund and refund_basis >= 0:
		row["refund_basis"] = refund_basis
	return row
