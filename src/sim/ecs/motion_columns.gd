class_name MotionColumns
extends RefCounted
## World-local ECS pilot for kinematic outputs. A row owns velocity and the two counters.
## SimUnit exposes that row to current consumers; units keep their stable ids and step order.
## The columns never own SimUnits, so releasing a row cannot make a reference cycle.

## Snapshot when a world is created. The production route is unchanged unless enabled.
static var enabled: bool = false

var velocity := PackedVector2Array()
var run := PackedInt64Array()
var still := PackedInt64Array()
var _free := PackedInt32Array()


func capacity() -> int:
	return velocity.size()


func size() -> int:
	return velocity.size() - _free.size()


func allocate(initial_velocity: Vector2, initial_run: int, initial_still: int) -> int:
	if _free.is_empty():
		var row := velocity.size()
		velocity.append(initial_velocity)
		run.append(initial_run)
		still.append(initial_still)
		return row
	var row := _free[_free.size() - 1]
	_free.resize(_free.size() - 1)
	velocity[row] = initial_velocity
	run[row] = initial_run
	still[row] = initial_still
	return row


func release(row: int) -> void:
	_free.append(row)


## Same position delta and thresholds as Movement.update_motion_counters. Write directly
## into the columns to avoid an accessor call per output. Read the current UnitDef:
## effects/doctrines may change it after an entity was spawned.
func advance(units: Array[SimUnit]) -> void:
	for unit in units:
		var row := unit.motion_row
		var moved := unit.pos - unit.prev_pos
		velocity[row] = moved * float(SimWorld.TICK_RATE)
		var full_step := unit.def.speed / float(SimWorld.TICK_RATE)
		var distance_sq := moved.length_squared()
		var still_distance := full_step * Movement.STILL_THRESHOLD
		var run_distance := full_step * Movement.RUN_THRESHOLD
		var moving := distance_sq >= still_distance * still_distance
		if unit.is_engaged():
			run[row] = 0
		elif distance_sq >= run_distance * run_distance:
			run[row] = mini(run[row] + 1, SimWorld.TICK_RATE * 10)
		else:
			run[row] = maxi(0, run[row] - Movement.RUN_DECAY_PER_STILL_TICK)
		still[row] = 0 if moving else mini(still[row] + 1, SimWorld.TICK_RATE * 10)
