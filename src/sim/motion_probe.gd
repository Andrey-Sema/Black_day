class_name MotionProbe
extends RefCounted
## Read-only meter of how smoothly soldiers move: fed the world after every tick, it counts
## the twitches a player sees as jitter. Used by tools/motion_survey.gd and by tests; the
## simulation never reads it.
##   reversals   — a moving soldier steps backwards (turn over 90°) from one tick to the next;
##   sharp turns — turns over 60°;
##   speed jerk  — mean change of step length between ticks, as a share of a full step;
##   stop-go     — a soldier halts and starts again within a few ticks (stutter);
##   gait flips  — the walk/stand animation switches (SoldierGait).

## A step shorter than this share of a full step does not count as moving.
const MOVING_SHARE: float = 0.15
## A halt no longer than this many ticks, followed by a new start, is a stutter.
const STUTTER_TICKS: int = 3

var moving_ticks: int = 0
var reversals: int = 0
var sharp_turns: int = 0
var stop_go: int = 0
var gait_flips: int = 0
var unit_ticks: int = 0
var _jerk_sum: float = 0.0
var _jerk_pairs: int = 0
var _last_step: Dictionary[int, Vector2] = {}
var _still_for: Dictionary[int, int] = {}
var _walking: Dictionary[int, int] = {}


func observe(world: SimWorld) -> void:
	for unit in world.units:
		if unit.z != 0.0 or unit.withdrawing or unit.state == SimUnit.State.ROUTING:
			_last_step.erase(unit.id)  # climbing and fleeing are not marching
			continue
		unit_ticks += 1
		var full := unit.def.speed / float(SimWorld.TICK_RATE)
		var step := unit.pos - unit.prev_pos
		var length := step.length()
		var moving := length > full * MOVING_SHARE
		var held: int = _walking.get(unit.id, 0)
		var hold := SoldierGait.next_hold(held, unit.velocity)
		if _walking.has(unit.id) and (hold > 0) != (_walking[unit.id] > 0):
			gait_flips += 1
		_walking[unit.id] = hold
		var before: Vector2 = _last_step.get(unit.id, Vector2.ZERO)
		var before_length := before.length()
		var was_moving := before_length > full * MOVING_SHARE
		if moving:
			moving_ticks += 1
			var halted: int = _still_for.get(unit.id, 0)
			if halted > 0 and halted <= STUTTER_TICKS:
				stop_go += 1
			_still_for[unit.id] = 0
			if was_moving:
				var turn := step.dot(before) / (length * before_length)
				if turn < 0.0:
					reversals += 1
				if turn < 0.5:
					sharp_turns += 1
				_jerk_sum += absf(length - before_length) / full
				_jerk_pairs += 1
		elif _still_for.has(unit.id):
			_still_for[unit.id] += 1
		_last_step[unit.id] = step


func speed_jerk() -> float:
	return _jerk_sum / float(maxi(1, _jerk_pairs))


## Share of moving soldier-ticks that reverse direction.
func reversal_rate() -> float:
	return float(reversals) / float(maxi(1, moving_ticks))


func sharp_turn_rate() -> float:
	return float(sharp_turns) / float(maxi(1, moving_ticks))


## Stutters per soldier per minute.
func stop_go_per_minute() -> float:
	return float(stop_go) / float(maxi(1, unit_ticks)) * float(SimWorld.TICK_RATE * 60)


## Walk/stand animation switches per soldier per minute.
func gait_flips_per_minute() -> float:
	return float(gait_flips) / float(maxi(1, unit_ticks)) * float(SimWorld.TICK_RATE * 60)


func summary() -> String:
	return (
		(
			"moving %d | reversals %.2f%% | sharp turns %.2f%% | speed jerk %.3f"
			+ " | stop-go %.2f/min | gait flips %.2f/min"
		)
		% [
			moving_ticks,
			reversal_rate() * 100.0,
			sharp_turn_rate() * 100.0,
			speed_jerk(),
			stop_go_per_minute(),
			gait_flips_per_minute()
		]
	)
