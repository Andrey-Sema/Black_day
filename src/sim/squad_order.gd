class_name SquadOrder
extends RefCounted
## One squad's movement or engagement order, including the destination of a queued leg.

var kind: SimSquad.Order
var point: Vector2
var facing: Vector2
var target_id: int
var front_files: int
var prioritize_keep: bool


func _init(
	p_kind: SimSquad.Order,
	p_point: Vector2,
	p_facing: Vector2,
	p_target_id: int = -1,
	p_front_files: int = 0
) -> void:
	kind = p_kind
	point = p_point
	facing = p_facing
	target_id = p_target_id
	front_files = p_front_files


func is_valid() -> bool:
	return (
		kind > SimSquad.Order.NONE
		and kind <= SimSquad.Order.RETREAT
		and front_files >= 0
		and (not prioritize_keep or kind == SimSquad.Order.ATTACK_MOVE)
		and point.is_finite()
		and facing.is_finite()
		and is_equal_approx(facing.length_squared(), 1.0)
		and (target_id > 0 if kind == SimSquad.Order.ATTACK else target_id == -1)
	)


## Fold optional intent into the existing order slot; false retains historic digests.
static func checksum_kind(order: SimSquad.Order, keep: bool) -> int:
	return int(order) | (1 << 8 if keep else 0)
