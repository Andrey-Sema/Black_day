class_name CanvasLoop
extends RefCounted
## Looping decorations (pennons, flames, smoke, sparks, ripples) recorded once into a canvas
## item: while [member record] is set, a painter draws every frame of its loop, each under
## CanvasItem.draw_animation_slice, and the renderer shows the frame of the moment by its own
## clock. The fortress (LandscapeLayer) is then redrawn only when its state changes, not on
## every tick just to wave its flags. Outside a recording a painter draws the pose of the
## given tick, as before.
##
## The renderer's clock runs in real time: a recorded loop keeps its pace at any game speed and
## also while the battle is paused. Only cosmetic loops may be recorded.

## While set, painters record their loops whole (LandscapeLayer sets it around its own draw).
static var record: bool = false
## The tick a recording is made at: a painter's tick ahead of it (tick + 3) shifts its loop in
## time, so loops a painter sets apart stay apart. The poses themselves are those of the loop's
## own ticks (0 .. period), the same in every recording, and a painter may cache them.
static var origin: int = 0
## How many loops were recorded (for tests and profiling).
static var recorded: int = 0


## Draws [param pose] (called with a tick, a float) for [param tick] or, while recording, every
## [param frames] poses of its loop of [param period] ticks, one after another in time. A
## frame shows the pose of the tick the renderer's clock has reached, so a loop keeps its phase
## over a new recording.
static func paint(canvas: Node2D, tick: float, period: float, frames: int, pose: Callable) -> void:
	if not record:
		pose.call(tick)
		return
	for frame in frames:
		slice(canvas, tick, period, frames, frame)
		pose.call(frame * period / frames)
	canvas.draw_end_animation()


## While recording, starts [param frame] of a loop (see [method paint]) whose pose is that of
## tick frame * period / frames; a painter that draws its own frames ends the loop with
## CanvasItem.draw_end_animation.
static func slice(canvas: Node2D, tick: float, period: float, frames: int, frame: int) -> void:
	recorded += int(frame == 0)
	var length := period / SimWorld.TICK_RATE
	var step := length / frames
	# The last slice runs past the loop's end: rounding leaves no instant without a pose.
	var until := (frame + 1) * step if frame < frames - 1 else length * 2.0
	canvas.draw_animation_slice(length, frame * step, until, (origin - tick) / SimWorld.TICK_RATE)


## Starts recording loops at [param tick] (see [member origin]).
static func begin(tick: int) -> void:
	record = true
	origin = tick


static func end() -> void:
	record = false
	origin = 0
