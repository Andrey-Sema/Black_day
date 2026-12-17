class_name RedrawPace
extends RefCounted
## Caps how often a canvas that changes on every frame is redrawn: the countryside's and the
## field's life (CountryLife, FieldLife) redraw at most MAX_RATE times a second of real time,
## not on each of 250 frames (docs/performance/FRAME_GAP.md). A view that uncovers what the
## last drawing left out is drawn at once.
##
## The pace keeps to a schedule (one redraw per interval on average) and lets a frame a little
## early through, so 60 Hz screens with jittery frames still redraw every frame, and 144 or
## 250 Hz ones redraw about 60 times a second, not on every n-th frame.

const MAX_RATE: int = 60
const INTERVAL_USEC: int = 16_667  ## 1 s / MAX_RATE
## A frame this early for its slot still redraws (frame-time jitter on a 60 Hz screen).
const EARLY_USEC: int = 4_000

var _next_usec: int = 0
var _started: bool = false


## Whether to redraw at [param now_usec] (real time). [param uncovered]: the screen shows what
## the last drawing did not reach, so redraw regardless of the pace.
func due(now_usec: int, uncovered: bool = false) -> bool:
	if not _started:
		_started = true
		_next_usec = now_usec + INTERVAL_USEC
		return true
	if now_usec < _next_usec - EARLY_USEC:
		return uncovered  # off the schedule: it stays as it was
	var late := now_usec - _next_usec
	_next_usec = _next_usec + INTERVAL_USEC if late < INTERVAL_USEC else now_usec + INTERVAL_USEC
	return true


## The next call redraws (a new scene).
func reset() -> void:
	_started = false
