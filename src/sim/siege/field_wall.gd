class_name FieldWall
extends RefCounted
## A length of stone wall the defenders built where they chose (FieldWorks): it blocks the
## way like masonry and attackers hack at it once they cannot walk round it.

var id: int
var center: Vector2
## True: it runs across the field (along x); false: along it, like the keep's own wall.
var across: bool
var hp: int
var max_hp: int
var level: int = 1


func _init(p_id: int, p_center: Vector2, p_across: bool, health: int) -> void:
	id = p_id
	center = p_center
	across = p_across
	hp = health
	max_hp = health


func reinforce(amount: int) -> void:
	level = 2
	max_hp += amount
	hp += amount


## Ground the wall covers, for [param length] by [param thickness] px.
func rect(length: float, thickness: float) -> Rect2:
	var size := Vector2(length, thickness) if across else Vector2(thickness, length)
	return Rect2(center - size * 0.5, size)
