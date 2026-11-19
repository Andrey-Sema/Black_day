class_name SimUnit
extends RefCounted
## Per-instance state of one soldier. Shared stats live in [member def] (Type Object).
## Only SimWorld mutates units; views read them.

enum State { IDLE, MOVING, ATTACKING, DEAD }
enum Order { NONE, MOVE }

var id: int
var def: UnitDef
var team: int
var pos: Vector2  ## x = along the battlefield, y = depth
var prev_pos: Vector2  ## position at the previous tick, for render interpolation
var hp: int
var state: State = State.IDLE
var order: Order = Order.NONE
var order_point: Vector2 = Vector2.ZERO
var target_id: int = -1
var cooldown_ticks: int = 0
var retarget_phase: int = 0


func _init(p_id: int, p_def: UnitDef, p_team: int, p_pos: Vector2) -> void:
	id = p_id
	def = p_def
	team = p_team
	pos = p_pos
	prev_pos = p_pos
	hp = p_def.max_hp


func is_alive() -> bool:
	return state != State.DEAD
