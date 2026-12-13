class_name FixedTicker
extends RefCounted
## Turns variable frame time into a whole number of fixed simulation ticks.
## Pattern: "Game Loop" (fixed update, variable render) from Game Programming Patterns.

## Upper bound of ticks per rendered frame. When the machine cannot keep up we drop
## the backlog and the game slows down instead of freezing ("spiral of death").
const MAX_TICKS_PER_FRAME: int = 8

var tick_rate: int
var time_scale: float = 1.0
var paused: bool = false
## Interpolation share for the world as it is drawn this frame. SimRunner runs the ticks that
## [method advance] returns after drawing, so the world on screen has not run them yet: it
## sits where the previous frame's ticks left it, and the matching share is the one from
## before this frame's advance. Drawing with [method get_alpha] instead pairs a stale world
## with a newer remainder: on every frame that queues a tick, soldiers jumped back about two
## thirds of a tick and then forward by more than one (visible as a stutter in every march).
var drawn_alpha: float = 0.0

var dropped_ticks: int = 0  ## Whole ticks clipped by the catch-up cap.

var _accumulator: float = 0.0


func _init(p_tick_rate: int) -> void:
	assert(p_tick_rate > 0, "tick rate must be positive")
	tick_rate = p_tick_rate


func get_tick_duration() -> float:
	return 1.0 / float(tick_rate)


## Returns how many ticks must be simulated for a frame that lasted [param frame_delta] seconds.
func advance(frame_delta: float) -> int:
	drawn_alpha = get_alpha()
	if paused:
		return 0
	_accumulator += maxf(frame_delta, 0.0) * time_scale
	var step := get_tick_duration()
	var ticks := 0
	while _accumulator >= step and ticks < MAX_TICKS_PER_FRAME:
		_accumulator -= step
		ticks += 1
	if ticks == MAX_TICKS_PER_FRAME:
		dropped_ticks += floori(_accumulator / step)
		_accumulator = minf(_accumulator, step * 0.999)
	return ticks


## Share of the next tick already elapsed, 0..1. The renderer interpolates with it.
func get_alpha() -> float:
	return clampf(_accumulator / get_tick_duration(), 0.0, 1.0)
