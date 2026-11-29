class_name SiegeBuilding
extends RefCounted
## One destructible campaign outbuilding. The powder store keeps its explosion lifecycle.

const SIZE := Vector2(92.0, 70.0)

var kind: String
var point: Vector2
var hp: int
var max_hp: int


func _init(p_kind: String, p_point: Vector2, capacity: int) -> void:
	kind = p_kind
	point = p_point
	hp = capacity
	max_hp = capacity


static func footprint(at: Vector2) -> Rect2:
	return Rect2(at - SIZE * 0.5, SIZE)


func to_row() -> Dictionary:
	return {"kind": kind, "x": point.x, "y": point.y, "hp": hp}
